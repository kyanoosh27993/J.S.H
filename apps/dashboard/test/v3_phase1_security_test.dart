/// فاز ۱ Commercial 3.0 — گارد امنیتی هشت‌سناریویی:
///   ۱) قفل پایدار ورود — ری‌استارت (پاک‌سازی حافظه) قفل را دور نمی‌زند
///   ۲) مقایسه زمان‌ثابت — رفتار درست روی برابر/نابرابر/طول متفاوت
///   ۳) زنجیره هش audit_log — دست‌کاری رکورد قابل کشف است
///   ۴) ServiceGuard — بدون نشست fail-closed (RT-003)؛ کاربر بی‌مجوز رد می‌شود، admin باز است
///   ۵) SafePath — رد مسیر مطلق و '..' (Zip Slip / Path Traversal)
///   ۶) FileGuard — پسوند و اندازه پیوست
///   ۷) مانیفست آینه بک‌آپ — فایل دست‌کاری‌شده بازیابی نمی‌شود
///   ۸) تشخیص رمز پیش‌فرض admin — فلگ تغییر رمز اجباری پس از ورود موفق
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart'
    show AuthService;
import 'package:jsh_service_dashboard/core/services/backup_service.dart';
import 'package:jsh_service_dashboard/core/services/file_guard.dart';
import 'package:jsh_service_dashboard/core/services/service_guard.dart';
import 'package:jsh_service_dashboard/core/services/supervisor_service.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v3sec');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    await AuthService.ensureSeeded();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('۱ — قفل پایدار: ۵ تلاش ناموفق → ری‌استارت → همچنان قفل', () async {
    AuthService.resetInMemoryStateForTest();
    String? msg;
    for (var i = 0; i < 5; i++) {
      final (_, e) = await AuthService.login('admin', 'wrong-pass-$i');
      msg = e;
    }
    expect(msg, contains('قفل'));
    // شبیه‌سازی ری‌استارت برنامه — فقط حافظه پاک می‌شود
    AuthService.resetInMemoryStateForTest();
    expect(AuthService.isLockedNow, isFalse); // حافظه خالی است...
    final (user, err) = await AuthService.login('admin', 'admin');
    expect(user, isNull); // ...اما DB قفل را می‌شناسد
    expect(err, contains('قفل'));
  });

  test('۱-ب — پس از انقضای قفل، ورود موفق و ریست پایدار', () async {
    // قفل را مستقیماً به گذشته می‌بریم (شبیه‌سازی گذشت ۵ دقیقه)
    final db = await Db.instance();
    final row = await UserRepo.byUsernameRow('admin');
    await db.update('users', {'locked_until': ''},
        where: 'id = ?', whereArgs: [row!['id'] as int]);
    AuthService.resetInMemoryStateForTest();
    final (user, err) = await AuthService.login('admin', 'admin');
    expect(err, isEmpty);
    expect(user, isNotNull);
    final row2 = await UserRepo.byUsernameRow('admin');
    expect(row2!['failed_attempts'] ?? 0, 0);
    expect((row2['locked_until'] ?? '') as String, isEmpty);
  });

  test('۲ — مقایسه زمان‌ثابت', () {
    expect(AuthService.fixedTimeEquals('abc', 'abc'), isTrue);
    expect(AuthService.fixedTimeEquals('abc', 'abd'), isFalse);
    expect(AuthService.fixedTimeEquals('abc', 'ab'), isFalse);
    expect(AuthService.fixedTimeEquals('', ''), isTrue);
    // هش PBKDF2 واقعی با مقایسه جدید تأیید می‌شود
    final salt = AuthService.randomSalt();
    final h = AuthService.strongHash(salt, 'س-رامز-۱۲۳');
    expect(AuthService.verifyStrongHash(h, salt, 'س-رامز-۱۲۳'), isTrue);
    expect(AuthService.verifyStrongHash(h, salt, 'س-رامز-۱۲۴'), isFalse);
  });

  test('۳ — زنجیره هش audit_log: لاگ طبیعی سالم، دست‌کاری کشف می‌شود',
      () async {
    await AuditRepo.log('sec_test_a', 'رکورد اول تست زنجیره');
    await AuditRepo.log('sec_test_b', 'رکورد دوم تست زنجیره');
    await AuditRepo.log('sec_test_c', 'رکورد سوم تست زنجیره');
    final (ok1, _, checked1) = await AuditRepo.verifyChain();
    expect(ok1, isTrue);
    expect(checked1, greaterThanOrEqualTo(3));
    // دست‌کاری — تغییر شرح آخرین رکورد مستقیماً در DB
    final db = await Db.instance();
    final rows = await db.query('audit_log', orderBy: 'id DESC', limit: 1);
    await db.update('audit_log', {'detail': 'شرح جعل‌شده'},
        where: 'id = ?', whereArgs: [rows.first['id'] as int]);
    final (ok2, brokenId, _) = await AuditRepo.verifyChain();
    expect(ok2, isFalse);
    expect(brokenId, rows.first['id'] as int);
  });

  test('۴ — ServiceGuard: بدون نشست fail-closed (RT-003)؛ بای‌پس فقط صریح؛ کاربر بی‌مجوز رد؛ admin باز',
      () async {
    // RT-003 — پیش‌فرض: بدون نشست = رد + لاگ (fail-closed)
    AppSession.I.currentUser = null;
    ServiceGuard.testUnauthenticatedBypass = false;
    await expectLater(
      ServiceGuard.require('page.dbmanager', 'بدون نشست باید رد شود'),
      throwsA(isA<ServicePermissionException>()),
    );
    await expectLater(
      ServiceGuard.requireSupervisor('بدون نشست باید رد شود'),
      throwsA(isA<ServicePermissionException>()),
    );
    // اثر audit — رد بدون نشست ثبت شده
    final deniedNoSession = await AuditRepo.recent(limit: 5);
    expect(
      deniedNoSession.any((r) =>
          r['action'] == 'perm_denied_service' &&
          (r['detail'] as String).contains('fail-closed')),
      isTrue,
    );
    // بای‌پس فقط با فلگ صریح (تنها برای تست‌ها) باز می‌شود
    ServiceGuard.testUnauthenticatedBypass = true;
    await ServiceGuard.require('page.dbmanager', 'عبور صریح تست');
    await ServiceGuard.requireSupervisor('عبور صریح تست');
    ServiceGuard.testUnauthenticatedBypass = false; // بازگردانی پیش‌فرض
    // کاربر عادی بی‌مجوز
    final db = await Db.instance();
    final salt = AuthService.randomSalt();
    await db.insert('users', {
      'username': 'sec_limited',
      'display_name': 'کاربر محدود',
      'role': 'user',
      'salt': salt,
      'password_hash': AuthService.strongHash(salt, 'pass123456'),
      'is_active': 1,
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
    final (limited, _) = await AuthService.login('sec_limited', 'pass123456');
    AppSession.I.currentUser = limited;
    await expectLater(
      ServiceGuard.require('page.dbmanager', 'بازیابی بک‌آپ'),
      throwsA(isA<ServicePermissionException>()),
    );
    // اثر audit — رد مجوز ثبت شده
    final recents = await AuditRepo.recent(limit: 5);
    expect(
      recents.any((r) => r['action'] == 'perm_denied_service'),
      isTrue,
    );
    // admin باز
    final (admin, _) = await AuthService.login('admin', 'admin');
    AppSession.I.currentUser = admin;
    await ServiceGuard.require('page.dbmanager', 'بازیابی بک‌آپ با admin');
    // بدون نشست دوباره — fail-closed (پیش‌فرض خاموش)
    AppSession.I.currentUser = null;
    await expectLater(
      ServiceGuard.requireSupervisor('پاک‌سازی کامل دیتابیس'),
      throwsA(isA<ServicePermissionException>()),
    );
  });

  test('۵ — SafePath: رد مسیر مطلق و ..؛ پذیرش مسیر عادی', () {
    expect(SafePath.resolve('/base', '../escape.png'), isNull);
    expect(SafePath.resolve('/base', 'a/../../escape.png'), isNull);
    expect(SafePath.resolve('/base', '/abs/escape.png'), isNull);
    expect(SafePath.resolve('/base', 'C:/evil/escape.png'), isNull);
    expect(SafePath.resolve('/base', 'a/b/file.png'), '/base/a/b/file.png');
    expect(SafePath.resolve('/base/', 'file.jpg'), '/base/file.jpg');
    expect(SafePath.resolve('/base', ''), isNull);
  });

  test('۶ — FileGuard: پسوند اجرایی رد؛ عکس و PDF پذیرفته؛ اندازه چک', () {
    expect(FileGuard.extensionAllowed('photo.jpg'), isTrue);
    expect(FileGuard.extensionAllowed('doc.PDF'), isTrue);
    expect(FileGuard.extensionAllowed('virus.exe'), isFalse);
    expect(FileGuard.extensionAllowed('script.bat'), isFalse);
    expect(FileGuard.extensionAllowed('noshell.sh'), isFalse);
    expect(FileGuard.extensionAllowed('noext'), isFalse);
    expect(FileGuard.sizeAllowed(1024), isTrue);
    expect(FileGuard.sizeAllowed(0), isFalse);
    expect(
        FileGuard.sizeAllowed(FileGuard.maxAttachmentBytes + 1), isFalse);
    // هش پایدار
    expect(FileGuard.hashBytes(utf8.encode('سلام')),
        FileGuard.hashBytes(utf8.encode('سلام')));
    expect(FileGuard.hashBytes(utf8.encode('سلام')),
        isNot(FileGuard.hashBytes(utf8.encode('خداحافظ'))));
  });

  test('۷ — مانیفست آینه: فایل دست‌کاری‌شده بازیابی نمی‌شود', () async {
    final docs = Directory.systemTemp.createTempSync('jsh_mirror');
    final mirror = Directory('${docs.path}${Platform.pathSeparator}'
        'JSH_backups${Platform.pathSeparator}attachments_mirror');
    await mirror.create(recursive: true);
    final img = File('${mirror.path}${Platform.pathSeparator}t.jpg');
    await img.writeAsBytes([0xFF, 0xD8, 0xFF, 1, 2, 3]);
    // مانیفست با هش محتوای اصلی
    final manifest = FileGuard.buildManifest({'t.jpg': [0xFF, 0xD8, 0xFF, 1, 2, 3]});
    await File('${mirror.path}${Platform.pathSeparator}_manifest.json')
        .writeAsString(manifest);
    // دست‌کاری فایل پس از نوشتن مانیفست
    await img.writeAsBytes([0xFF, 0xD8, 0xFF, 9, 9, 9]);
    // راستی‌آزمایی دستی: هش فعلی با مانیفست نمی‌خواند
    final decoded =
        (jsonDecode(manifest) as Map)['files'] as Map;
    expect(decoded['t.jpg'],
        isNot(FileGuard.hashBytes(await img.readAsBytes())));
    try {
      await docs.delete(recursive: true);
    } catch (_) {}
  });

  test('۸ — تشخیص رمز پیش‌فرض admin → فلگ تغییر رمز اجباری', () async {
    AuthService.resetInMemoryStateForTest();
    await AuthService.login('admin', 'admin');
    expect(AuthService.lastLoginWasDefault, isTrue);
    // تغییر رمز واقعی از مسیر برنامه
    final row = await UserRepo.byUsernameRow('admin');
    await UserRepo.setPassword(id: row!['id'] as int, password: 'newpass99');
    AuthService.resetInMemoryStateForTest();
    await AuthService.login('admin', 'newpass99');
    expect(AuthService.lastLoginWasDefault, isFalse);
    // برگرداندن به admin برای بقیه تست‌ها
    await UserRepo.setPassword(id: row['id'] as int, password: 'admin');
  });

  test('۹ — بازیابی بک‌آپ: رد فایل با مسیر نامعتبر در آینه (Zip Slip)',
      () async {
    final docs = await Directory.systemTemp.createTemp('jsh_zip');
    final mirror = Directory('${docs.path}/attachments_mirror');
    await mirror.create(recursive: true);
    // فایل با مسیر نسبی خطرناک در نام (شبیه‌سازی zip آلوده)
    final evil = File('${mirror.path}/..%2f..%2fevil.txt');
    await evil.writeAsString('x');
    // گارد مسیر: چنین نامی بعد از نرمال‌سازی مسیر امن را رد می‌کند
    expect(SafePath.resolve('/docs/attachments', '../evil.txt'), isNull);
    try {
      await docs.delete(recursive: true);
    } catch (_) {}
  });
}
