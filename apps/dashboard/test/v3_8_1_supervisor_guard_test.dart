/// گارد SEC-007 (3.8.1) — فاز سه پرامپت ممیزی:
/// (الف) حذف کامل مسیر «رمز سازنده» با SHA-256 تک‌دوری از ورود سوپروایزر
/// (ب) قفل پایدار تلاش‌های ناموفق در SQLite (جدول supervisor_security — با
///     ری‌استارت پاک نمی‌شود) با خواندن/به‌روزرسانی درون تراکنش
///
/// نکته شفاف (قانون ۳ — تست صوری ممنوع): رمز خام اکانت سازنده در سورس
/// موجود نیست (فقط هش SHA-256)؛ بنابراین «اثبات رد شدن رمز سازنده» با دو
/// لایه پوشش داده می‌شود:
///  ۱) رفتاری — ورود سوپروایزر فقط با تطبیق PBKDF2 پذیرفته می‌شود؛ هر رمز
///     دیگر (شامل admin) رد می‌شود و جزئیات audit «رمز سازنده» هرگز تولید
///     نمی‌شود (کد قدیمی در مسیر creatorOk همان متن را می‌نوشت).
///  ۲) ساختاری مکمل — مرجع creatorHash/creatorSalt/creatorOk در کد سرویس
///     سوپروایزر نباید وجود داشته باشد. این گارد جایگزین تست رفتاری نیست و
///     صرفاً بازگشت ناخواسته مسیر حذف‌شده را در CI می‌گیرد.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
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

  const correct = 'رمزآزمون-SEC7-۱۰۲۴';
  const wrong = 'رمزاشتباه-۷۷';
  const testSalt = 'salt-guard-sec7';

  Future<Map<String, Object?>> secRow() async {
    final db = await Db.instance();
    final rows = await db.query('supervisor_security', where: 'id = 1');
    return rows.first;
  }

  Future<void> setRow(Map<String, Object?> values) async {
    final db = await Db.instance();
    await db.update('supervisor_security', values, where: 'id = 1');
    await SupervisorService.reloadFromDb();
  }

  Future<List<Map<String, Object?>>> auditRows() =>
      AuditRepo.recent(limit: 300);

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_sec7_supervisor');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    await Db.reset();
    SupervisorService.testHashOverride = null;
    SupervisorService.testSaltOverride = null;
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  setUp(() async {
    // بازنشانی رکورد یگانه بین تست‌ها — هر تست از پنجره تازه شروع می‌شود
    await setRow({
      'failed_attempts': 0,
      'locked_until': '',
      'updated_at': DateTime.now().toIso8601String(),
    });
    SupervisorService.resetInMemoryStateForTest();
    SupervisorService.testHashOverride =
        AuthService.strongHash(testSalt, correct);
    SupervisorService.testSaltOverride = testSalt;
  });

  test(
      '۱) مهاجرت — جدول supervisor_security با رکورد یگانه پس از بازکردن بانک وجود دارد',
      () async {
    final row = await secRow();
    expect(row['id'], 1);
    expect(row['failed_attempts'], 0);
    expect((row['locked_until'] ?? '') as String, isEmpty);
  });

  test('۲) ورود با رمز صحیح — فقط مسیر PBKDF2 — پذیرفته و شمارنده صفر می‌شود',
      () async {
    expect(await SupervisorService.login(correct), isTrue);
    expect(SupervisorService.active, isTrue);
    final row = await secRow();
    expect(row['failed_attempts'], 0);
    expect((row['locked_until'] ?? '') as String, isEmpty);
    final audits = await auditRows();
    expect(
        audits.any((a) => (a['action'] ?? '') == 'supervisor_login'), isTrue);
  });

  test('۳) رمز اشتباه — رد می‌شود و شمارنده پایدار در بانک بالا می‌رود',
      () async {
    expect(await SupervisorService.login(wrong), isFalse);
    expect(await SupervisorService.login(wrong), isFalse);
    final row = await secRow();
    expect(row['failed_attempts'], 2);
    expect(SupervisorService.failCount, 2);
    final audits = await auditRows();
    expect(audits.where((a) => (a['action'] ?? '') == 'supervisor_fail').length,
        greaterThanOrEqualTo(2));
  });

  test('۴) رمز اکانت سازنده — رد می‌شود؛ مسیر creatorOk عملاً حذف شده است',
      () async {
    // رمز سازنده در سورس نیست؛ هر رمز دیگری غیر از رمز PBKDF2 باید رد شود —
    // شامل رمز پیش‌فرض admin که در کد قدیمی از مسیر سازنده پذیرفته می‌شد.
    expect(await SupervisorService.login('admin'), isFalse);
    expect(
        await SupervisorService.login(correct), isTrue); // مسیر صحیح سالم است
    // گارد ساختاری مکمل: هیچ مرجعی از مسیر حذف‌شده در سرویس نباشد
    final src =
        File('lib/core/services/supervisor_service.dart').readAsStringSync();
    expect(src.contains('creatorHash'), isFalse,
        reason:
            'مسیر SHA-256 سازنده باید از احراز هویت سوپروایزر حذف شده باشد');
    expect(src.contains('creatorOk'), isFalse);
    // جزئیات «ورود با رمز سازنده» از کد قدیمی دیگر تولید نمی‌شود
    final audits = await auditRows();
    expect(audits.any((a) => '${a['detail'] ?? ''}'.contains('رمز سازنده')),
        isFalse);
  });

  test('۵) پنج تلاش ناموفق — قفل فعال، ثبت audit، ورود درست هم پذیرفته نمی‌شود',
      () async {
    for (var i = 0; i < 5; i++) {
      expect(await SupervisorService.login(wrong), isFalse);
    }
    final row = await secRow();
    expect(row['failed_attempts'], 5);
    final lu = DateTime.parse((row['locked_until'] ?? '') as String);
    expect(lu.isAfter(DateTime.now()), isTrue);
    expect(SupervisorService.isLockedNow, isTrue);
    final audits = await auditRows();
    expect(
        audits.any((a) => (a['action'] ?? '') == 'supervisor_lockout'), isTrue);
    // در حالت قفل حتی رمز درست پذیرفته نمی‌شود (سیاست امنیتی)
    expect(await SupervisorService.login(correct), isFalse);
  });

  test('۶) ری‌استارت برنامه — قفل از بانک برمی‌گردد و پاک نمی‌شود', () async {
    for (var i = 0; i < 5; i++) {
      await SupervisorService.login(wrong);
    }
    // شبیه‌سازی ری‌استارت: پاک‌کردن آینه حافظه + بارگذاری دوباره از بانک
    SupervisorService.resetInMemoryStateForTest();
    expect(SupervisorService.isLockedNow, isFalse); // حافظه خالی است
    await SupervisorService.reloadFromDb();
    expect(SupervisorService.isLockedNow, isTrue); // قفل از بانک برگشت
    expect(SupervisorService.failCount, 5);
    expect(await SupervisorService.login(correct), isFalse);
  });

  test('۷) پایان زمان قفل — پنجره تازه: شمارنده صفر و ورود درست مجاز می‌شود',
      () async {
    await setRow({
      'failed_attempts': 5,
      'locked_until':
          DateTime.now().subtract(const Duration(seconds: 1)).toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
    expect(SupervisorService.isLockedNow, isFalse); // قفل منقضی
    expect(await SupervisorService.login(correct), isTrue);
    final row = await secRow();
    expect(row['failed_attempts'], 0);
    expect((row['locked_until'] ?? '') as String, isEmpty);
  });

  test('۸) ورود موفق پس از شکست‌ها — شمارنده در بانک صفر می‌شود', () async {
    await SupervisorService.login(wrong);
    await SupervisorService.login(wrong);
    expect(await SupervisorService.login(correct), isTrue);
    final row = await secRow();
    expect(row['failed_attempts'], 0);
    expect((row['locked_until'] ?? '') as String, isEmpty);
    expect(SupervisorService.failCount, 0);
  });

  test(
      '۹) تلاش‌های هم‌زمان — شمارنده در تراکنش دقیق می‌ماند و قفل دور زده نمی‌شود',
      () async {
    final results = await Future.wait(
        List.generate(6, (_) => SupervisorService.login(wrong)));
    expect(results.every((r) => r == false), isTrue);
    final row = await secRow();
    // بدون تراکنش، خواندن‌های هم‌زمان شمارنده را گم می‌کردند (بجای ۶ کمتر می‌شد)
    // R10/DB-010 (4.2.0) — قرارداد تازه: پنجمین شکست قفل را فعال می‌کند و
    // تلاش ششم (که درون تراکنش قفلِ فعال می‌بیند) رد و «شمردن نمی‌شود» —
    // قفل فعال با تلاش بیشتر طولانی/شمرده نمی‌شود
    expect(row['failed_attempts'], 5);
    expect(
        DateTime.parse((row['locked_until'] ?? '') as String)
            .isAfter(DateTime.now()),
        isTrue);
  });

  test('۱۰) هیچ رمز خام در audit_log ثبت نمی‌شود', () async {
    await SupervisorService.login(wrong);
    await SupervisorService.login(correct);
    final audits = await auditRows();
    for (final a in audits) {
      final detail = '${a['detail'] ?? ''}';
      expect(detail.contains(wrong), isFalse,
          reason: 'رمز خام در جزئیات audit (${a['action']}) ثبت شده!');
      expect(detail.contains(correct), isFalse,
          reason: 'رمز خام در جزئیات audit (${a['action']}) ثبت شده!');
    }
  });
}
