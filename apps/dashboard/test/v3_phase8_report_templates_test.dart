/// تست‌های نسخه ۳ — فاز ۸ (بند ۱۵ گزارش کاربر): گزارش‌ساز قالب‌محور با
/// قالب‌های پیش‌فرض آماده:
///   • بار اول (جدول خالی) → قالب‌های پیش‌فرض بذر می‌شوند
///   • اجرای دوباره → قالب تکراری ثبت نمی‌شود (ایده‌مپوتنت)
///   • قالب حذف‌شده توسط کاربر دوباره بذر نمی‌شود (احترام به حذف کاربر)
///   • ساختار config هر قالب دقیقاً همان قرارداد گزارش‌ساز است
library;

import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/report_template_seed.dart';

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
    tempDir = await Directory.systemTemp.createTemp('jsh_v3_phase8');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('بند ۱۵ — بذر قالب‌های پیش‌فرض فقط وقتی جدول خالی است', () async {
    final db = await Db.instance();
    // جدول را خالی می‌کنیم تا سناریوی «بار اول» شبیه‌سازی شود
    await db.execute('DELETE FROM report_templates');

    await ReportTemplateSeed.ensure(db);
    final rows = await db.query('report_templates', orderBy: 'id');
    expect(rows.length, ReportTemplateSeed.defaults.length,
        reason: 'همه قالب‌های پیش‌فرض در بار اول ثبت می‌شوند');
    expect(
      rows.every((r) => '${r['name']}'.startsWith('پیش‌فرض:')),
      isTrue,
      reason: 'نام همه قالب‌های پیش‌فرض با برچسب «پیش‌فرض:» شروع می‌شود',
    );
  });

  test('بند ۱۵ — اجرای دوباره بذر تکراری نمی‌سازد', () async {
    final db = await Db.instance();
    await ReportTemplateSeed.ensure(db);
    await ReportTemplateSeed.ensure(db);
    final rows = await db.query('report_templates');
    expect(rows.length, ReportTemplateSeed.defaults.length,
        reason: 'بذر ایده‌مپوتنت است — جدول غیرخالی دست‌نخورده می‌ماند');
  });

  test('بند ۱۵ — قالب حذف‌شده توسط کاربر دوباره بذر نمی‌شود', () async {
    final db = await Db.instance();
    await db.execute(
        "DELETE FROM report_templates WHERE name LIKE 'پیش‌فرض: سفارش%'");
    await ReportTemplateSeed.ensure(db);
    final rows = await db.query('report_templates');
    expect(rows.length, ReportTemplateSeed.defaults.length - 1,
        reason: 'حذف کاربر محترم است — بذر فقط برای جدول کاملاً خالی است');
  });

  test('بند ۱۵ — ساختار config قالب‌ها با قرارداد گزارش‌ساز سازگار است',
      () async {
    final db = await Db.instance();
    await ReportTemplateSeed.ensure(db);
    final rows = await db.query('report_templates');
    for (final r in rows) {
      final c = jsonDecode('${r['config']}') as Map<String, Object?>;
      expect(c.containsKey('source'), isTrue,
          reason: 'منبع گزارش در config الزامی است');
      expect(c['fields'], isA<List>(),
          reason: 'فهرست فیلدهای انتخابی الزامی است');
      expect(c.containsKey('groupIdx'), isTrue);
      expect(c.containsKey('sumIdx'), isTrue);
      expect(c.containsKey('sortCol'), isTrue);
    }
  });
}
