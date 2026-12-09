/// گارد v3.8 فاز ۱ — چیدمان منوی سایدبار ۰..۱۰ (گزارش صاحب برنامه)
/// مبنا: docs/v3/ROADMAP_V38.md فاز ۱
/// ۱) ترتیب تخت ریل: خانه، مدیریت پنجره‌های باز، تعاریف پایه، ثبت و عملیات،
///    انبار، گزارش‌ها و ابزارها، دستیار، پشتیبان‌گیری و بازیابی، اتصال موبایل،
///    آموزش و تعریف کلیدهای میانبر، تماس با ما
/// ۲) خانه: آیتم مستقل بدون زیرمنو + همیشه صفحه ورود (ایندکس ۰)
/// ۳) انتقال‌ها: تقویم/یادآوری‌ها → گزارش‌ها و ابزارها؛ پشتیبانی → تماس با ما؛
///    اطلاعات شرکت سازنده زیرمنوی تماس با ما
/// ۴) تغییر نام: دیتابیس → پشتیبان‌گیری و بازیابی
/// ۵) سایر زیرمنوها دست‌نخورده (ثبت و عملیات/انبار/تعاریف پایه)
/// ۶) دستیار و اتصال موبایل بدون زیرمنو در ریل (آیتم مستقل)
library;

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/menu_order.dart';
import 'package:jsh_service_dashboard/features/shell/shell.dart';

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

/// پمپ تا پایان لود واقعی صفحات (داشبورد با CircularProgressIndicator شروع می‌شود)
/// نکته: داخل بلوک runAsync بیرونی صدا زده می‌شود — خودش runAsync ندارد
Future<void> _pumpUntilLoaded(WidgetTester tester) async {
  for (var i = 0; i < 60; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v3_8_p1');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    await MenuOrder.save(const [], const {}); // ترتیب پیش‌فرض
    await MenuOrder.load();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('ساختار ۱-الف: رجیستری منو — تغییر نام پشتیبان‌گیری و بازیابی', () {
    final reg = MainShell.menuRegistrySnapshot();
    final labels = [for (final e in reg) e.$1];
    // تغییر نام آیتم ۷
    expect(labels, contains('پشتیبان‌گیری و بازیابی'),
        reason: 'بند ۸: منوی هفتم «پشتیبان‌گیری و بازیابی» نام دارد');
    expect(labels, isNot(contains('دیتابیس')),
        reason: 'برچسب قدیمی «دیتابیس» نباید در منو باشد');
    // آیتم‌های جدید گروه‌های ۹ و ۱۰
    expect(labels, contains('آموزش'));
    expect(labels, contains('تعریف کلیدهای میانبر'));
    expect(labels, contains('اطلاعات شرکت سازنده'));
    expect(labels, contains('مدیریت پنجره‌های باز'));
    // permKey اطلاعات سازنده = همان صفحه پشتیبانی
    final maker =
        reg.firstWhere((e) => e.$1 == 'اطلاعات شرکت سازنده');
    expect(maker.$2, 'page.support');
  });

  testWidgets('ساختار ۱-ب: ریل دسکتاپ — ترتیب تخت ۰..۱۰ از بالا به پایین',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final s = _adminSession();
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: MainShell(session: s, onLogout: () {}),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await _pumpUntilLoaded(tester);
      // ریل با hover باز می‌شود
      final gesture =
          await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: const Offset(300, 500));
      addTearDown(gesture.removePointer);
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveTo(const Offset(1560, 300));
      await tester.pump(const Duration(milliseconds: 120));
      await gesture.moveTo(const Offset(1558, 320));
      await tester.pump(const Duration(milliseconds: 600));

      // ترتیب عمودی برچسب‌های ریل باز
      final expected = [
        'خانه', // ۰
        'مدیریت پنجره‌های باز', // ۱
        'تعاریف پایه', // ۲
        'ثبت و عملیات', // ۳
        'انبار', // ۴
        'گزارش‌ها و ابزارها', // ۵
        'دستیار', // ۶
        'پشتیبان‌گیری و بازیابی', // ۷
        'اتصال موبایل', // ۸
        'آموزش و تعریف کلیدهای میانبر', // ۹
        'تماس با ما', // ۱۰
      ];
      final positions = <double>[];
      final foundLabels = <String>[];
      for (final label in expected) {
        final t = find.text(label);
        if (tester.any(t)) {
          final pos = tester.getTopLeft(t.first).dy;
          if (pos > 0) {
            positions.add(pos);
            foundLabels.add(label);
          }
        }
      }
      expect(foundLabels, hasLength(expected.length),
          reason: 'هر ۱۱ ردیف ریل باید رندر شده باشند: $foundLabels');
      for (var i = 1; i < positions.length; i++) {
        expect(positions[i], greaterThan(positions[i - 1]),
            reason:
                'ترتیب عمودی ریل درست نیست: ${foundLabels[i - 1]} باید بالای ${foundLabels[i]} باشد');
      }
    });
  });

  testWidgets('ساختار ۱-ج: خانه مستقل است — بدون زیرمنوی آبشاری', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final s = _adminSession();
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: MainShell(session: s, onLogout: () {}),
      ));
      await _pumpUntilLoaded(tester);
      final gesture =
          await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: const Offset(300, 500));
      addTearDown(gesture.removePointer);
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveTo(const Offset(1560, 300));
      await tester.pump(const Duration(milliseconds: 120));
      await gesture.moveTo(const Offset(1558, 320));
      await tester.pump(const Duration(milliseconds: 600));
      // خانه آیتم مستقل است: کلیک روی آن هیچ آبشاری باز نمی‌کند
      final homeTile = find.text('خانه').first;
      expect(homeTile, findsOneWidget);
      await tester.tap(homeTile);
      await tester.pump(const Duration(milliseconds: 400));
      // صفحه خانه = داشبورد — با اسکرول پایین، دکمه شروع سریع پیدا می‌شود
      await tester.scrollUntilVisible(
        find.text('پذیرش دستگاه جدید'), 400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('پذیرش دستگاه جدید'), findsOneWidget);
    });
  });

  testWidgets('ساختار ۱-د: انتقال‌ها — تقویم/یادآوری‌ها زیر گزارش‌ها و ابزارها',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final s = _adminSession();
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: MainShell(session: s, onLogout: () {}),
      ));
      await _pumpUntilLoaded(tester);
      final gesture =
          await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: const Offset(300, 500));
      addTearDown(gesture.removePointer);
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveTo(const Offset(1560, 300));
      await tester.pump(const Duration(milliseconds: 120));
      await gesture.moveTo(const Offset(1558, 320));
      await tester.pump(const Duration(milliseconds: 600));

      // باز کردن گروه «گزارش‌ها و ابزارها» (ردیف ۵)
      await tester.tap(find.text('گزارش‌ها و ابزارها').first);
      await tester.pump(const Duration(milliseconds: 400));
      // تقویم و یادآوری‌ها حالا زیرمجموعه این گروه‌اند
      expect(find.text('تقویم'), findsWidgets,
          reason: 'بند ۷: تقویم از دستیار به گزارش‌ها و ابزارها منتقل شد');
      expect(find.text('یادآوری‌ها'), findsWidgets,
          reason: 'بند ۷: یادآوری‌ها هم منتقل شد');
      // جمع کردن گروه و اسکرول ریل به پایین تا «تماس با ما» دیده شود
      await tester.tap(find.text('گزارش‌ها و ابزارها').first);
      await tester.pump(const Duration(milliseconds: 300));
      final railScrollable = find.descendant(
        of: find.byKey(const Key('jsh-rail')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('تماس با ما'), 200,
        scrollable: railScrollable,
      );
      await tester.tap(find.text('تماس با ما').first);
      await tester.pump(const Duration(milliseconds: 400));
      // زیرمنوهای تماس با ما ممکن است خودشان نیاز به دیدن داشته باشند
      await tester.scrollUntilVisible(
        find.text('اطلاعات شرکت سازنده'), 120,
        scrollable: railScrollable,
      );
      expect(find.text('اطلاعات شرکت سازنده'), findsWidgets,
          reason: 'بند ۱۱: اطلاعات شرکت سازنده زیرمنوی تماس با ما');
      expect(find.text('پشتیبانی'), findsWidgets,
          reason: 'بند ۱۱: پشتیبانی از گزارش‌ها و ابزارها به تماس با ما');
    });
  });

  testWidgets('ساختار ۱-ه: صفحه اول برنامه = خانه (لندینگ دائمی)',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final s = _adminSession();
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: MainShell(session: s, onLogout: () {}),
      ));
      await _pumpUntilLoaded(tester);
      // شل با داشبورد (خانه) بالا می‌آید — عنوان نوار برنامه منوی جاری را
      // می‌گوید و باید «خانه» باشد (لندینگ دائمی)
      expect(find.textContaining('خانه'), findsWidgets,
          reason: 'بند ۱: خانه همیشه صفحه ورود برنامه است');
      // دکمه شروع سریع پذیرش در پایین داشبورد — با اسکرول پیدا می‌شود
      await tester.scrollUntilVisible(
        find.text('پذیرش دستگاه جدید'), 400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('پذیرش دستگاه جدید'), findsOneWidget);
    });
  });
}
