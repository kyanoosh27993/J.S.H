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

  /// نام‌های دستگاه رزرو‌شدهٔ ویندوز — هر نام فایلی با این ساقه حتی با
  /// پسوند (مثل CON.jpg) به دستگاه اشاره می‌کند نه فایل
  static const Set<String> _winReserved = {
    'CON', 'PRN', 'AUX', 'NUL',
    'COM1', 'COM2', 'COM3', 'COM4', 'COM5', 'COM6', 'COM7', 'COM8', 'COM9',
    'LPT1', 'LPT2', 'LPT3', 'LPT4', 'LPT5', 'LPT6', 'LPT7', 'LPT8', 'LPT9',
  };

  /// پیوند امن مسیر نسبی به ریشه — خروجی null یعنی مسیر نامعتبر
  /// رد می‌کند: مسیر مطلق، بخش‌های '..'، نام تهی، نویسه کنترلی،
  /// R10/DB-010: جریان داده جایگزین NTFS («:» در نام = ADS)، نام‌های
  /// دستگاه رزرو ویندوز، دنباله نقطه/فاصله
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
      // R10/DB-010 — «:» در نام بخش = جریان داده جایگزین NTFS (ADS)؛
      // روی ویندوز نوشتن در foo.jpg:evil به فایل اصلی نمی‌رسد
      if (seg.contains(':')) return null;
      // R10/DB-010 — نام دستگاه رزرو ویندوز (CON/NUL/COM1…) با هر پسوندی
      final stem = seg.split('.').first.toUpperCase();
      if (_winReserved.contains(stem)) return null;
      // R10/DB-010 — دنباله نقطه/فاصله: ویندوز بی‌صدا می‌بُرد (پنهان‌کاری نام)
      if (seg != seg.trim() || seg.endsWith('.')) return null;
    }
    return baseDir.endsWith('/')
        ? '$baseDir$rel'
        : '$baseDir/$rel';
  }

  /// R10/DB-010 — گارد symlink: آیا هیچ حلقه‌ای از زنجیره مسیر پیوند نمادین
  /// است؟ (خواندن/نوشتن از مسیر پیوندی = خواندن/نوشتن بیرون از ریشه)
  static Future<bool> symlinkFree(String path) async {
    try {
      var p = path;
      while (true) {
        if (await Link(p).exists()) return false;
        final parent = File(p).parent.path;
        if (parent == p || parent.isEmpty) break;
        p = parent;
      }
      return true;
    } catch (_) {
      return false; // شکست بررسی = ناامن
    }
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
