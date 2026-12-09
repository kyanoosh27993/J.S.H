/// گارد K-15 (v3.6.3) — ریل سایدبار: باز شدن با هاور و جمع شدن با خروج موس
/// بدون هیچ جابجایی محتوا. ریشه باگ صاحب برنامه: ریل فرزند Row بود؛ با هر
/// هاور، پدینگ عمودی آیتم‌ها عوض می‌شد و محتوا به چپ پرت می‌شد → «منو از
/// زیر موس غیب می‌شود و زیر فرم‌ها محو می‌شود». حالا ریل لایه‌ای روی محتوا
/// است و نوار ۸۴px رزروشده هرگز تغییر نمی‌کند.
library;

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/constants.dart';
import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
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
    perms: {},
  );
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v363_shell');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  testWidgets('K-15 — هاور باز می‌کند، خروج جمع می‌کند؛ عرض محتوا ثابت می‌ماند',
      (tester) async {
    final s = _adminSession();
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: MainShell(session: s, onLogout: () {}),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await tester.pump();
    });
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }

    const railKey = Key('jsh-rail');
    const stripKey = Key('jsh-rail-strip');
    const contentKey = ValueKey(0);

    // حالت اولیه: ریل جمع — نوار رزروشده ۸۴ — عرض محتوا ۸۰۰−۸۴
    expect(tester.getSize(find.byKey(stripKey)).width, 84);
    final contentWidthBefore = tester.getSize(find.byKey(contentKey)).width;
    expect(contentWidthBefore, 800 - 84,
        reason: 'محتوا باید نوار ثابت ریل را رزرو کند');

    // هاور روی ریل → باز شدن (۲۱۸ + حاشیه ۸×۲ = ۲۳۴)
    final railCenter = tester.getCenter(find.byKey(railKey));
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: railCenter);
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(tester.getSize(find.byKey(railKey)).width, 234,
        reason: 'هاور باید ریل را باز کند (۲۱۸ + حاشیه)');

    // ریشه باگ «منو از زیر موس غیب می‌شود»: نوار رزروشده و عرض محتوا نباید
    // هنگام باز/جمع شدن تغییر کنند — ریل به‌صورت لایه روی محتوا باز می‌شود
    expect(tester.getSize(find.byKey(stripKey)).width, 84);
    expect(tester.getSize(find.byKey(contentKey)).width, contentWidthBefore,
        reason: 'باز شدن ریل نباید محتوا را جابجا کند (رفع باگ صاحب برنامه)');

    // خروج موس از ریل → جمع شدن دوباره (۶۸ + حاشیه = ۸۴)
    await gesture.moveTo(const Offset(400, 300));
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(tester.getSize(find.byKey(railKey)).width, 84,
        reason: 'خروج موس باید ریل را جمع کند');
    expect(tester.getSize(find.byKey(contentKey)).width, contentWidthBefore);
    await gesture.removePointer();

    // تخلیه تایمرهای فیک باقی‌مانده (sqflite txn watchdog ۱۰ ثانیه‌ای از
    // FutureBuilder داشبورد) — وگرنه flutter_test «Timer still pending» می‌گیرد
    await tester.pump(const Duration(seconds: 12));
    await tester.pump(const Duration(seconds: 12));
  });
}
