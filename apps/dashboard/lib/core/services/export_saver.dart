/// ذخیره خروجی (PDF/اکسل) در مسیر دلخواه کاربر — v2.2 (مورد ۹ گزارش کاربر)
/// قبلاً بعد از ساخت فایل، explorer.exe باز می‌شد (پنجره My Documents)؛
/// اکنون دیالوگ «ذخیره به‌عنوان» باز می‌شود و کاربر مسیر را خودش انتخاب می‌کند.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

class ExportSaver {
  /// خروجی تولیدشده (PDF/اکسل) را به مسیر انتخابی کاربر منتقل/ذخیره می‌کند.
  /// هیچ Explorer ای باز نمی‌شود. اگر کاربر لغو کند، فایل تولیدشده دست‌نخورده
  /// می‌ماند و مسیرش برگردانده می‌شود تا در پیام به کاربر اعلام شود.
  static Future<String> saveGenerated(
    BuildContext context,
    String generatedPath,
    String suggestedName,
  ) async {
    final mess = ScaffoldMessenger.of(context);
    try {
      final loc = await getSaveLocation(suggestedName: suggestedName);
      if (loc == null) {
        return generatedPath; // لغو — همان مسیر پیش‌فرض می‌ماند
      }
      final bytes = await File(generatedPath).readAsBytes();
      final dest = File(loc.path);
      await dest.writeAsBytes(bytes, flush: true);
      mess.showSnackBar(SnackBar(
        content: Text('فایل ذخیره شد: ${dest.path}'),
      ));
      return dest.path;
    } catch (e) {
      mess.showSnackBar(SnackBar(
        content: Text('ذخیره در مسیر انتخابی ناموفق بود: $e'),
        backgroundColor: Colors.red,
      ));
      return generatedPath;
    }
  }

  /// v2.3 (مورد ۲ گزارش کاربر) — دکمه چاپ: انتخاب کاربر بین
  /// «چاپ مستقیم» (پنجره چاپ ویندوز با پیش‌نمایش) و «ذخیره در مسیر دلخواه» —
  /// هیچ Explorer ای باز نمی‌شود
  static Future<void> printOrSave(
    BuildContext context,
    String generatedPath,
    String suggestedName,
  ) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          icon: const Icon(Icons.print_outlined),
          title: const Text('چاپ / ذخیره سند'),
          content: const Text(
            'PDF سند ساخته شد. چاپ مستقیم پنجره چاپ ویندوز را باز می‌کند و '
            'ذخیره PDF فایل را در مسیری که انتخاب می‌کنید می‌نویسد.',
            style: TextStyle(fontSize: 12.5, height: 1.8),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف')),
            OutlinedButton.icon(
              icon: const Icon(Icons.save, size: 16),
              label: const Text('ذخیره در مسیر دلخواه'),
              onPressed: () => Navigator.pop(ctx, 'save'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.print, size: 16),
              label: const Text('چاپ مستقیم'),
              onPressed: () => Navigator.pop(ctx, 'print'),
            ),
          ],
        ),
      ),
    );
    if (choice == 'save') {
      await saveGenerated(context, generatedPath, suggestedName);
    } else if (choice == 'print') {
      await directPrint(context, generatedPath);
    }
  }

  /// چاپ مستقیم فایل PDF از طریق پنجره چاپ سیستم‌عامل
  static Future<void> directPrint(
      BuildContext context, String pdfPath) async {
    try {
      final bytes = await File(pdfPath).readAsBytes();
      await Printing.layoutPdf(onLayout: (_) => bytes);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('چاپ ناموفق بود: $e'),
        backgroundColor: Colors.red,
      ));
    }
  }

  /// ساخت فایل از بایت‌ها و ذخیره در مسیر انتخابی کاربر
  static Future<String?> saveBytes(
    BuildContext context,
    List<int> bytes,
    String suggestedName,
  ) async {
    final mess = ScaffoldMessenger.of(context);
    try {
      final loc = await getSaveLocation(suggestedName: suggestedName);
      if (loc == null) return null;
      final dest = File(loc.path);
      await dest.writeAsBytes(bytes, flush: true);
      mess.showSnackBar(SnackBar(
        content: Text('فایل ذخیره شد: ${dest.path}'),
      ));
      return dest.path;
    } catch (e) {
      mess.showSnackBar(SnackBar(
        content: Text('ذخیره ناموفق بود: $e'),
        backgroundColor: Colors.red,
      ));
      return null;
    }
  }
}
