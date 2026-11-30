/// ذخیره خروجی (PDF/اکسل) در مسیر دلخواه کاربر — v2.2 (مورد ۹ گزارش کاربر)
/// قبلاً بعد از ساخت فایل، explorer.exe باز می‌شد (پنجره My Documents)؛
/// اکنون دیالوگ «ذخیره به‌عنوان» باز می‌شود و کاربر مسیر را خودش انتخاب می‌کند.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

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
