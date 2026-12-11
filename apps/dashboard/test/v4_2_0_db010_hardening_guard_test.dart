/// R10/DB-010 (4.2.0) — گارد هاردنینگ استاتیک
///
///  ۱) SafePath: رد جریان داده جایگزین NTFS (ADS «:»)، نام‌های دستگاه رزرو
///     ویندوز (CON/NUL/COM1…)، دنباله نقطه/فاصله — به‌علاوه رگرسیون
///     مسیر مطلق و «..»
///  ۲) گارد symlink در بازیابی اتچمنت‌ها: پوشه/فایل پیوندی در آینه
///     دنبال نمی‌شود؛ مقصدِ پیوندی رد می‌شود؛ فایل بیرون مانیفست رد و
///     در لاگ حسابرسی ثبت می‌شود (رفع کد مرده قدیمی)
///  ۳) bind مقاوم پورت سرور عکس: shared → دو bind هم‌زمان مجاز؛ اشغال
///     پورت = سه تلاش و پیام خطای روشن فارسی
///  ۴) قفل سوپروایزر: بررسی قفل فعال درون تراکنش (ساختاری) + مسابقهٔ
///     ۵ تلاش هم‌زمان = دقیقا قفل بدون گم‌شدن شمارنده
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/attach_service.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/backup_service.dart';
import 'package:jsh_service_dashboard/core/services/file_guard.dart';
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
    tempDir = await Directory.systemTemp.createTemp('jsh_r10_db010');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    SupervisorService.testHashOverride = null;
    SupervisorService.testSaltOverride = null;
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('۱) SafePath — ADS/رزرو/دنباله', () {
    test('جریان داده جایگزین NTFS (ADS) رد می‌شود', () {
      expect(SafePath.resolve('/base', 'a/b.jpg:evil'), isNull);
      expect(SafePath.resolve('/base', 'img.jpg:\$DATA'), isNull);
      expect(SafePath.resolve('/base', 'a:b/c.jpg'), isNull);
    });

    test('نام‌های دستگاه رزرو ویندوز رد می‌شوند (با هر پسوندی)', () {
      for (final bad in ['CON.jpg', 'nul.png', 'com1.jpg', 'LPT9.webp', 'AUX']) {
        expect(SafePath.resolve('/base', bad), isNull, reason: bad);
      }
    });

    test('دنباله نقطه رد می‌شود؛ فاصله‌های ابتدا/انتها نرمال‌سازی امن می‌شوند', () {
      // نقطهٔ پایانی: ویندوز بی‌صدا می‌بُرد → مانیفست و فایل واقعی ناهم‌خوان
      expect(SafePath.resolve('/base', 'foo.jpg.'), isNull);
      expect(SafePath.resolve('/base', 'foo.'), isNull);
      // فاصله: trim سراسری مسیر را پاک می‌کند — فایل نام‌ابهام نمی‌سازد
      expect(SafePath.resolve('/base', 'foo.jpg '), '/base/foo.jpg');
      expect(SafePath.resolve('/base', ' foo.jpg'), '/base/foo.jpg');
    });

    test('مسیرهای عادی (فارسی/چندسطحی) همچنان مجازند', () {
      expect(SafePath.resolve('/base', 'a/b.jpg'), '/base/a/b.jpg');
      expect(SafePath.resolve('/base/', 'عکس ۱.jpg'), '/base/عکس ۱.jpg');
    });

    test('رگرسیون — مسیر مطلق و .. همچنان رد می‌شوند', () {
      expect(SafePath.resolve('/base', '../etc/passwd'), isNull);
      expect(SafePath.resolve('/base', '/etc/passwd'), isNull);
      expect(SafePath.resolve('/base', 'C:/win'), isNull);
    });
  });

  group('۲) گارد symlink در بازیابی اتچمنت', () {
    late String mirror;
    late String destRoot;
    late String outside;

    setUp(() async {
      mirror = '${tempDir.path}/mirror_${DateTime.now().microsecondsSinceEpoch}';
      destRoot =
          '${tempDir.path}/dest_${DateTime.now().microsecondsSinceEpoch}';
      outside =
          '${tempDir.path}/outside_${DateTime.now().microsecondsSinceEpoch}';
      await Directory(mirror).create(recursive: true);
      await Directory(destRoot).create(recursive: true);
      await Directory(outside).create(recursive: true);
    });

    test('فایل سالم بازیابی؛ پیوند نمادین دنبال/کپی نمی‌شود؛ بیرون مانیفست رد و لاگ می‌شود',
        () async {
      // فایل سالم داخل مانیفست
      final good = File('$mirror/good.jpg');
      await good.writeAsBytes(List.filled(300, 7), flush: true);
      // فایل بیرون مانیفست
      await File('$mirror/rogue.txt')
          .writeAsBytes(List.filled(200, 1), flush: true);
      // پیوند نمادین فایل به بیرون آینه
      final secret = File('$outside/secret.jpg');
      await secret.writeAsBytes(List.filled(300, 9), flush: true);
      final linkFile = Link('$mirror/link.jpg');
      await linkFile.create(secret.path);
      // پیوند نمادین پوشه به بیرون آینه
      await File('$outside/deep/inner.jpg').create(recursive: true);
      final linkDir = Link('$mirror/linkeddir');
      await linkDir.create('$outside/deep');

      final manifest = FileGuard.buildManifest({
        'good.jpg': List.filled(300, 7),
        'link.jpg': List.filled(300, 9),
        'linkeddir/inner.jpg': List.filled(0, 0),
      });
      await File('$mirror/_manifest.json').writeAsString(manifest, flush: true);

      final n = await BackupService.restoreAttachmentsFromMirror(mirror,
          destRootOverride: destRoot);
      expect(n, 1, reason: 'فقط فایل سالم بازیابی می‌شود');
      expect(await File('$destRoot/good.jpg').exists(), isTrue);
      // پیوندها کپی نشده‌اند و محتوای بیرون دست‌نخورده است
      expect(await File('$destRoot/link.jpg').exists(), isFalse);
      expect(await File('$destRoot/linkeddir/inner.jpg').exists(), isFalse);
      expect(await Link('$mirror/link.jpg').exists(), isTrue);
      // لاگ حسابرسی ردِ فایل بیرون مانیفست (رفع کد مرده قدیمی) ثبت شد
      final rows = await AuditRepo.recent(limit: 50);
      expect(
          rows.any((r) => '${r['action']}' == 'mirror_skip_external'), isTrue);
    });

    test('مقصدِ پیوندی = نوشتن از ریشه بیرون؛ رد می‌شود', () async {
      // مهاجم از قبل symlink در مقصد کاشته — کپی باید از آن رد شود
      final target = File('$outside/victim.txt');
      await target.writeAsBytes(List.filled(10, 3), flush: true);
      final planted = Link('$destRoot/planted.jpg');
      await planted.create(target.path);

      final good = File('$mirror/planted.jpg');
      await good.writeAsBytes(List.filled(300, 5), flush: true);
      final manifest = FileGuard.buildManifest({
        'planted.jpg': List.filled(300, 5),
      });
      await File('$mirror/_manifest.json').writeAsString(manifest, flush: true);

      final n = await BackupService.restoreAttachmentsFromMirror(mirror,
          destRootOverride: destRoot);
      expect(n, 0, reason: 'نوشتن از مسیر پیوندی رد می‌شود');
      // قربانی دست‌نخورده
      expect(await target.length(), 10);
      expect(await Link('$destRoot/planted.jpg').exists(), isTrue);
    });
  });

  group('۳) bind مقاوم سرور عکس (پورت ۸۸۹۹)', () {
    test('shared — دو bind هم‌زمان روی همان پورت مجاز است (بازگشتی سریع پس از کرش)',
        () async {
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = probe.port;
      await probe.close();
      final a = await WifiPhotoServer.bindResilient(port: port);
      final b = await WifiPhotoServer.bindResilient(port: port);
      expect(a.port, port);
      expect(b.port, port);
      await a.close(force: true);
      await b.close(force: true);
    });

    test('اشغال پورت با سوکت غیرمشترک — سه تلاش و پیام خطای فارسی روشن',
        () async {
      // سوکت اشغال‌کننده بدون shared (بدون REUSEPORT) روی پورت آزاد موقت
      final blocker = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
      final port = blocker.port;
      Object? caught;
      try {
        await WifiPhotoServer.bindResilient(port: port);
      } catch (e) {
        caught = e;
      }
      expect(caught, isNotNull);
      expect('$caught', contains('آزاد نشد'));
      await blocker.close();
    });
  });

  group('۴) قفل سوپروایزر — مسابقهٔ هم‌زمانی', () {
    const correct = 'رمزآزمون-DB010';
    const testSalt = 'salt-r10-db010';

    setUp(() async {
      final db = await Db.instance();
      await db.update(
          'supervisor_security',
          {
            'failed_attempts': 0,
            'locked_until': '',
            'updated_at': DateTime.now().toIso8601String(),
          },
          where: 'id = 1');
      SupervisorService.resetInMemoryStateForTest();
      SupervisorService.testHashOverride =
          AuthService.strongHash(testSalt, correct);
      SupervisorService.testSaltOverride = testSalt;
    });

    test('۵ تلاش هم‌زمان رمز غلط — دقیقا قفل؛ هیچ شمارنده‌ای گم نمی‌شود',
        () async {
      final results =
          await Future.wait(List.generate(5, (_) async => await SupervisorService.login('غلط')));
      expect(results.every((r) => r == false), isTrue);
      final db = await Db.instance();
      final row = (await db.query('supervisor_security', where: 'id = 1')).first;
      expect((row['failed_attempts'] ?? 0) as int, 5,
          reason: 'هیچ تلاشی گم نشد و هیچ تلاشی دوباره‌شماری نشد');
      expect('${row['locked_until'] ?? ''}', isNotEmpty,
          reason: 'پس از پنجمین شکست قفل فعال است');
    });

    test('قفل فعال — رمز درست هم پذیرفته نمی‌شود و قفل مصرف نمی‌شود',
        () async {
      final db = await Db.instance();
      final until = DateTime.now().add(const Duration(minutes: 3));
      await db.update('supervisor_security',
          {'locked_until': until.toIso8601String()}, where: 'id = 1');
      await SupervisorService.reloadFromDb();
      expect(await SupervisorService.login(correct), isFalse);
      final row = (await db.query('supervisor_security', where: 'id = 1')).first;
      expect('${row['locked_until'] ?? ''}', until.toIso8601String(),
          reason: 'قفل دست‌نخورده ماند');
    });

    test('قفل منقضی — شمارنده صفر و ورود درست پذیرفته می‌شود', () async {
      final db = await Db.instance();
      await db.update(
          'supervisor_security',
          {
            'failed_attempts': 5,
            'locked_until':
                DateTime.now().subtract(const Duration(minutes: 1)).toIso8601String(),
          },
          where: 'id = 1');
      expect(await SupervisorService.login(correct), isTrue);
      final row = (await db.query('supervisor_security', where: 'id = 1')).first;
      expect((row['failed_attempts'] ?? 0) as int, 0);
      expect('${row['locked_until'] ?? ''}', isEmpty);
      SupervisorService.logout();
    });

    test('ساختاری — ردِ قفل فعال داخل تراکنش است (نه فقط آینه حافظه)',
        () async {
      // گارد بازگشت: بررسی «قفل فعال» باید داخل _applyAttempt (تراکنش)
      // باشد؛ بررسی حافظه‌ای تنها در login یک مسیر سریع است
      final src = await File('lib/core/services/supervisor_service.dart')
          .readAsString();
      expect(
          src.contains(RegExp(
              r'if \(lockedUntil != null\) \{\s*\n\s*return \(false, fails, lockedUntil\);')),
          isTrue,
          reason: 'ردِ قفل درون تراکنش نباید حذف شود (R10/DB-010)');
    });
  });
}
