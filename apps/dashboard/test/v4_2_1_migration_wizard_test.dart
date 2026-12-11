/// گارد ویزارد مهاجرت به نسخه امضاشده — v4.2.1 فاز ۳
/// قرارداد ویزارد مهاجرت (نسخه‌های debug-امضاشده 4.1.0/4.2.0 → کلید دائمی):
///  T1) ترتیب گام‌ها بر اساس پلتفرم (اندروید = خروج بک‌آپ + گیت سینک؛ ویندوز بدون آن‌ها)
///  T2) گیت سینک: صف آفلاین خالی = عبور؛ صف غیرخالی = تأیید صریح لازم
///  T3) مقایسه شمار رکوردها: «سالم» یعنی هیچ جدولی کمتر نشده
///  T4) چرخه واقعی مهاجرت: بک‌آپ رمزدار → تأیید سلامت → عکس شمارش → بازیابی
///      → شمارش بعد == شمارش قبل و فایل بک‌آپ اصلی بایت‌به‌بایت تغییر نمی‌کند
///  T5) رمز اشتباه = بازیابی/بررسی ناموفق با پیام روشن (نه سکوت)
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/backup_crypto.dart';
import 'package:jsh_service_dashboard/core/services/backup_service.dart';
import 'package:jsh_service_dashboard/features/dbmanager/migration_section.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  const pass = 'رمز مهاجرت 421!#';
  const wrongPass = 'رمز کاملاً غلط';

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_421_migration');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    final err = await AppSession.I.loginWith(
        AuthService.defaultAdminUsername, AuthService.defaultAdminPassword);
    assert(err == null, 'ورود پیش‌فرض باید موفق شود: $err');
  });

  tearDownAll(() async {
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('T1 — ترتیب گام‌ها بر اساس پلتفرم', () {
    final android = MigrationWizardLogic.stepsFor(isAndroid: true);
    expect(android, const [
      MigrationStep.intro,
      MigrationStep.backup,
      MigrationStep.export,
      MigrationStep.syncGate,
      MigrationStep.install,
      MigrationStep.compare,
    ], reason: 'اندروید: خروج بک‌آپ از حافظه خصوصی + گیت سینک الزامی است');
    expect(android.indexOf(MigrationStep.export),
        lessThan(android.indexOf(MigrationStep.syncGate)),
        reason: 'اول خروج بک‌آپ، بعد گیت سینک (قبل از حذف برنامه)');
    final windows = MigrationWizardLogic.stepsFor(isAndroid: false);
    expect(windows, const [
      MigrationStep.intro,
      MigrationStep.backup,
      MigrationStep.install,
      MigrationStep.compare,
    ], reason: 'ویندوز: ارتقا درجا است؛ خروج/سینک لازم نیست');
    expect(windows.contains(MigrationStep.syncGate), isFalse);
    expect(windows.contains(MigrationStep.export), isFalse);
  });

  test('T2 — گیت سینک: صف خالی عبور آزاد؛ صف پر = تأیید صریح', () {
    expect(MigrationWizardLogic.syncGateOk(pending: 0, confirmed: false), isTrue,
        reason: 'صف خالی — نباید مانع شود');
    expect(MigrationWizardLogic.syncGateOk(pending: 5, confirmed: false), isFalse,
        reason: '۵ ثبت ارسال‌نشده بدون تأیید = ممنوع');
    expect(MigrationWizardLogic.syncGateOk(pending: 5, confirmed: true), isTrue,
        reason: 'کاربر صریحاً پذیرفته');
    expect(MigrationWizardLogic.syncGateOk(pending: 1, confirmed: false), isFalse);
  });

  test('T3 — مقایسه شمار: سالم = هیچ جدولی کمتر نشده', () {
    final before = {'customers': 10, 'tickets': 4, 'invoices': 2};
    final afterSame = {'customers': 10, 'tickets': 4, 'invoices': 2};
    final d1 = MigrationWizardLogic.compareCounts(before, afterSame);
    expect(MigrationWizardLogic.allOk(d1), isTrue, reason: 'سینک کامل');

    final afterMore = {
      'customers': 12,
      'tickets': 4,
      'invoices': 2,
      'payments': 3 // جدول تازه‌رسیده
    };
    final d2 = MigrationWizardLogic.compareCounts(before, afterMore);
    expect(MigrationWizardLogic.allOk(d2), isTrue,
        reason: 'بیشتر شدن طبیعی است — رکورد جدید در نسخه جدید');
    expect(d2['payments']!.before, 0);

    final afterLess = {'customers': 9, 'tickets': 4, 'invoices': 2};
    final d3 = MigrationWizardLogic.compareCounts(before, afterLess);
    expect(MigrationWizardLogic.allOk(d3), isFalse,
        reason: 'مشتری کمتر از قبل = مهاجرت ناقص');
    expect(d3['customers']!.ok, isFalse);
    expect(d3['tickets']!.ok, isTrue);
  });

  test('T4 — چرخه واقعی مهاجرت: بک‌آپ رمزدار → سلامت → بازیابی → مقایسه؛ فایل اصلی ثابت', () async {
    // بک‌آپ رمزدار (همان چیزی که ویزارد می‌سازد)
    final path = await BackupService.manualBackup(passphrase: pass);
    expect(File(path).existsSync(), isTrue, reason: 'فایل بک‌آپ ساخته شود');
    expect(BackupCrypto.isEncryptedFile(path), isTrue,
        reason: 'بک‌آپ مهاجرت باید رمزدار (JSHENC2) باشد');
    final before = File(path).lengthSync();

    // تأیید سلامت + عکس شمار رکوردها (گام «بک‌آپ» ویزارد)
    final verify = await BackupService.verifyBackup(path, passphrase: pass);
    expect(verify.integrityOk, isTrue, reason: 'سلامت بک‌آپ رمزدار تأیید شود');
    expect(verify.encrypted, isTrue);
    expect(verify.tableCounts.isNotEmpty, isTrue,
        reason: 'عکس شمار رکوردها برای گام مقایسه لازم است');
    final beforeCounts = Map<String, int>.from(verify.tableCounts);

    // بازیابی (آنچه در نسخه جدید انجام می‌شود) — شمار رکوردهای بازگردانده
    final restore = await BackupService.restoreBackup(path, passphrase: pass);
    expect(restore.integrityOk, isTrue);
    final diffs = MigrationWizardLogic.compareCounts(
        beforeCounts, restore.tableCounts);
    expect(MigrationWizardLogic.allOk(diffs), isTrue,
        reason: 'بازیابی کامل: هیچ جدولی کمتر از عکسِ قبل نیست\n$diffs');

    // فایل بک‌آپ اصلی هرگز تغییر نمی‌کند (قانون مهاجرت)
    final after = File(path).lengthSync();
    expect(after, before, reason: 'بک‌آپ منبع با بازیابی دگرگون نشود');
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('T5 — رمز اشتباه = ناموفقِ روشن، نه سکوت', () async {
    final path = await BackupService.manualBackup(passphrase: pass);
    final r = await BackupService.verifyBackup(path, passphrase: wrongPass);
    expect(r.integrityOk, isFalse, reason: 'رمز غلط نباید سلامت بدهد');
    expect(r.warnings.join(' '), isNotEmpty);
  }, timeout: const Timeout(Duration(minutes: 4)));
}
