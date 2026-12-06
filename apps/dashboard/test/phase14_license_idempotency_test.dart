/// تست‌های فاز ۱۴ (K-9) — idempotency شمارش نصب لایسنس:
/// سناریو ۱: نصب اول → شمارنده ۱
/// سناریو ۲: فعال‌سازی مجدد همان دستگاه → شمارنده همان ۱ (idempotent)
/// سناریو ۳: دستگاه دوم و سوم → ۲ و ۳ (تا سقف سبز است)
/// سناریو ۴: تلاش چهارم (دستگاه چهارم) → گارد می‌قفلد با پیام تماس با پشتیبانی
/// + نمایش «X از ۳» (سقف و پیام قفل با ارقام فارسی)
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/constants.dart';
import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/license_service.dart';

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

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_phase14_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    // فایل پنهان شمارنده از تست‌های قبلی نباید نتیجه را خراب کند
    try {
      final f = File(await LicenseService.hiddenStorePath());
      if (await f.exists()) await f.delete();
    } catch (_) {}
  });

  tearDownAll(() async {
    try {
      final f = File(await LicenseService.hiddenStorePath());
      if (await f.exists()) await f.delete();
    } catch (_) {}
    await tempDir.delete(recursive: true);
  });

  test('سناریو ۱ — نصب اول: شمارنده ۱ و دستگاه ثبت می‌شود', () async {
    expect(await LicenseService.knownDevices(), isEmpty);
    final count = await LicenseService.registerInstall('FP-DEVICE-ALPHA');
    expect(count, 1);
    expect(await LicenseService.isKnownDevice('FP-DEVICE-ALPHA'), isTrue);
    expect(await LicenseService.readInstallCount(), 1,
        reason: 'فایل پنهان هم باید ۱ را نشان دهد');
    // گارد تا سقف سبز است
    await LicenseService.guard(count); // نباید پرتاب کند
  });

  test('سناریو ۲ — فعال‌سازی مجدد همان دستگاه: idempotent (بقیه ۱)', () async {
    final c1 = await LicenseService.registerInstall('FP-DEVICE-ALPHA');
    final c2 = await LicenseService.registerInstall('FP-DEVICE-ALPHA');
    final c3 = await LicenseService.registerInstall('FP-DEVICE-ALPHA');
    expect(c1, 1);
    expect(c2, 1, reason: 'همان دستگاه نباید شمارنده را بالا ببرد');
    expect(c3, 1);
    expect((await LicenseService.knownDevices()).length, 1);
    await LicenseService.guard(c3);
  });

  test('سناریو ۳ — دستگاه دوم و سوم: ۲ و ۳ (تا سقف مجاز)', () async {
    final c2 = await LicenseService.registerInstall('FP-DEVICE-BETA');
    final c3 = await LicenseService.registerInstall('FP-DEVICE-GAMMA');
    expect(c2, 2);
    expect(c3, 3);
    expect(await LicenseService.maxLimit(), AppInfo.maxInstalls);
    expect(AppInfo.maxInstalls, 3);
    await LicenseService.guard(3); // سقف — سبز
  });

  test('سناریو ۴ — تلاش چهارم: قفل با پیام تماس با پشتیبانی', () async {
    final c4 = await LicenseService.registerInstall('FP-DEVICE-DELTA');
    expect(c4, 4);
    var locked = false;
    try {
      await LicenseService.guard(4);
    } on LicenseLockedException {
      locked = true;
    }
    expect(locked, isTrue, reason: 'بعد از سقف ۳، گارد باید قفل کند');
    final msg = await LicenseService.lockMessage(4);
    expect(msg, isNotEmpty);
    expect(msg, contains('۳'), reason: 'سقف با ارقام فارسی در پیام باشد');
    expect(msg, contains(VendorInfo.companyName));
  });

  test('نمایش «X از ۳» — سقف و اعداد فارسی در پیام قفل', () async {
    // نمایش «نصب X از Y» در پوسته/آنبوردینگ از license.installCount و
    // LicenseService.maxLimit() می‌خواند — اینجا منبع داده تایید می‌شود
    expect(await LicenseService.maxLimit(), 3);
    final msg = await LicenseService.lockMessage(2);
    expect(msg, contains('۲'));
    // شناسه دستگاه‌ها ثابت می‌ماند — خواندن دوباره idempotent است
    final devices = await LicenseService.knownDevices();
    expect(devices.length, 4);
    expect(devices.toSet().length, 4, reason: 'هر دستگاه فقط یک‌بار');
  });
}
