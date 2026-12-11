/// اکانت سوپروایزر — قاعده ۹ و ۱۲
/// SEC-007 (3.8.1): تنها مسیر ورود = PBKDF2؛ مسیر «رمز سازنده» SHA-256 حذف شد.
/// قفل تلاش‌های ناموفق در SQLite پایدار است (جدول supervisor_security).
/// حالت سوپروایزر فقط در حافظه نشست است و هر عملیت آن در audit_log ثبت می‌شود.
/// ضد دستکاری لایسنس: HMAC رکورد لایسنس — ویرایش دستی بانک قفل برنامه را فعال می‌کند.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';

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

  // SEC-007 (3.8.1) — قفل پایدار: منبع حقیقت = جدول supervisor_security در
  // SQLite (با ری‌استارت پاک نمی‌شود)؛ متغیرهای زیر فقط آینه نمایشی UI هستند.
  // شمارش/قفل/صفرکردن شمارنده همگی درون یک تراکنش SQLite انجام می‌شوند تا
  // درخواست‌های هم‌زمان نتوانند قفل را دور بزنند یا شمارنده را گم کنند.
  static const int _maxFails = 5;
  static const Duration _lockDuration = Duration(minutes: 5);

  // سیم تست: فقط برای گاردهای خودکار — در اجرای واقعی null است و مسیر
  // احراز هویت همان هش کامپایل‌شده PBKDF2 باقی می‌ماند.
  @visibleForTesting
  static String? testHashOverride;
  @visibleForTesting
  static String? testSaltOverride;

  static bool _active = false;
  static int _fails = 0;
  static DateTime? _lockedUntil;

  static bool get active => _active;
  static bool get isLockedNow =>
      _lockedUntil != null && DateTime.now().isBefore(_lockedUntil!);
  static int get failCount => _fails;

  /// SEC-007 — بارگذاری وضعیت قفل از بانک (در شروع نشست و هر تلاش ورود؛
  /// پس از ری‌استارت برنامه قفل از بانک برمی‌گردد، نه از حافظه)
  static Future<void> reloadFromDb() async {
    try {
      final db = await Db.instance();
      final rows =
          await db.query('supervisor_security', where: 'id = 1', limit: 1);
      if (rows.isEmpty) return;
      _fails = (rows.first['failed_attempts'] ?? 0) as int;
      final lu = ((rows.first['locked_until'] ?? '') as String);
      _lockedUntil = lu.isEmpty ? null : DateTime.tryParse(lu);
    } catch (_) {
      // بانک هنوز آماده نیست — آینه‌ها روی مقدار پیش‌فرض می‌مانند
    }
  }

  /// خواندن → اعتبارسنجی → به‌روزرسانی شمارنده/قفل، همه در یک تراکنش SQLite.
  /// خروجی: (پذیرفته‌شده، شمارنده جدید، قفل جدید یا null)
  /// R10/DB-010 (4.2.0) — بررسی «قفل فعال» هم داخل همین تراکنش انجام
  /// می‌شود؛ قبلاً فقط از آینهٔ حافظه‌ای بیرون تراکنش بررسی می‌شد و دو
  /// درخواست هم‌زمان می‌توانستند پنجرهٔ بین خواندن و قفل شدن را دور بزنند.
  static Future<(bool, int, DateTime?)> _applyAttempt(bool passwordOk) async {
    final db = await Db.instance();
    return db.transaction<(bool, int, DateTime?)>((txn) async {
      final rows =
          await txn.query('supervisor_security', where: 'id = 1', limit: 1);
      var fails = (rows.first['failed_attempts'] ?? 0) as int;
      final luRaw = ((rows.first['locked_until'] ?? '') as String);
      var lockedUntil = luRaw.isEmpty ? null : DateTime.tryParse(luRaw);
      final now = DateTime.now();
      // سیاست قفل منقضی: پس از پایان زمان قفل، شمارنده صفر و پنجره تازه باز می‌شود
      if (lockedUntil != null && !now.isBefore(lockedUntil)) {
        fails = 0;
        lockedUntil = null;
      }
      // R10/DB-010 — قفل فعال: درون تراکنش رد می‌شود؛ حتی رمز درست هم
      // پذیرفته نمی‌شود و شمارنده دست‌نخورده می‌ماند
      if (lockedUntil != null) {
        return (false, fails, lockedUntil);
      }
      if (passwordOk) {
        await txn.update(
            'supervisor_security',
            {
              'failed_attempts': 0,
              'locked_until': '',
              'updated_at': now.toIso8601String(),
            },
            where: 'id = 1');
        return (true, 0, null);
      }
      final newFails = fails + 1;
      final newLocked = newFails >= _maxFails ? now.add(_lockDuration) : null;
      await txn.update(
          'supervisor_security',
          {
            'failed_attempts': newFails,
            'locked_until': newLocked?.toIso8601String() ?? '',
            'updated_at': now.toIso8601String(),
          },
          where: 'id = 1');
      return (false, newFails, newLocked);
    });
  }

  static Future<bool> login(String password) async {
    if (password.isEmpty) return false;
    await reloadFromDb();
    if (isLockedNow) return false; // قفل فعال — حتی رمز درست پذیرفته نمی‌شود
    // SEC-005 — تنها مسیر مجاز: مقایسه PBKDF2 زمان‌ثابت.
    // SEC-007 — مسیر «رمز سازنده» با SHA-256 تک‌دوری کامل حذف شد؛ رمز اکانت
    // سازنده دیگر نقش رمز سوپروایزر ندارد.
    final hash = testHashOverride ?? _hash;
    final salt = testSaltOverride ?? _salt;
    final ok = AuthService.verifyStrongHash(hash, salt, password);
    final (accepted, fails, locked) = await _applyAttempt(ok);
    _fails = fails;
    _lockedUntil = locked;
    if (accepted) {
      _active = true;
      await AuditRepo.log('supervisor_login',
          'ورود موفق سوپروایزر — ${DateTime.now().toIso8601String()}');
      return true;
    }
    _active = false;
    if (locked != null) {
      await AuditRepo.log(
          'supervisor_lockout', '۵ تلاش ناموفق ورود سوپروایزر — قفل ۵ دقیقه');
    }
    // هیچ رمز خام یا مشتق محرمانه در لاگ ثبت نمی‌شود — فقط شمارنده
    await AuditRepo.log('supervisor_fail', 'تلاش ناموفق #$fails');
    return false;
  }

  @visibleForTesting
  static void resetInMemoryStateForTest() {
    _active = false;
    _fails = 0;
    _lockedUntil = null;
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
        final rows = await db.query('audit_log', orderBy: 'id DESC', limit: 1);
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
          .convert(utf8.encode('$prevHash|$action|$detail|$ts|${userId ?? ''}'))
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
