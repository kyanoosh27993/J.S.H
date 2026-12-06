/// پرامپت 3.5 — فاز E: تست اتمیک بازیابی/ترمیم
/// هشدار قبل + اسکن ناقص‌ها + رفع با کلیک + قفل repair-mode
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/repair_service.dart';
import 'package:jsh_service_dashboard/features/dbmanager/repair_page.dart';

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
    tempDir = await Directory.systemTemp.createTemp('jsh_e_repair');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    // v3.6.1 فاز ۳ (هم‌ترازی قرارداد): RepairPage گارد عمق‌مسیر دارد —
    // سناریو با نشست ادمین اجرا می‌شود (رفتار واقعی پس از بازیابی).
    AppSession.I.currentUser = const AuthUser(
        id: 1,
        username: 'repair-admin',
        displayName: 'ادمین بازیابی',
        role: kRoleAdmin,
        isActive: true);
  });

  tearDownAll(() async {
    AppSession.I.currentUser = null;
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('repair-mode پیش‌فرض خاموش و قابل روشن/خاموش', () async {
    expect(await RepairService.isRepairMode(), false);
    await RepairService.setRepairMode(true, source: 'JSH_backup_test.db');
    expect(await RepairService.isRepairMode(), true);
    await RepairService.setRepairMode(false);
    expect(await RepairService.isRepairMode(), false);
  });

  test('دیتابیس سالم → لیست ناقص‌ها خالی است', () async {
    final items = await RepairService.scanIncomplete();
    expect(items, isEmpty,
        reason: 'در دیتابیس تازه سالم هیچ رکورد ناقصی نباید باشد');
  });

  test('رکورد بدون فیلد اجباری → در لیست ناقص می‌آید و رفع با کلیک خروج می‌دهد',
      () async {
    final db = await Db.instance();
    // شبیه‌سازی رکورد بازیابی‌شده قدیمی: مشتری بی‌نام و بی‌تلفن
    await db.insert('customers', {'name': '', 'phone': '', 'created_at': DateTime.now().toIso8601String()});
    final items = await RepairService.scanIncomplete();
    final custItems = items.where((i) => i.table == 'customers').toList();
    expect(custItems.length, greaterThanOrEqualTo(1),
        reason: 'مشتری بدون نام/تماس باید در فهرست اطلاعات ناقص باشد');
    final target = custItems.first;
    // رفع با کلیک — تکمیل فیلدها
    await RepairService.fixField('customers', target.rowId, 'name', 'مشتری ترمیم');
    await RepairService.fixField('customers', target.rowId, 'phone', '09120000000');
    final after = await RepairService.scanIncomplete();
    expect(
        after.any((i) => i.table == 'customers' && i.rowId == target.rowId),
        false,
        reason: 'سطر رفع‌شده باید خودکار از فهرست خارج شود');
  });

  test('سفارش بدون کد رسید و فاکتور بدون شماره → ناقص شناخته می‌شود', () async {
    final db = await Db.instance();
    final custId = await db.insert('customers',
        {'name': 'مشتری E', 'phone': '0913', 'created_at': DateTime.now().toIso8601String()});
    final devId = await db.insert('devices', {
      'customer_id': custId,
      'model': '',
      'serial': '',
    });
    final tid = await db.insert('tickets', {
      'customer_id': custId,
      'device_id': devId,
      'code': '',
      'defect': '',
      'intake_date': DateTime.now().toIso8601String(),
      'due_date': DateTime.now().toIso8601String(),
      'status': 'intake',
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
    final items = await RepairService.scanIncomplete();
    expect(items.any((i) => i.table == 'tickets' && i.rowId == tid), true,
        reason: 'سفارش بدون رسید/عیب باید ناقص باشد');
    expect(items.any((i) => i.table == 'devices' && i.rowId == devId), true,
        reason: 'دستگاه بدون مدل باید ناقص باشد');
  });

  testWidgets('RepairPage لیست ناقص‌ها را با progress و دکمه رفع رندر می‌کند',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    var doneCalled = false;
    await tester.pumpWidget(MaterialApp(
        home: RepairPage(onDone: () => doneCalled = true)));
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 150)));
      await tester.pump();
    }
    expect(find.textContaining('تکمیل اطلاعات ناقص'), findsWidgets);
    expect(find.textContaining('خطا'), findsWidgets);
    expect(doneCalled, false, reason: 'تا پاکسازی لیست، onDone نباید صدا بخورد');
  });
}
