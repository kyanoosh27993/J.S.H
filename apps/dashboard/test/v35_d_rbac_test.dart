/// پرامپت 3.5 — فاز D: تست اتمیک RBAC چهارگانه per-فرم + گروه‌های کاربری
/// سناریوهای نمونه مالک (K4): فقط بک‌آپ بگیرد | بک‌آپ+لیست+حذف | منوی بک‌آپ نامرئی
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/rbac_service.dart';
import 'package:jsh_service_dashboard/core/services/service_guard.dart';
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

int _uid = 0;

Future<AuthUser> _mkUser(String name, {Set<String> perms = const {}}) async {
  final (id, err) = await UserRepo.create(
    username: name,
    displayName: name,
    role: kRoleUser,
    password: 'pass1234',
  );
  expect(err, '');
  _uid = id!;
  await UserRepo.setPerms(id, perms.toList());
  final own = await UserRepo.permsOf(id);
  final effective = await RbacService.effectivePerms(id, own.toSet());
  return AuthUser(
      id: id,
      username: name,
      displayName: name,
      role: kRoleUser,
      isActive: true,
      perms: effective);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_d_rbac');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance(); // kSchema + _migrate + RbacService.ensureSeeded
    // v3.6.1 فاز ۳ (هم‌ترازی قرارداد): RbacService تغییراتش گارد سرویس دارد —
    // این سناریوها با نشست ادمین اجرا می‌شوند (رفتار واقعی برنامه).
    AppSession.I.currentUser = const AuthUser(
        id: 1,
        username: 'test-admin',
        displayName: 'ادمین تست',
        role: kRoleAdmin,
        isActive: true);
  });

  tearDownAll(() async {
    ServiceGuard.testUnauthenticatedBypass = false;
    AppSession.I.currentUser = null;
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('بذر گروه‌ها و ماتریس چهارگانه', () {
    test('گروه‌های پیش‌فرض مالک بذر شده‌اند با مجوزهای درست', () async {
      final groups = await RbacService.groups();
      final names = groups.map((g) => '${g['name']}').toList();
      for (final n in [
        'مدیران',
        'پشتیبان (فقط بک‌آپ)',
        'پشتیبان کامل',
        'کاربر ساده',
        'فروش',
        'خرید',
        'تعمیرکار',
        'مالی-اداری'
      ]) {
        expect(names.contains(n), true, reason: 'گروه «$n» باید بذر شود');
      }
      final backupOnly = groups.firstWhere((g) => '${g['name']}' == 'پشتیبان (فقط بک‌آپ)');
      final p1 = await RbacService.groupPerms(backupOnly['id'] as int);
      expect(p1.contains('view.dbmanager'), true);
      expect(p1.contains('create.dbmanager'), true);
      expect(p1.contains('delete.dbmanager'), false,
          reason: 'سناریو ۱ مالک: فقط گرفتن بک‌آپ — بدون حذف');
    });

    test('کلیدهای چهارگانه و فهرست صفحات مرجع', () {
      expect(RbacActions.key('view', 'cashbox'), 'view.cashbox');
      expect(RbacPages.exists('ledger'), true);
      expect(RbacPages.exists('nonexistent'), false);
      expect(RbacPages.labelOf('dbmanager'), 'بک‌آپ و بازیابی');
      expect(RbacActions.all.length, 4);
    });
  });

  group('سناریوهای نمونه مالک روی بک‌آپ', () {
    test('سناریو ۱ — عضو «پشتیبان (فقط بک‌آپ)»: می‌گیرد، لیست/حذف نه', () async {
      final groups = await RbacService.groups();
      final g = groups.firstWhere((g) => '${g['name']}' == 'پشتیبان (فقط بک‌آپ)');
      final u = await _mkUser('backup_only_1');
      await RbacService.addMember(g['id'] as int, u.id);
      final own = await UserRepo.permsOf(u.id);
      final eff = await RbacService.effectivePerms(u.id, own.toSet());
      final me = AuthUser(
          id: u.id,
          username: u.username,
          displayName: u.username,
          role: kRoleUser,
          isActive: true,
          perms: eff);
      expect(me.canView('dbmanager'), true,
          reason: 'می‌تواند منوی بک‌آپ را ببیند و بک‌آپ بگیرد');
      expect(me.canCreate('dbmanager'), true);
      expect(me.canDelete('dbmanager'), false,
          reason: 'حذف بک‌آپ برای این گروه مجاز نیست');
    });

    test('سناریو ۲ — عضو «پشتیبان کامل»: بگیرد + ببیند + حذف کند', () async {
      final groups = await RbacService.groups();
      final g = groups.firstWhere((g) => '${g['name']}' == 'پشتیبان کامل');
      final u = await _mkUser('backup_full_1');
      await RbacService.addMember(g['id'] as int, u.id);
      final own = await UserRepo.permsOf(u.id);
      final eff = await RbacService.effectivePerms(u.id, own.toSet());
      final me = AuthUser(
          id: u.id,
          username: u.username,
          displayName: u.username,
          role: kRoleUser,
          isActive: true,
          perms: eff);
      expect(me.canView('dbmanager'), true);
      expect(me.canCreate('dbmanager'), true);
      expect(me.canDelete('dbmanager'), true,
          reason: 'سناریو ۲ مالک: لیست ببیند و حذف کند');
    });

    test('سناریو ۳ — عضو «کاربر ساده»: منوی بک‌آپ نامرئی و عمق مسیر بسته', () async {
      final groups = await RbacService.groups();
      final g = groups.firstWhere((g) => '${g['name']}' == 'کاربر ساده');
      final u = await _mkUser('simple_1');
      await RbacService.addMember(g['id'] as int, u.id);
      final own = await UserRepo.permsOf(u.id);
      final eff = await RbacService.effectivePerms(u.id, own.toSet());
      final me = AuthUser(
          id: u.id,
          username: u.username,
          displayName: u.username,
          role: kRoleUser,
          isActive: true,
          perms: eff);
      expect(me.canView('dbmanager'), false,
          reason: 'اصلا در منو و سایدبار نمایش داده نمی‌شود');
      expect(me.can('page.dbmanager'), false,
          reason: 'حتی مجوز قدیمی page.* هم ندارد');
      // گارد عمق مسیر — ورود مستقیم
      expect(me.canView('dbmanager') || me.can('page.dbmanager'), false,
          reason: 'از سایر بخش‌ها هم نمی‌تواند وارد شود');
      expect(me.canView('intake'), true, reason: 'پذیرش برایش باز است');
    });

    test('ادغام مجوز خود کاربر با گروه‌ها (union)', () async {
      final groups = await RbacService.groups();
      final g = groups.firstWhere((g) => '${g['name']}' == 'فروش');
      // کاربر با مجوز شخصی view.ledger + عضویت در گروه فروش
      final u = await _mkUser('mixed_1', perms: {'view.ledger'});
      await RbacService.addMember(g['id'] as int, u.id);
      final own = await UserRepo.permsOf(u.id);
      final eff = await RbacService.effectivePerms(u.id, own.toSet());
      expect(eff.contains('view.ledger'), true, reason: 'مجوز خودش');
      expect(eff.contains('view.invoices'), true, reason: 'از گروه فروش');
    });
  });

  group('گارد عمق مسیر و صفحه دسترسی غیرمجاز', () {
    testWidgets('کاربر بدون view صفحه انکار با نام فرم می‌بیند', (tester) async {
      const me = AuthUser(
          id: 99,
          username: 'guest',
          displayName: 'مهمان',
          role: kRoleUser,
          isActive: true);
      await tester.pumpWidget(MaterialApp(
          home: PermGuard.gate(
              user: me, pageKey: 'dbmanager', child: const Scaffold())));
      await tester.pump();
      expect(find.text('دسترسی غیرمجاز'), findsOneWidget);
      expect(find.textContaining('بک‌آپ و بازیابی'), findsOneWidget,
          reason: 'نام دقیق فرم در پیام انکار باید باشد');
    });

    testWidgets('کاربر با view صفحه اصلی را می‌بیند', (tester) async {
      const me = AuthUser(
          id: 98,
          username: 'ok',
          displayName: 'مجاز',
          role: kRoleUser,
          isActive: true,
          perms: {'view.dbmanager'});
      await tester.pumpWidget(MaterialApp(
          home: PermGuard.gate(
              user: me,
              pageKey: 'dbmanager',
              child: const Scaffold(body: Text('صفحه بک‌آپ')))));
      await tester.pump();
      expect(find.text('صفحه بک‌آپ'), findsOneWidget);
    });

    testWidgets('صفحه مدیریت گروه‌ها رندر می‌شود', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: GroupsPage())));
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 150)));
        await tester.pump();
      }
      expect(find.textContaining('گروه‌های کاربری'), findsWidgets);
      expect(find.text('گروه جدید'), findsOneWidget);
    });
  });

  group('چهارگانه روی AuthUser', () {
    test('canView/canCreate بدون کلید رد می‌شود؛ admin همیشه مجاز', () {
      const u = AuthUser(
          id: 1,
          username: 'u',
          displayName: 'u',
          role: kRoleUser,
          isActive: true);
      expect(u.canView('orders'), false);
      expect(u.canCreate('orders'), false);
      expect(u.canEdit('orders'), false);
      expect(u.canDelete('orders'), false);
      const a = AuthUser(
          id: 2,
          username: 'a',
          displayName: 'a',
          role: kRoleAdmin,
          isActive: true);
      expect(a.canView('orders'), true);
      expect(a.canCreate('orders'), true);
    });
  });
}
