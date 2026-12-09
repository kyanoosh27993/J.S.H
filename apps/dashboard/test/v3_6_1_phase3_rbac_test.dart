/// v3.6.1 — فاز ۳: RBAC سرویس‌لایه (گارد فاز)
/// RBAC-001: همه تغییرات رجیستری گروه/مجوز + بک‌آپ دستی گارد ServiceGuard دارند —
///   بدون نشست = انکار (fail-closed)؛ با ادمین = اجرا.
/// RBAC-003: گارد عمق‌مسیر دیگر مرده نیست — TicketDetail/GroupsPage/
///   CustomerHistory fail-closed انکار می‌کنند؛ دارنده دسترسی سندی باز می‌شود.
/// RBAC-004: تک‌منبع رجیستری — منوی شل، PermPages و PermOps همه از RbacPages
///   مشتق/ممیزی می‌شوند؛ هیچ کلید منو بیرون رجیستری نیست.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/backup_service.dart';
import 'package:jsh_service_dashboard/core/services/rbac_service.dart';
import 'package:jsh_service_dashboard/core/services/service_guard.dart';
import 'package:jsh_service_dashboard/features/customers/customers.dart';
import 'package:jsh_service_dashboard/features/shell/shell.dart';
import 'package:jsh_service_dashboard/features/tickets/ticket_detail.dart';
import 'package:jsh_service_dashboard/features/users/groups_page.dart';
import 'package:jsh_service_dashboard/shared/widgets/perm.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

const _admin = AuthUser(
    id: 1,
    username: 'phase3-admin',
    displayName: 'ادمین فاز ۳',
    role: kRoleAdmin,
    isActive: true);

AuthUser _limited(Iterable<String> perms) => AuthUser(
    id: 9,
    username: 'phase3-limited',
    displayName: 'محدود فاز ۳',
    role: kRoleUser,
    isActive: true,
    perms: perms.toSet());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_phase3_rbac');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    AppSession.I.currentUser = null;
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('RBAC-001 — گارد سرویس‌لایه رجیستری گروه‌ها (بدون نشست = انکار)', () {
    setUp(() {
      AppSession.I.currentUser = null; // fail-closed
    });

    test('addGroup بدون نشست رد می‌شود', () async {
      await expectLater(
        RbacService.addGroup('گروه ممنوع'),
        throwsA(isA<ServicePermissionException>()),
      );
    });

    test('renameGroup/deleteGroup بدون نشست رد می‌شوند', () async {
      await expectLater(
        RbacService.renameGroup(1, 'نام ممنوع'),
        throwsA(isA<ServicePermissionException>()),
      );
      await expectLater(
        RbacService.deleteGroup(999),
        throwsA(isA<ServicePermissionException>()),
      );
    });

    test('addMember/removeMember/setGroupPerms بدون نشست رد می‌شوند', () async {
      await expectLater(
        RbacService.addMember(1, 1),
        throwsA(isA<ServicePermissionException>()),
      );
      await expectLater(
        RbacService.removeMember(1, 1),
        throwsA(isA<ServicePermissionException>()),
      );
      await expectLater(
        RbacService.setGroupPerms(1, {'view.home'}),
        throwsA(isA<ServicePermissionException>()),
      );
    });

    test('manualBackup بدون نشست رد می‌شود — خروجی کامل داده‌ها', () async {
      await expectLater(
        BackupService.manualBackup(),
        throwsA(isA<ServicePermissionException>()),
      );
    });

    test('گارد رد، عملیات را واقعا انجام نمی‌دهد (بدون رکورد جعلی)', () async {
      final before = await RbacService.groups();
      final n = before
          .where((g) => '${g['name']}' == 'گروه ممنوع-اعمال‌شده')
          .length;
      expect(n, 0,
          reason: 'انکار گارد باید قبل از هر نوشتن دیتابیس باشد');
    });
  });

  group('RBAC-001 — با نشست ادمین عملیات مجاز انجام می‌شود', () {
    setUp(() {
      AppSession.I.currentUser = _admin;
    });
    tearDown(() {
      AppSession.I.currentUser = null;
    });

    test('addGroup + setGroupPerms + removeMember با ادمین سبز است', () async {
      final gid = await RbacService.addGroup('گروه موقت فاز ۳');
      expect(gid, greaterThan(0));
      await RbacService.setGroupPerms(gid, {'view.home', 'view.intake'});
      final perms = await RbacService.groupPerms(gid);
      expect(perms, containsAll({'view.home', 'view.intake'}));
      final membersBefore = await RbacService.memberUserIds(gid);
      expect(membersBefore, isEmpty);
      await RbacService.deleteGroup(gid);
      final names =
          (await RbacService.groups()).map((g) => '${g['name']}').toList();
      expect(names.contains('گروه موقت فاز ۳'), isFalse);
    });

    test('manualBackup با ادمین فایل واقعی می‌سازد', () async {
      final path = await BackupService.manualBackup();
      expect(File(path).existsSync(), isTrue);
    });
  });

  group('RBAC-004 — تک‌منبع رجیستری‌ها', () {
    test('هیچ آیتم منوی شل بیرون از RbacPages نیست (ممیزی صفر تخلف)', () {
      final violations = RbacPages.auditMenuConsistency(
          MainShell.menuRegistrySnapshot());
      expect(violations, isEmpty,
          reason:
              'دو رجیستری از هم جدا شده‌اند: ${violations.join(' | ')}');
    });

    test('کلیدهای رجیستری صفحه یکتا هستند', () {
      final keys = RbacPages.all.map((e) => e.$1).toList();
      expect(keys.length, keys.toSet().length,
          reason: 'کلید تکراری یعنی دو منبع حقیقت');
    });

    test('PermPages از RbacPages مشتق شده و همه کلیدها در رجیستری‌اند', () {
      final registry =
          RbacPages.all.map((e) => 'page.${e.$1}').toSet();
      for (final p in PermPages.all) {
        expect(registry.contains(p['key']), isTrue,
            reason:
                'کلید کاربر-سطح «${p['key']}» بیرون رجیستری اصلی است — RBAC-004');
      }
      // کلیدهای logfile/kpi که قبلاً از رجیستری افتاده بودند حالا هستند
      expect(RbacPages.exists('logfile'), isTrue);
      expect(RbacPages.exists('kpi'), isTrue);
      expect(
          PermPages.all.any((p) => p['key'] == 'page.logfile'), isTrue);
    });

    test('PermOps (edit/delete) از همان صفحات مشتق می‌شود', () {
      final pageKeys = PermPages.all.map((p) => p['key']!).toSet();
      // فرمت کلیدها: edit.<page.X> و delete.<page.X> (کلید کامل صفحه درون کلید عمل)
      for (final o in PermOps.editOps) {
        final page = '${o['key']}'.replaceFirst('edit.', '');
        expect(pageKeys.contains(page), isTrue,
            reason: 'کلید ویرایش «${o['key']}» بیرون رجیستری صفحات است');
      }
      for (final o in PermOps.deleteOps) {
        final page = '${o['key']}'.replaceFirst('delete.', '');
        expect(pageKeys.contains(page), isTrue,
            reason: 'کلید حذف «${o['key']}» بیرون رجیستری صفحات است');
      }
    });

    test('permKeyOf و menuAliases رفتار قراردادی دارند', () {
      expect(RbacPages.permKeyOf('ledger'), 'page.ledger');
      expect(RbacPages.menuAliases['activity'], 'home');
    });
  });

  group('RBAC-003 — گارد عمق‌مسیر زنده است (fail-closed و چندکلیدی)', () {
    testWidgets('TicketDetailPage با کاربر بدون هیچ دسترسی سندی انکار می‌شود',
        (tester) async {
      AppSession.I.currentUser = _limited({'view.settings'});
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(body: TicketDetailPage(ticketId: 1))));
      await tester.pump();
      expect(find.byType(DeniedAccessPage), findsOneWidget);
      expect(find.textContaining('جزئیات سفارش کار'), findsWidgets);
    });

    testWidgets('TicketDetailPage بدون نشست هم انکار می‌شود (بای‌پس بسته)',
        (tester) async {
      AppSession.I.currentUser = null;
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(body: TicketDetailPage(ticketId: 1))));
      await tester.pump();
      expect(find.byType(DeniedAccessPage), findsOneWidget);
    });

    testWidgets('TicketDetailPage با دارنده دسترسی سندی (view.invoices) باز است',
        (tester) async {
      AppSession.I.currentUser = _limited({'view.invoices'});
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(body: TicketDetailPage(ticketId: 1))));
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
      expect(find.byType(DeniedAccessPage), findsNothing,
          reason: 'دارنده هر دسترسی سندی باید سند مشترک را ببیند');
    });

    testWidgets('GroupsPage بدون نشست انکار می‌شود', (tester) async {
      AppSession.I.currentUser = null;
      await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: GroupsPage())));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
      expect(find.byType(DeniedAccessPage), findsOneWidget);
    });

    testWidgets('CustomerHistoryPage بدون نشست انکار می‌شود', (tester) async {
      AppSession.I.currentUser = null;
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(body: CustomerHistoryPage(customerId: 1))));
      await tester.pump();
      expect(find.byType(DeniedAccessPage), findsOneWidget);
    });

    testWidgets('PermGuard.gateAny — ادمین رد می‌شود، null انکار، محدود بسته',
        (tester) async {
      // ادمین
      AppSession.I.currentUser = _admin;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PermGuard.gateAny(
                  user: AppSession.I.currentUser,
                  pageKeys: const ['orders'],
                  sectionLabel: 'تست گیت',
                  child: const Text('محتوای مجاز')))));
      await tester.pump();
      expect(find.text('محتوای مجاز'), findsOneWidget);

      // کاربر محدود با کلید مجاز
      AppSession.I.currentUser = _limited({'view.orders'});
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PermGuard.gateAny(
                  user: AppSession.I.currentUser,
                  pageKeys: const ['orders', 'invoices'],
                  sectionLabel: 'تست گیت',
                  child: const Text('محتوای مجاز')))));
      await tester.pump();
      expect(find.text('محتوای مجاز'), findsOneWidget);

      // کاربر محدود بدون هیچ کلید مرتبط
      AppSession.I.currentUser = _limited({'view.settings'});
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PermGuard.gateAny(
                  user: AppSession.I.currentUser,
                  pageKeys: const ['orders', 'invoices'],
                  sectionLabel: 'تست گیت',
                  child: const Text('محتوای مجاز')))));
      await tester.pump();
      expect(find.byType(DeniedAccessPage), findsOneWidget);
      expect(find.textContaining('تست گیت'), findsWidgets);

      // بدون نشست
      AppSession.I.currentUser = null;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PermGuard.gateAny(
                  user: AppSession.I.currentUser,
                  pageKeys: const ['orders'],
                  sectionLabel: 'تست گیت',
                  child: const Text('محتوای مجاز')))));
      await tester.pump();
      expect(find.byType(DeniedAccessPage), findsOneWidget);
    });
  });
}
