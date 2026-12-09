/// تست‌های نسخه ۳ — فاز ۵ (بند ۷ گزارش کاربر): منوی آبشاری سایدبار
/// ۱) ترتیب گروه‌ها با MenuOrder.groupOrder ذخیره و اعمال می‌شود
/// ۲) کلیک روی گروه در ریل → زیرمنو آبشاری داخل خود ریل باز می‌شود
///    (صفحات گروه زیر گروه پیدا می‌شوند — نه دیالوگ وسط صفحه)
/// ۳) کشویی اندروید ساختار درختی ExpansionTile دارد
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

AppSession _session({required String role}) {
  final s = AppSession.I;
  s.currentUser = AuthUser(
    id: 1,
    username: 'testuser',
    displayName: 'کاربر تست',
    role: role,
    isActive: true,
    perms: const {},
  );
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v3_menu');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    await MenuOrder.load(); // ترتیب پیش‌فرض
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('MenuOrder — ترتیب گروه‌ها ذخیره و پاک\u200cسازی می\u200cشود', () async {
    await MenuOrder.save(const [], const {}, newGroupOrder: [
      'دستیار',
      'پشتیبان\u200cگیری',
      'تعاریف پایه',
    ]);
    await MenuOrder.load();
    expect(MenuOrder.groupOrder.first, 'دستیار');
    expect(MenuOrder.groupOrder, hasLength(3));
    await MenuOrder.save(const [], const {});
    expect(MenuOrder.groupOrder, isEmpty, reason: 'بازگشت به پیش\u200cفرض');
  });

  testWidgets('کلیک روی گروه در ریل → زیرمنو آبشاری داخل ریل باز می‌شود',
      (tester) async {
    // دسکتاپ واقعی — عرض منطقی بزرگ تا ریل (نه کشویی) رندر شود
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final s = _session(role: kRoleAdmin);
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: MainShell(session: s, onLogout: () {}),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
      // ریل حرفه‌ای روی دسکتاپ جمع است — با ماوس hover باز می‌شود
      final gesture =
          await tester.createGesture(kind: PointerDeviceKind.mouse);
      // نقطه شروع بیرون ریل — تا گذار «ورود» واقعاً رخ دهد
      await gesture.addPointer(location: const Offset(300, 500));
      addTearDown(gesture.removePointer);
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveTo(const Offset(1560, 300));
      await tester.pump(const Duration(milliseconds: 120));
      await gesture.moveTo(const Offset(1558, 320));
      await tester.pump(const Duration(milliseconds: 500));
      // حالا ریل باز است — گروه «تعاریف پایه» را لمس می‌کنیم
      // (v3.8 فاز ۱: «دستیار» مستقل شد؛ تقویم/یادآوری‌ها به گزارش‌ها و
      // ابزارها رفتند — گروه نمونه تعاریف پایه است)
      final groupTile = find.text('تعاریف پایه').first;
      expect(groupTile, findsWidgets, reason: 'گروه تعاریف پایه در ریل هست');
      await tester.tap(groupTile);
      await tester.pump(const Duration(milliseconds: 300));
      // بعد از باز شدن آبشاری، برچسب صفحات گروه رندر شده‌اند
      expect(find.text('تنظیمات'), findsWidgets,
          reason: 'زیرمنو آبشاری داخل ریل — صفحه تنظیمات پیدا می‌شود');
      expect(find.text('تم و ظاهر'), findsWidgets,
          reason: 'صفحه تم و ظاهر هم در آبشاری ریل ظاهر می‌شود');
      // هیچ دیالوگ SimpleDialog وسط صفحه باز نشده
      expect(find.byType(SimpleDialog), findsNothing,
          reason: 'بند ۷: زیرمنو وسط صفحه باز نمی‌شود — داخل ریل است');
      // کلیک روی صفحه داخل آبشاری → ناوبری
      await tester.tap(find.text('تنظیمات').last);
      await tester.pump(const Duration(milliseconds: 250));
    });
  });

  testWidgets('کشویی اندروید — گروه‌ها ExpansionTile درختی دارند', (tester) async {
    tester.view.physicalSize = const Size(600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final s = _session(role: kRoleAdmin);
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: MainShell(session: s, onLogout: () {}),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 120));
      }
      // باز کردن کشویی
      final menuBtn = find.byIcon(Icons.menu);
      expect(menuBtn, findsOneWidget);
      await tester.tap(menuBtn);
      await tester.pump(const Duration(milliseconds: 400));
      // گروه‌ها به‌صورت ExpansionTile
      expect(find.byType(ExpansionTile), findsWidgets,
          reason: 'ساختار درختی در کشویی اندروید');
      // آیتم‌های مستقل (مثل LOGFILE/گزارش‌ساز) بیرون از گروه‌ها هستند
      expect(find.byType(ListTile), findsWidgets);
    });
  });
}
