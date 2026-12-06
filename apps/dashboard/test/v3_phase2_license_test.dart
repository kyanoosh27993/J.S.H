/// فاز ۲ Commercial 3.0 — گارد لایسنس نسخه ۲ در برنامه اصلی:
///   ۱) فعال‌سازی با توکن واقعی سازنده (فیکسچر امضاشده با کلید خصوصی خارج مخزن)
///   ۲) ذخیره پایدار وضعیت — نسخه/مشتری/انقضا/امکانات
///   ۳) رد توکن با اثر انگشت ناهم‌خوان دستگاه
///   ۴) Feature Entitlement — هسته باز، امکانات جدید وابسته نسخه
///   ۵) ابطال محلی پشتیبانی
///   ۶) مسیر قدیمی (کد JSH-) دست‌نخورده — توکن‌های غیر v2 به مسیر قبلی می‌روند
library;

import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/activation_service.dart';
import 'package:jsh_service_dashboard/core/services/license_v2_service.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

/// توکن نمونه امضاشده با کلید خصوصی واقعی سازنده (خارج از مخزن) —
/// همان فیکسچر هسته license_v2_core
const String kRealSampleToken =
    'JSHLIC2.eyJjdXN0IjoiQ1VTVC1TQU1QTEUiLCJlZGl0aW9uIjoicHJvZmVzc2lvbmFsIiwiZXhwIjoiMjAzMC0wMS0wMVQwMDowMDowMC4wMDBaIiwiZmVhdCI6WyJjb3JlIiwicG9zIiwiY3VzdG9tZXJzIiwiaW52ZW50b3J5IiwicmVwb3J0cyIsImFjY291bnRpbmciLCJ0aGVybWFsX3ByaW50IiwibWFuYWdlcl9zdGF0cyJdLCJmcCI6IlNBTVBMRS1GUCIsImlzcyI6IjIwMjYtMDEtMDFUMDA6MDA6MDAuMDAwWiIsImtleUlkIjoianNoLTIwMjYtMDEiLCJsaWQiOiJKU0gtTC1TQU1QTEUtMDAwMSIsIm1heERldiI6MywicGxhdCI6ImJvdGgiLCJwcm9kIjoiSlNIIiwidmVyIjoyfQ.3AiTloA_-yIEkk6H2KrP-LIQr3TI-5r7lConCnQlSGFSebwl2KLXRFVUkahzQCTYBo7QY9Q2CLckmG-w70c8Bg.jsh-2026-01';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late io.Directory tempDir;

  setUpAll(() async {
    tempDir = await io.Directory.systemTemp.createTemp('jsh_v3lic2');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('۱ — فعال‌سازی با توکن واقعی سازنده → موفق و وضعیت ذخیره', () async {
    final state = LicenseState()..fingerprint = 'SAMPLE-FP';
    final err = await ActivationService.activate(state, kRealSampleToken);
    expect(err, isNull, reason: 'خطا: $err');
    final st = await LicenseV2Service.status();
    expect(st, isNotNull);
    expect(st!['lid'], 'JSH-L-SAMPLE-0001');
    expect(st['edition'], 'professional');
    expect(st['max_devices'], '3');
    expect(state.activationExpiry, contains('2030'));
  });

  test('۲ — توکن برای دستگاه دیگر → رد با پیام فارسی', () async {
    final state = LicenseState()..fingerprint = 'OTHER-DEVICE-99';
    final err = await ActivationService.activate(state, kRealSampleToken);
    expect(err, isNotNull);
    expect(err, contains('دستگاه'));
  });

  test('۳ — Feature Entitlement: هسته باز؛ multi_branch فقط enterprise',
      () async {
    // لایسنس professional ثبت شده — هسته باز
    expect(await LicenseV2Service.featureAllowed('pos'), isTrue);
    expect(await LicenseV2Service.featureAllowed('accounting'), isTrue);
    // امکانات تجاری جدید نسخه ۳ — فقط با نسخه بالاتر
    expect(await LicenseV2Service.featureAllowed('multi_branch'), isFalse);
    // بدون لایسنس نسخه ۲ — امکانات جدید بسته
    await LicenseV2Service.revokeLocal();
    expect(await LicenseV2Service.featureAllowed('multi_branch'), isFalse);
    expect(await LicenseV2Service.featureAllowed('pos'), isTrue); // هسته باز
  });

  test('۴ — ورودی غیر توکن به مسیر قدیمی می‌رود', () async {
    final state = LicenseState()..fingerprint = 'SAMPLE-FP';
    final err = await ActivationService.activate(state, 'JSH-ABCDEF-123');
    // مسیر قدیمی پیام قالب خودش را می‌دهد — نه پیام نسخه ۲
    expect(err, isNotNull);
    expect(err, isNot(contains('توکن')));
  });
}
