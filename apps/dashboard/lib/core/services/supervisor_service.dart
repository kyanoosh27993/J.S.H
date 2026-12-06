/// اکانت سوپروایزر — قاعده ۹ و ۱۲
/// رمز در سورس فقط به‌صورت SHA-256 با نمک ثابت برنامه ذخیره می‌شود؛
/// حالت سوپروایزر فقط در حافظه نشست است و هر عملیت آن در audit_log ثبت می‌شود.
/// ضد دستکاری لایسنس: HMAC رکورد لایسنس — ویرایش دستی بانک قفل برنامه را فعال می‌کند.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../db/db.dart';
import '../repos.dart';
import 'auth_service.dart';

class SupervisorService {
  // SEC-005 (v3.6.1) — هش سوپروایزر از SHA-256 تک‌دوری با نمک ثابت عمومی
  // به PBKDF2-SHA256 با ۶۰٬۰۰۰ دور ارتقا یافت (فرمت ذخیره‌سازی هم‌خانواده
  // رمز کاربران — AuthService.strongHash).
  // رمز خام تغییری نکرده است — فقط شکستن هش کامپایل‌شده با دیکشنری/
  // بروت‌فورس دیگر عملی نیست (قبل: یک SHA-256 = میلیاردها تلاش در ثانیه).
  static const String _salt = 'e2a15ca0cbb1d0fb';
  static const String _hash =
      'pbkdf2\$60000\$5s8YF9Qg3CNbRXUUfDvtmclQBbP11bXX8D44Y4cAXCg=';

  // قفل تلاش‌های ناموفق — فقط در حافظه نشست
  static int _fails = 0;
  static DateTime? _lockedUntil;

  static bool _active = false;
  static bool get active => _active;
  static bool get isLockedNow =>
      _lockedUntil != null && DateTime.now().isBefore(_lockedUntil!);
  static int get failCount => _fails;

  static Future<bool> login(String password) async {
    if (isLockedNow) return false;
    // SEC-005 — مقایسه PBKDF2 (فرمت جدید، زمان‌ثابت) — مسیر قدیمی SHA-256 حذف شد
    final ok = AuthService.verifyStrongHash(_hash, _salt, password);
    // بند ۱۵ نسخه ۳ — رمز اکانت سازنده نیز به‌عنوان کد سوپروایزر پذیرفته می‌شود
    final creatorOk = AuthService.fixedTimeEquals(
        sha256
            .convert(utf8.encode(AuthService.creatorSalt + password))
            .toString(),
        AuthService.creatorHash);
    if (ok || creatorOk) {
      _active = true;
      _fails = 0;
      await AuditRepo.log(
          'supervisor_login',
          creatorOk
              ? 'ورود سوپروایزر با رمز سازنده — ${DateTime.now().toIso8601String()}'
              : 'ورود سوپروایزر — ${DateTime.now().toIso8601String()}');
      return true;
    }
    _fails++;
    if (_fails >= 5) {
      _lockedUntil = DateTime.now().add(const Duration(minutes: 5));
      await AuditRepo.log(
          'supervisor_lockout', '۵ تلاش ناموفق ورود سوپروایزر — قفل ۵ دقیقه');
    }
    await AuditRepo.log('supervisor_fail', 'تلاش ناموفق #$_fails');
    return false;
  }

  static void logout() {
    _active = false;
  }
}

/// ثبت رویدادهای حساس امنیتی — فاز ۱ Commercial 3.0: زنجیره هش ضد دست‌کاری
/// هر رکورد هشِ (هشِ رکورد قبل | عملیات | شرح | زمان) را دارد؛ ویرایش یا حذف
/// دستی ردیف‌ها با AuditRepo.verifyChain قابل کشف است.
class AuditRepo {
  static Future<void> log(String action, String detail, {int? userId}) async {
    try {
      final db = await Db.instance();
      // زنجیره — هش رکورد قبلی را می‌خوانیم (قدیمی‌ها row_hash='' دارند)
      Map<String, Object?>? prev;
      try {
        final rows =
            await db.query('audit_log', orderBy: 'id DESC', limit: 1);
        if (rows.isNotEmpty) prev = rows.first;
      } catch (_) {}
      final prevHash = (prev?['row_hash'] ?? '') as String;
      final ts = DateTime.now().toIso8601String();
      final rowHash = _rowHash(prevHash, action, detail, ts, userId);
      await db.insert('audit_log', {
        'action': action,
        'detail': detail,
        // v2.3 — کاربر ثبت‌کننده برای گزارش LOGFILE
        'user_id': userId,
        'created_at': ts,
        // فاز ۱ — زنجیره هش
        'prev_hash': prevHash,
        'row_hash': rowHash,
      });
    } catch (_) {}
  }

  static String _rowHash(String prevHash, String action, String detail,
          String ts, int? userId) =>
      sha256
          .convert(utf8.encode(
              '$prevHash|$action|$detail|$ts|${userId ?? ''}'))
          .toString();

  /// راستی‌آزمایی زنجیره از آخرین رکورد هش‌دار به عقب — خروجی: (سالم، آی‌دی شکست، تعداد بررسی)
  /// رکوردهای قدیمی بدون هش (row_hash='') به‌عنوان بذر معتبر شمرده می‌شوند.
  static Future<(bool, int?, int)> verifyChain() async {
    try {
      final db = await Db.instance();
      final rows = await db.query('audit_log', orderBy: 'id ASC');
      if (rows.isEmpty) return (true, null, 0);
      var checked = 0;
      String? expectedPrev; // هش مورد انتظار از رکورد قبلیِ هش‌دار
      for (var i = 0; i < rows.length; i++) {
        final r = rows[i];
        final rh = ((r['row_hash'] ?? '') as String);
        if (rh.isEmpty) continue; // بذر قدیمی
        final ph = ((r['prev_hash'] ?? '') as String);
        if (expectedPrev != null && ph != expectedPrev) {
          return (false, r['id'] as int, checked);
        }
        final re = _rowHash(
          ph,
          (r['action'] ?? '') as String,
          (r['detail'] ?? '') as String,
          (r['created_at'] ?? '') as String,
          r['user_id'] as int?,
        );
        if (re != rh) return (false, r['id'] as int, checked);
        expectedPrev = rh;
        checked++;
      }
      return (true, null, checked);
    } catch (_) {
      return (false, null, 0);
    }
  }

  static Future<List<Map<String, Object?>>> recent({int limit = 100}) async {
    final db = await Db.instance();
    return db.query('audit_log', orderBy: 'id DESC', limit: limit);
  }
}

/// ضد دستکاری لایسنس (F-09):
/// کلید HMAC = نمک ثابت برنامه + اثر انگشت دستگاه.
/// کپی بانک روی دستگاه دیگر یا ویرایش دستی رکورد، ناهم‌خوانی HMAC می‌دهد
/// و برنامه با پیام «دستکاری» قفل می‌شود. بازگشایی فقط با پشتیبانی سازنده.
class LicenseIntegrity {
  static List<int> _key(String fingerprint) =>
      utf8.encode('$saltPrefix|HMAC|$fingerprint');

  static const String saltPrefix = 'JSH::AVRIN_SEGAL::LICENSE';

  static String compute(String fingerprint, Map<String, Object?> row) {
    final payload = [
      row['fingerprint'] ?? '',
      row['install_count'] ?? 0,
      row['user_email'] ?? '',
      row['buyer_name'] ?? '',
      row['consented_at'] ?? '',
      row['report_status'] ?? '',
      row['first_run_at'] ?? '',
    ].join('|');
    return Hmac(sha256, _key(fingerprint))
        .convert(utf8.encode(payload))
        .toString();
  }

  /// نوشتن امضای صحیح — بعد از هر تغییر معتبر لایسنس (فعال‌سازی، افزایش شمارنده)
  static Future<void> write() async {
    try {
      final db = await Db.instance();
      final rows = await db.query('license_state', limit: 1);
      if (rows.isEmpty) return;
      await SettingsRepo.set(
          'license_hmac', compute(_fpFrom(rows.first), rows.first));
    } catch (_) {}
  }

  static String _fpFrom(Map<String, Object?> row) =>
      (row['fingerprint'] ?? '') as String;

  /// بررسی سلامت — بعد از هر شروع برنامه
  /// خروجی: true یعنی سالم یا امضا ثبت نشده (نصب تازه)
  static Future<LicenseIntegrityResult> verify() async {
    try {
      final db = await Db.instance();
      final rows = await db.query('license_state', limit: 1);
      if (rows.isEmpty) return LicenseIntegrityResult.ok;
      final stored = await SettingsRepo.get('license_hmac');
      if (stored.isEmpty) return LicenseIntegrityResult.ok; // نصب تازه
      final fp = _fpFrom(rows.first);
      final expected = compute(fp, rows.first);
      if (stored != expected) return LicenseIntegrityResult.tampered;
      // بررسی ثابت‌بودن شمارنده نسبت به ذخیره‌های خارج از بانک
      final external =
          int.tryParse(await SettingsRepo.get('install_count_mirror')) ?? 0;
      final dbCount = (rows.first['install_count'] ?? 0) as int;
      if (dbCount < external) return LicenseIntegrityResult.rolledBack;
      return LicenseIntegrityResult.ok;
    } catch (_) {
      return LicenseIntegrityResult.ok;
    }
  }

  /// ذخیره آینه شمارنده خارج از رکورد لایسنس
  static Future<void> mirrorCount(int count) async {
    await SettingsRepo.set('install_count_mirror', '$count');
  }
}

enum LicenseIntegrityResult { ok, tampered, rolledBack }
