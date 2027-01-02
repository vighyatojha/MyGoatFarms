import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/customer_sales_history.dart';
import '../models/farm_model.dart';
import 'firestore_service.dart';

const _green = PdfColor.fromInt(0xFF166B30);
const _tint = PdfColor.fromInt(0xFFEDF6EF);
const _line = PdfColor.fromInt(0xFFDDE5DF);
const _grey = PdfColor.fromInt(0xFF66736A);
const _blue = PdfColor.fromInt(0xFF1E73C8);

pw.TextStyle _t(
    double size, {
      PdfColor color = PdfColors.black,
      bool bold = false,
    }) => pw.TextStyle(
  fontSize: size,
  color: color,
  fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
);

pw.BoxDecoration _box(PdfColor fill, {double radius = 10, PdfColor? border}) =>
    pw.BoxDecoration(
      color: fill,
      borderRadius: pw.BorderRadius.circular(radius),
      border: border == null ? null : pw.Border.all(color: border),
    );

pw.Widget _chip(
    String text, {
      PdfColor fill = PdfColors.white,
      PdfColor color = PdfColors.black,
    }) => pw.Container(
  padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 3),
  decoration: _box(fill, radius: 8, border: _line),
  child: pw.Text(text, style: _t(7.5, color: color, bold: true)),
);

/// Builds the customer's trading statement and opens the share sheet.
Future<void> shareCustomerLedger(
    String farmId,
    String name,
    CustomerSalesHistory h,
    ) async {
  final farm = await FirestoreService.instance
      .getFarmById(farmId)
      .timeout(FirestoreService.timeout);
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(
      base: await PdfGoogleFonts.notoSansRegular(),
      bold: await PdfGoogleFonts.notoSansBold(),
    ),
  );

  pw.MemoryImage? logo;
  try {
    final own = farm?.profileImage;
    logo = pw.MemoryImage(
      own != null && own.isNotEmpty
          ? own
          : (await rootBundle.load('assets/icon/app_icon.png')).buffer
          .asUint8List(),
    );
  } catch (_) {
    logo = null;
  }

  final money = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );
  final day = DateFormat('dd MMM yyyy');
  final now = DateTime.now();

  // Oldest first to work out the running balance, then shown newest first.
  var balance = 0.0;
  final rows = <(AccountHistoryEntry, double)>[];
  for (final e in h.accountHistory.reversed) {
    if (e.isBill) {
      balance -= e.amount;
    } else if (e.kind == MoneyEventKind.received) {
      balance += e.amount;
    } else if (e.kind == MoneyEventKind.adjusted) {
      balance -= e.amount;
    }
    rows.add((e, balance));
  }

  final dates = [
    for (final r in rows)
      if (r.$1.date != null) r.$1.date!,
  ]..sort();
  String period() {
    if (dates.isEmpty) return '-';
    final a = dates.first, b = dates.last;
    final end = DateFormat('MMM yyyy').format(b);
    if (a.year == b.year && a.month == b.month) return end;
    return '${DateFormat(a.year == b.year ? 'MMM' : 'MMM yyyy').format(a)} - $end';
  }

  final ref = h.lines.isEmpty ? '' : h.lines.first.id;
  final payments = rows
      .where((r) => r.$1.kind == MoneyEventKind.received)
      .length;
  final bills = rows.where((r) => r.$1.isBill).length;
  final farmName = farm?.farmName.trim() ?? '';
  final address = farm?.address.trim() ?? '';
  final contact = [
    farm?.mobileNumber.trim() ?? '',
    farm?.email.trim() ?? '',
  ].where((s) => s.isNotEmpty).join('  |  ');

  pw.Widget header() => pw.Container(
    padding: const pw.EdgeInsets.all(18),
    decoration: _box(_green, radius: 12),
    child: pw.Row(
      children: [
        if (logo != null) ...[
          pw.Container(
            width: 52,
            height: 52,
            padding: const pw.EdgeInsets.all(2),
            decoration: const pw.BoxDecoration(
              color: PdfColors.white,
              shape: pw.BoxShape.circle,
            ),
            child: pw.ClipOval(child: pw.Image(logo, fit: pw.BoxFit.cover)),
          ),
          pw.SizedBox(width: 14),
        ],
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                farmName.isEmpty ? 'My Goat Farms' : farmName,
                style: _t(18, color: PdfColors.white, bold: true),
              ),
              if (address.isNotEmpty)
                pw.Text(address, style: _t(9, color: PdfColors.white)),
              if (contact.isNotEmpty)
                pw.Text(contact, style: _t(9, color: PdfColors.white)),
            ],
          ),
        ),
        pw.SizedBox(width: 12),
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Text(
              'CUSTOMER LEDGER STATEMENT',
              style: _t(8.5, color: PdfColors.white, bold: true),
            ),
            pw.SizedBox(height: 6),
            _chip(ref.isEmpty ? 'TRADING' : 'TRADING  ·  $ref', color: _blue),
          ],
        ),
      ],
    ),
  );

  pw.Widget fact(String label, String value) => pw.Padding(
    padding: const pw.EdgeInsets.only(left: 22),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(label, style: _t(8, color: _grey)),
        pw.Text(value, style: _t(10, bold: true)),
      ],
    ),
  );

  pw.Widget customer() => pw.Container(
    padding: const pw.EdgeInsets.all(14),
    decoration: _box(const PdfColor.fromInt(0xFFF6F9F7), border: _line),
    child: pw.Row(
      children: [
        pw.Container(
          width: 36,
          height: 36,
          alignment: pw.Alignment.center,
          decoration: const pw.BoxDecoration(
            color: _tint,
            shape: pw.BoxShape.circle,
          ),
          child: pw.Text(
            name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
            style: _t(15, color: _green, bold: true),
          ),
        ),
        pw.SizedBox(width: 12),
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Row(
                children: [
                  pw.Text('CUSTOMER', style: _t(8, color: _grey, bold: true)),
                  pw.SizedBox(width: 8),
                  _chip('Trading Account', color: _blue),
                ],
              ),
              pw.Text(name, style: _t(13, bold: true)),
              pw.Text(
                'Goat Trading (Buy & Sell)',
                style: _t(8.5, color: _grey),
              ),
            ],
          ),
        ),
        fact('Statement Date', day.format(now)),
        fact('Statement Period', period()),
      ],
    ),
  );

  pw.Widget stat(
      String label,
      double value,
      String note, {
        bool highlight = false,
      }) => pw.Expanded(
    child: pw.Container(
      padding: const pw.EdgeInsets.all(14),
      decoration: _box(highlight ? _tint : PdfColors.white, border: _line),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label,
            style: _t(9, color: highlight ? _green : _grey, bold: highlight),
          ),
          pw.Text(
            money.format(value),
            style: _t(
              17,
              color: highlight ? _green : PdfColors.black,
              bold: true,
            ),
          ),
          pw.Text(note, style: _t(8, color: _grey)),
        ],
      ),
    ),
  );

  pw.Widget cell(pw.Widget child, {bool right = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 9),
    child: pw.Align(
      alignment: right ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
      child: child,
    ),
  );

  String signed(double v) => v.abs() < 0.005
      ? money.format(0)
      : '${money.format(v.abs())} ${v > 0 ? 'Cr' : 'Due'}';

  pw.TableRow entryRow(int i, (AccountHistoryEntry, double) r) {
    final (e, running) = r;
    final received = e.kind == MoneyEventKind.received;
    final type = e.isBill
        ? 'Sale Bill'
        : received
        ? 'Payment Received'
        : e.kind == MoneyEventKind.voided
        ? 'Voided (not counted)'
        : 'Adjustment';
    // detail is "sale id · method or goats · note"
    final parts = e.detail.split(' · ');
    return pw.TableRow(
      verticalAlignment: pw.TableCellVerticalAlignment.middle,
      decoration: pw.BoxDecoration(
        color: i.isOdd ? const PdfColor.fromInt(0xFFF4F9F5) : PdfColors.white,
        border: const pw.Border(bottom: pw.BorderSide(color: _line)),
      ),
      children: [
        cell(pw.Text(e.date == null ? '-' : day.format(e.date!), style: _t(9))),
        cell(
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(e.title, style: _t(9.5, bold: true)),
              pw.Text(type, style: _t(7.5, color: _grey)),
            ],
          ),
        ),
        cell(
          pw.Wrap(
            spacing: 5,
            runSpacing: 3,
            crossAxisAlignment: pw.WrapCrossAlignment.center,
            children: [
              pw.Text(e.saleId, style: _t(9)),
              for (final p in parts.skip(1)) _chip(p),
            ],
          ),
        ),
        cell(
          pw.Text(
            '${received
                ? '+ '
                : e.kind == MoneyEventKind.adjusted
                ? '- '
                : ''}${money.format(e.amount)}',
            style:
            _t(
              9.5,
              color: received ? _green : PdfColors.black,
              bold: true,
            ).copyWith(
              decoration: e.kind == MoneyEventKind.voided
                  ? pw.TextDecoration.lineThrough
                  : null,
            ),
          ),
          right: true,
        ),
        cell(pw.Text(signed(running), style: _t(9, bold: true)), right: true),
      ],
    );
  }

  // Goats sold: one row per sale (h.lines holds each sale once), oldest
  // first, including bookings still waiting for delivery.
  final sales = h.lines.reversed.toList();
  final goatTotal = sales.fold(0, (t, l) => t + l.goatCount);

  String statusOf(CustomerSaleLine l) => switch (l.stage) {
    SaleStage.delivered => 'Delivered',
    SaleStage.waiting => 'Wait on Delivery',
    SaleStage.onHold => 'Booking & Holding',
    SaleStage.transferredToPalai => 'Moved to Palai',
  };

  final statusCounts = <String, int>{};
  for (final l in sales) {
    statusCounts.update(
      statusOf(l),
          (n) => n + l.goatCount,
      ifAbsent: () => l.goatCount,
    );
  }

  String goatsOf(CustomerSaleLine l) {
    if (l.sale.isLotSale) return l.lots.keys.join(', ');
    return l.goats
        .map((g) {
      final info = [g.breed, g.gender].where((v) => v.isNotEmpty).join(', ');
      return info.isEmpty ? g.tag : '${g.tag} ($info)';
    })
        .join('\n');
  }

  pw.TableRow saleRow(int i, CustomerSaleLine l) {
    // Open bookings are not billed yet, so their figures are estimates.
    var bill = '-';
    var due = '-';
    if (l.priceNotTracked) {
      bill = 'Not recorded';
    } else if (!l.isOpen) {
      bill = money.format(l.total);
      due = money.format(l.balance);
    } else if (l.estimateNeedsWeight) {
      bill = 'At pickup';
      due = 'At pickup';
    } else {
      final estimate = l.estimate(now);
      if (estimate != null) {
        bill = '${money.format(estimate.payable)}\n(estimate)';
        due = '${money.format(estimate.balanceDue)}\n(estimate)';
      }
    }

    return pw.TableRow(
      decoration: pw.BoxDecoration(
        color: i.isOdd ? const PdfColor.fromInt(0xFFF4F9F5) : PdfColors.white,
        border: const pw.Border(bottom: pw.BorderSide(color: _line)),
      ),
      children: [
        cell(
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(l.id, style: _t(9, bold: true)),
              pw.Text(
                l.date == null ? '-' : day.format(l.date!),
                style: _t(7.5, color: _grey),
              ),
            ],
          ),
        ),
        cell(
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                '${l.goatCount} goat${l.goatCount == 1 ? '' : 's'}',
                style: _t(9, bold: true),
              ),
              pw.Text(goatsOf(l), style: _t(7.5, color: _grey)),
            ],
          ),
        ),
        cell(pw.Text(statusOf(l), style: _t(8.5))),
        cell(pw.Text(bill, style: _t(8.5)), right: true),
        cell(
          pw.Text(
            l.priceNotTracked ? '-' : money.format(l.received),
            style: _t(8.5),
          ),
          right: true,
        ),
        cell(pw.Text(due, style: _t(8.5, bold: true)), right: true),
      ],
    );
  }

  const widths = {
    0: pw.FlexColumnWidth(1.5),
    1: pw.FlexColumnWidth(2.2),
    2: pw.FlexColumnWidth(2),
    3: pw.FlexColumnWidth(1.7),
    4: pw.FlexColumnWidth(1.8),
  };

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      footer: (context) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 12),
        padding: const pw.EdgeInsets.only(top: 10),
        decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: _green)),
        ),
        child: pw.Row(
          children: [
            pw.Text('My Goat Farms', style: _t(9.5, color: _green, bold: true)),
            pw.Text(
              '   |   Grow Together, Prosper Together',
              style: _t(8.5, color: _grey),
            ),
            pw.Spacer(),
            _chip(
              'Page ${context.pageNumber} of ${context.pagesCount}',
              fill: _tint,
              color: _green,
            ),
          ],
        ),
      ),
      build: (_) => [
        header(),
        pw.SizedBox(height: 14),
        customer(),
        pw.SizedBox(height: 14),
        pw.Row(
          children: [
            stat(
              'Total Billed',
              h.totalBought,
              '$bills bill${bills == 1 ? '' : 's'} raised',
            ),
            pw.SizedBox(width: 10),
            stat(
              'Total Received',
              h.ledgerReceived,
              '$payments payment${payments == 1 ? '' : 's'} recorded',
              highlight: true,
            ),
            pw.SizedBox(width: 10),
            stat(
              'Pending Balance',
              h.pending,
              h.pending > 0 ? 'Payment due' : 'Settled',
            ),
          ],
        ),
        if (sales.isNotEmpty) ...[
          pw.SizedBox(height: 16),
          pw.Row(
            children: [
              pw.Text('Goats Sold', style: _t(11, bold: true)),
              pw.SizedBox(width: 8),
              _chip('$goatTotal Goat${goatTotal == 1 ? '' : 's'}', fill: _tint),
            ],
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            statusCounts.entries.map((e) => '${e.key}: ${e.value}').join('   |   '),
            style: _t(8.5, color: _grey),
          ),
          pw.SizedBox(height: 8),
          pw.Table(
            columnWidths: const {
              0: pw.FlexColumnWidth(1.5),
              1: pw.FlexColumnWidth(2.2),
              2: pw.FlexColumnWidth(1.5),
              3: pw.FlexColumnWidth(1.7),
              4: pw.FlexColumnWidth(1.6),
              5: pw.FlexColumnWidth(1.6),
            },
            children: [
              pw.TableRow(
                repeat: true,
                decoration: const pw.BoxDecoration(color: _green),
                children: [
                  for (final (i, title) in [
                    'Sale',
                    'Goats',
                    'Status',
                    'Bill',
                    'Received',
                    'Due',
                  ].indexed)
                    cell(
                      pw.Text(
                        title,
                        style: _t(9, color: PdfColors.white, bold: true),
                      ),
                      right: i > 2,
                    ),
                ],
              ),
              for (final (i, l) in sales.indexed) saleRow(i, l),
            ],
          ),
        ],
        pw.SizedBox(height: 16),
        pw.Row(
          children: [
            pw.Text('Ledger Transactions', style: _t(11, bold: true)),
            pw.SizedBox(width: 8),
            _chip('${rows.length} Entries', fill: _tint),
            pw.Spacer(),
            pw.Text('All amounts in INR (₹)', style: _t(8, color: _grey)),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Table(
          columnWidths: widths,
          children: [
            pw.TableRow(
              repeat: true,
              decoration: const pw.BoxDecoration(color: _green),
              children: [
                for (final (i, title) in [
                  'Date',
                  'Entry',
                  'Details',
                  'Amount',
                  'Balance',
                ].indexed)
                  cell(
                    pw.Text(
                      title,
                      style: _t(9, color: PdfColors.white, bold: true),
                    ),
                    right: i > 2,
                  ),
              ],
            ),
            for (final (i, r) in rows.reversed.indexed) entryRow(i, r),
          ],
        ),
        pw.Container(
          color: _tint,
          padding: const pw.EdgeInsets.all(10),
          child: pw.Row(
            children: [
              pw.Text(
                'Closing Summary (${day.format(now)})',
                style: _t(9.5, color: _green, bold: true),
              ),
              pw.Spacer(),
              pw.Text(
                'Received ${money.format(h.ledgerReceived)}',
                style: _t(9.5, color: _green, bold: true),
              ),
              pw.SizedBox(width: 24),
              pw.Text(
                '${money.format(h.pending)} Due',
                style: _t(9.5, color: _green, bold: true),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 14),
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(12),
          decoration: _box(const PdfColor.fromInt(0xFFF8FAF9), border: _line),
          child: pw.Text(
            'This is a system-generated ledger statement from My Goat Farms. Please verify entries and '
                'contact ${farmName.isEmpty ? 'the farm' : farmName} for any discrepancies.',
            style: _t(8.5, color: _grey),
          ),
        ),
      ],
    ),
  );

  await Printing.sharePdf(
    bytes: await doc.save(),
    filename: 'ledger_statement.pdf',
  );
}