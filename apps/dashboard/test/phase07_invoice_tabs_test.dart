/// تست‌های فاز ۷ (K-4) — تب‌های «خرید تسویه‌نشده/تسویه‌شده» صفحه فاکتورها
/// + سه ستون عملیات (چاپ PDF/اکسل/پرینت) + کلیک سطر → مدیریت:
/// تسویه / اصلاح سند (شماره/تاریخ/تخفیف با اصلاح دفتر) / گارانتی و انبار ذخیره اقلام
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/features/invoices/invoices.dart';
import 'package:jsh_service_dashboard/features/invoices/purchase_tabs.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

int _remaining(Map<String, Object?> r) =>
    ((r['total'] ?? 0) as num).toInt() -
    ((r['discount'] ?? 0) as num).toInt() -
    ((r['paid'] ?? 0) as num).toInt();

/// انتظار تا پایان بارگذاری لیست (I/O دیتابیس در تست ویجت با runAsync واقعی می‌شود)
Future<void> _waitLoaded(WidgetTester tester) async {
  for (var k = 0; k < 25; k++) {
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      return;
    }
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late int invId;
  late int wh2;
  late int itemId1;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_phase7_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    await AppSession.I.loginWith('admin', 'admin');

    final vId = await AccountingRepo.addVendor({'name': 'فروشنده فاز ۷'});
    final units = await AccountingRepo.units();
    final unitId = units.isNotEmpty ? units.first['id'] as int : null;
    final unitName = units.isNotEmpty ? '${units.first['name']}' : 'عدد';
    wh2 = await AccountingRepo.addWarehouse('انبار فرعی', 'branch');

    invId = await AccountingService.createPurchaseInvoice(
      number: 'PI-PH7-1',
      vendorId: vId,
      vendorName: 'فروشنده فاز ۷',
      date: DateTime.now(),
      items: [
        {
          'name': 'باتری لپ‌تاپ',
          'qty': 2,
          'unitId': unitId,
          'unitName': unitName,
          'unitCost': 1500000,
          'hasWarranty': true,
          'warrantyMonths': 12,
        },
        {
          'name': 'کابل شارژر',
          'qty': 5,
          'unitId': unitId,
          'unitName': unitName,
          'unitCost': 200000,
          'hasWarranty': false,
          'warrantyMonths': 0,
        },
      ],
    );
    final items = await AccountingRepo.purchaseItems(invId);
    itemId1 = items.firstWhere((it) => '${it['name']}' == 'باتری لپ‌تاپ')['id']
        as int;
  });

  tearDownAll(() async {
    await tempDir.delete(recursive: true);
  });

  group('سرویس فاز ۷ — اصلاح قلم/سند خرید', () {
    test('تغییر انبار ذخیره قلم → purchase_items و inventory_moves همگام می‌شوند',
        () async {
      await AccountingRepo.updatePurchaseItemFlags(
        itemId: itemId1,
        invoiceId: invId,
        warehouseId: wh2,
        userId: 1,
      );
      final items = await AccountingRepo.purchaseItems(invId);
      final it = items.firstWhere((x) => x['id'] == itemId1);
      expect(it['warehouse_id'], wh2,
          reason: 'انبار مقصد قلم باید به انبار فرعی تغییر کند');
      final db = await Db.instance();
      final moves = await db.query('inventory_moves',
          where: "ref_kind='purchase' AND ref_id=? AND item_name=?",
          whereArgs: [invId, 'باتری لپ‌تاپ']);
      expect(moves, isNotEmpty);
      for (final mv in moves) {
        expect(mv['warehouse_id'], wh2,
            reason: 'گردش انبار همان قلم هم باید به انبار فرعی برود');
      }
    });

    test('تغییر گارانتی قلم → در purchase_items و audit_log ثبت می‌شود',
        () async {
      await AccountingRepo.updatePurchaseItemFlags(
        itemId: itemId1,
        invoiceId: invId,
        hasWarranty: true,
        warrantyMonths: 24,
        userId: 1,
      );
      final items = await AccountingRepo.purchaseItems(invId);
      final it = items.firstWhere((x) => x['id'] == itemId1);
      expect(it['warranty_months'], 24);
      final db = await Db.instance();
      final audits = await db.query('audit_log',
          where: "action='purchase_item_edit' AND detail LIKE ?",
          whereArgs: ['%باتری لپ‌تاپ%']);
      expect(audits, isNotEmpty,
          reason: 'هر تغییر قلم باید در لاگ حسابرسی بیاید');
    });

    test('اصلاح تخفیف سند → بستانکاری فروشنده در دفتر حساب هم اصلاح می‌شود',
        () async {
      final before = (await AccountingRepo.purchaseInvoices())
          .firstWhere((r) => r['id'] == invId);
      final total = ((before['total'] ?? 0) as num).toInt();
      await AccountingRepo.updatePurchaseInvoiceMeta(
        id: invId,
        discount: 500000,
        note: 'تخفیف هماهنگی',
        userId: 1,
      );
      final after = (await AccountingRepo.purchaseInvoices())
          .firstWhere((r) => r['id'] == invId);
      expect(after['discount'], 500000);
      final db = await Db.instance();
      final ledger = await db.query('ledger',
          where: "ref_kind='purchase' AND ref_id=? AND credit>0",
          whereArgs: [invId]);
      expect(ledger, isNotEmpty);
      for (final l in ledger) {
        expect(l['credit'], total - 500000,
            reason: 'بستانکار فروشنده = کل − تخفیف');
      }
      final audits = await db.query('audit_log',
          where: "action='purchase_meta_edit' AND detail LIKE ?",
          whereArgs: ['%فاکتور خرید%']);
      expect(audits, isNotEmpty);
    });

    test('پس از تسویه کامل، فاکتور از تسویه‌نشده به تسویه‌شده می‌رود',
        () async {
      var inv = (await AccountingRepo.purchaseInvoices())
          .firstWhere((r) => r['id'] == invId);
      expect(_remaining(inv) > 0, isTrue,
          reason: 'بدون پرداخت، فاکتور تسویه‌نشده است');
      final remaining = _remaining(inv);
      final cbs = await AccountingRepo.cashboxes();
      await AccountingService.payPurchaseInvoice(
        invoiceId: invId,
        vendorId: inv['vendor_id'] as int?,
        vendorName: '${inv['vendor_name']}',
        amount: remaining,
        source: 'cashbox',
        sourceId: cbs.isNotEmpty ? cbs.first['id'] as int : null,
        fishNo: '',
        date: DateTime.now(),
      );
      inv = (await AccountingRepo.purchaseInvoices())
          .firstWhere((r) => r['id'] == invId);
      expect(_remaining(inv) <= 0 || inv['status'] == 'settled', isTrue,
          reason: 'بعد از پرداخت کامل باید در تب تسویه‌شده دیده شود');
    });
  });

  group('ویجت فاز ۷ — تب‌های خرید در صفحه فاکتورها', () {
    setUpAll(() async {
      // فاکتور باز برای تست تب تسویه‌نشده (فاکتور قبلی توسط تست‌های سرویس کامل پرداخت شد)
      final vId = (await AccountingRepo.vendors(
              q: 'فروشنده فاز ۷'))
          .first['id'] as int;
      await AccountingService.createPurchaseInvoice(
        number: 'PI-PH7-2',
        vendorId: vId,
        vendorName: 'فروشنده فاز ۷',
        date: DateTime.now(),
        items: [
          {
            'name': 'مانیتور ال سی دی',
            'qty': 1,
            'unitId': null,
            'unitName': 'عدد',
            'unitCost': 8000000,
            'hasWarranty': false,
            'warrantyMonths': 0,
          },
        ],
      );
    });

    testWidgets('سه ستون عملیات (چاپ PDF/اکسل/پرینت) در تب خرید دیده می‌شود',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('fa', 'IR'),
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child!,
        ),
        home: const Scaffold(body: PurchaseTabView(settled: false)),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await _waitLoaded(tester);
      expect(find.text('چاپ PDF'), findsOneWidget);
      expect(find.text('اکسل'), findsWidgets);
      expect(find.text('پرینت'), findsOneWidget);
      // فاکتور تسویه‌نشده در تب تسویه‌نشده
      expect(find.textContaining('PI-PH7-2'), findsWidgets,
          reason: 'فاکتور باز باید در تب خرید تسویه‌نشده باشد');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('تب خرید تسویه‌شده پس از تسویه کامل فاکتور را نشان می‌دهد',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('fa', 'IR'),
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child!,
        ),
        home: const Scaffold(body: PurchaseTabView(settled: true)),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await _waitLoaded(tester);
      expect(find.textContaining('PI-PH7-1'), findsWidgets,
          reason: 'فاکتور کامل پرداخت‌شده باید در تب تسویه‌شده باشد');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('صفحه فاکتورها پنج سربرگ دارد', (tester) async {
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('fa', 'IR'),
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child!,
        ),
        home: const Scaffold(body: InvoicesPage()),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('خرید تسویه‌نشده'), findsOneWidget);
      expect(find.text('خرید تسویه‌شده'), findsOneWidget);
      expect(find.text('ابطال‌شده‌ها'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
    });
  });
}
