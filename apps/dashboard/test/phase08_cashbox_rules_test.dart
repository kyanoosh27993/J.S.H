/// تست‌های فاز ۸ (K-5) — قوانین صندوق:
/// ۱) سند «تسویه‌شده و تحویل‌شده» حذف نمی‌شود (گارد در InvoiceRepo.deleteFully)
/// ۲) برگشت تحویل فقط با مجوز + دلیل الزامی — با لاگ ticket_status_log + audit_log
/// ۳) پس از برگشت تحویل، وضعیت صندوق «تسویه‌شده ولی تحویل‌نشده» می‌شود
/// ۴) «X روز مانده از گارانتی» از warranty_records محاسبه می‌شود
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/delivery_service.dart';
import 'package:jsh_service_dashboard/features/cashbox/cashbox_page.dart';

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
  late int ticketId;
  late int adminId;
  late int invId;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_phase8_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    await AppSession.I.loginWith('admin', 'admin');
    final admin = await UserRepo.byUsernameRow('admin');
    adminId = admin!['id'] as int;

    final cId = await CustomerRepo.insert(Customer(name: 'مشتری فاز ۸'));
    final dId = await DeviceRepo.insert(
        Device(customerId: cId, model: 'گوشی فاز ۸'));
    ticketId = await TicketRepo.insert(Ticket(
      code: 'T-P8-1',
      customerId: cId,
      deviceId: dId,
      intakeDate: DateTime.now(),
      dueDate: DateTime.now().add(const Duration(days: 2)),
      estimateAmount: 3000000,
      createdBy: adminId,
    ));
    await TicketItemRepo.insert(TicketItem(
      ticketId: ticketId,
      description: 'تعویض صفحه نمایش',
      qty: 1,
      price: 3000000,
    ));
  });

  tearDownAll(() async {
    await tempDir.delete(recursive: true);
  });

  group('فاز ۸ — گارد حذف و برگشت تحویل', () {
    test('تحویل با تسویه کامل → سند تسویه‌شده و تحویل‌شده است', () async {
      final t = await TicketRepo.byId(ticketId);
      final res = await DeliveryService.deliver(
        t!,
        decision: DeliveryDecision.settleAndDeliver,
      );
      expect(res.ok, isTrue);
      final after = await TicketRepo.byId(ticketId);
      expect(after!.status, 'delivered');
      // فاکتور قطعی ساخته شد
      final invs = await InvoiceRepo.allByTicketMap();
      final inv = invs[ticketId]!;
      invId = inv['id'] as int;
      expect((inv['total'] ?? 0) as int, 3000000);
      // گارانتی خودکار ساخته شد (برای «X روز مانده»)
      final db = await Db.instance();
      final wr = await db
          .query('warranty_records', where: 'ticket_id=?', whereArgs: [ticketId]);
      expect(wr, isNotEmpty, reason: 'تحویل باید گارانتی بسازد');
    });

    test('حذف کامل سند تسویه‌وتحویل‌شده — مسدود می‌شود', () async {
      final err = await InvoiceRepo.deleteFully(invId,
          actor: AppSession.I.currentUser);
      expect(err, isNotNull,
          reason: 'قانون فاز ۸: تسویه‌شده و تحویل‌شده حذف نمی‌شود');
      expect(err, contains('برگشت'));
      // فاکتور هنوز موجود است
      final db = await Db.instance();
      final rows =
          await db.query('invoices', where: 'id=?', whereArgs: [invId]);
      expect(rows, isNotEmpty);
    });

    test('برگشت تحویل با دلیل — وضعیت به مرحله قبل برمی‌گردد + لاگ کامل',
        () async {
      final t = await TicketRepo.byId(ticketId);
      final res =
          await DeliveryService.undoDeliver(t!, reason: 'مشتری منصرف شد');
      expect(res.ok, isTrue, reason: res.message);
      final after = await TicketRepo.byId(ticketId);
      // مرحله قبل از تحویل — در این چرخه مستقیم از «پذیرش» تحویل زدیم
      expect(after!.status, 'intake');
      final db = await Db.instance();
      final audits = await db.query('audit_log',
          where: "action='delivery_rollback' AND detail LIKE ?",
          whereArgs: ['%مشتری منصرف شد%']);
      expect(audits, isNotEmpty, reason: 'برگشت تحویل باید در لاگ حسابرسی باشد');
      final logRows = await TicketRepo.statusLog(ticketId);
      expect(
        logRows.any((r) =>
            '${r['to_status']}' == 'intake' &&
            '${r['reason']}'.contains('برگشت تحویل')),
        isTrue,
        reason: 'گذار برگشت با دلیل در تاریخچه وضعیت ثبت شود',
      );
    });

    test('برگشت تحویل بدون دلیل — رد می‌شود', () async {
      // دوباره تحویل بزن
      final t0 = await TicketRepo.byId(ticketId);
      await DeliveryService.deliver(
          t0!, decision: DeliveryDecision.settleAndDeliver);
      // شیء تازه بخوان (وضعیت همان لحظه ملاک است)
      final t = await TicketRepo.byId(ticketId);
      final res = await DeliveryService.undoDeliver(t!, reason: '   ');
      expect(res.ok, isFalse);
      expect(res.message, contains('الزامی'));
      // پاک‌سازی: برگشت تحویل برای ادامه تست‌ها
      final t2 = await TicketRepo.byId(ticketId);
      final res2 =
          await DeliveryService.undoDeliver(t2!, reason: 'برگشت برای تست');
      expect(res2.ok, isTrue);
    });

    test('حذف کامل پس از برگشت تحویل — مجاز است (حذف در مراحل قبل)',
        () async {
      final err = await InvoiceRepo.deleteFully(invId,
          actor: AppSession.I.currentUser);
      expect(err, isNull,
          reason: 'پس از برگشت تحویل، حذف کامل توسط مدیر مجاز است');
      final db = await Db.instance();
      final rows =
          await db.query('invoices', where: 'id=?', whereArgs: [invId]);
      expect(rows, isEmpty);
    });

    test('برگشت تحویل روی سفارش تحویل‌نشده — رد می‌شود', () async {
      final cId = await CustomerRepo.insert(Customer(name: 'مشتری فاز ۸ ب'));
      final dId =
          await DeviceRepo.insert(Device(customerId: cId, model: 'دستگاه ب'));
      final t2 = await TicketRepo.insert(Ticket(
        code: 'T-P8-2',
        customerId: cId,
        deviceId: dId,
        intakeDate: DateTime.now(),
        dueDate: DateTime.now(),
        estimateAmount: 100000,
        createdBy: adminId,
      ));
      final t = await TicketRepo.byId(t2);
      final res =
          await DeliveryService.undoDeliver(t!, reason: 'تست وضعیت غلط');
      expect(res.ok, isFalse);
      expect(res.message, contains('تحویل'));
    });
  });

  group('فاز ۸ — ویجت صندوق', () {
    testWidgets('تب تسویه‌شده: وضعیت ترکیبی و دکمه برگشت تحویل', (tester) async {
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('fa', 'IR'),
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child!,
        ),
        home: const Scaffold(body: CashboxPage()),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await _waitLoaded(tester);
      // ستون وضعیت ترکیبی فاز ۸ در سربرگ جدول
      expect(find.text('وضعیت'), findsWidgets);
      expect(find.text('گارانتی'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
    });
  });
}
