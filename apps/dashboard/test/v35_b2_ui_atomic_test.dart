/// پرامپت 3.5 — فاز B2: تست اتمیک UI (دفتر حساب، پذیرش، گذار وضعیت)
/// هر تست یک رفتار کاربر-محور را از داخل خود فرم‌ها آزمایش می‌کند.
/// برچسب BUG-xx-ui ↔ سند AUDIT_35_01 §۸ (بازسازی دفتر حساب).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/repos_returns.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/features/accounting/reports_page.dart';
import 'package:jsh_service_dashboard/features/intake/intake.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

late int _custId;
late int _partA;
late int _whId;
final DateTime _now = DateTime.now();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_b2_ui_atomic');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    final db = await Db.instance();
    _custId = await db.insert('customers', {
      'name': 'مشتری B2',
      'phone': '09131111111',
      'created_at': _now.toIso8601String(),
    });
    _partA = await db.insert('parts', {'name': 'قطعه B2', 'qty': 0});
    _whId = await AccountingRepo.addWarehouse('انبار B2', 'central');

    // فیکسچر: فروش نسیه ۵۰۰٫۰۰۰ + برگشت کامل اعتباری → بدهی واقعی صفر
    final devId = await db.insert('devices', {
      'customer_id': _custId,
      'model': 'دستگاه B2',
      'serial': 'SN-B2',
    });
    final t = Ticket(
      customerId: _custId,
      deviceId: devId,
      intakeDate: _now,
      dueDate: _now,
      code: 'RCP-B2-001',
    );
    final tid = await TicketRepo.insert(t);
    await TicketItemRepo.insert(TicketItem(
      ticketId: tid,
      kind: 'part',
      description: 'قطعه B2',
      qty: 2,
      price: 250000,
      partId: _partA,
    ));
    final t2 = (await TicketRepo.byId(tid))!;
    final invId = await InvoiceRepo.createFromTicket(ticket: t2, kind: 'final');
    await SalesReturnRepo.create(
      ticketId: tid,
      invoiceId: invId,
      customerId: _custId,
      customerName: 'مشتری B2',
      reason: 'برگشت کامل تست B2',
      date: _now,
      refundKind: 'credit',
      items: [
        SalesReturnItemInput(
          ticketItemId: (await TicketItemRepo.byTicket(tid)).first.id,
          partId: _partA,
          name: 'قطعه B2',
          qty: 2,
          price: 250000,
          warehouseId: _whId,
        ),
      ],
    );
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });


  /// صف بندی واقعی I/O دیتابیس در تست ویجت — pump پله‌ای بدون settle
  Future<void> settle(WidgetTester tester, {int steps = 10}) async {
    for (var i = 0; i < steps; i++) {
      await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
    }
  }
  group('دفتر حساب — LedgerPage', () {
    testWidgets('گارد | لیست اشخاص شامل مشتری با گردش نمایش داده می‌شود',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LedgerPage())));
      await settle(tester);
      expect(find.text('مشتری B2'), findsOneWidget);
    });

    testWidgets('BUG-20 | دفتر حساب در عرض ۸۰۰px سرریز افقی ندارد',
        (tester) async {
      // سطح پیش‌فرض تست ۸۰۰×۶۰۰ است — سربرگ باید واکنش‌گرا باشد
      await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: LedgerPage())));
      await settle(tester, steps: 6);
      expect(find.text('دفتر حساب'), findsWidgets);
      expect(find.text('دفتر حساب مشتری / فروشنده'), findsOneWidget);
    });

    testWidgets(
        'BUG-02UI | مشتری با فروش+برگشت کامل نباید «طلبکار» خوانده شود',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LedgerPage())));
      await settle(tester);
      // بدهی واقعی صفر است؛ نمایش باید «بدهکار/طلبکار» نباشد (خنثی)
      expect(find.textContaining('طلبکار'), findsNothing,
          reason: 'جدول ledger فقط بستانکاری برگشت را دارد و بدهکاری فروش را '
              'نپست کرده — مشتری بدهکارِ واقعاً صفر، طلبکارِ غلط دیده می‌شود');
      expect(find.textContaining('بدهکار'), findsNothing);
    });
  });

  group('فرم پذیرش — اعتبارسنجی کلید به کلید', () {
    testWidgets('گارد | ثبت بدون تکمیل → پیام «موارد ناقص» با فهرست الزامی‌ها',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 980);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(body: IntakePage())));
      await settle(tester);
      // دکمه ثبت پایین ListView تنبل است — اسکرول تا ساخت و دیده شدن
      await tester.scrollUntilVisible(
        find.text('ثبت پذیرش و صدور رسید'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester, steps: 2);
      await tester.tap(find.text('ثبت پذیرش و صدور رسید'));
      await settle(tester, steps: 6);
      expect(find.textContaining('موارد ناقص'), findsOneWidget);
      // فیلدهای اجباری مطابق bند پذیرش باید در پیام باشند
      expect(find.textContaining('مدل دستگاه'), findsWidgets);
      expect(find.textContaining('عیب دستگاه'), findsWidgets);
      expect(find.textContaining('اقرارنامه'), findsWidgets);
    });

    testWidgets('گارد | کدملی نادرست در مشتری جدید پیام اعتبارسنجی می‌گیرد',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 980);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(body: IntakePage())));
      await settle(tester);
      // تب مشتری جدید اگر چیپ/کلیدی دارد — تلاش بر اساس متن رایج
      final newChip = find.textContaining('مشتری جدید');
      if (newChip.evaluate().isNotEmpty) {
        await tester.tap(newChip.first);
        await settle(tester, steps: 2);
        final nid = find.byWidgetPredicate((w) =>
            w is TextField &&
            (w.decoration?.labelText ?? '').contains('کد ملی'));
        if (nid.evaluate().isNotEmpty) {
          await tester.enterText(nid.first, '12345');
          await tester.enterText(
              find.byWidgetPredicate((w) =>
                  w is TextField &&
                  (w.decoration?.labelText ?? '').contains('نام')),
              'مشتری تستی B2');
          await tester.enterText(
              find.byWidgetPredicate((w) =>
                  w is TextField &&
                  (w.decoration?.labelText ?? '').contains('مدل')),
              'مدل تست');
          await tester.enterText(
              find.byWidgetPredicate((w) =>
                  w is TextField &&
                  (w.decoration?.labelText ?? '').contains('عیب')),
              'عیب تست');
          await tester.tap(find.text('ثبت پذیرش و صدور رسید'));
          await settle(tester, steps: 6);
          expect(find.textContaining('۱۰ رقم'), findsOneWidget,
              reason: 'کدملی ۵ رقم باید رد شود (۱۰ رقم/۱۱ رقم شرکت)');
        }
      }
    });
  });

  group('گذار وضعیت کارتابل (جابجایی مرحله کار)', () {
    test('گارد | PermTransitions — ۶ گذار رو به جلو + ۶ گذار ابطال (PROD-005)',
        () {
      // v3.6.1 (PROD-005) — شش گذار ابطال رسمی به رجیستری اضافه شد
      expect(PermTransitions.all.length, 12);
      final fwd = PermTransitions.all
          .where((e) => !(e['key'] ?? '').endsWith('__cancelled'))
          .length;
      final cancels = PermTransitions.all
          .where((e) => (e['key'] ?? '').endsWith('__cancelled'))
          .length;
      expect(fwd, 6, reason: 'گذارهای رو به جلو حفظ شده‌اند');
      expect(cancels, 6, reason: 'گذارهای ابطال از همه مراحل غیرتحویل');
      expect(PermTransitions.keyFor('intake', 'diagnosis'),
          'status.intake__diagnosis');
      expect(PermTransitions.keyFor('ready', 'cancelled'),
          'status.ready__cancelled');
      expect(PermTransitions.labelOf('status.unknown__key'),
          'status.unknown__key', reason: 'labelOf برای کلید ناشناخته خود کلید');
    });

    test('گارد | کاربر عادی بدون مجوز گذار رد می‌شود؛ مدیر مجاز است', () {
      const fwd = 'status.intake__diagnosis';
      const user = AuthUser(
          id: 2,
          username: 'u2',
          displayName: 'کاربر ۲',
          role: 'user',
          isActive: true);
      const admin = AuthUser(
          id: 1,
          username: 'a1',
          displayName: 'مدیر',
          role: 'admin',
          isActive: true);
      expect(user.can(fwd), false,
          reason: 'بدون کلید مجوز، گذار مرحله باید رد شود');
      expect(admin.can(fwd), true);
      const user2 = AuthUser(
          id: 3,
          username: 'u3',
          displayName: 'کاربر ۳',
          role: 'user',
          isActive: true,
          perms: {fwd});
      expect(user2.can(fwd), true);
    });

    test('گارد | بازگردانی وضعیت (مرحله قبل) کلید جداگانه می‌خواهد', () {
      const user = AuthUser(
          id: 2,
          username: 'u2',
          displayName: 'کاربر ۲',
          role: 'user',
          isActive: true,
          perms: {'status.intake__diagnosis'});
      expect(user.can('action.status.revert'), false,
          reason: 'جابجایی به مرحله قبل باید مجوز صریح بخواهد');
      const user3 = AuthUser(
          id: 4,
          username: 'u4',
          displayName: 'کاربر ۴',
          role: 'user',
          isActive: true,
          perms: {'status.intake__diagnosis', 'action.status.revert'});
      expect(user3.can('action.status.revert'), true);
    });
  });
}
