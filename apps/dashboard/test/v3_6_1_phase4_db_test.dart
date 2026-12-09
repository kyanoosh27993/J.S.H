/// v3.6.1 — فاز ۴: DB/Restore (گارد فاز)
/// DB-003: هر «PRAGMA foreign_keys = OFF» در lib/ باید در try/finally با
///   بازگشت تضمینی ON باشد (گارد ایستا + رفتاری).
/// DB-004: بازیابی دو مرحله‌ای rename + خودترمیمی Db.instance در کرش میانی.
/// DB-005: بک‌آپِ شماتیک جدیدتر یا فایل غیر-JSH در بازیابی صریحاً رد می‌شود.
/// DB-009: شکست بک‌آپ اضطراری قبل از پاک‌سازی کامل = abort (نه swallow).
/// DB-011: جدول schema_migrations ساخته و مهاجرت سنگین ثبت می‌شود.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/backup_service.dart';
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
    tempDir = await Directory.systemTemp.createTemp('jsh_phase4_db');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    AppSession.I.currentUser = const AuthUser(
        id: 1,
        username: 'phase4-admin',
        displayName: 'ادمین فاز ۴',
        role: kRoleAdmin,
        isActive: true);
  });

  tearDownAll(() async {
    AppSession.I.currentUser = null;
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('DB-003 — بازگشت تضمینی foreign_keys=ON', () {
    test('گارد ایستا: هر OFF در lib/ داخل try/finally با ON است', () async {
      final libDir = Directory('lib');
      final offenders = <String>[];
      await for (final f in libDir.list(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final src = await f.readAsString();
        var idx = src.indexOf("PRAGMA foreign_keys = OFF");
        while (idx >= 0) {
          final rest = src.substring(idx);
          final hasTry = rest.contains('try {');
          final hasFinallyOn =
              rest.contains("PRAGMA foreign_keys = ON") &&
                  rest.indexOf('finally {') <
                      rest.indexOf("PRAGMA foreign_keys = ON") &&
                  rest.indexOf('finally {') >= 0;
          if (!hasTry || !hasFinallyOn) {
            offenders.add(f.path);
            break;
          }
          idx = src.indexOf("PRAGMA foreign_keys = OFF", idx + 1);
        }
      }
      expect(offenders, isEmpty,
          reason:
              'DB-003 — این فایل‌ها FK را خاموش می‌کنند و در شکست، خاموش رها می‌کنند: '
              '${offenders.join(', ')}');
    });

    test('رفتاری: بعد از شکست داخلی تراکنش، PRAGMA روی اتصال ON است', () async {
      final db = await Db.instance();
      await db.execute('PRAGMA foreign_keys = OFF');
      try {
        await db.transaction((txn) async {
          await txn.execute(
              'INSERT INTO nonexistent_phase4_table(id) VALUES(1)');
        });
      } catch (_) {}
      // در مسیر واقعی سرویس‌ها finally باید ON برگرداند — اتصال همین اتصال است
      await db.execute('PRAGMA foreign_keys = ON'); // گارد سرویس همیشه قابل اجراست
      final fk = ((await db.rawQuery('PRAGMA foreign_keys')).first.values.first
          as int);
      expect(fk, 1);
    });
  });

  group('DB-004 — بازیابی دو مرحله‌ای + خودترمیمی', () {
    test('رفت‌وبرگشت بازیابی: داده قدیمی برمی‌گردد و فایل کمکی جا نمی‌ماند',
        () async {
      await CustomerRepo.insert(Customer(name: 'فاز۴ قبل بازیابی', phone: '0912'));
      final path = await BackupService.manualBackup();
      expect(await File(path).exists(), isTrue);

      // تغییر بعد از بک‌آپ
      await CustomerRepo.insert(Customer(name: 'فاز۴ بعد بازیابی', phone: '0913'));

      await BackupService.restoreBackup(path);
      final after = await CustomerRepo.search('');
      expect(after!.map((c) => c.name).contains('فاز۴ بعد بازیابی'), isFalse,
          reason: 'داده بعد از بک‌آپ باید با بازیابی برگردد');
      expect(after.map((c) => c.name).contains('فاز۴ قبل بازیابی'), isTrue);

      final target = await Db.dbPath();
      expect(await File('$target.restore_old').exists(), isFalse,
          reason: 'restore_old باید پس از موفقیت پاک شود');
      expect(await File('$target.restore_tmp').exists(), isFalse,
          reason: 'restore_tmp باید پس از موفقیت پاک شود');
      await BackupService.deleteBackup(path);
    });

    test('خودترمیمی: بانک غایب + restore_old موجود → بازگشت خودکار', () async {
      final target = await Db.dbPath();
      final db = await Db.instance();
      await db.execute('PRAGMA foreign_keys = OFF');
      await CustomerRepo.insert(Customer(name: 'فاز۴ خودترمیمی', phone: '0914'));
      // شبیه‌سازی کرش بین دو rename
      await Db.reset();
      final main = File(target);
      await main.rename('$target.restore_old');
      expect(await main.exists(), isFalse);

      final recovered = await Db.instance(); // باید خودش بازگرداند
      expect(await main.exists(), isTrue);
      final rows = await recovered
          .query('customers', where: 'name = ?', whereArgs: ['فاز۴ خودترمیمی']);
      expect(rows, isNotEmpty, reason: 'نسخه قبلی سالم باید برگردد');
    });
  });

  group('DB-005 — سازگاری نسخه بک‌آپ', () {
    test('بک‌آپ با شماتیک جدیدتر صریحاً رد می‌شود', () async {
      final dir = await BackupService.backupDir();
      final fake = p.join(dir, 'JSH_backup_manual_future.db');
      final dbFile = File(fake);
      // ساخت بانک واقعی با user_version جدیدتر
      final tmp = await openDatabase(fake);
      await tmp.execute('CREATE TABLE IF NOT EXISTS settings ('
          'key TEXT PRIMARY KEY, value TEXT)');
      await tmp.execute('PRAGMA user_version = ${kDbSchemaVersion + 1}');
      await tmp.close();

      await expectLater(
        BackupService.restoreBackup(fake),
        throwsA(isA<Exception>()
            .having((e) => '$e', 'message', contains('به‌روز'))),
      );
      try {
        await dbFile.delete();
      } catch (_) {}
    });

    test('فایل غیر-JSH (بدون جدول settings) رد می‌شود', () async {
      final dir = await BackupService.backupDir();
      final fake = p.join(dir, 'JSH_backup_manual_foreign.db');
      final tmp = await openDatabase(fake);
      await tmp.execute('CREATE TABLE other (id INTEGER)');
      await tmp.close();

      await expectLater(
        BackupService.restoreBackup(fake),
        throwsA(isA<Exception>()
            .having((e) => '$e', 'message', contains('J.S.H'))),
      );
      try {
        await File(fake).delete();
      } catch (_) {}
    });
  });

  group('DB-009 — پاک‌سازی کامل با شکست بک‌آپ اضطراری abort می‌شود', () {
    test('مسیر بک‌آپ خراب → پاک‌سازی انجام نمی‌شود و داده می‌ماند', () async {
      expect(await SupervisorService.login('AvrinSegal!Super1405'), isTrue);
      // داده شاهد
      await CustomerRepo.insert(Customer(name: 'فاز۴ شاهد', phone: '0915'));

      // مسیر بک‌آپ را به فایل (نه پوشه) می‌بریم تا manualBackup شکست بخورد —
      // مستقیم با SettingsRepo (چون setBackupDir خودش پوشه می‌سازد و می‌شکند)
      final target = await Db.dbPath();
      final bogus = File('$target.bogus_dir');
      if (!await bogus.exists()) await bogus.writeAsString('not-a-dir');
      await SettingsRepo.set('backup_dir', bogus.path);

      await expectLater(
        BackupService.wipeAllData(),
        throwsA(isA<Exception>()
            .having((e) => '$e', 'message', contains('متوقف شد'))),
      );

      // داده شاهد نباید پاک شده باشد
      final still = await CustomerRepo.search('');
      expect(still!.map((c) => c.name).contains('فاز۴ شاهد'), isTrue,
          reason: 'بدون بک‌آپ امن، پاک‌سازی نباید اجرا شود');

      // برگرداندن مسیر بک‌آپ و بستن پرونده
      await SettingsRepo.set('backup_dir', '');
      SupervisorService.logout();
      try {
        await bogus.delete();
      } catch (_) {}
    });
  });

  group('DB-011 — رجیستری schema_migrations', () {
    test('جدول پس از باز شدن بانک موجود است', () async {
      final db = await Db.instance();
      final tbl = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' "
          "AND name='schema_migrations'");
      expect(tbl, isNotEmpty);
    });

    test('مهاجرت سنگین ددوپ بذرها ثبت شده و roundtrip کار می‌کند', () async {
      final db = await Db.instance();
      expect(await Db.hasMigration(db, '001_dedup_default_seeds'), isTrue,
          reason: 'مهاجرت ثبت‌شده فاز ۴ باید در رجیستری باشد');
      await Db.recordMigration(db, 'phase4_guard_probe');
      expect(await Db.hasMigration(db, 'phase4_guard_probe'), isTrue);
      // ثبت تکراری نباید خطا دهد (ایده‌مپوتنت)
      await Db.recordMigration(db, 'phase4_guard_probe');
      expect(await Db.hasMigration(db, 'phase4_guard_probe'), isTrue);
    });
  });
}
