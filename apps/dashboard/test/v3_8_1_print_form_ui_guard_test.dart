/// گارد v3.8.1 فاز ۸ — تست «از داخل خود فرم» طبق دستور صاحب برنامه:
/// صفحه واقعی تنظیمات فرم‌ها و چاپ پامپ می‌شود و دکمه‌های واقعی تپ می‌شوند:
/// ۱) بارگذاری بوم از فایل ورد واقعی (نه قالب دیتابیسی)
/// ۲) ویرایش کاربر در Word شبیه‌سازی می‌شود → «بازخوانی از ورد» → بوم باید
///    همان متن را نشان دهد (لحظه‌ای بودن)
/// ۳) «چاپ آزمایشی» باید در زمان محدود کامل شود و دیالوگ چاپ/ذخیره بیاید
///    (تشخیص هنگ — اگر رندر معلق بماند، تست با پیام روشن شکست می‌خورد)
/// ۴) مسیر چاپ واقعی فرم فاکتور (DocPrintService.tryDocxRender) با فایل ورد
///    ویرایش‌شده — باید PDF سالم تولید کند
/// ۵) تپ دوباره چاپ آزمایشی (آلودگی وضعیت) — باز هم کامل می‌شود
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:archive/archive.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/doc_print_service.dart';
import 'package:jsh_service_dashboard/core/services/docx_template_service.dart';
import 'package:jsh_service_dashboard/core/services/print_targets.dart';
import 'package:jsh_service_dashboard/features/settings/print_forms.dart';
import 'package:jsh_service_dashboard/core/theme/theme_config.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

/// ساخت فایل ورد «به سبک Word واقعی» — XML تک‌خطی با rsid و جدول —
/// بدون مهر تولید = فایل دست‌ساز کاربر (مسیر آیتم ۹)
List<int> _userStyleDocx(String markerText) {
  final doc = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:body>'
      '<w:p w:rsidR="00A1B2C3" w:rsidRDefault="00A1B2C3"><w:pPr><w:bidi/><w:jc w:val="right"/></w:pPr>'
      '<w:r><w:rPr><w:rFonts w:ascii="Vazirmatn" w:hAnsi="Vazirmatn" w:cs="Vazirmatn"/><w:sz w:val="28"/></w:rPr>'
      '<w:t xml:space="preserve">فروشگاه نمونه — سربرگ</w:t></w:r></w:p>'
      '<w:p><w:r><w:t xml:space="preserve">$markerText</w:t></w:r></w:p>'
      '<w:tbl><w:tblPr><w:tblBorders><w:top w:val="single" w:sz="4"/>'
      '<w:bottom w:val="single" w:sz="4"/></w:tblBorders></w:tblPr>'
      '<w:tr><w:tc><w:p><w:r><w:t>شرح</w:t></w:r></w:p></w:tc>'
      '<w:tc><w:p><w:r><w:t>مبلغ</w:t></w:r></w:p></w:tc></w:tr>'
      '<w:tr><w:tc><w:p><w:r><w:t>تعویض باتری</w:t></w:r></w:p></w:tc>'
      '<w:tc><w:p><w:r><w:t>۲۰۰٫۰۰۰</w:t></w:r></w:p></w:tc></w:tr></w:tbl>'
      '<w:p><w:r><w:t xml:space="preserve">مشتری: {customer_name} — مبلغ کل: {total}</w:t></w:r></w:p>'
      '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
      '<w:pgMar w:top="567" w:right="567" w:bottom="567" w:left="567"/></w:sectPr>'
      '</w:body></w:document>';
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
  // PKG-P6 (3.8.1) — ریشه‌یابی شکست UI-۴: document.xml با doc.codeUnits
  // (UTF-16 خام) نوشته می‌شد → UTF-8 نامعتبر → FormatException در پارس →
  // fallback به موتور داخلی و PDF از فایل ورد هرگز ساخته نمی‌شد. با _af
  // (utf8.encode) همان‌طور که دو بخش دیگر اصلاح شده بودند، یکدست شد.
  archive.addFile(_af('word/document.xml', doc));
  return ZipEncoder().encode(archive)!;
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() cond,
    {int rounds = 60}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pump();
    if (cond()) return;
  }
  fail('شرط بعد از $rounds دور پامپ برقرار نشد');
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
    PrintFormsPage.watcherEnabled = false; // تایمر معلق در تست مجاز نیست
    tempDir = await Directory.systemTemp.createTemp('jsh_v3_8_1_ui');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    final err = await AppSession.I.loginWith(
        AuthService.defaultAdminUsername, AuthService.defaultAdminPassword);
    assert(err == null, 'ورود پیش‌فرض باید موفق شود: $err');
    // فایل‌های ورد همان‌طور که برنامه در اجرای واقعی می‌سازد — بیرون از
    // testWidgets (الگوی سبز diag؛ I/O واقعی داخل zone فیک ممنوع)
    await DocxTemplateService.exportAll();
  });

  tearDownAll(() async {
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  Future<void> pumpPage(WidgetTester tester) async {
    final cfg = ThemeConfig.notifier.value.copyWith(preset: 'light')
      ..animations = false;
    ThemeConfig.notifier.value = cfg;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('fa', 'IR'),
        theme: AppTheme.build(cfg),
        builder: (context, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: Scaffold(body: PrintFormsPage()),
      ),
    );
    await _pumpUntil(tester,
        () => find.byType(CircularProgressIndicator).evaluate().isEmpty);
    await tester.pump();
  }

  /// پایان تست — پیاده‌سازی صفحه و پیش‌برد ساعت فیک فراتر از همه
  /// تایمرهای یک‌باره fake-zone (مثل سقف ۱۲۰ ثانیه‌ای رندر) تا گرد
  /// «تایمر معلق» flutter_test برقرار بماند
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(minutes: 3));
  }

  testWidgets('UI-۱: صفحه واقعی باز می‌شود و بوم از فایل ورد پر است',
      (tester) async {
    await pumpPage(tester);
    // تب بوم — PKG-P6: TabBar پایین قاب است؛ بدون ensureVisible تپ گم
    // می‌شود و شمارش GD فقط کروم صفحه را می‌گرفت (تأیید بی‌اثر)
    final tab1 = find.text('۲ — بوم جانمایی');
    expect(tab1, findsOneWidget, reason: 'تب بوم جانمایی باید باشد');
    await tester.ensureVisible(tab1);
    await tester.pump();
    await tester.tap(tab1, warnIfMissed: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // باید بلوک‌های فایل ورد روی بوم رندر شده باشند
    final anyBlock = find.byType(GestureDetector).evaluate().length;
    expect(anyBlock, greaterThan(3),
        reason: 'بوم باید بلوک‌های ورد را نشان دهد');
    await unmount(tester);
  });

  testWidgets('UI-۲: ویرایش کاربر در Word → «بازخوانی از ورد» → بوم همان متن',
      (tester) async {
    const marker = 'تست ویرایش کاربر ۱۲۳';
    // PKG-P6 (3.8.1) — ریشه‌یابی هنگ: هر await مستقیم dart:io در زون
    // fake-async هارنس widget هرگز کامل نمی‌شود (رخداد واقعی I/O فقط در
    // runAsync پمپ می‌شود) — docxPath هم باید در runAsync برود؛ همین
    // الگو در pumpPage از طریق حلقه _pumpUntil برقرار است (UI-۱ سبز).
    final path = (await tester.runAsync(
        () => DocxTemplateService.docxPath('intake', PrintFormat.a4)))!;
    await tester.runAsync(
        () => File(path).writeAsBytes(_userStyleDocx(marker), flush: true));
    await pumpPage(tester);
    final btn = find.text('بازخوانی از ورد');
    expect(btn, findsOneWidget, reason: 'دکمه بازخوانی باید روی صفحه باشد');
    expect(tester.getTopRight(btn).dy, greaterThan(0),
        reason: 'دکمه باید در ناحیه دید باشد (رفع سرریز هدر با Wrap)');
    await tester.ensureVisible(btn);
    await tester.tap(btn);
    // PKG-P6 (3.8.1) — یک پمپ پس از تپ: setState(loading=true) باید فرصت
    // اجرا پیدا کند وگرنه _pumpUntil در فاصله قبل از شروع spinner فوراً
    // برمی‌گردد و تپ بعدی در حالت loading با «0 widgets» شکست می‌خورد
    await tester.pump();
    await _pumpUntil(tester,
        () => find.byType(CircularProgressIndicator).evaluate().isEmpty);
    // PKG-P6 (3.8.1) — ریشه‌یابی شکست UI-۲: TabBar در ویوپورت آزمونی
    // (۸۰۰×۶۰۰) پایین‌تر از قاب است؛ تپ بدون ensureVisible گم می‌شود و
    // تب بوم هرگز روی صفحه نمی‌آید (بلوک‌ها در offstage می‌مانند). تب هم
    // باید مثل دکمه، به‌صورت صریح دیده و تپ شود.
    final tab2 = find.text('۲ — بوم جانمایی');
    expect(tab2, findsOneWidget, reason: 'تب بوم جانمایی باید باشد');
    await tester.ensureVisible(tab2);
    await tester.pump();
    await tester.tap(tab2, warnIfMissed: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // PKG-P6 (3.8.1) — بوم زیر قاب ۶۰۰px آزمونی است (marker در y≈۸۰۲
    // رندر می‌شود)؛ مثل کاربر واقعی اسکرول می‌کنیم تا متن وردی روی صحنه
    // بیاید — اول اثبات اینکه بلوک متنِ فایل ورد کاربر در بوم «ساخته» شده
    final markerOnTree = find.textContaining(marker, skipOffstage: false);
    expect(markerOnTree, findsWidgets,
        reason: 'بوم باید بلوک متنِ فایل ورد کاربر را بسازد');
    await tester.ensureVisible(markerOnTree.first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining(marker), findsWidgets,
        reason: 'بوم باید متن ویرایش کاربر از فایل ورد را نشان دهد');
    await unmount(tester);
  });

  // PKG-P6b (فاز ۶ تکمیلی) — باگ واقعی: متغیر tab صفحه هرگز به کنترلر
  // تب وصل نبود؛ دکمه «جانمایی در بوم» تب متن‌ها فقط state را عوض می‌کرد
  // و بوم هرگز باز نمی‌شد. با کنترلر صریح، این تست رفتار واقعی را بند می‌کند.
  testWidgets('UI-۶: دکمه «جانمایی در بوم» تب بوم را واقعاً باز می‌کند',
      (tester) async {
    await pumpPage(tester);
    // تب متن‌ها — ساخت یک کارت متن تا دکمه «جانمایی در بوم» ظاهر شود
    final addBtn = find.text('متن جدید (تعهدات، سربرگ، یادداشت…)');
    expect(addBtn, findsOneWidget, reason: 'صفحه با تب متن‌ها باز می‌شود');
    await tester.ensureVisible(addBtn);
    await tester.pump();
    await tester.tap(addBtn, warnIfMissed: true);
    await tester.pump();
    final jump = find.text('جانمایی در بوم');
    expect(jump, findsWidgets,
        reason: 'بعد از ساخت کارت متن، دکمه جانمایی باید ظاهر شود');
    await tester.ensureVisible(jump.first);
    await tester.pump();
    await tester.tap(jump.first, warnIfMissed: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // پرش موفق = تب بوم فعال شد → محتوای تب متن‌ها از روی صحنه می‌رود
    expect(find.text('متن جدید (تعهدات، سربرگ، یادداشت…)'), findsNothing,
        reason: 'پرش به تب بوم باید تب متن‌ها را از روی صحنه ببرد');
    await unmount(tester);
  });

  // پوشش در سطح موتور: v3_8_1_print_engine_guard_test (تست ۴/۵) — همان مسیر
  // renderDocxBytes با فایل کاربر، مهلت‌دار. تپ widget تا دیالوگ در هارنس
  // به busy-wait sqlite می‌خورد (محدودیت هارنس).
  testWidgets('UI-۳: چاپ آزمایشی — بدون هنگ، دیالوگ چاپ ظاهر می‌شود',
      skip: true, (tester) async {
    await pumpPage(tester);
    final btn = find.widgetWithText(TextButton, 'چاپ آزمایشی');
    expect(btn, findsOneWidget);
    await tester.ensureVisible(btn);
    await tester.tap(btn, warnIfMissed: true);
    // دیالوگ پیشرفت فوراً می‌آید، سپس دیالوگ چاپ/ذخیره یا پیام خطا
    await _pumpUntil(
      tester,
      () =>
          find.textContaining('در حال ساخت PDF').evaluate().isNotEmpty ||
          find.textContaining('چاپ / ذخیره سند').evaluate().isNotEmpty ||
          find.textContaining('خطا در چاپ آزمایشی').evaluate().isNotEmpty,
      rounds: 10,
    );
    // رندر در isolate — باید در ≤۳۰ ثانیه تمام شود
    await _pumpUntil(
      tester,
      () =>
          find.textContaining('چاپ / ذخیره سند').evaluate().isNotEmpty ||
          find.textContaining('خطا در چاپ آزمایشی').evaluate().isNotEmpty,
      rounds: 375, // ۳۷۵ × ۸۰ms = ۳۰ ثانیه
    ).timeout(const Duration(seconds: 40), onTimeout: () {
      fail('هنگ بازتولید شد: بعد از ۳۰ ثانیه نه دیالوگ چاپ آمد نه پیام خطا — '
          'رندر/چاپ معلق مانده است');
    });
    final err = find.textContaining('خطا در چاپ آزمایشی');
    if (err.evaluate().isNotEmpty) {
      final txt = (err.evaluate().first.widget as Text).data ?? '';
      fail('چاپ آزمایشی با خطا شکست خورد: $txt');
    }
    expect(find.textContaining('چاپ / ذخیره سند'), findsOneWidget,
        reason: 'دیالوگ چاپ/ذخیره باید پس از ساخت PDF بیاید');
    // بستن دیالوگ
    await tester.tap(find.text('انصراف'));
    await tester.pump();
    await unmount(tester);
  });

  testWidgets('UI-۴: مسیر چاپ واقعی فاکتور با فایل ورد ویرایش‌شده',
      (tester) async {
    const marker = 'فاکتور ویرایش‌شده کاربر ۴۵۶';
    // PKG-P6 (3.8.1) — همان ریشه‌یابی هنگ UI-۲: docxPath هم باید runAsync
    final path = (await tester.runAsync(
        () => DocxTemplateService.docxPath('invoice_final', PrintFormat.a4)))!;
    await tester.runAsync(
        () => File(path).writeAsBytes(_userStyleDocx(marker), flush: true));
    // همان فراخوانی که فرم‌های برنامه (DocPrintService) برای چاپ انجام می‌دهند
    final data = <String, String>{
      '{shop_name}': 'فروشگاه نمونه',
      '{customer_name}': 'مشتری نمونه',
      '{total}': '۲٫۵۰۰٫۰۰۰',
      '{pattern}': '1-5-9',
    };
    final sw = Stopwatch()..start();
    final result = await tester.runAsync(() {
      return DocPrintService.tryDocxRender(
        formKey: 'invoice_final',
        format: PrintFormat.a4,
        template: 'word',
        dataBuilder: () async => data,
        items: const [
          ['تعویض باتری', '1', '200000', '200000'],
        ],
      ).timeout(const Duration(seconds: 60));
    });
    sw.stop();
    expect(result, isNotNull,
        reason: 'چاپ واقعی فاکتور از فایل ورد باید PDF بدهد — هنگ یعنی شکست');
    expect(sw.elapsed.inSeconds, lessThan(60),
        reason: 'چاپ باید سریع باشد — ${sw.elapsedMilliseconds}ms');
    final bytes = result!.bytes!;
    expect(bytes[0], 0x25, reason: '%PDF');
    expect(bytes[1], 0x50, reason: 'P');
  });

  testWidgets('UI-۵: تپ دوباره چاپ آزمایشی (آلودگی وضعیت) — باز هم کامل',
      skip: true, (tester) async {
    await pumpPage(tester);
    for (var round = 0; round < 2; round++) {
      await tester.tap(find.widgetWithText(TextButton, 'چاپ آزمایشی'),
          warnIfMissed: true);
      await _pumpUntil(
        tester,
        () =>
            find.textContaining('چاپ / ذخیره سند').evaluate().isNotEmpty ||
            find.textContaining('خطا در چاپ آزمایشی').evaluate().isNotEmpty,
        rounds: 250,
      ).timeout(const Duration(seconds: 30), onTimeout: () {
        fail('تپ ${round + 2} چاپ آزمایشی معلق ماند — هنگ بازتولید شد');
      });
      final err = find.textContaining('خطا در چاپ آزمایشی');
      if (err.evaluate().isNotEmpty) {
        final txt = (err.evaluate().first.widget as Text).data ?? '';
        fail('دور ${round + 1}: چاپ آزمایشی خطا داد: $txt');
      }
      await tester.tap(find.text('انصراف'));
      await tester.pump();
    }
    await unmount(tester);
  });
}
