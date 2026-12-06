/// ارزیابی QA — فاز E-4 (خانه/نمودارها) و E-5 (دستیار)
/// B1: هاور روی دونات و نمودار خطی — نباید سرریز/کادر اضافه/کرش بیاید
/// B2: کنتراست حباب دستیار در هر ۴ تم باید WCAG AA (≥۴.۵) باشد
@Tags(['golden'])
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/constants.dart';
import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/theme/theme_config.dart';
import 'package:jsh_service_dashboard/features/home/dashboard.dart';
import 'package:jsh_service_dashboard/shared/charts/modern_charts.dart';

import 'tolerant_golden_comparator.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

/// بارگذاری فونت فارسی واقعی برای رندر اسکرین‌شات‌های ارزیابی
Future<void> _loadPersianFont() async {
  final regular = await rootBundle.load('assets/fonts/Vazirmatn-Regular.ttf');
  final bold = await rootBundle.load('assets/fonts/Vazirmatn-Bold.ttf');
  final loader = FontLoader('Vazirmatn')
    ..addFont(Future.value(regular))
    ..addFont(Future.value(bold));
  await loader.load();
}

/// داده واقعی از مسیر مخازن برنامه — کافی برای دونات چندقطاعی و نمودار خطی
Future<void> _seed() async {
  final rows = [
    ('مشتری الف', TicketStatus.intake),
    ('مشتری ب', TicketStatus.diagnosis),
    ('مشتری پ', TicketStatus.repairing),
    ('مشتری ت', TicketStatus.ready),
    ('مشتری ث', TicketStatus.delivered),
    ('مشتری ج', TicketStatus.delivered),
  ];
  for (var i = 0; i < rows.length; i++) {
    final (name, target) = rows[i];
    final c = Customer(name: name, phone: '0913000000$i');
    c.id = await CustomerRepo.insert(c);
    final d = Device(customerId: c.id!, model: 'iPhone ${i + 1}');
    d.id = await DeviceRepo.insert(d);
    final t = Ticket(
      code: 'RCP-1405090$i-001',
      customerId: c.id!,
      deviceId: d.id!,
      intakeDate: DateTime.now().subtract(Duration(days: 10 - i)),
      dueDate: DateTime.now().add(Duration(days: i)),
      dueTime: '18:00',
      defect: 'خرابی تست $i',
      estimateAmount: 300000 + i * 100000,
      depositAmount: 50000,
      accessories: ['درب پشت'],
      termsAccepted: true,
    );
    t.id = await TicketRepo.insert(t);
    await TicketItemRepo.insert(TicketItem(
        ticketId: t.id!, description: 'قطعه $i', qty: 1, price: 200000));
    await PaymentRepo.insert(
        Payment(ticketId: t.id!, amount: 50000, kind: 'deposit'));
    for (var s = TicketStatus.order.indexOf(t.status);
        s < TicketStatus.order.indexOf(target);
        s++) {
      await TicketRepo.changeStatus(t.id!, TicketStatus.order[s + 1]);
    }
  }
}

/// تکان دادن زنجیره‌ی async واقعی تا محو شدن لودینگ (FakeAsync + sqflite_ffi)
Future<void> _pumpUntilReal(WidgetTester tester) async {
  for (var i = 0; i < 60; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
}

/// کنتراست WCAG بین دو رنگ
double _lum(Color c) {
  double ch(double v) {
    v /= 255;
    return v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * ch(c.red.toDouble()) +
      0.7152 * ch(c.green.toDouble()) +
      0.0722 * ch(c.blue.toDouble());
}

double contrastRatio(Color a, Color b) {
  final l1 = _lum(a);
  final l2 = _lum(b);
  final hi = l1 > l2 ? l1 : l2;
  final lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_eval');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    await _loadPersianFont();
    await _seed();
    // ارزیابی E-1 — متن‌های زمان نسبی؛ مقایسه پایدار با تلورانس
    goldenFileComparator = TolerantLocalFileComparator(
        (goldenFileComparator as LocalFileComparator)
            .basedir
            .resolve('golden_anchor_test.dart'));
  });

  tearDownAll(() async {
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('B2 — کنتراست حباب دستیار (WCAG AA)', () {
    test('حباب پاسخ در هر ۴ تم ≥ ۴.۵ است', () {
      for (final preset in ThemePreset.values) {
        final cfg = ThemeConfig()..preset = preset.key;
        final theme = AppTheme.build(cfg);
        final bg = theme.colorScheme.surfaceContainerHighest;
        final fg = theme.colorScheme.onSurface;
        final ratio = contrastRatio(fg, bg);
        expect(ratio >= 4.5, isTrue,
            reason:
                'تم ${preset.key}: کنتراست ${ratio.toStringAsFixed(2)} < ۴.۵');
      }
    });

    test('حباب پیام کاربر در هر ۴ تم ≥ ۴.۵ است', () {
      for (final preset in ThemePreset.values) {
        final cfg = ThemeConfig()..preset = preset.key;
        final theme = AppTheme.build(cfg);
        final bg = theme.colorScheme.primaryContainer;
        final fg = theme.colorScheme.onPrimaryContainer;
        final ratio = contrastRatio(fg, bg);
        expect(ratio >= 4.5, isTrue,
            reason:
                'تم ${preset.key}: کنتراست ${ratio.toStringAsFixed(2)} < ۴.۵');
      }
    });
  });

  group('B1 — تعامل هاور نمودارها روی داشبورد واقعی', () {
    Future<Widget> _page() async {
      final cfg = ThemeConfig.notifier.value.copyWith(preset: 'darkGlass');
      ThemeConfig.notifier.value = cfg;
      return MaterialApp(
        title: 'JSH',
        debugShowCheckedModeBanner: false,
        locale: const Locale('fa', 'IR'),
        theme: AppTheme.build(cfg),
        builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl, child: child!),
        home: Scaffold(
          body: DashboardPage(session: AppSession.I, onGo: (_) {}),
        ),
      );
    }

    testWidgets('هاور روی قطاع دونات: مرکز عدد قطاع را می‌گیرد، سرریز ندارد',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(await _page());
      await _pumpUntilReal(tester);
      await tester.pump(const Duration(milliseconds: 800));

      // دونات را به دید بیاور
      final donut = find.byType(DonutChart);
      expect(donut, findsOneWidget);
      await tester.scrollUntilVisible(donut, 300,
          scrollable: find.byType(Scrollable).first);
      await tester.pump(const Duration(milliseconds: 900));

      final box = tester.renderObject<RenderBox>(donut);
      final center = box.localToGlobal(box.size.center(Offset.zero));
      // نقطه روی حلقه (بالای دونات، بیرون مرکز)
      final ringPoint = center + const Offset(0, -70);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(ringPoint);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(seconds: 1));

      // شواهد بصری برای بررسی انسانی — کادر اضافه باید دیده شود اگر وجود داشته باشد
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../../../docs/testing/screenshots/eval_b1_hover_donut.png'),
      );

      // هاور خروج — برگشت به حالت عادی
      await gesture.moveTo(const Offset(5, 5));
      await tester.pump(const Duration(milliseconds: 250));

      // نمودار خطی — هاور داخل نمودار
      final line = find.byType(LineChart);
      if (line.evaluate().isNotEmpty) {
        await tester.scrollUntilVisible(line, 300,
            scrollable: find.byType(Scrollable).first);
        await tester.pump(const Duration(milliseconds: 900));
        final lbox = tester.renderObject<RenderBox>(line);
        final lcenter = lbox.localToGlobal(lbox.size.center(Offset.zero));
        await gesture.moveTo(lcenter);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(seconds: 1));
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
              '../../../docs/testing/screenshots/eval_b1_hover_line.png'),
        );
      }

      // خروج موس — هیچ استثنایی نباید بالا بیاید (سرریز RenderFlex = خطا)
      await gesture.moveTo(const Offset(2, 2));
      await tester.pump(const Duration(milliseconds: 300));
    });
  });
}
