/// v2.3 — تست رگرسیون موارد گزارش کاربر ۱۴۰۵/۰۹/۰۹ (دور دوم)
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/menu_order.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  late final String supportPath = '$base/support';
  late final String docsPath = '$base/docs';
  _FakePP(this.base);

  @override
  Future<String?> getApplicationSupportPath() async => supportPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => docsPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v23');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
  });

  test('مورد ۱۵ — تعریف کالا: جدول parts + مهاجرت ستون‌های کاربر', () async {
    final db = await Db.instance();
    final id = await db.insert('parts', {
      'name': 'صفحه نمایش تست',
      'buy_price': 1000,
      'sell_price': 2000,
      'qty': 5,
    });
    final r = await db.query('parts', where: 'id = ?', whereArgs: [id]);
    expect(r.first['name'], 'صفحه نمایش تست');
    // مهاجرت user_id برای LOGFILE و جزئیات دفتر حساب
    final colsA =
        (await db.rawQuery('PRAGMA table_info(audit_log)')).map((e) => e['name']);
    expect(colsA, contains('user_id'));
    final colsT =
        (await db.rawQuery('PRAGMA table_info(ticket_items)')).map((e) => e['name']);
    expect(colsT, contains('user_id'));
    // جدول قالب گزارش‌ساز
    final colsR = (await db.rawQuery('PRAGMA table_info(report_templates)'))
        .map((e) => e['name']);
    expect(colsR, contains('config'));
  });

  test('مورد ۸ — بدهی فاکتور باز در بدهکاران (پذیرش بدون تحویل)', () async {
    final db = await Db.instance();
    final custId = await db.insert('customers', {
      'name': 'کیانوش قویدل تست',
      'created_at': DateTime.now().toIso8601String(),
    });
    final deviceId = await db
        .insert('devices', {'model': 'گوشی تست', 'customer_id': custId});
    final ticketId = await db.insert('tickets', {
      'code': 'RCP-V23T-001',
      'customer_id': custId,
      'device_id': deviceId,
      'status': 'intake',
      'estimate_amount': 1000000,
      'intake_date': DateTime.now().toIso8601String(),
      'due_date': DateTime.now().toIso8601String(),
      'due_time': '18:00',
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
    final invId = await db.insert('invoices', {
      'ticket_id': ticketId,
      'number': 'V23-001',
      'kind': 'pre',
      'total': 1000000,
      'discount': 50000,
      'paid': 200000,
      'remaining': 750000,
      'issued_at': DateTime.now().toIso8601String(),
    });
    // همان کوئری صفحه بدهکاران — بدهی باید > 0 بیاید
    final debts = await db.rawQuery('''
      SELECT c.id AS customer_id, c.name AS party_name,
             COALESCE(SUM(i.total - i.discount - i.paid), 0) AS inv_debt
      FROM invoices i
      JOIN tickets t ON t.id = i.ticket_id
      JOIN customers c ON c.id = t.customer_id
      WHERE i.status != 'cancelled'
      GROUP BY c.id HAVING inv_debt > 0
    ''');
    final found = debts
        .where((e) => e['customer_id'] == custId)
        .map((e) => (e['inv_debt'] ?? 0) as int)
        .firstOrNull;
    expect(found, 750000,
        reason: 'پذیرش باز باید در بدهکاران با مانده درست دیده شود');
    await db.delete('invoices', where: 'id = ?', whereArgs: [invId]);
    await db.delete('tickets', where: 'id = ?', whereArgs: [ticketId]);
    await db.delete('devices', where: 'id = ?', whereArgs: [deviceId]);
    await db.delete('customers', where: 'id = ?', whereArgs: [custId]);
  });

  test('مورد ۱ — ترتیب شناور منوها و زیرمنوها', () async {
    final items = [
      _NavItemFake('A', ['س1', 'س2']),
      _NavItemFake('B', ['س3']),
      _NavItemFake('C', []),
    ];
    MenuOrder.applyTo<_NavItemFake>(
      items,
      (it) => it.label,
      (it) => it.sections,
    );
    // بدون ترتیب ذخیره‌شده — ترتیب حفظ می‌شود
    expect(items.map((e) => e.label).toList(), ['A', 'B', 'C']);
    await MenuOrder.save(['C', 'A', 'B'],
        {'A': ['س2', 'س1']});
    MenuOrder.applyTo<_NavItemFake>(
      items,
      (it) => it.label,
      (it) => it.sections,
    );
    expect(items.map((e) => e.label).toList(), ['C', 'A', 'B']);
    expect(items[1].sections, ['س2', 'س1'],
        reason: 'زیرمنوها هم باید طبق ترتیب شخصی جابجا شوند');
    await MenuOrder.save(const [], const {});
  });

  test('مورد ۹ — درآمد شامل پیش‌فاکتور (پذیرش باز) است', () async {
    final db = await Db.instance();
    // کوئری profitLoss با kind IN ('pre','final') — منطق در repos_accounting
    final custId = await db.insert('customers', {
      'name': 'درآمد تست',
      'created_at': DateTime.now().toIso8601String(),
    });
    final deviceId2 = await db
        .insert('devices', {'model': 'گوشی تست ۲', 'customer_id': custId});
    final ticketId = await db.insert('tickets', {
      'code': 'RCP-V23T-002',
      'customer_id': custId,
      'device_id': deviceId2,
      'status': 'intake',
      'intake_date': DateTime.now().toIso8601String(),
      'due_date': DateTime.now().toIso8601String(),
      'due_time': '18:00',
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
    await db.insert('invoices', {
      'ticket_id': ticketId,
      'number': 'V23-002',
      'kind': 'pre',
      'total': 300000,
      'remaining': 300000,
      'issued_at': DateTime.now().toIso8601String(),
    });
    final r = await db.rawQuery('''
      SELECT COALESCE(SUM(total-discount),0) s FROM invoices
      WHERE kind IN ('pre','final') AND status!='cancelled' ''');
    expect(((r.first['s'] ?? 0) as num).toInt(), greaterThanOrEqualTo(300000));
    await db.delete('invoices', where: 'ticket_id = ?', whereArgs: [ticketId]);
    await db.delete('tickets', where: 'id = ?', whereArgs: [ticketId]);
    await db.delete('devices', where: 'id = ?', whereArgs: [deviceId2]);
    await db.delete('customers', where: 'id = ?', whereArgs: [custId]);
  });
}

class _NavItemFake {
  final String label;
  final List<String> sections;
  _NavItemFake(this.label, this.sections);
}
