/// پرامپت 3.1 §۱۶ — تست بصری Golden سه تم شیشه‌ای
/// صفحات کلیدی پرامپت: داشبورد، سفارشات، فاکتورها، صندوق
/// اسکرین‌شات واقعی از رندر Flutter در سه تم Glass White/Black/Royal
@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/theme/theme_config.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/features/home/dashboard.dart';
import 'package:jsh_service_dashboard/features/orders/orders_page.dart';
import 'package:jsh_service_dashboard/features/invoices/invoices.dart';
import 'package:jsh_service_dashboard/features/cashbox/cashbox_page.dart';

import 'tolerant_golden_comparator.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

Future<void> _loadPersianFont() async {
  final regular = await rootBundle.load('assets/fonts/Vazirmatn-Regular.ttf');
  final bold = await rootBundle.load('assets/fonts/Vazirmatn-Bold.ttf');
  final loader = FontLoader('Vazirmatn')
    ..addFont(Future.value(regular))
    ..addFont(Future.value(bold));
  await loader.load();
}

Widget _host(Widget page, ThemeConfig cfg) => MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('fa', 'IR'),
      theme: AppTheme.build(cfg),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(body: page),
    );

Future<void> _shot(
  WidgetTester tester,
  String name,
  Widget Function() make,
  String preset,
) async {
  tester.view.physicalSize = const Size(1366, 850);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final cfg = ThemeConfig(preset: preset, animations: false);
  ThemeConfig.notifier.value = cfg;
  await tester.pumpWidget(
    ScrollConfiguration(
      behavior: const MaterialScrollBehavior().copyWith(scrollbars: false),
      child: _host(make(), cfg),
    ),
  );
  // صفحات داده‌محور لود async دارند — چند فریم واقعی
  for (var i = 0; i < 25; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
  await tester.pump(const Duration(milliseconds: 400));
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('../../../docs/testing/screenshots/glass_${preset}_$name.png'),
  );
}

void main() {
  // سه تم شیشه‌ای پرامپت §۱۶ — با دیتابیس واقعی و فونت فارسی (هم‌ارز eval_pages)
  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('jsh_glass_golden');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    await _loadPersianFont();
    goldenFileComparator = TolerantLocalFileComparator(
        (goldenFileComparator as LocalFileComparator)
            .basedir
            .resolve('golden_anchor_test.dart'));
  });

  // سه تم شیشه‌ای پرامپت §۱۶ — هر یک حداقل ۴ صفحه کلیدی
  for (final preset in ['glassLight', 'darkGlass', 'royalGlass']) {
    testWidgets('داشبورد در تم $preset', (tester) async {
      await _shot(
          tester,
          'dashboard',
          () => DashboardPage(
              session: AppSession.I, onGo: (i) {}),
          preset);
    });
    testWidgets('سفارشات در تم $preset', (tester) async {
      await _shot(tester, 'orders', OrdersPage.new, preset);
    });
    testWidgets('فاکتورها در تم $preset', (tester) async {
      await _shot(tester, 'invoices', InvoicesPage.new, preset);
    });
    testWidgets('صندوق در تم $preset', (tester) async {
      await _shot(tester, 'cashbox', CashboxPage.new, preset);
    });
  }
}
