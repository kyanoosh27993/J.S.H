/// گارد v3.8 فاز ۲ — سیستم چندپنجره (بند ب گزارش صاحب برنامه)
/// ۱) WindowService: باز کردن منو → پنجره؛ منوی تکراری → فوکوس نه پنجره جدید
/// ۲) فوکوس/جابجایی z-order؛ لیست پنجره‌ها؛ بستن تکی؛ بستن همه
/// ۳) DirtyFormRegistry: فرم dirty → closeIfClean رد می‌شود؛ save → clean
/// ۴) دیالوگ سه‌گزینه‌ای: «بدون ذخیره ببند / ذخیره و بستن / لغو دستور بستن»
/// ۵) صفحه مدیریت پنجره‌های باز: لیست + دکمه نمایش + بستن
/// ۶) کلیک منو در شل واقعی → پنجره باز می‌شود (منوی مستقل)
library;

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/dirty_form_registry.dart';
import 'package:jsh_service_dashboard/core/services/menu_order.dart';
import 'package:jsh_service_dashboard/features/shell/shell.dart';
import 'package:jsh_service_dashboard/features/windows/window_service.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

AppSession _adminSession() {
  final s = AppSession.I;
  s.currentUser = AuthUser(
    id: 1,
    username: 'testuser',
    displayName: 'کاربر تست',
    role: kRoleAdmin,
    isActive: true,
    perms: const {},
  );
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v3_8_p2');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    await MenuOrder.save(const [], const {});
    await MenuOrder.load();
  });

  setUp(() {
    WindowService.I.resetForTest();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('سرویس پنجره‌ها (منطق خالص)', () {
    test('پنجره ۲-الف: باز کردن منو → پنجره؛ تکرار → فوکوس نه جدید', () {
      final svc = WindowService.I;
      svc.open(
          id: 'فاکتور خرید', title: 'فاکتور خرید', icon: Icons.receipt, menuIndex: 18);
      svc.open(
          id: 'مشتریان', title: 'مشتریان', icon: Icons.people, menuIndex: 4);
      expect(svc.windows, hasLength(2), reason: 'دو منو = دو پنجره');
      // کلیک دوباره روی منوی باز — فقط فوکوس
      svc.open(
          id: 'فاکتور خرید', title: 'فاکتور خرید', icon: Icons.receipt, menuIndex: 18);
      expect(svc.windows, hasLength(2),
          reason: 'منوی باز دوباره پنجره جدید نمی‌سازد — فقط فوکوس');
      expect(svc.activeId, 'فاکتور خرید');
    });

    test('پنجره ۲-ب: فوکوس = جلو آمدن (z-order) + onMenuFocus شل', () {
      final svc = WindowService.I;
      svc.open(id: 'a', title: 'الف', icon: Icons.audiotrack, menuIndex: 1);
      svc.open(id: 'b', title: 'ب', icon: Icons.bathtub, menuIndex: 2);
      expect(svc.activeId, 'b');
      int? focusedMenu;
      svc.onMenuFocus = (i) => focusedMenu = i;
      svc.focus('a');
      expect(svc.activeId, 'a', reason: 'فوکوس الف = روی همه');
      expect(focusedMenu, 1, reason: 'فوکوس پنجره، منوی شل را هم می‌برد');
    });

    test('پنجره ۲-ج: بستن تکی و بستن همه', () {
      final svc = WindowService.I;
      svc.open(id: 'a', title: 'الف', icon: Icons.audiotrack, menuIndex: 1);
      svc.open(id: 'b', title: 'ب', icon: Icons.bathtub, menuIndex: 2);
      svc.open(id: 'c', title: 'ج', icon: Icons.cake, menuIndex: 3);
      expect(svc.closeSilently('b'), isTrue);
      expect(svc.windows, hasLength(2));
      final dirtyLeft = svc.closeAllSilently();
      expect(dirtyLeft, isEmpty);
      expect(svc.hasWindows, isFalse, reason: 'بستن همه = خالی');
    });

    test('پنجره ۲-د: فرم ذخیره‌نشده → closeIfClean رد؛ ذخیره → بسته می‌شود', () async {
      final svc = WindowService.I;
      svc.open(id: 'پذیرش', title: 'پذیرش دستگاه جدید',
          icon: Icons.add_box, menuIndex: 1);
      // کاربر چیزی تایپ کرده → dirty
      var saved = false;
      DirtyFormRegistry.markDirty('پذیرش', 'پذیرش دستگاه جدید',
          onSave: () async {
        saved = true;
        return true;
      });
      expect(svc.closeIfClean('پذیرش'), isFalse,
          reason: 'بستن بی‌پرسش فرم dirty ممنوع');
      // «ذخیره و بستن» دیالوگ → اکشن ذخیره اجرا → پنجره بسته می‌شود
      expect(await svc.saveDirty('پذیرش'), isTrue);
      expect(saved, isTrue, reason: 'اکشن ذخیره فرم صدا زده شد');
      expect(svc.closeIfClean('پذیرش'), isTrue);
    });

    test('پنجره ۲-ه: بستن همه با فرم dirty — عنوان‌ها برمی‌گردند', () {
      final svc = WindowService.I;
      svc.open(id: 'clean', title: 'تمیز', icon: Icons.check, menuIndex: 1);
      svc.open(id: 'dirty', title: 'فرم نیمه‌کاره', icon: Icons.edit, menuIndex: 2);
      DirtyFormRegistry.markDirty('dirty', 'فرم نیمه‌کاره');
      final left = svc.closeAllSilently();
      expect(left, ['فرم نیمه‌کاره'],
          reason: 'پنجره تمیز بسته شد؛ dirty ماند برای دیالوگ');
      expect(svc.windows, hasLength(1));
      expect(svc.windows.first.id, 'dirty');
    });
  });

  group('شل واقعی — کلیک منو → پنجره', () {
    testWidgets('پنجره ۲-و: کلیک منوی مستقل در ریل → پنجره با همان عنوان',
        (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final s = _adminSession();
      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
          home: MainShell(session: s, onLogout: () {}),
        ));
        // صبر برای لود داشبورد
        for (var i = 0; i < 60; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          await tester.pump();
          if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
        }
        await tester.pump(const Duration(milliseconds: 400));
        // باز کردن ریل با hover
        final gesture =
            await tester.createGesture(kind: PointerDeviceKind.mouse);
        await gesture.addPointer(location: const Offset(300, 500));
        addTearDown(gesture.removePointer);
        await tester.pump(const Duration(milliseconds: 100));
        await gesture.moveTo(const Offset(1560, 300));
        await tester.pump(const Duration(milliseconds: 120));
        await gesture.moveTo(const Offset(1558, 320));
        await tester.pump(const Duration(milliseconds: 600));

        // کلیک روی منوی مستقل «دستیار» → پنجره باز می‌شود
        await tester.tap(find.text('دستیار').first);
        await tester.pump(const Duration(milliseconds: 500));
        expect(WindowService.I.hasWindows, isTrue,
            reason: 'کلیک منو → پنجره باز شد');
        // نوار عنوان پنجره عنوان همان منو را دارد
        expect(find.text('دستیار'), findsWidgets);
        // باز کردن منوی دوم → دو پنجره همزمان
        await tester.scrollUntilVisible(
          find.text('پشتیبان‌گیری و بازیابی'), 200,
          scrollable: find.descendant(
            of: find.byKey(const Key('jsh-rail')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.tap(find.text('پشتیبان‌گیری و بازیابی').first);
        await tester.pump(const Duration(milliseconds: 500));
        expect(WindowService.I.windows, hasLength(2),
            reason: 'بند ب: همزمان چندین منو باز می‌مانند');
      });
    });

    testWidgets('پنجره ۲-ز: صفحه مدیریت پنجره‌های باز — لیست + بستن همه',
        (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final s = _adminSession();
      await tester.runAsync(() async {
        // دو پنجره از قبل باز
        WindowService.I.open(
            id: 'فاکتورها', title: 'فاکتورها', icon: Icons.receipt_long, menuIndex: 5);
        WindowService.I.open(
            id: 'صندوق', title: 'صندوق', icon: Icons.account_balance_wallet, menuIndex: 6);
        await tester.pumpWidget(MaterialApp(
          home: MainShell(session: s, onLogout: () {}),
        ));
        for (var i = 0; i < 60; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          await tester.pump();
          if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
        }
        await tester.pump(const Duration(milliseconds: 400));
        // رفتن به منوی «مدیریت پنجره‌های باز» (ایندکس مستقیم — پنجره نمی‌شود)
        final svc = WindowService.I;
        final shell = tester.state<State>(find.byType(MainShell));
        // از ریل: کلیک روی آیتم مدیریت پنجره‌های باز
        final gesture =
            await tester.createGesture(kind: PointerDeviceKind.mouse);
        await gesture.addPointer(location: const Offset(300, 500));
        addTearDown(gesture.removePointer);
        await tester.pump(const Duration(milliseconds: 100));
        await gesture.moveTo(const Offset(1560, 300));
        await tester.pump(const Duration(milliseconds: 120));
        await gesture.moveTo(const Offset(1558, 320));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.tap(find.text('مدیریت پنجره‌های باز').first);
        await tester.pump(const Duration(milliseconds: 600));
        // صفحه لیست: دو ردیف + دکمه بستن همه
        expect(find.text('فاکتورها'), findsWidgets,
            reason: 'پنجره باز در لیست دیده می‌شود');
        expect(find.text('صندوق'), findsWidgets);
        expect(find.text('بستن همه پنجره‌ها'), findsOneWidget);
        await tester.tap(find.text('بستن همه پنجره‌ها'));
        await tester.pump(const Duration(milliseconds: 500));
        expect(svc.hasWindows, isFalse, reason: 'بستن همه = صفر پنجره');
      });
    });
  });
}
