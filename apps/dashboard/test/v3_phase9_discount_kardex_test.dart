/// تست‌های نسخه ۳ — فاز ۹ (بند ۱۷ و ۲۳ گزارش کاربر):
///   بند ۱۷ — تاییدیه تخفیف: ثبت/نمایش/اصلاح/حذف + برگشت تخفیف فاکتور
///   بند ۲۳ — کارتکس: ویرایش/حذف گردش با همگام‌سازی خودکار موجودی + فرم مرجع
///             + قفل گردش‌های متصل به سند مالی (قانون همگام‌سازی انبار)
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/warehouse_report_service.dart';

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
  late int invId;
  late int tickId;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v3_phase9');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    try {
      await AppSession.I.loginWith('admin', 'admin');
    } catch (_) {}

    // مشتری → دستگاه → سفارش → فاکتور (زنجیره FK)
    final db = await Db.instance();
    final custId = await db.insert('customers', {
      'name': 'مشتری فاز ۹',
      'phone': '09120000000',
      'created_at': DateTime.now().toIso8601String(),
    });
    final devId = await db.insert('devices', {
      'customer_id': custId,
      'model': 'گوشی آزمون',
    });
    tickId = await db.insert('tickets', {
      'code': 'PH9-1',
      'customer_id': custId,
      'device_id': devId,
      'intake_date': DateTime.now().toIso8601String(),
      'due_date': DateTime.now().toIso8601String(),
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
    invId = await db.insert('invoices', {
      'ticket_id': tickId,
      'number': 'F-PH9-1',
      'total': 1000000,
      'discount': 0,
      'paid': 200000,
      'remaining': 800000,
      'issued_at': DateTime.now().toIso8601String(),
    });
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('بند ۱۷ — تاییدیه تخفیف (درصدی/نقدی)', () {
    test('اعمال تخفیف نقدی → تاییدیه ثبت و در لاگ حسابرسی ثبت می‌شود', () async {
      await InvoiceRepo.applyDiscount(invId,
          amount: 50000, ticketId: tickId, note: 'تخفیف وفاداری');
      final db = await Db.instance();
      final aps = await InvoiceRepo.listDiscountApprovals(ticketId: tickId);
      expect(aps.length, 1);
      expect('${aps.first['kind']}', 'cash');
      expect((aps.first['amount'] ?? 0) as int, 50000);
      expect('${aps.first['note']}', 'تخفیف وفاداری');
      expect((aps.first['prev_discount'] ?? 0) as int, 0);
      // فاکتور به‌روز شد
      final inv = await db.query('invoices',
          where: 'id = ?', whereArgs: [invId], limit: 1);
      expect((inv.first['discount'] ?? 0) as int, 50000);
      expect((inv.first['remaining'] ?? 0) as int, 750000);
      // لاگ حسابرسی
      final logs = await db.query('audit_log',
          where: "action = 'discount_approval'", limit: 1);
      expect(logs, isNotEmpty, reason: 'ثبت تاییدیه در لاگ حسابرسی الزامی است');
    });

    test('اعمال تخفیف درصدی → kind=percent و مبلغ محاسبه‌شده ثبت می‌شود',
        () async {
      await InvoiceRepo.applyDiscount(invId,
          percent: 10, ticketId: tickId, note: 'تخفیف ۱۰ درصدی');
      final aps = await InvoiceRepo.listDiscountApprovals(ticketId: tickId);
      expect(aps.length, 2);
      expect('${aps.first['kind']}', 'percent');
      expect(((aps.first['percent'] ?? 0) as num).toDouble(), 10.0);
      // ۱۰٪ از ۱۰۰۰۰۰۰ = ۱۰۰۰۰۰
      expect((aps.first['amount'] ?? 0) as int, 100000);
      expect((aps.first['prev_discount'] ?? 0) as int, 50000);
    });

    test('اصلاح تاییدیه → فاکتور با مقدار جدید به‌روز می‌شود', () async {
      final aps = await InvoiceRepo.listDiscountApprovals(ticketId: tickId);
      // اصلاح تاییدیه «نقدی» (درصدی سرِ جای خودش اصلاح می‌شود — گارد UI)
      final cash = aps.firstWhere((a) => '${a['kind']}' == 'cash');
      final id = cash['id'] as int;
      await InvoiceRepo.updateDiscountApproval(id,
          amount: 120000, note: 'اصلاح توسط مدیر');
      final db = await Db.instance();
      final inv = await db.query('invoices',
          where: 'id = ?', whereArgs: [invId], limit: 1);
      expect((inv.first['discount'] ?? 0) as int, 120000);
      expect((inv.first['remaining'] ?? 0) as int, 680000);
      final after = await db.query('discount_approvals',
          where: 'id = ?', whereArgs: [id], limit: 1);
      expect('${after.first['note']}', 'اصلاح توسط مدیر');
      // اصلاح رکورد تازه نمی‌سازد
      final all = await InvoiceRepo.listDiscountApprovals(ticketId: tickId);
      expect(all.length, 2);
    });

    test('حذف تاییدیه → تخفیف فاکتور به پیش از آن تاییدیه برگشت می‌شود',
        () async {
      final aps = await InvoiceRepo.listDiscountApprovals(ticketId: tickId);
      // حذف تاییدیه دوم (درصدی) → برگشت به تخفیفِ پیش از آن یعنی ۱۲۰۰۰۰ (اصلاح‌شده)
      final pct = aps.firstWhere((a) => '${a['kind']}' == 'percent');
      await InvoiceRepo.deleteDiscountApproval(pct['id'] as int);
      final db = await Db.instance();
      final inv = await db.query('invoices',
          where: 'id = ?', whereArgs: [invId], limit: 1);
      expect((inv.first['discount'] ?? 0) as int, 120000,
          reason: 'تخفیف به مقدار prev_discount تاییدیه حذف‌شده برمی‌گردد');
      final all = await InvoiceRepo.listDiscountApprovals(ticketId: tickId);
      expect(all.length, 1);
      final logs = await db.query('audit_log',
          where: "action = 'discount_approval_delete'", limit: 1);
      expect(logs, isNotEmpty);
    });
  });

  group('بند ۲۳ — کارتکس: ویرایش/حذف گردش + همگام‌سازی انبار', () {
    late int partId;
    late int whId;
    late int moveId;

    test('موجودی اولیه ثبت و با ویرایش گردش همگام می‌شود', () async {
      final db = await Db.instance();
      partId = await db.insert('parts', {
        'name': 'قطعه کارتکس ف۹',
        'buy_price': 100000,
        'sell_price': 150000,
        'qty': 0,
        'min_qty': 0,
        'tags': '',
        'reorder_point': 0,
        'reorder_note': '',
      });
      whId = await db.insert('warehouses', {
        'name': 'انبار ف۹',
        'kind': 'central',
      });
      moveId = await db.insert('inventory_moves', {
        'warehouse_id': whId,
        'kind': 'in',
        'part_id': partId,
        'item_name': 'قطعه کارتکس ف۹',
        'qty': 5,
        'unit_name': 'عدد',
        'cost_price': 100000,
        'date': DateTime.now().toIso8601String(),
        'ref_kind': 'opening',
        'user_id': null,
        'is_deleted': 0,
      });
      // موجودی اولیه در parts ثبت نشده بود — بازمحاسبه با ویرایش انجام می‌شود
      await WarehouseReportService.updateKardexMove(moveId, qty: 8);
      final p = await db.query('parts',
          where: 'id = ?', whereArgs: [partId], limit: 1);
      // اثر: in 5 → +5 سپس 8 → +3 = جمع 8 (بازمحاسبه از منبع)
      expect((p.first['qty'] ?? 0) as int, 8,
          reason: 'قانون همگام‌سازی انبار: parts.qty از کل گردش‌ها بازمحاسبه می‌شود');
    });

    test('حذف گردش → حذف نرم + اثر از موجودی برگردانده می‌شود', () async {
      final db = await Db.instance();
      await WarehouseReportService.deleteKardexMove(moveId);
      final m = await db.query('inventory_moves',
          where: 'id = ?', whereArgs: [moveId], limit: 1);
      expect((m.first['is_deleted'] ?? 0) as int, 1,
          reason: 'حذف فیزیکی ممنوع — حذف گردش نرم است');
      final p = await db.query('parts',
          where: 'id = ?', whereArgs: [partId], limit: 1);
      expect((p.first['qty'] ?? 0) as int, 0,
          reason: 'با حذف تنها گردش ورود، موجودی صفر می‌شود');
    });

    test('گردش متصل به سند مالی (فروش) مستقیم ویرایش/حذف نمی‌شود', () async {
      final db = await Db.instance();
      final saleMove = await db.insert('inventory_moves', {
        'warehouse_id': whId,
        'kind': 'out',
        'part_id': partId,
        'item_name': 'قطعه کارتکس ف۹',
        'qty': 2,
        'unit_name': 'عدد',
        'cost_price': 100000,
        'date': DateTime.now().toIso8601String(),
        'ref_kind': 'sale',
        'ref_id': tickId,
        'is_deleted': 0,
      });
      expect(
        () => WarehouseReportService.updateKardexMove(saleMove, qty: 9),
        throwsA(isA<StateError>()),
        reason: 'قانون همگام‌سازی انبار: گردش فروش فقط از فرم سفارش اصلاح می‌شود',
      );
      expect(
        () => WarehouseReportService.deleteKardexMove(saleMove),
        throwsA(isA<StateError>()),
      );
      // حذف نرم نشده باشد
      final m = await db.query('inventory_moves',
          where: 'id = ?', whereArgs: [saleMove], limit: 1);
      expect((m.first['is_deleted'] ?? 0) as int, 0);
    });

    test('فرم مرجع گردش فروش سفارش و مشتری را نشان می‌دهد (کلیک ردیف)',
        () async {
      final db = await Db.instance();
      final moves = await db.query('inventory_moves',
          where: "ref_kind = 'sale'", limit: 1);
      final mid = moves.first['id'] as int;
      final ref = await WarehouseReportService.moveReference(mid);
      expect(ref['ref_title'], contains('PH9-1'),
          reason: 'کلیک ردیف کارتکس → فرم مرجع با کد سفارش');
      expect('${ref['ref_detail']}', contains('مشتری فاز ۹'));
    });
  });
}
