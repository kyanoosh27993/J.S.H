/// فاز ۲ — کاربران، دسترسی تفکیکی و اکانت سازنده (بند ۸ + بند ۲ جدید — قاعده ۱۲)
///
/// - رمز اکانت سازنده هرگز در سورس نیست؛ فقط هش SHA-256 با نمک ثابت برنامه.
/// - اکانت سازنده: دسترسی کامل، غیرقابل حذف و غیرقابل ویرایش توسط دیگران،
///   در فهرست کاربران با نقش «سازنده» دیده می‌شود و هر عملیاتش در audit_log ثبت می‌شود.
/// - هر کاربر عادی می‌تواند دسترسی جداگانه به تک‌تک صفحات و عملیات‌ها بگیرد
///   (مثال بند ۸: کاربری که فقط سفارش ثبت می‌کند، تسویه می‌کند و فقط وضعیت را
///   از پذیرش به تشخیص تغییر می‌دهد).
library;

import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../db/db.dart';
import 'rbac_service.dart';
import '../repos.dart';
import 'pair_service.dart';
import 'supervisor_service.dart' show AuditRepo;

// ─────────────────────────────────────────────────────────────────────────────
// نقش‌ها
// ─────────────────────────────────────────────────────────────────────────────
const String kRoleCreator = 'creator';
const String kRoleAdmin = 'admin';
const String kRoleUser = 'user';

/// فهرست کلیدهای دسترسی — صفحات
/// RBAC-004 (v3.6.1): تک‌منبع شد — کلیدها از RbacPages (رجیستری اصلی) مشتق
/// می‌شوند؛ برچسب‌های قدیمی برای ثبات UI حفظ شده‌اند. هر کلید صفحه جدید در
/// RbacPages خودبه‌خود در دیالوگ دسترسی کاربر هم ظاهر می‌شود (بدون drift).
class PermPages {
  /// برچسب‌های قدیمی که در دیالوگ کاربران حفظ شده‌اند (ثبات نمایش)
  static const Map<String, String> _legacyLabels = {
    'page.users': 'مدیریت کاربران',
    // v3.8 (فاز ۱) — نام جدید منو (قبلاً «دیتابیس»)
    'page.dbmanager': 'پشتیبان‌گیری و بازیابی',
    'page.mobilelink': 'اتصال موبایل / اسکن',
    'page.logfile': 'گزارش LOGFILE',
  };

  /// صفحات مستعار منو که در دیالوگ کاربران تکراری‌اند (گزارش فعالیت‌ها با
  /// page.home گیت می‌شود؛ فرم‌ها و چاپ با page.settings)
  static const Set<String> _hiddenPages = {'activity', 'printforms'};

  static final List<Map<String, String>> all = [
    for (final (pk, plabel) in RbacPages.all)
      if (!_hiddenPages.contains(pk))
        {
          'key': RbacPages.permKeyOf(pk),
          'label':
              _legacyLabels[RbacPages.permKeyOf(pk)] ?? plabel,
        },
  ];

  static String labelOf(String key) => all
      .firstWhere((e) => e['key'] == key, orElse: () => {'label': key})['label']!;
}

/// فهرست کلیدهای دسترسی — عملیات‌های حساس
class PermActions {
  static const List<Map<String, String>> all = [
    {'key': 'action.intake.create', 'label': 'ثبت پذیرش جدید'},
    {'key': 'action.ticket.settle', 'label': 'تسویه حساب سفارش (دریافت وجه)'},
    {'key': 'action.delegation.assign', 'label': 'واگذاری سفارش به کاربر'},
    {'key': 'action.status.revert', 'label': 'برگشت وضعیت به مرحله قبل'},
    {'key': 'action.invoice.edit', 'label': 'ویرایش/ابطال فاکتور و پیش‌فاکتور'},
  ];

  static String labelOf(String key) => all
      .firstWhere((e) => e['key'] == key, orElse: () => {'label': key})['label']!;
}

/// v0.15.1 — دسترسی تفکیکی ویرایش/حذف برای هر بخش
/// کلیدها: edit.<page.*> و delete.<page.*> — مدیر/سازنده همیشه مجاز
class PermOps {
  /// کلیدهای ویرایش/ثبت برای همه بخش‌ها
  static List<Map<String, String>> get editOps => [
        for (final p in PermPages.all)
          {'key': 'edit.${p['key']}', 'label': '${p['label']}'},
      ];

  /// کلیدهای حذف برای همه بخش‌ها
  static List<Map<String, String>> get deleteOps => [
        for (final p in PermPages.all)
          {'key': 'delete.${p['key']}', 'label': '${p['label']}'},
      ];

  static String labelOfPage(String key) => PermPages.labelOf(key);
}

/// گذارهای وضعیت کارتابل — فقط رو به جلو؛ برگشت با قاعده «فقط تغییردهنده»
/// + دسترسی action.status.revert کنترل می‌شود.
class PermTransitions {
  static const List<Map<String, String>> all = [
    {'key': 'status.intake__diagnosis', 'label': 'پذیرش ← تشخیص'},
    {'key': 'status.diagnosis__waiting_part', 'label': 'تشخیص ← انتظار قطعه'},
    {'key': 'status.waiting_part__repairing', 'label': 'انتظار قطعه ← تعمیر'},
    {'key': 'status.repairing__testing', 'label': 'تعمیر ← تست'},
    {'key': 'status.testing__ready', 'label': 'تست ← آماده تحویل'},
    {'key': 'status.ready__delivered', 'label': 'آماده تحویل ← تحویل شده'},
    // PROD-005 (v3.6.1) — ابطال سفارش به‌عنوان گذار رسمی (با RBAC + دلیل)؛
    // تحویل‌شده‌ها از این مسیر ابطال نمی‌شوند (مسیر قانونی: برگشت تحویل)
    {'key': 'status.intake__cancelled', 'label': 'پذیرش ← ابطال شده'},
    {'key': 'status.diagnosis__cancelled', 'label': 'تشخیص ← ابطال شده'},
    {'key': 'status.waiting_part__cancelled', 'label': 'انتظار قطعه ← ابطال شده'},
    {'key': 'status.repairing__cancelled', 'label': 'تعمیر ← ابطال شده'},
    {'key': 'status.testing__cancelled', 'label': 'تست ← ابطال شده'},
    {'key': 'status.ready__cancelled', 'label': 'آماده تحویل ← ابطال شده'},
  ];

  static String keyFor(String from, String to) => 'status.${from}__$to';

  static String labelOf(String key) => all
      .firstWhere((e) => e['key'] == key, orElse: () => {'label': key})['label']!;
}

// ─────────────────────────────────────────────────────────────────────────────
// کاربر جاری نشست
// ─────────────────────────────────────────────────────────────────────────────
class AuthUser {
  final int id;
  final String username;
  final String displayName;
  final String role;
  final bool isActive;
  final Set<String> perms;

  const AuthUser({
    required this.id,
    required this.username,
    required this.displayName,
    required this.role,
    required this.isActive,
    this.perms = const {},
  });

  bool get isCreator => role == kRoleCreator;
  bool get isAdmin => role == kRoleAdmin || isCreator;
  String get roleLabelFa =>
      isCreator ? 'سازنده' : (role == kRoleAdmin ? 'مدیر' : 'کاربر');

  /// بررسی دسترسی — مدیر و سازنده همه‌چیز دارند؛ کاربر عادی فقط کلیدهای ثبت‌شده
  bool can(String permKey) => isAdmin || perms.contains(permKey);

  /// v0.15.1 — اجازه ویرایش/ثبت در بخش — مدیر و سازنده همیشه مجاز
  bool canEdit(String pageKey) => isAdmin || perms.contains('edit.$pageKey');

  /// v0.15.1 — اجازه حذف در بخش — مدیر و سازنده همیشه مجاز
  bool canDelete(String pageKey) =>
      isAdmin || perms.contains('delete.$pageKey');

  /// v3.5 (فاز D) — RBAC چهارگانه per-فرم:
  /// view = نمایش فرم در منو و مشاهده اطلاعات | create = ثبت اطلاعات و اقلام جدید
  bool canView(String pageKey) => isAdmin || perms.contains('view.$pageKey');

  bool canCreate(String pageKey) =>
      isAdmin || perms.contains('create.$pageKey');

  String get bestName => displayName.isEmpty ? username : displayName;
}

// ─────────────────────────────────────────────────────────────────────────────
// سرویس احراز هویت
// ─────────────────────────────────────────────────────────────────────────────
class AuthService {
  /// اکانت سازنده — فقط هش + نمک در سورس (قاعده ۱۲ و بند ۲ جدید)
  /// نام کاربری سازنده در فهرست کاربران دیده می‌شود؛ رمز هرگز قابل بازیابی نیست.
  static const String creatorUsername = 'kyanoosh27993';
  static const String creatorSalt = '1f81928ce3c48347';
  static const String creatorHash =
      'affa4857add70a58b85618537ec216b665dabad7c3d02f381f71d99f264a1f82';
  static const String _creatorSalt = creatorSalt;
  static const String _creatorHash = creatorHash;

  /// نام کاربری اکانت مدیر پیش‌فرض (بند ۸ — admin/admin)
  static const String defaultAdminUsername = 'admin';
  static const String defaultAdminPassword = 'admin';

  // قفل تلاش‌های ناموفق — حافظه برای نمایش + پایدار در DB (فاز ۱ Commercial 3.0)
  // ری‌استارت برنامه دیگر قفل را دور نمی‌زند: حقیقت از ستون‌های
  // users.failed_attempts / users.locked_until خوانده می‌شود.
  //
  // v3.6.6 (آیتم ۶ گزارش صاحب برنامه) — رفع باگ «قفل ۵ دقیقه‌ای همیشگی»:
  // شمارنده per-کاربر است (نه سراسری) و مهم‌تر اینکه به‌محض منقضی شدن قفل،
  // شمارنده پایدار DB هم صفر می‌شود؛ پیش‌تر failed_attempts پس از انقضای
  // قفل صفر نمی‌شد و همین باعث می‌شد اولین تلاش مجدد، قفلِ تازه‌ای بسازد —
  // یعنی کاربر هرگز پایان قفل را نمی‌دید. مدت قفل هم از ۵ به ۲ دقیقه کاهش یافت.
  static const int kLockoutMaxFails = 5;
  static const int kLockoutMinutes = 2;

  /// شمارنده per-username (نام‌های ناموجود که ردیف DB ندارند)
  static final Map<String, int> _failsByName = {};
  static DateTime? _lockedUntil;

  /// آخرین ورود موفق با رمز پیش‌فرض admin/admin بود؟ → UI باید تغییر رمز اجباری بگیرد
  static bool lastLoginWasDefault = false;

  static bool get isLockedNow =>
      _lockedUntil != null && DateTime.now().isBefore(_lockedUntil!);
  static int get failCount => _failsByName.values.fold(0, (s, v) => v > s ? v : s);

  /// زمان باقی‌مانده قفل فعلی برای نمایش در UI (آیتم ۶)
  static String lockRemainingText() {
    final u = _lockedUntil;
    if (u == null) return '';
    final left = u.difference(DateTime.now());
    if (left <= Duration.zero) return '';
    final m = left.inMinutes;
    final s = left.inSeconds % 60;
    return m > 0 ? '$m دقیقه و $s ثانیه' : '$s ثانیه';
  }

  /// زمان باقی‌مانده قفل به ثانیه — برای پاسخ لاگین مرکزی به گوشی (آیتم ۸)
  static int get lockRemainingSeconds {
    final u = _lockedUntil;
    if (u == null) return 0;
    final left = u.difference(DateTime.now()).inSeconds;
    return left > 0 ? left : 0;
  }

  /// شبیه‌سازی ری‌استارت برنامه برای تست — فقط حافظه پاک می‌شود؛
  /// قفل پایدار در DB باقی می‌ماند و باید آن را دور بزند.
  static void resetInMemoryStateForTest() {
    _failsByName.clear();
    _lockedUntil = null;
    lastLoginWasDefault = false;
  }

  /// v3.6.6 (آیتم ۳) — آیا اکانت admin هنوز روی رمز پیش‌فرض admin است؟
  /// صفحه ورود فقط در این حالت admin/admin را پیش‌پر می‌کند؛ پس از تغییر
  /// رمز در اولین ورود، فرم خالی می‌آید و hint پیش‌فرض هم حذف می‌شود.
  static Future<bool> adminStillDefault() async {
    try {
      final row = await UserRepo.byUsernameRow(defaultAdminUsername);
      if (row == null) {
        // v3.7 — اکانت admin وجود ندارد (نام‌کاربری در بند ۱ تغییر کرده است)
        // → «دیگر روی پیش‌فرض نیست»؛ هیچ اکانتی برای پیش‌پر کردن نیست
        return false;
      }
      final stored = (row['password_hash'] ?? '') as String;
      final salt = (row['salt'] ?? '') as String;
      if (stored.isEmpty) return true;
      return fixedTimeEquals(hash(salt, defaultAdminPassword), stored) ||
          fixedTimeEquals(strongHash(salt, defaultAdminPassword), stored);
    } catch (_) {
      return false; // خطای DB → فرم خالی (امن‌تر)
    }
  }

  /// v3.7 (بند ۱ پرامپت 3.7) — تغییر اجباری هم‌زمان نام‌کاربری و رمز.
  /// پیش‌تر فقط رمز اجباری بود و اکانت admin با همان نام کاربری باقی می‌ماند؛
  /// اکنون مدیر در اولین ورود باید هم نام‌کاربری و هم رمز را عوض کند تا
  /// «admin» به‌کلی از سیستم حذف شود (نسخه موبایل هم دیگر با admin/admin
  /// وارد نمی‌شود چون چنین اکانتی وجود ندارد). خروجی: null = موفق، وگرنه
  /// متن خطا برای نمایش در UI.
  static Future<String?> changeUsernameAndPassword({
    required int userId,
    required String newUsername,
    required String newPassword,
  }) async {
    final u = newUsername.trim();
    if (u.length < 3) return 'نام کاربری باید حداقل ۳ نویسه باشد';
    if (u.toLowerCase() == defaultAdminUsername) {
      return 'نام کاربری جدید نمی‌تواند admin باشد';
    }
    if (!RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(u)) {
      return 'نام کاربری فقط حروف انگلیسی، رقم و نقطه/خط تیره مجاز است';
    }
    if (newPassword == defaultAdminPassword) {
      return 'رمز جدید نمی‌تواند admin باشد';
    }
    if (newPassword.length < 6) return 'رمز باید حداقل ۶ نویسه باشد';
    try {
      final db = await Db.instance();
      final dup = await db.query('users',
          where: 'username = ? AND id != ?', whereArgs: [u, userId], limit: 1);
      if (dup.isNotEmpty) return 'این نام کاربری قبلاً ثبت شده است';
      final rows = await db
          .query('users', where: 'id = ?', whereArgs: [userId], limit: 1);
      if (rows.isEmpty) return 'کاربر یافت نشد';
      final row = rows.first;
      if ((row['username'] ?? '') as String == creatorUsername) {
        return 'نام‌کاربری اکانت سازنده قابل تغییر نیست';
      }
      final salt = randomSalt();
      await db.update(
        'users',
        {
          'username': u,
          'salt': salt,
          'password_hash': strongHash(salt, newPassword),
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [userId],
      );
      await AuditRepo.log('admin_rename',
          'تغییر اجباری نام‌کاربری و رمز اکانت پیش‌فرض (v3.7 بند ۱) — شناسه $userId');
      _failsByName.remove(u);
      lastLoginWasDefault = false;
      return null;
    } catch (e) {
      return 'خطا در تغییر نام‌کاربری/رمز: ${e.toString()}';
    }
  }

  /// v3.6.6 (آیتم ۸) — لاگین مرکزی روی PC برای گوشی.
  /// رمزها هرگز در گوشی چک نمی‌شوند: نام کاربری/رمز از کانال امن
  /// (X25519 + AES-GCM) به PC می‌رود، PC بر جدول users خودش حکم می‌دهد و
  /// فقط پروفایل کاربر + مجوزها برمی‌گردد — هش/نمک هرگز منتقل نمی‌شود
  /// (SEC-001 حفظ می‌شود). نتیجه: تغییر رمز admin در ویندوز، بلافاصله
  /// روی لاگین گوشی هم معتبر است.
  static Future<(AuthUser?, String)> _centralLogin(
      String username, String password) async {
    Map<String, Object?> res;
    try {
      res = await PairService.secureOp('login', {
        'username': username,
        'password': password,
      });
    } catch (e) {
      return (null,
          'بررسی ورود باید روی سیستم اصلی انجام شود؛ اتصال به PC برقرار نیست.\n'
          '(${e.toString().substring(0, e.toString().length.clamp(0, 90))})');
    }
    if (res['ok'] != true) {
      final err = (res['error'] ?? 'ورود ناموفق بود').toString();
      // آیتم ۶/۸ — شمارش معکوس قفل مرکزی روی گوشی
      final secs = ((res['lock_remaining'] ?? 0) as num).toInt();
      if (secs > 0) {
        _lockedUntil = DateTime.now().add(Duration(seconds: secs));
      }
      return (null, err);
    }
    final u = Map<String, Object?>.from((res['user'] ?? {}) as Map);
    if (u.isEmpty) return (null, 'پاسخ ناقص از سیستم اصلی');
    final perms = ((res['perms'] ?? const []) as List)
        .map((e) => e.toString())
        .toSet();
    final user = AuthUser(
      id: (u['id'] ?? 0) as int,
      username: (u['username'] ?? '') as String,
      displayName: (u['display_name'] ?? '') as String,
      role: (u['role'] ?? kRoleUser) as String,
      isActive: true,
      perms: perms,
    );
    lastLoginWasDefault = res['must_change_password'] == true;
    _lockedUntil = null;
    _failsByName.remove(username.trim());
    return (user, '');
  }

  /// مقایسه زمان‌ثابت رشته‌ها (فاز ۱ — ضد حمله زمان‌سنجی)
  static bool fixedTimeEquals(String a, String b) {
    // طول مؤثر ثابت = بزرگ‌ترِ دو طول؛ تفاوت طول فقط از طریق acc برگردانده می‌شود
    final n = a.length > b.length ? a.length : b.length;
    var acc = 0;
    for (var i = 0; i < n; i++) {
      final ca = i < a.length ? a.codeUnitAt(i) : -1;
      final cb = i < b.length ? b.codeUnitAt(i) : -1;
      acc |= ca ^ cb;
    }
    return acc == 0;
  }

  /// قفل پایدار از DB برای یک ردیف کاربر — خروجی: (قفل فعال، تا کی، تعداد تلاش)
  /// v3.6.6 — وضعیت «expired» هم تفکیک می‌شود تا صداکننده شمارنده را ریست کند.
  static (bool, DateTime?, int) lockStateOfRow(Map<String, Object?> row) {
    final fails = (row['failed_attempts'] ?? 0) as int;
    final untilRaw = ((row['locked_until'] ?? '') as String).trim();
    if (untilRaw.isEmpty) return (false, null, fails);
    final until = DateTime.tryParse(untilRaw);
    if (until == null) return (false, null, fails);
    if (DateTime.now().isBefore(until)) return (true, until, fails);
    // v3.6.6 (آیتم ۶) — قفل منقضی: تا کی (گذشته) برگردانده می‌شود تا
    // صداکننده انقضا را تشخیص دهد و شمارنده پایدار را صفر کند
    return (false, until, fails);
  }

  /// ریست پایدار شمارنده/قفل یک کاربر پس از انقضای قفل — ریشه باگ آیتم ۶
  static Future<void> _resetExpiredLock(int userId) async {
    try {
      final db = await Db.instance();
      await db.update('users',
          {'failed_attempts': 0, 'locked_until': ''},
          where: 'id = ?', whereArgs: [userId]);
    } catch (_) {}
  }

  static String hash(String salt, String password) =>
      sha256.convert(utf8.encode(salt + password)).toString();

  // ── v2.5.1 — هاردنینگ رمز: PBKDF2-HMAC-SHA256 با مهاجرت شفاف ──
  /// رمزهای ذخیره‌شده قدیمی (sha256(salt+pw)) در نخستین ورود موفق به
  /// PBKDF2 ارتقا می‌یابند؛ فرمت ذخیره: `pbkdf2$<تکرار>$<b64>`. کاربران جدید
  /// و تغییر رمز مستقیماً PBKDF2 می‌گیرند.
  static const int kPbkdf2Iterations = 60000;
  static const String kPbkdf2Prefix = 'pbkdf2';

  static Uint8List _pbkdf2Block(Uint8List salt, Uint8List pass, int iterations) {
    final hmac = Hmac(sha256, pass);
    // dkLen = 32 — یک بلوک کافی است (رنگ کلید ۲۵۶ بیتی)
    var u = Uint8List.fromList([...salt, 0, 0, 0, 1]);
    final acc = Uint8List(32);
    for (var i = 0; i < iterations; i++) {
      final dig = hmac.convert(u).bytes;
      u = Uint8List.fromList(dig);
      for (var j = 0; j < 32; j++) {
        acc[j] ^= dig[j];
      }
    }
    return acc;
  }

  /// هش PBKDF2 در فرمت ذخیره‌سازی جدید
  static String strongHash(String salt, String password) {
    final block = _pbkdf2Block(
        Uint8List.fromList(utf8.encode(salt)),
        Uint8List.fromList(utf8.encode(password)),
        kPbkdf2Iterations);
    return '$kPbkdf2Prefix\$$kPbkdf2Iterations\$${base64.encode(block)}';
  }

  /// آیا هش ذخیره‌شده فرمت قدیمی است؟
  static bool isLegacyHash(String stored) =>
      !stored.startsWith('$kPbkdf2Prefix\$');

  /// مقایسه هش قدیمی SHA-256 — زمان‌ثابت
  static bool verifyHash(String stored, String salt, String password) =>
      stored.isNotEmpty &&
      fixedTimeEquals(hash(salt, password), stored);

  /// بازخوانی هش فرمت جدید — [stored] = pbkdf2$iters$b64
  static bool verifyStrongHash(String stored, String salt, String password) {
    try {
      final parts = stored.split('\$');
      if (parts.length != 3 || parts[0] != kPbkdf2Prefix) return false;
      final iters = int.parse(parts[1]);
      final block = _pbkdf2Block(
          Uint8List.fromList(utf8.encode(salt)),
          Uint8List.fromList(utf8.encode(password)),
          iters);
      // فاز ۱ — مقایسه زمان‌ثابت بایت‌به‌بایت
      return fixedTimeEquals(base64.encode(block), parts[2]);
    } catch (_) {
      return false;
    }
  }

  static String randomSalt() {
    final rnd = Random.secure();
    return List.generate(16, (_) => rnd.nextInt(16).toRadixString(16)).join();
  }

  /// بذر اکانت‌های اولیه — ایده‌مپوتنت؛ هرگز کاربر موجود را بازنویسی نمی‌کند
  static Future<void> ensureSeeded() async {
    final db = await Db.instance();
    final now = DateTime.now().toIso8601String();

    // اکانت سازنده — غیرقابل حذف/ویرایش، دسترسی کامل (نقش creator)
    final creatorRows = await db.query('users',
        where: 'username = ?', whereArgs: [creatorUsername], limit: 1);
    if (creatorRows.isEmpty) {
      await db.insert('users', {
        'username': creatorUsername,
        'display_name': 'سازنده برنامه',
        'role': kRoleCreator,
        'salt': _creatorSalt,
        'password_hash': _creatorHash,
        'is_active': 1,
        'created_at': now,
        'updated_at': now,
      });
      await AuditRepo.log('user_seed',
          'اکانت سازنده ($creatorUsername) بر پایه قاعده ۱۲ ایجاد شد — فقط هش ذخیره شده است');
    }

    // اکانت مدیر پیش‌فرض admin/admin — بند ۸
    // v3.7 (بند ۱ پرامپت 3.7) — شرط بذر از «غیبت username='admin'» به «نبودِ
    // هیچ کاربر با نقش admin» تغییر کرد. پیش‌تر پس از تغییر اجباری نام‌کاربری
    // (همان بند ۱) در هر راه‌اندازی دوباره admin/admin ساخته می‌شد و کل
    // مکانیزم اجبار را دور می‌زد.
    final adminRoleRows = await db.query('users',
        where: 'role = ?', whereArgs: [kRoleAdmin], limit: 1);
    if (adminRoleRows.isEmpty) {
      final salt = randomSalt();
      await db.insert('users', {
        'username': defaultAdminUsername,
        'display_name': 'مدیر سیستم',
        'role': kRoleAdmin,
        'salt': salt,
        // v2.5.1 — هاردنینگ: اکانت اول مستقیماً PBKDF2
        'password_hash': strongHash(salt, defaultAdminPassword),
        'is_active': 1,
        'created_at': now,
        'updated_at': now,
      });
      await AuditRepo.log('user_seed',
          'اکانت مدیر پیش‌فرض admin ایجاد شد — نبودِ هر کاربر admin-role (v3.7 بند ۱)');
    }
  }

  /// ورود کاربر — خروجی: (کاربر، پیام خطا)؛ کاربر فقط وقتی فعال است
  /// v3.6.6 (آیتم ۸) — روی اندروید، احراز هویت مرکزی روی PC انجام می‌شود
  /// (کانال امن جفت‌سازی)؛ PC مرجع حکم است و رمز قدیمی پس از تغییر در
  /// ویندوز دیگر روی گوشی کار نمی‌کند.
  static Future<(AuthUser?, String)> login(
      String username, String password) async {
    final u = username.trim();
    if (u.isEmpty || password.isEmpty) {
      return (null, 'نام کاربری و رمز عبور را وارد کنید');
    }
    // آیتم ۸ — اندروید: حکم از PC (اگر جفت‌سازی شده باشد)
    if (!kIsWeb && Platform.isAndroid) {
      final paired = await PairService.host() != null;
      if (paired) return _centralLogin(u, password);
    }
    if (isLockedNow) {
      return (null,
          'به دلیل تلاش‌های ناموفق، ورود موقتاً قفل است. زمان باقی‌مانده: ${lockRemainingText()}');
    }
    final row = await UserRepo.byUsernameRow(u);
    if (row == null) {
      final fails = (_failsByName[u] ?? 0) + 1;
      _failsByName[u] = fails;
      await AuditRepo.log('login_fail', 'نام کاربری ناموجود: $u');
      return (null, 'نام کاربری یا رمز عبور اشتباه است');
    }
    // فاز ۱ — قفل پایدار از DB: ری‌استارت برنامه قفل را دور نمی‌زند
    final (dbLocked, dbUntil, dbFails) = lockStateOfRow(row);
    if (dbLocked) {
      _lockedUntil = dbUntil;
      await AuditRepo.log('login_lock_block',
          'تلاش ورود در زمان قفل پایدار (کاربر: $u — تا $dbUntil)');
      return (null,
          'به دلیل تلاش‌های ناموفق، ورود موقتاً قفل است. زمان باقی‌مانده: ${lockRemainingText()}');
    }
    // v3.6.6 (آیتم ۶) — فقط وقتی «قفلی وجود داشته و منقضی شده» (dbUntil
    // گذشته باشد) شمارنده پایدار صفر می‌شود؛ تلاش‌های معمولی (بدون قفل)
    // شمارنده را از DB ادامه می‌دهند تا پس از ری‌استارت هم قفل درست کار کند
    // (رفتار فاز ۱ حفظ شد). مهم: پس از ریستِ قفل منقضی، پایه شمارش صفر است —
    // پیش‌تر dbFails قدیمیِ خوانده‌شده پایه می‌شد و قفل دوباره می‌گرفت.
    int baseFails = _failsByName[u] ?? 0;
    if (dbUntil != null) {
      await _resetExpiredLock(row['id'] as int);
      _failsByName.remove(u);
      baseFails = 0;
    } else if (dbFails > baseFails) {
      baseFails = dbFails;
    }
    final stored = (row['password_hash'] ?? '') as String;
    final salt = (row['salt'] ?? '') as String;
    // v2.5.1 — مقایسه امن (فرمت جدید PBKDF2 یا قدیمی SHA-256)
    final ok = stored.isNotEmpty &&
        (isLegacyHash(stored)
            ? verifyHash(stored, salt, password)
            : verifyStrongHash(stored, salt, password));
    if (!ok) {
      final nowFails = baseFails + 1;
      _failsByName[u] = nowFails;
      // فاز ۱ — ثبت پایدار تلاش ناموفق در DB
      try {
        final db = await Db.instance();
        await db.update(
            'users',
            {'failed_attempts': nowFails},
            where: 'id = ?',
            whereArgs: [row['id'] as int]);
      } catch (_) {}
      await AuditRepo.log('login_fail', 'رمز اشتباه برای $u — تلاش #$nowFails');
      if (nowFails >= kLockoutMaxFails) {
        final until =
            DateTime.now().add(const Duration(minutes: kLockoutMinutes));
        _lockedUntil = until;
        // فاز ۱ — قفل پایدار در DB (مقاوم به ری‌استارت)
        try {
          final db = await Db.instance();
          await db.update(
              'users',
              {
                'failed_attempts': nowFails,
                'locked_until': until.toIso8601String(),
              },
              where: 'id = ?',
              whereArgs: [row['id'] as int]);
        } catch (_) {}
        await AuditRepo.log(
            'login_lockout',
            '$kLockoutMaxFails تلاش ناموفق ورود — قفل موقت $kLockoutMinutes دقیقه (کاربر: $u)');
        return (null,
            '$kLockoutMaxFails تلاش ناموفق — ورود $kLockoutMinutes دقیقه قفل شد');
      }
      return (null, 'نام کاربری یا رمز عبور اشتباه است');
    }
    if (((row['is_active'] ?? 1) as int) != 1) {
      await AuditRepo.log('login_fail', 'اکانت غیرفعال: $u');
      return (null, 'این اکانت غیرفعال است — با مدیر سیستم تماس بگیرید');
    }
    _failsByName.remove(u);
    _lockedUntil = null;
    lastLoginWasDefault = false;
    // فاز ۱ — ریست پایدار تلاش‌ها و قفل پس از ورود موفق
    await _resetExpiredLock(row['id'] as int);
    // فاز ۱ — تشخیص رمز پیش‌فرض admin برای تغییر اجباری در UI
    if (u == defaultAdminUsername &&
        (fixedTimeEquals(hash(salt, defaultAdminPassword), stored) ||
            fixedTimeEquals(
                strongHash(salt, defaultAdminPassword), stored))) {
      lastLoginWasDefault = true;
    }
    // v2.5.1 — مهاجرت شفاف هش قدیمی به PBKDF2 پس از ورود موفق
    if (isLegacyHash(stored)) {
      try {
        final db = await Db.instance();
        await db.update(
            'users',
            {
              'salt': salt,
              'password_hash': strongHash(salt, password),
              'updated_at': DateTime.now().toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [row['id'] as int]);
        await AuditRepo.log('security_upgrade',
            'هش رمز کاربر ${row['username']} به PBKDF2 ارتقا یافت');
      } catch (_) {
        // مهاجرت هرگز مانع ورود نمی‌شود
      }
    }
    // v3.5 (فاز D) — مجوز مؤثر = مجوزهای خود کاربر ∪ مجوز همه گروه‌های او
    final ownPerms = (await UserRepo.permsOf(row['id'] as int)).toSet();
    final user = AuthUser(
      id: row['id'] as int,
      username: (row['username'] ?? '') as String,
      displayName: (row['display_name'] ?? '') as String,
      role: (row['role'] ?? kRoleUser) as String,
      isActive: true,
      perms: await RbacService.effectivePerms(row['id'] as int, ownPerms),
    );
    await AuditRepo.log('login', 'ورود موفق: ${user.username} (${user.roleLabelFa})');
    return (user, '');
  }

  /// خروج کاربر — ثبت در حسابرسی
  static Future<void> logout(AuthUser u) async {
    await AuditRepo.log('logout', 'خروج: ${u.username}');
  }
}

/// بذر اکانت‌ها — از Db.instance() فراخوانی می‌شود تا هر نصب/بازیابی، کاربران
/// پایه را داشته باشد (ایده‌مپوتنت).
class AuthSeed {
  static Future<void> ensure() => AuthService.ensureSeeded();
}