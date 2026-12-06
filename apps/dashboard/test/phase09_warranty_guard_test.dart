/// تست‌های فاز ۹ (K-6) — گارانتی:
/// ۱) گارد «گارانتی ما > گارانتی فروشنده» (تطبیق نام/قطعه با آخرین خرید)
/// ۲) ثبت تایید هشدار در audit_log با قالب «... تایید شد»
/// ۳) دو لیست جدا: فروخته‌شده ما / خریداری‌شده از فروشنده
/// ۴) اقلام گارانتی‌دار فاکتورهای ابطالی از لیست حذف می‌شوند
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/delivery_service.dart';
import 'package:jsh_service_dashboard/core/services/warranty_guard_service.dart';
import 'package:jsh_service_dashboard/features/warranty/warranty_page.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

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
  late int adminId;
  int keepTicket = 0; // سفارش کنترل — گارانتی فعال می‌ماند
  int cancelTicket = 0; // سفارش با فاکتور ابطالی — باید از لیست برود
  const keepItem = 'شارژر کنترل فاز ۹';
  const cancelItem = 'کاور ابطالی فاز ۹';

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_phase9b_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    await AppSession.I.loginWith('admin', 'admin');
    final admin = await UserRepo.byUsernameRow('admin');
    adminId = admin!['id'] as int;

    // خرید گارانتی‌دار از فروشنده — منبع تطبیق گارد
    final vId = await AccountingRepo.addVendor({'name': 'فروشنده گارانتی ۹'});
    await AccountingService.createPurchaseInvoice(
      number: 'PI-W9-1',
      vendorId: vId,
      vendorName: 'فروشنده گارانتی ۹',
      date: DateTime.now(),
      items: [
        {
          'name': 'باتری اصلی سامسونگ',
          'qty': 3,
          'unitId': null,
          'unitName': 'عدد',
          'unitCost': 900000,
          'hasWarranty': true,
          'warrantyMonths': 6,
        },
        {
          'name': keepItem,
          'qty': 1,
          'unitId': null,
          'unitName': 'عدد',
          'unitCost': 300000,
          'hasWarranty': true,
          'warrantyMonths': 12,
        },
      ],
    );

    // سفارش کنترل: تحویل با قلم گارانتی‌دار (فاکتور فعال)
    final c1 = await CustomerRepo.insert(Customer(name: 'مشتری گارانتی ۹'));
    final d1 = await DeviceRepo.insert(Device(customerId: c1, model: 'دستگاه کنترل'));
    keepTicket = await TicketRepo.insert(Ticket(
      code: 'T-W9-KEEP',
      customerId: c1,
      deviceId: d1,
      intakeDate: DateTime.now(),
      dueDate: DateTime.now(),
      estimateAmount: 1000000,
      createdBy: adminId,
    ));
    await TicketItemRepo.insert(TicketItem(
      ticketId: keepTicket,
      description: keepItem,
      qty: 1,
      price: 1000000,
      warrantyMonths: 12,
    ));
    final t1 = await TicketRepo.byId(keepTicket);
    await DeliveryService.deliver(t1!,
        decision: DeliveryDecision.settleAndDeliver);

    // سفارش ابطالی: تحویل + ابطال فاکتور
    final c2 = await CustomerRepo.insert(Customer(name: 'مشتری ابطالی ۹'));
    final d2 = await DeviceRepo.insert(Device(customerId: c2, model: 'دستگاه ابطالی'));
    cancelTicket = await TicketRepo.insert(Ticket(
      code: 'T-W9-CANCEL',
      customerId: c2,
      deviceId: d2,
      intakeDate: DateTime.now(),
      dueDate: DateTime.now(),
      estimateAmount: 500000,
      createdBy: adminId,
    ));
    await TicketItemRepo.insert(TicketItem(
      ticketId: cancelTicket,
      description: cancelItem,
      qty: 1,
      price: 500000,
      warrantyMonths: 6,
    ));
    final t2 = await TicketRepo.byId(cancelTicket);
    await DeliveryService.deliver(t2!,
        decision: DeliveryDecision.settleAndDeliver);
    final inv = await InvoiceRepo.mainForTicket(cancelTicket);
    if (inv != null) {
      await InvoiceRepo.cancel((inv['id'] ?? 0) as int, 'تست ابطال فاز ۹',
          userId: adminId);
    }
  });

  tearDownAll(() async {
    await tempDir.delete(recursive: true);
  });

  group('فاز ۹ — گارد گارانتی فروشنده', () {
    test('تطبیق با نام کالا: گارانتی فروشنده پیدا می‌شود', () async {
      final v = await WarrantyGuardService.vendorMonthsFor(
          name: 'باتری اصلی سامسونگ');
      expect(v, 6);
    });

    test('نیاز به هشدار: فقط وقتی گارانتی ما > فروشنده', () async {
      expect(
          await WarrantyGuardService.needsWarning(
              name: 'باتری اصلی سامسونگ', saleMonths: 12),
          isTrue);
      expect(
          await WarrantyGuardService.needsWarning(
              name: 'باتری اصلی سامسونگ', saleMonths: 6),
          isFalse,
          reason: 'مساوی — هشدار لازم نیست');
      expect(
          await WarrantyGuardService.needsWarning(
              name: 'باتری اصلی سامسونگ', saleMonths: 3),
          isFalse);
      expect(
          await WarrantyGuardService.needsWarning(
              name: 'کالای بی‌سابقه خرید', saleMonths: 24),
          isFalse,
          reason: 'خرید گارانتی‌دار ندارد — هشدار لازم نیست');
    });

    test('ثبت تایید هشدار با قالب «تایید شد» + کاربر + تاریخ شمسی', () async {
      await WarrantyGuardService.acknowledgeOverWarranty(
        ticketId: keepTicket,
        itemName: keepItem,
        saleMonths: 24,
        vendorMonths: 12,
        userId: adminId,
        userName: 'admin',
      );
      final db = await Db.instance();
      final audits = await db.query('audit_log',
          where: "action='warranty_warning_ack' AND detail LIKE ?",
          whereArgs: ['%$keepItem%']);
      expect(audits, isNotEmpty);
      final d = '${audits.first['detail']}';
      expect(d, contains('هشدار توسط admin'));
      expect(d, contains('تایید شد'));
      expect(d, contains('بیشتر از گارانتی فروشنده'));
    });
  });

  group('فاز ۹ — دو لیست گارانتی و حذف ابطالی‌ها', () {
    testWidgets('دو لیست جدا با کلید «فروخته‌شده ما / خریداری‌شده از فروشنده»',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('fa', 'IR'),
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child!,
        ),
        home: const Scaffold(body: WarrantyPage()),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await _waitLoaded(tester);
      expect(find.text('فروخته‌شده ما'), findsOneWidget);
      // لیست فروش: سفارش کنترل هست
      expect(find.textContaining(keepItem), findsWidgets);
      // سوئیچ به لیست خرید فروشنده — قلم خرید گارانتی‌دار دیده می‌شود
      await tester.tap(find.text('خریداری‌شده از فروشنده'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('باتری اصلی سامسونگ'), findsWidgets);
      expect(find.textContaining('فروشنده گارانتی ۹'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets('اقلام سفارش با فاکتور ابطالی از لیست گارانتی حذف می‌شوند',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('fa', 'IR'),
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child!,
        ),
        home: const Scaffold(body: WarrantyPage()),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await _waitLoaded(tester);
      expect(find.textContaining(cancelItem), findsNothing,
          reason: 'فاکتور این سفارش ابطال شده — قلمش نباید در لیست باشد');
      expect(find.textContaining(keepItem), findsWidgets,
          reason: 'سفارش کنترل با فاکتور فعال سر جایش است');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
    });
  });
}
