/// v3.6.5 — سرویس امضای مشتری (آیتم ۴ گزارش صاحب برنامه)
/// «امضای تعریف‌شده برای فروشگاه در قالب‌های چاپی به عنوان امضای فروشنده لحاظ
/// شده که کاملاً اشتباه است» — قانون ۱۷: تصویر امضای فروشگاه هرگز در کادر
/// امضای مشتری نمی‌نشیند.
///
/// نحوه اخذ امضای مشتری هنگام ثبت پذیرش یا صدور فاکتور توسط کاربر تعیین می‌شود:
///  - «خالی بماند»: پس از چاپ کاغذی از مشتری امضا گرفته می‌شود (دستی)
///  - «عکس»: انتخاب تصویر امضا (اسکن/دوربین) از فایل
///  - «قلم لمسی»: امضا با انگشت/قلم روی پد لمسی درون برنامه
///  - «اثر انگشت»: تأیید هویت با دستگاه اثر انگشت + انتخاب تصویر اثر انگشت
///    ثبت‌شده توسط اسکنر اثر انگشت (فایل تصویر خروجی اسکنر)
/// مقدار روی ticket.signature_path + ticket.signature_kind ذخیره می‌شود و
/// همه موتورهای چاپ از همین مرجع می‌خوانند.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:signature/signature.dart';

import '../models.dart';
import '../repos.dart';
import 'device_service.dart';

/// نحوه اخذ امضای مشتری
enum SigKind {
  empty('خالی — پس از چاپ با دست امضا می‌شود'),
  image('عکس امضا (فایل تصویر)'),
  stylus('قلم لمسی — امضا روی پد'),
  fingerprint('اثر انگشت — تصویر اسکنر');

  final String label;
  const SigKind(this.label);
}

class CustomerSignatureService {
  /// بایت‌های امضای مشتری از مرجع واقعی تیکت — بدون هیچ fallback فروشگاهی
  /// خروجی null یعنی کادر امضای مشتری در چاپ «خالی» می‌ماند (قانون صفر محتوای
  /// استاتیک — قانون ۲۰).
  static Future<Uint8List?> bytesForTicket(Ticket ticket) async {
    final path = ticket.signaturePath;
    if (path.isEmpty) return null;
    final f = File(path);
    if (!await f.exists()) return null;
    try {
      final b = await f.readAsBytes();
      if (b.length < 8) return null;
      final isPng = b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47;
      final isJpeg = b[0] == 0xFF && b[1] == 0xD8;
      if (!isPng && !isJpeg) return null;
      return b;
    } catch (_) {
      return null;
    }
  }

  /// پوشه ذخیره تصاویر امضا (کنار تصاویر فروشگاه)
  static Future<String> _signaturesDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = p.join(docs.path, 'JSH_images', 'signatures');
    await Directory(dir).create(recursive: true);
    return dir;
  }

  /// دیالوگ اخذ امضای مشتری — از پذیرش، جزئیات سفارش و صدور فاکتور قابل
  /// فراخوانی است. خروجی: (kind, path) ذخیره‌شده یا null (انصراف/بدون تغییر).
  static Future<(String, String)?> showCaptureSheet(
    BuildContext context, {
    required int ticketId,
    String currentKind = '',
    String currentPath = '',
  }) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          icon: const Icon(Icons.draw_outlined),
          title: const Text('امضای مشتری'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
              currentPath.isEmpty
                  ? 'نحوه اخذ امضای مشتری را انتخاب کنید:'
                  : 'امضای مشتری قبلاً ثبت شده است — می‌توانید تغییر دهید:',
              style: const TextStyle(fontSize: 12.5, height: 1.7),
            ),
            const SizedBox(height: 10),
            for (final k in SigKind.values)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: SizedBox(
                  width: 320,
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx, k.name),
                    child: Text(k.label, style: const TextStyle(fontSize: 13)),
                  ),
                ),
              ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف')),
          ],
        ),
      ),
    );
    if (choice == null) return null;

    switch (choice) {
      case 'empty':
        await TicketRepo.updateSignature(ticketId, '', '');
        return ('', '');
      case 'image':
        final path = await _pickImageFile(context);
        if (path == null) return null;
        await TicketRepo.updateSignature(ticketId, path, 'image');
        return ('image', path);
      case 'stylus':
        final path = await _stylusCapture(context, ticketId);
        if (path == null) return null;
        await TicketRepo.updateSignature(ticketId, path, 'stylus');
        return ('stylus', path);
      case 'fingerprint':
        final path = await _fingerprintCapture(context);
        if (path == null) return null;
        await TicketRepo.updateSignature(ticketId, path, 'fingerprint');
        return ('fingerprint', path);
    }
    return null;
  }

  static Future<String?> _pickImageFile(BuildContext context) async {
    try {
      final f = await openFile(acceptedTypeGroups: const [
        XTypeGroup(label: 'تصویر', extensions: ['png', 'jpg', 'jpeg'])
      ]);
      if (f == null) return null;
      final bytes = await f.readAsBytes();
      return await _saveBytes(context, bytes, 'image');
    } catch (_) {
      return null;
    }
  }

  /// پد امضای لمسی (قلم/انگشت) — PNG شفاف ذخیره می‌شود
  static Future<String?> _stylusCapture(BuildContext context, int ticketId) async {
    final ctrl = SignatureController(
        penColor: Colors.black, penStrokeWidth: 3, exportPenColor: Colors.black);
    final bytes = await showDialog<Uint8List>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('امضای مشتری روی پد'),
          content: SizedBox(
            width: 340,
            height: 240,
            child: Signature(
              controller: ctrl,
              backgroundColor: Colors.white,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                ctrl.clear();
              },
              child: const Text('پاک کردن'),
            ),
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف')),
            FilledButton(
              onPressed: () async {
                if (ctrl.isEmpty) return;
                final b = await ctrl.toPngBytes();
                if (!ctx.mounted) return;
                Navigator.pop(ctx, b);
              },
              child: const Text('ثبت امضا'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (bytes == null) return null;
    return await _saveBytes(context, bytes, 'stylus');
  }

  /// اثر انگشت: تأیید هویت با سنسور دستگاه (وقتی موجود باشد) + انتخاب فایل
  /// تصویر اثر انگشت ثبت‌شده توسط اسکنر اثر انگشت.
  /// بدون سنسور/عدم تأیید → فقط انتخاب تصویر اسکنر (فایل خروجی اسکنر)
  static Future<String?> _fingerprintCapture(BuildContext context) async {
    // local_auth 3.x — الگوی رسمی پروژه: DeviceService.authenticateFingerprint
    final ok = await DeviceService.authenticateFingerprint(
        'برای ثبت اثر انگشت مشتری، هویت را تأیید کنید');
    if (!ok && context.mounted) {
      final cont = await showDialog<bool>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تأیید هویت انجام نشد'),
            content: const Text(
                'تأیید با اثر انگشت انجام نشد. می‌توانید تصویر اثر انگشت ثبت‌شدهٔ اسکنر را انتخاب کنید یا انصراف بدهید.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('انصراف')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('انتخاب تصویر')),
            ],
          ),
        ),
      );
      if (cont != true) return null;
    }
    final path = await _pickImageFile(context);
    return path;
  }

  static Future<String?> _saveBytes(
      BuildContext context, Uint8List bytes, String tag) async {
    try {
      final dir = await _signaturesDir();
      final path =
          p.join(dir, 'sig_${ticketTag(tag)}_${DateTime.now().millisecondsSinceEpoch}.png');
      final f = File(path);
      await f.writeAsBytes(bytes, flush: true);
      return path;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('ذخیره امضا ناموفق بود: $e'),
            backgroundColor: Colors.red));
      }
      return null;
    }
  }

  static String ticketTag(String tag) => tag.isEmpty ? 'sig' : tag;
}
