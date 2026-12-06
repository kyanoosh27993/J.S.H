/// v2.1 — تست رگرسیون فرم پذیرش بازطراحی‌شده
/// سناریوهای گزارش کاربر (۱۴۰۵/۰۹/۰۹):
///   ۱) ثبت برچسب جدید → نباید بنر «Null check operator» ظاهر شود
///   ۲) تایید اقرارنامه (قوانین) → نباید بنر خطا ظاهر شود
///   ۳) تغییر مشتری/لوازم → فرم پایدار بماند
/// و در همه حالات هیچ ErrorWidget (بنر «این بخش بارگذاری نشد») نباشد.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/features/intake/intake.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  late final String supportPath = '$base/support';
  late final String docsPath = '$base/docs';
  _FakePP(this.base);

  @override
  Future<String?> getApplicationSupportPath() async => supportPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => docsPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_intake_v21');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
  });

  Future<void> pumpForm(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(body: IntakePage()),
    ));
    // بارگذاری تنظیمات/کاربران/برچسب‌ها — درون runAsync تا sqflite واقعی تمام شود
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
  }

  void assertNoErrorWidgets(WidgetTester tester) {
    final errs = find.byWidgetPredicate((w) => w is ErrorWidget);
    expect(errs, findsNothing,
        reason: 'بنر «این بخش بارگذاری نشد» در فرم پذیرش ظاهر شده است');
  }

  testWidgets('۱) بارگذاری اولیه فرم — بدون هیچ خطای ساخت', (tester) async {
    await pumpForm(tester);
    expect(find.text('ثبت پذیرش جدید — رسید سپردن دیجیتال'), findsOneWidget);
    assertNoErrorWidgets(tester);
  });

  testWidgets('۲) ثبت برچسب جدید از دیالوگ مدیریت — بدون کرش', (tester) async {
    await pumpForm(tester);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    final manageBtn = find.byTooltip('مدیریت لیست برچسب‌ها');
    expect(manageBtn, findsOneWidget);
    await tester.tap(manageBtn);
    await tester.pumpAndSettle();
    expect(find.text('مدیریت لیست برچسب‌ها'), findsOneWidget);

    await tester.enterText(
        find.widgetWithText(TextField, 'برچسب جدید'), 'گارانتی طلایی');
    await tester.pump();
    await tester.tap(find.byTooltip('افزودن برچسب جدید'));
    await tester.pumpAndSettle();
    // چیپ داخل دیالوگ ساخته شده باشد
    expect(find.text('گارانتی طلایی'), findsWidgets);

    await tester.tap(find.text('ذخیره'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    });
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    // پاک‌سازی تایمرهای درون‌زمانی باقی‌مانده (sqflite) تا invariant تایمر تخطی نشود
    await tester.pump(const Duration(seconds: 11));
    assertNoErrorWidgets(tester);
    // فرم همچنان پایدار است
    expect(find.text('ثبت پذیرش جدید — رسید سپردن دیجیتال'), findsOneWidget);
  });

  testWidgets('۳) تایید اقرارنامه (قوانین) — بدون کرش', (tester) async {
    await pumpForm(tester);
    final row = find.text(
        'متن اقرارنامه فرم سپردن را تایید می‌کنم: «آورنده قبض صحت گوشی شناخته می‌شود؛ در صورت بروز هرگونه مشکل و خاموش شدن گوشی، هیچ‌گونه ادعایی نسبت به این فروشگاه ندارم.»');
    expect(row, findsOneWidget);
    await tester.ensureVisible(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    // چک‌باکس فعال شده باشد
    final cb = find.byType(Checkbox).first;
    expect(tester.widget<Checkbox>(cb).value, isTrue);
    assertNoErrorWidgets(tester);
  });

  testWidgets('۴) انتخاب لوازم همراه — بدون کرش', (tester) async {
    await pumpForm(tester);
    final chip = find.byType(FilterChip).first;
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(chip).selected, isTrue);
    assertNoErrorWidgets(tester);
  });
}
