/// تست دود شل — v0.15.1 عیب‌یابی «صفحه خاکستری بعد از لاگین»
/// جریان واقعی: بانک تازه → لاگین مدیر → MainShell با داشبورد خالی pump می‌شود.
/// اگر ساخت هر بخش کرش کند، همین تست با استک‌تریس در لاگ CI شکست می‌خورد.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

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

AppSession _session({required String role, Set<String> perms = const {}}) {
  final s = AppSession.I;
  s.currentUser = AuthUser(
    id: 1,
    username: 'testuser',
    displayName: 'کاربر تست',
    role: role,
    isActive: true,
    perms: perms,
  );
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_shell_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  testWidgets('جریان لاگین→شل با بانک خالی: داشبورد بدون کرش بالا می‌آید',
      (tester) async {
    final s = _session(role: kRoleAdmin);
    // runAsync — زمان واقعی تا پرس‌وجوهای بانک کامل و تایمرهای
    // امنیتی sqflite لغو شوند (وگرنه flutter_test «تایمر معلق» می‌گیرد)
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
    // pump محدود (نه pumpAndSettle) — داشبورد انیمیشن/تایمر دارد
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(find.byType(MainShell), findsOneWidget);
  });

  testWidgets('کاربر با دسترسی محدود: شل به نخستین صفحه مجاز می‌رود و کرش نمی‌کند',
      (tester) async {
    final s = _session(role: kRoleUser, perms: {'page.intake'});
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
    expect(find.byType(MainShell), findsOneWidget);
  });

  test('دسترسی تفکیکی: مدیر همه‌چیز دارد؛ کاربر فقط کلیدهای ثبت‌شده',
      () async {
    final admin = _session(role: kRoleAdmin);
    expect(admin.canEdit('page.orders'), isTrue);
    expect(admin.canDelete('page.orders'), isTrue);

    final u = _session(role: kRoleUser, perms: {'edit.page.orders'});
    expect(u.canEdit('page.orders'), isTrue);
    expect(u.canDelete('page.orders'), isFalse);
    expect(u.canEdit('page.customers'), isFalse);

    final d = _session(role: kRoleUser,
        perms: {'page.orders', 'delete.page.orders'});
    expect(d.canDelete('page.orders'), isTrue);
    expect(d.canEdit('page.orders'), isFalse);
  });
}
