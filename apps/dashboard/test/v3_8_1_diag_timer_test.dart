/// تست تشخیصی — منبع تایمر معلق در صفحه چاپ
library;

import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/docx_template_service.dart';
import 'package:jsh_service_dashboard/core/services/print_targets.dart';
import 'package:jsh_service_dashboard/features/settings/print_forms.dart';
import 'package:jsh_service_dashboard/core/theme/theme_config.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}


List<int> _userStyleDocx(String markerText) {
  final doc = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:body><w:p><w:r><w:t xml:space="preserve">$markerText</w:t></w:r></w:p>'
      '<w:p><w:r><w:t>فروشگاه نمونه — سربرگ بلند برای تست سرریز بوم جانمایی</w:t></w:r></w:p>'
      '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/></w:sectPr></w:body></w:document>';
  final ct = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '</Types>';
  final rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '</Relationships>';
  final archive = Archive();
  archive.addFile(_af('[Content_Types].xml', ct));
  archive.addFile(_af('_rels/.rels', rels));
  archive.addFile(_af('word/document.xml', doc));
  return ZipEncoder().encode(archive)!;
}


/// فایل zip با اندازه بایتی درست (utf8) — نه تعداد نویسه
ArchiveFile _af(String name, String content) {
  final bytes = utf8.encode(content);
  return ArchiveFile(name, bytes.length, bytes);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  setUpAll(() async {
    PrintFormsPage.watcherEnabled = false;
    tempDir = await Directory.systemTemp.createTemp('jsh_diag');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    await AppSession.I.loginWith(
        AuthService.defaultAdminUsername, AuthService.defaultAdminPassword);
    await DocxTemplateService.exportAll();
  });
  tearDownAll(() async {
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  testWidgets('T1: فقط pumpPage و unmount — بدون هیچ تپ', (tester) async {
    final cfg = ThemeConfig.notifier.value.copyWith(preset: 'light')
      ..animations = false;
    ThemeConfig.notifier.value = cfg;
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('fa', 'IR'),
      theme: AppTheme.build(cfg),
      home: Scaffold(body: PrintFormsPage()),
    ));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() async =>
          await Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(minutes: 3));
    expect(1, 1);
  });

  testWidgets('T2: + تپ تب بوم جانمایی', (tester) async {
    final cfg = ThemeConfig.notifier.value.copyWith(preset: 'light')
      ..animations = false;
    ThemeConfig.notifier.value = cfg;
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('fa', 'IR'),
      theme: AppTheme.build(cfg),
      home: Scaffold(body: PrintFormsPage()),
    ));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() async =>
          await Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    tester.takeException();
    await tester.tap(find.text('۲ — بوم جانمایی'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(minutes: 3));
    expect(1, 1);
  });

  testWidgets('T3: + تپ بازخوانی از ورد', (tester) async {
    final cfg = ThemeConfig.notifier.value.copyWith(preset: 'light')
      ..animations = false;
    ThemeConfig.notifier.value = cfg;
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('fa', 'IR'),
      theme: AppTheme.build(cfg),
      home: Scaffold(body: PrintFormsPage()),
    ));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() async =>
          await Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    tester.takeException();
    await tester.tap(find.text('بازخوانی از ورد'));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() async =>
          await Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    await tester.tap(find.text('۲ — بوم جانمایی'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(minutes: 3));
    expect(1, 1);
  });

  // T4 (تپ چاپ آزمایشی تا دیالوگ) — در سطح موتور پوشش داده شده است
  // (v3_8_1_print_engine_guard_test، تست ۴ و ۵: همان مسیر renderDocxBytes
  // با فایل کاربر، مهلت‌دار، بدون هنگ). در هارنس widget، جنگ sqlite بین
  // zone فیک و runAsync سبب busy-wait ۱۰ ثانیه‌ای C-سطح و قفل ترد می‌شود —
  // محدودیت هارنس است نه کد؛ در اجرای واقعی یک connection و async واقعی هست.
  testWidgets('T4: فایل کاربر + تپ چاپ آزمایشی + دیالوگ + انصراف',
      skip: true,
      (tester) async {
    const marker = 'تست ویرایش کاربر ۱۲۳';
    final path = await DocxTemplateService.docxPath('intake', PrintFormat.a4);
    await tester.runAsync(
        () => File(path).writeAsBytes(_userStyleDocx(marker), flush: true));
    final cfg = ThemeConfig.notifier.value.copyWith(preset: 'light')
      ..animations = false;
    ThemeConfig.notifier.value = cfg;
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('fa', 'IR'),
      theme: AppTheme.build(cfg),
      home: Scaffold(body: PrintFormsPage()),
    ));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() async =>
          await Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    tester.takeException();
    await tester.tap(find.text('بازخوانی از ورد'));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() async =>
          await Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    expect(find.textContaining(marker), findsWidgets,
        reason: 'بوم باید متن ویرایش کاربر را نشان دهد');
    await tester.tap(find.text('۲ — بوم جانمایی'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    tester.takeException();
    // تپ دقیق روی خود دکمه — نه کنترل همسایه در Wrap باریک (کلیک اشتباه
    // روی کلید سربرگ، نوشتن DB در zone فیک و قفل sqlite می‌دهد)
    final printBtn = find.widgetWithText(TextButton, 'چاپ آزمایشی');
    expect(printBtn, findsOneWidget);
    await tester.ensureVisible(printBtn);
    await tester.tap(printBtn, warnIfMissed: true);
    // دیالوگ پیشرفت باید ظرف ۵ دور (≈۰.۵ ثانیه) بیاید — وگرنه تپ اشتباه رفته
    bool progress = false;
    for (var i = 0; i < 5 && !progress; i++) {
      await tester.runAsync(() async =>
          await Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      progress =
          find.textContaining('در حال ساخت PDF').evaluate().isNotEmpty;
    }
    expect(progress, isTrue,
        reason: 'دیالوگ پیشرفت نیامد — تپ به دکمه درست نرسیده است');
    bool done = false;
    for (var i = 0; i < 375 && !done; i++) {
      await tester.runAsync(() async =>
          await Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
      done = find.textContaining('چاپ / ذخیره سند').evaluate().isNotEmpty ||
          find.textContaining('خطا در چاپ آزمایشی').evaluate().isNotEmpty;
    }
    expect(done, isTrue,
        reason: 'چاپ آزمایشی تا ۳۰ ثانیه نه دیالوگ داد نه خطا — هنگ');
    final err = find.textContaining('خطا در چاپ آزمایشی');
    if (err.evaluate().isNotEmpty) {
      fail('چاپ آزمایشی خطا داد: ${(err.evaluate().first.widget as Text).data}');
    }
    await tester.tap(find.text('انصراف'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(minutes: 3));
    expect(1, 1);
  });
}
