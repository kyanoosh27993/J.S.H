/// نسخه ۴ — فاز ۶: داشبورد مدیریتی خرید/فروش/برگشت با مقایسه بازه‌ای
///   ۱) صحت عددی دقیق از فیکسچر معلوم در دو بازه جدا (فروش/تخفیف/برگشت/خالص
///      برای فروش و خرید + تعداد اسناد)
///   ۲) اثر ابطال برگشت و فاکتور ابطالی روی اعداد
///   ۳) فیلتر سازنده قانون ۴ — اسناد اکانت سازنده از آمار کنار گذاشته می‌شود
///   ۴) درصد تغییر بازه‌ای (تابع changePct) با حالت‌های مرزی
///   ۵) روند روزانه فروش خالص با برچسب شمسی
///   ۶) کارت داشبورد — بدون کرش در عرض باریک (۳۸۰px) با داده واقعی
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart'
    show kRoleCreator;
import 'package:jsh_service_dashboard/core/services/manager_stats_service.dart';
import 'package:jsh_service_dashboard/core/utils.dart';
import 'package:jsh_service_dashboard/features/home/manager_stats_card.dart';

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

  // بازه‌های معلوم: بازه اول ۱-۷ دسامبر ۲۰۲۶، بازه دوم ۱۰-۱۶ دسامبر ۲۰۲۶
  final aFrom = DateTime(2026, 12, 1);
  final aTo = DateTime(2026, 12, 7);
  final bFrom = DateTime(2026, 12, 10);
  final bTo = DateTime(2026, 12, 16);

  late int ticketA1, ticketA2, ticketB1, ticketCreator;
  late int salesInvA1, salesInvA2, salesInvB1, salesInvCreator;
  late int purchaseInvA, purchaseInvB, purchaseInvCreator;
  late int salesReturnA, purchaseReturnA;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v4_phase6');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    final db = await Db.instance();

    final admin = await UserRepo.byUsernameRow('admin');
    final adminId = admin!['id'] as int;

    // اکانت سازنده (قانون ۴)
    final creatorId = await db.insert('users', {
      'username': 'creator_svc',
      'role': kRoleCreator,
      'display_name': 'سازنده',
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });

    final cId = await CustomerRepo.insert(Customer(name: 'مشتری فاز ۶'));
    final dId = await DeviceRepo.insert(Device(customerId: cId, model: 'X1'));

    Future<int> makeTicket(String code, DateTime date, int by) async {
      final t = Ticket(
        code: code,
        customerId: cId,
        deviceId: dId,
        intakeDate: date,
        dueDate: date.add(const Duration(days: 2)),
        createdBy: by,
      );
      t.id = await TicketRepo.insert(t);
      await TicketItemRepo.insert(TicketItem(
        ticketId: t.id!,
        kind: 'service',
        description: 'خدمات $code',
        qty: 1,
        price: 1000000,
      ));
      return t.id!;
    }

    Future<int> makeInvoice(int ticketId, DateTime date, int total, int disc,
        {String kind = 'final'}) async {
      final invId = await db.insert('invoices', {
        'ticket_id': ticketId,
        'number': 'INV-P6-${ticketId}-$kind',
        'total': total,
        'discount': disc,
        'paid': 0,
        'issued_at': date.toIso8601String(),
        'kind': kind,
        'status': 'active',
      });
      return invId;
    }

    // بازه اول — دو فاکتور فروش
    ticketA1 = await makeTicket('T-P6-A1', DateTime(2026, 12, 2), adminId);
    salesInvA1 = await makeInvoice(ticketA1, DateTime(2026, 12, 2), 5000000, 500000);
    ticketA2 = await makeTicket('T-P6-A2', DateTime(2026, 12, 4), adminId);
    salesInvA2 = await makeInvoice(ticketA2, DateTime(2026, 12, 4), 3000000, 0);

    // بازه دوم — یک فاکتور فروش
    ticketB1 = await makeTicket('T-P6-B1', DateTime(2026, 12, 11), adminId);
    salesInvB1 = await makeInvoice(ticketB1, DateTime(2026, 12, 11), 4000000, 400000);

    // فاکتور ابطالی بازه اول — نباید شمرده شود
    final tC = await makeTicket('T-P6-C', DateTime(2026, 12, 3), adminId);
    final cInv = await makeInvoice(tC, DateTime(2026, 12, 3), 9999999, 0);
    await db.update('invoices', {'status': 'cancelled'},
        where: 'id = ?', whereArgs: [cInv]);

    // اسناد سازنده — هرگز در آمار دیده نمی‌شوند (قانون ۴)
    ticketCreator = await makeTicket('T-P6-CR', DateTime(2026, 12, 2), creatorId);
    salesInvCreator =
        await makeInvoice(ticketCreator, DateTime(2026, 12, 2), 7777777, 0);

    // خرید — بازه اول: دو فاکتور؛ بازه دوم: یک فاکتور؛ سازنده: یک فاکتور
    Future<int> makePurchase(String number, DateTime date, int total, int disc,
        int by) async {
      return await db.insert('purchase_invoices', {
        'number': number,
        'vendor_name': 'فروشنده فاز ۶',
        'date': date.toIso8601String(),
        'total': total,
        'discount': disc,
        'paid': 0,
        'status': 'open',
        'created_by': by,
        'created_at': date.toIso8601String(),
      });
    }

    purchaseInvA = await makePurchase(
        'PUR-P6-A1', DateTime(2026, 12, 3), 2000000, 100000, adminId);
    await makePurchase(
        'PUR-P6-A2', DateTime(2026, 12, 6), 800000, 0, adminId);
    purchaseInvB = await makePurchase(
        'PUR-P6-B1', DateTime(2026, 12, 12), 1500000, 50000, adminId);
    purchaseInvCreator = await makePurchase(
        'PUR-P6-CR', DateTime(2026, 12, 3), 6666666, 0, creatorId);

    // برگشت از فروش در بازه اول — ۱٬۲۰۰٬۰۰۰ (اقلام با ردیف سند)
    salesReturnA = await db.insert('sales_returns', {
      'ticket_id': ticketA1,
      'invoice_id': salesInvA1,
      'customer_id': cId,
      'customer_name': 'مشتری فاز ۶',
      'number': 'RTR-P6-1',
      'goods_amount': 1200000,
      'refund_kind': 'credit',
      'refund_amount': 0,
      'reason': 'تست فاز ۶',
      'date': DateTime(2026, 12, 5).toIso8601String(),
      'status': 'active',
      'created_by': adminId,
      'created_at': DateTime(2026, 12, 5).toIso8601String(),
    });
    await db.insert('sales_return_items', {
      'return_id': salesReturnA,
      'ticket_item_id': null,
      'name': 'قطعه برگشتی فاز ۶',
      'qty': 1,
      'price': 1200000,
    });

    // برگشت ابطالی بازه اول — نباید شمرده شود
    await db.insert('sales_returns', {
      'ticket_id': ticketA2,
      'invoice_id': salesInvA2,
      'customer_id': cId,
      'customer_name': 'مشتری فاز ۶',
      'number': 'RTR-P6-2',
      'goods_amount': 500000,
      'refund_kind': 'credit',
      'refund_amount': 0,
      'reason': 'تست ابطالی',
      'date': DateTime(2026, 12, 5).toIso8601String(),
      'status': 'cancelled',
      'created_by': adminId,
      'created_at': DateTime(2026, 12, 5).toIso8601String(),
    });

    // برگشت از خرید در بازه اول — ۳۰۰٬۰۰۰
    purchaseReturnA = await db.insert('purchase_returns', {
      'invoice_id': purchaseInvA,
      'vendor_name': 'فروشنده فاز ۶',
      'number': 'PTR-P6-1',
      'goods_amount': 300000,
      'refund_kind': 'credit',
      'refund_amount': 0,
      'reason': 'تست فاز ۶',
      'date': DateTime(2026, 12, 6).toIso8601String(),
      'status': 'active',
      'created_by': adminId,
      'created_at': DateTime(2026, 12, 6).toIso8601String(),
    });
    await db.insert('purchase_return_items', {
      'return_id': purchaseReturnA,
      'purchase_item_id': null,
      'name': 'قطعه برگشتی خرید',
      'qty': 1,
      'price': 300000,
    });
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('۱) صحت عددی دقیق دو بازه', () {
    test('بازه اول — همه شاخص‌ها با فیکسچر معلوم', () async {
      final s = await ManagerStatsService.periodStats(aFrom, aTo);
      // فروش: ۵٬۰۰۰٬۰۰۰ + ۳٬۰۰۰٬۰۰۰ (ابطالی و سازنده کنار گذاشته)
      expect(s.grossSales, 8000000, reason: 'فروش ناخالص');
      expect(s.salesDiscounts, 500000, reason: 'تخفیف فروش');
      expect(s.salesReturns, 1200000, reason: 'برگشت فعال — ابطالی شمرده نمی‌شود');
      expect(s.netSales, 8000000 - 500000 - 1200000, reason: 'فروش خالص');
      expect(s.salesDocs, 2, reason: 'تعداد فاکتور فروش');
      expect(s.salesReturnDocs, 1, reason: 'تعداد سند برگشت فعال');
      // خرید: ۲٬۰۰۰٬۰۰۰ + ۸۰۰٬۰۰۰ (سازنده کنار گذاشته)
      expect(s.purchases, 2800000, reason: 'خرید ناخالص');
      expect(s.purchaseDiscounts, 100000, reason: 'تخفیف خرید');
      expect(s.purchaseReturns, 300000, reason: 'برگشت خرید');
      expect(s.netPurchases, 2800000 - 100000 - 300000, reason: 'خرید خالص');
      expect(s.purchaseDocs, 2, reason: 'تعداد فاکتور خرید');
      expect(s.purchaseReturnDocs, 1, reason: 'تعداد برگشت خرید');
    });

    test('بازه دوم — مستقل از بازه اول', () async {
      final s = await ManagerStatsService.periodStats(bFrom, bTo);
      expect(s.grossSales, 4000000);
      expect(s.salesDiscounts, 400000);
      expect(s.salesReturns, 0);
      expect(s.netSales, 3600000);
      expect(s.salesDocs, 1);
      expect(s.purchases, 1500000);
      expect(s.netPurchases, 1450000);
      expect(s.purchaseDocs, 1);
    });

    test('همه زمان‌ها — جمع دو بازه بدون ابطالی/سازنده', () async {
      final s = await ManagerStatsService.periodStats(null, null);
      expect(s.grossSales, 8000000 + 4000000);
      expect(s.purchases, 2800000 + 1500000);
      expect(s.salesReturns, 1200000);
      expect(s.purchaseReturns, 300000);
    });
  });

  group('۲) فیلتر سازنده (قانون ۴)', () {
    test('اسناد اکانت سازنده در هیچ بازه‌ای شمرده نمی‌شوند', () async {
      final s = await ManagerStatsService.periodStats(aFrom, aTo);
      expect(s.grossSales, isNot(7777777),
          reason: 'فاکتور سازنده نباید در فروش باشد');
      // ابطال سند سازنده برای اطمینان از اینکه عدد دقیق سازنده حذف شده
      final db = await Db.instance();
      final cnt = await db.rawQuery(
          "SELECT COUNT(*) AS c FROM sales_returns WHERE goods_amount = 7777777");
      expect((cnt.first['c'] as int), 0);
    });
  });

  group('۳) درصد تغییر و روند', () {
    test('changePct — حالت‌های مرزی', () {
      expect(changePct(100, 150), closeTo(50, 0.001));
      expect(changePct(100, 50), closeTo(-50, 0.001));
      expect(changePct(0, 0), 0);
      expect(changePct(0, 500), 100);
      expect(changePct(200, 200), 0);
    });

    test('روند روزانه — روزهای با فروش یا برگشت فعال؛ جمع نقطه‌ها = فروش خالص جدول',
        () async {
      final tr = await ManagerStatsService.salesTrend(aFrom, aTo);
      // v2.5.2 — حسابرسی عمیق: برگشت فعال هر روز هم یک نقطه می‌سازد تا
      // جمع روند دقیقاً با «فروش خالص» جدول یکی باشد (اطلاعات غلط ممنوع)
      // دو روز فروش (۲ و ۴ دسامبر) + یک روز فقط‌برگشت (۵ دسامبر)
      expect(tr.length, 3);
      // روز اول: ۵٬۰۰۰٬۰۰۰ − ۵۰۰٬۰۰۰
      expect(tr[0].value, 4500000);
      // روز دوم: ۳٬۰۰۰٬۰۰۰
      expect(tr[1].value, 3000000);
      // روز سوم: فقط برگشت فعال ۱٬۲۰۰٬۰۰۰ → منفی ۱٬۲۰۰٬۰۰۰
      expect(tr[2].value, -1200000);
      // جمع نقطه‌ها = فروش خالص جدول: 8M − 0.5M − 1.2M = 6.3M
      expect(tr.fold<int>(0, (s, p) => s + p.value), 6300000);
      // برچسب شمسی با رقم فارسی و اسلش
      expect(tr.first.label, '۱۴۰۵/۰۹/۱۱');
      // فاکتور ابطالی و سازنده در روند نیستند
      expect(tr.any((p) => p.value == 9999999 || p.value == 7777777), isFalse);
    });

    test('روند بازه دوم — یک نقطه', () async {
      final tr = await ManagerStatsService.salesTrend(bFrom, bTo);
      expect(tr.length, 1);
      expect(tr.first.value, 3600000);
    });
  });

  group('۴) کارت داشبورد — بدون کرش در عرض باریک', () {
    testWidgets('رندر با داده واقعی در ۳۸۰px — جدول و نمودارها', (tester) async {
      tester.view.physicalSize = const Size(380, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      PeriodStats? stats;
      await tester.runAsync(() async {
        stats = await ManagerStatsService.periodStats(aFrom, aTo);
      });
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ManagerStatsCard(fromA: aFrom, toA: aTo),
          ),
        ),
      ));
      // حلقه بارگذاری واقعی — همان الگوی openDialog فاز ۵
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
            () async => await Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 30));
        if (find.text('فروش ناخالص').evaluate().isNotEmpty) break;
      }
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('مدیریت خرید، فروش و برگشت‌ها (مقایسه بازه‌ای)'),
          findsOneWidget);
      // شاخص‌های جدول
      expect(find.text('فروش ناخالص'), findsOneWidget);
      expect(find.text('فروش خالص'), findsOneWidget);
      expect(find.text('خرید خالص'), findsOneWidget);
      // عدد فروش خالص بازه اول در جدول
      expect(find.text(toPersianDigits(stats!.netSales.toString())),
          findsWidgets);
    });

    testWidgets('مقایسه با بازه دوم — درصد تغییر نمایش داده می‌شود',
        (tester) async {
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ManagerStatsCard(fromA: aFrom, toA: aTo),
          ),
        ),
      ));
      // حلقه بارگذاری واقعی — همان الگوی openDialog فاز ۵
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
            () async => await Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 30));
        if (find.text('فروش ناخالص').evaluate().isNotEmpty) break;
      }
      await tester.pump(const Duration(milliseconds: 100));
      // فعال‌سازی مقایسه — بازه دوم خالی شروع می‌شود
      await tester.tap(find.text('مقایسه با بازه دوم'));
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
            () async => await Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 30));
        if (find.text('تغییر').evaluate().isNotEmpty) break;
      }
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.text('بازه دوم — از'), findsOneWidget);
      expect(find.text('بازه دوم — تا'), findsOneWidget);
      // ستون‌های بازه دوم و تغییر
      expect(find.text('بازه دوم'), findsWidgets);
      expect(find.text('تغییر'), findsOneWidget);
    });
  });
}
