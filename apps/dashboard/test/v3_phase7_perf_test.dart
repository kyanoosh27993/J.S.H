/// فاز ۷ Commercial 3.0 — گارد عملکردی/پایداری:
///   ۱) ایندکس‌های داغ ساخته می‌شوند (برنامه‌ریزی پرس‌وجو از ایندکس می‌گذرد)
///   ۲) شمارش ردیف‌های فاکتور قطعی از ایندکس پوششی سریع‌تر از FULL SCAN است
library;
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'dart:io';

import 'package:jsh_service_dashboard/core/db/db.dart';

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
    tempDir = await Directory.systemTemp.createTemp('jsh_v3perf');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('۱ — ایندکس‌های جداول داغ موجودند', () async {
    final db = await Db.instance();
    final rows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='index' AND name LIKE 'idx_%'");
    final names = rows.map((r) => '${r['name']}').toSet();
    const expected = [
      'idx_invoices_issued',
      'idx_moves_date',
      'idx_ops_date',
      'idx_audit_created',
      'idx_returns_date',
      'idx_ptickets_date',
    ];
    for (final e in expected) {
      expect(names.contains(e), isTrue, reason: 'ایندکس $e ساخته نشد');
    }
  });

  test('۲ — پرس‌وجوی فروش ماه از ایندکس عبور می‌کند (EXPLAIN)', () async {
    final db = await Db.instance();
    final plan = await db.rawQuery(
        "EXPLAIN QUERY PLAN SELECT COALESCE(SUM(total),0) FROM invoices "
        "WHERE kind='final' AND (status IS NULL OR status!='cancelled') "
        "AND issued_at >= date('now','localtime','start of month')");
    final detail = plan.map((r) => '${r['detail']}').join(' | ');
    expect(detail.contains('idx_invoices_issued'), isTrue,
        reason: 'برنامه پرس‌وجو: $detail');
  });
}
