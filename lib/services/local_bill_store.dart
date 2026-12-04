import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/bill_settings_model.dart';
import '../models/monthly_bill_model.dart';

/// Keeps a copy of every monthly-bill PDF on THIS phone and remembers it in
/// a small SQLite table, so opening, sharing or downloading a bill that was
/// already made does not build the PDF again.
///
/// Where the files live:
///   <app folder>/MyGoatFarm/Bills/Bill_<bill number>.pdf
/// On Android this is the app's own storage on the phone (no storage
/// permission is needed there). On iOS it is the app's documents folder.
///
/// How a saved PDF is checked before it is reused:
///   1. SQLite has a row for this bill id,
///   2. the file is still on the phone and has the size that was saved, and
///   3. a fingerprint of everything printed on the PDF (the bill and the
///      bill settings) is unchanged.
/// If any of those fails the PDF is built again and saved over the old one,
/// so a payment, an edit, or a new bill number can never show an old PDF.
///
/// Nothing here can stop a bill from opening: every failure falls back to
/// building the PDF as before.
class LocalBillStore {
  LocalBillStore._();

  static final LocalBillStore instance = LocalBillStore._();

  /// The app folder name.
  static const String folderName = 'MyGoatFarm';
  static const String _billsSubfolder = 'Bills';

  /// Raise this number whenever the PDF layout code changes, so every saved
  /// PDF is rebuilt once with the new layout.
  static const int pdfVersion = 1;

  static const String _table = 'local_bill_files';

  Database? _db;
  Future<Database>? _opening;

  // ===========================================================================
  // PUBLIC
  // ===========================================================================

  /// The saved PDF for [bill], or null when there is none or it is out of
  /// date (see the class comment).
  Future<Uint8List?> read(MonthlyBill bill, BillSettings settings) async {
    try {
      final db = await _database();
      final rows = await db.query(
        _table,
        where: 'bill_id = ?',
        whereArgs: [bill.id],
        limit: 1,
      );
      if (rows.isEmpty) return null;

      final row = rows.first;
      if (row['fingerprint'] != _fingerprint(bill, settings)) return null;

      final file = File(row['file_path'] as String);
      if (!await file.exists()) return null;

      final bytes = await file.readAsBytes();
      if (bytes.length != (row['size_bytes'] as int)) return null;

      return bytes;
    } catch (e) {
      _log('read failed: $e');
      return null;
    }
  }

  /// Saves [bytes] as the PDF of [bill] and records it in SQLite. Replaces
  /// any older PDF of the same bill id.
  Future<void> save(
      MonthlyBill bill,
      BillSettings settings,
      Uint8List bytes,
      ) async {
    try {
      final dir = await _billsDirectory();
      final path = '${dir.path}/${_fileName(bill)}';

      // Write to a temporary file first so a half-written PDF is never
      // mistaken for a good one.
      final temp = File('$path.tmp');
      await temp.writeAsBytes(bytes, flush: true);
      final target = File(path);
      if (await target.exists()) await target.delete();
      await temp.rename(path);

      final db = await _database();
      final old = await db.query(
        _table,
        columns: ['file_path', 'created_at'],
        where: 'bill_id = ?',
        whereArgs: [bill.id],
        limit: 1,
      );

      final now = DateTime.now().millisecondsSinceEpoch;
      await db.insert(
        _table,
        {
          'bill_id': bill.id,
          'bill_number': bill.billNumber,
          'customer_id': bill.customerId,
          'period_key': _periodKey(bill),
          'file_path': path,
          'fingerprint': _fingerprint(bill, settings),
          'size_bytes': bytes.length,
          'created_at': old.isEmpty ? now : old.first['created_at'] as int,
          'updated_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      // A bill that was deleted and made again keeps its id but gets a new
      // bill number, so the old file has a different name: remove it.
      if (old.isNotEmpty) {
        final oldPath = old.first['file_path'] as String;
        if (oldPath != path) await _deleteQuietly(oldPath);
      }
    } catch (e) {
      _log('save failed: $e');
    }
  }

  /// Forgets a bill's saved PDF (file and SQLite row). Safe to call for a
  /// bill that was never saved.
  Future<void> remove(String billId) async {
    try {
      final db = await _database();
      final rows = await db.query(
        _table,
        columns: ['file_path'],
        where: 'bill_id = ?',
        whereArgs: [billId],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        await _deleteQuietly(rows.first['file_path'] as String);
      }
      await db.delete(_table, where: 'bill_id = ?', whereArgs: [billId]);
    } catch (e) {
      _log('remove failed: $e');
    }
  }

  // ===========================================================================
  // FILES
  // ===========================================================================

  Future<Directory> _billsDirectory() async {
    Directory? base;
    if (Platform.isAndroid) {
      try {
        base = await getExternalStorageDirectory();
      } catch (_) {
        base = null;
      }
    }
    base ??= await getApplicationDocumentsDirectory();

    final dir = Directory('${base.path}/$folderName/$_billsSubfolder');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  String _fileName(MonthlyBill bill) {
    final raw = bill.billNumber.trim().isEmpty ? bill.id : bill.billNumber;
    final safe = raw.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return 'Bill_$safe.pdf';
  }

  Future<void> _deleteQuietly(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  // ===========================================================================
  // SQLITE
  // ===========================================================================

  Future<Database> _database() {
    final ready = _db;
    if (ready != null) return Future.value(ready);
    return _opening ??= _open();
  }

  Future<Database> _open() async {
    try {
      final dir = await getDatabasesPath();
      final db = await openDatabase(
        '$dir/mygoatfarm_local.db',
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
CREATE TABLE $_table (
  bill_id TEXT PRIMARY KEY,
  bill_number TEXT NOT NULL,
  customer_id TEXT NOT NULL,
  period_key TEXT NOT NULL,
  file_path TEXT NOT NULL,
  fingerprint TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
)''');
          await db.execute(
            'CREATE INDEX idx_${_table}_customer ON $_table(customer_id)',
          );
        },
      );
      _db = db;
      return db;
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  // ===========================================================================
  // FINGERPRINT
  // ===========================================================================

  String _periodKey(MonthlyBill bill) {
    final m = bill.billingMonth;
    return '${m.year}-${m.month.toString().padLeft(2, '0')}';
  }

  /// A short code for everything printed on the PDF. It is built from the
  /// full bill and the full bill settings, so adding a field to either one
  /// later is picked up without touching this file.
  String _fingerprint(MonthlyBill bill, BillSettings settings) {
    final buffer = StringBuffer('v$pdfVersion|');
    _write(buffer, bill.toMap());
    buffer.write('|');
    _write(buffer, settings.toMap());
    return _hash(buffer.toString().codeUnits);
  }

  void _write(StringBuffer b, Object? v) {
    if (v == null) {
      b.write('~');
    } else if (v is Map) {
      final entries = v.entries.toList()
        ..sort((a, c) => a.key.toString().compareTo(c.key.toString()));
      b.write('{');
      for (final e in entries) {
        b.write(e.key.toString());
        b.write(':');
        _write(b, e.value);
        b.write(',');
      }
      b.write('}');
    } else if (v is Iterable) {
      b.write('[');
      for (final e in v) {
        _write(b, e);
        b.write(',');
      }
      b.write(']');
    } else if (v is Timestamp) {
      b.write('t${v.millisecondsSinceEpoch}');
    } else if (v is Blob) {
      b.write('blob${v.bytes.length}:${_hash(v.bytes)}');
    } else if (v is FieldValue) {
      b.write('fv');
    } else {
      b.write(v.toString());
    }
  }

  /// Two 32-bit FNV-style hashes joined into one 64-bit hex code.
  String _hash(Iterable<int> units) {
    var h1 = 0x811C9DC5;
    var h2 = 0x9E3779B9;
    for (final u in units) {
      h1 = ((h1 ^ u) * 0x01000193) & 0xFFFFFFFF;
      h2 = ((h2 ^ u) * 0x85EBCA6B) & 0xFFFFFFFF;
    }
    return h1.toRadixString(16).padLeft(8, '0') +
        h2.toRadixString(16).padLeft(8, '0');
  }

  void _log(String message) {
    if (kDebugMode) debugPrint('LocalBillStore: $message');
  }
}