import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'payment_reminder_service.dart';

enum WhatsAppShareResult {
  /// WhatsApp opened on the customer's chat with the PDF attached.
  opened,

  /// WhatsApp / WhatsApp Business is not installed.
  notInstalled,

  /// The customer's number can't be used.
  invalidNumber,

  /// Not supported on this phone (e.g. iPhone) or the call failed.
  unavailable,
}

/// Sends a PDF straight to one phone number's WhatsApp chat (Android).
///
/// The PDF is written to the app cache and handed to WhatsApp through a
/// FileProvider (see MainActivity.kt). The owner only taps WhatsApp's own
/// Send button.
class WhatsAppShareService {
  WhatsAppShareService._();
  static final WhatsAppShareService instance = WhatsAppShareService._();

  static const MethodChannel _channel =
  MethodChannel('com.mygoatfarms.app/whatsapp');

  Future<WhatsAppShareResult> sharePdfToNumber({
    required Uint8List bytes,
    required String fileName,
    required String mobile,
    String caption = '',
    String label = '',
  }) async {
    final phone = PaymentReminderService.instance.normalizePhone(mobile);
    if (phone == null) return WhatsAppShareResult.invalidNumber;

    // dart:io's Platform throws on web, so check kIsWeb first.
    if (kIsWeb || !Platform.isAndroid) return WhatsAppShareResult.unavailable;

    try {
      final tmp = await getTemporaryDirectory();
      final dir = Directory('${tmp.path}/bill_pdfs');
      if (!await dir.exists()) await dir.create(recursive: true);

      final safeName =
      fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final file = File('${dir.path}/$safeName');
      await file.writeAsBytes(bytes, flush: true);

      final reply = await _channel.invokeMethod<String>('sharePdfToNumber', {
        'path': file.path,
        'phone': phone,
        'caption': caption,
        'label': label,
      });

      return reply == 'not_installed'
          ? WhatsAppShareResult.notInstalled
          : WhatsAppShareResult.opened;
    } on PlatformException {
      return WhatsAppShareResult.unavailable;
    } on MissingPluginException {
      return WhatsAppShareResult.unavailable;
    }
  }
}