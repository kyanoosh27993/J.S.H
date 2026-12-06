/// گارد فایل‌ها — فاز ۱ Commercial 3.0
/// محافظت مسیر (Path Traversal / Zip Slip) و اعتبارسنجی فایل ورودی
/// همه استخراج‌ها/بازیابی‌های فایل باید از SafePath بگذرند تا هیچ فایلی
/// خارج از محدوده مجاز نوشته یا بازخوانی نشود.
library;

import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';

class SafePath {
  SafePath._();

  /// پیوند امن مسیر نسبی به ریشه — خروجی null یعنی مسیر نامعتبر
  /// رد می‌کند: مسیر مطلق، بخش‌های '..'، نام تهی، نویسه کنترلی
  static String? resolve(String baseDir, String relative) {
    final rel = relative.trim().replaceAll('\\', '/');
    if (rel.isEmpty) return null;
    if (rel.startsWith('/') || rel.startsWith(RegExp(r'[A-Za-z]:'))) {
      return null; // مسیر مطلق
    }
    if (rel.codeUnits.any((c) => c < 32)) return null; // نویسه کنترلی
    final parts = rel.split('/');
    for (final seg in parts) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') return null; // Zip Slip / Path Traversal
    }
    return baseDir.endsWith('/')
        ? '$baseDir$rel'
        : '$baseDir/$rel';
  }
}

/// گارد فایل ورودی — پسوند مجاز و اندازه
class FileGuard {
  FileGuard._();

  /// پسوندهای مجاز برای فایل‌های بازیابی‌شده از آینه بک‌آپ
  /// (عکس‌ها و اسناد — اجرایی/اسکریپت هرگز)
  static const List<String> allowedRestoreExts = [
    '.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp',
    '.pdf', '.txt', '.json',
  ];

  static const int maxAttachmentBytes = 20 * 1024 * 1024; // ۲۰ مگابایت

  /// آیا پسوند فایل برای بازیابی مجاز است؟
  static bool extensionAllowed(String fileName) {
    final ext = _extOf(fileName);
    if (ext.isEmpty) return false;
    return allowedRestoreExts.contains(ext);
  }

  static String _extOf(String name) {
    final i = name.lastIndexOf('.');
    return i < 0 ? '' : name.substring(i).toLowerCase();
  }

  /// آیا اندازه در محدوده مجاز است؟
  static bool sizeAllowed(int bytes) =>
      bytes > 0 && bytes <= maxAttachmentBytes;

  /// هش SHA-256 محتوای فایل — برای مانیفست بک‌آپ
  static String hashBytes(List<int> bytes) =>
      sha256.convert(bytes).toString();

  /// ساخت مانیفست JSON از فهرست فایل‌ها (نام نسبی → sha256)
  static String buildManifest(Map<String, List<int>> files) {
    final map = <String, String>{};
    for (final e in files.entries) {
      map[e.key] = hashBytes(e.value);
    }
    return jsonEncode({'version': 1, 'files': map});
  }
}
