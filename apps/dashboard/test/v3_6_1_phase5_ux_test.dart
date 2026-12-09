/// v3.6.1 — فاز ۵: UX/چاپ (گارد فاز)
/// UX-102: موتور قالب A4/A5 چندصفحه‌ای — بلوک‌های فراتر از ۱۰۰٪ به صفحه بعد
///   می‌روند (قبلاً clamp و حذف بی‌صدا)؛ قالب تک‌صفحه‌ای همان خروجی قبلی.
/// UX-103: یک‌دست‌سازی ارقام در چاپ — توکن عددی با رقم فارسی؛ کد حرف‌دار لاتین.
/// UX-104: متن راهنما در خروجی حرارتی ممنوع (قانون طلایی: صفرِ محتوای استاتیک).
/// UX-106: رنگ سلول تقویم از ColorScheme می‌آید — تم تاریک سلول تاریک دارد.
/// UX-107: ارقام عربی-هندی (٠-٩) در پارس اعداد پذیرفته می‌شوند.
/// UX-109: جدول خالی پیام empty-state عمومی دارد.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/services/print_form_service.dart';
import 'package:jsh_service_dashboard/core/utils.dart';
import 'package:jsh_service_dashboard/features/calendar/calendar_page.dart';
import 'package:jsh_service_dashboard/shared/widgets/data_table_pro.dart';
import 'package:jsh_service_dashboard/shared/widgets/empty_state.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

/// شمار صفحه از بایت‌های PDF — اشیاء /Type/Page (بدون /Pages)
/// موتور pdf شیء صفحه را `/Type/Page` و ریشه درخت را `/Type/Pages` می‌نویسد
int pdfPageCount(Uint8List bytes) {
  final raw = String.fromCharCodes(bytes);
  return RegExp('/Type/Page(?!s)').allMatches(raw).length;
}

String _nameOf(Map<String, String> r) => r['name'] ?? '';
String _qtyOf(Map<String, String> r) => r['qty'] ?? '';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_phase5_ux');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('UX-102 — موتور قالب چندصفحه‌ای', () {
    test('قالب تک‌صفحه‌ای — همان یک صفحه (رفتار قدیمی دست‌نخورده)', () async {
      final t = PrintFormTemplate(
        formKey: 'phase5_single',
        page: 'a4',
        blocks: [
          PrintBlock(id: 'b1', type: 'text', x: 5, y: 5, w: 90, h: 6)
            ..value = 'خط اول — تست تک‌صفحه‌ای',
          PrintBlock(id: 'b2', type: 'text', x: 5, y: 30, w: 90, h: 6)
            ..value = 'خط دوم در همان صفحه',
        ],
      );
      final path = await PrintFormService.build(t: t, data: const {});
      final bytes = await File(path).readAsBytes();
      expect(pdfPageCount(bytes), 1,
          reason: 'قالب کامل داخل یک صفحه باید یک صفحه باشد');
    });

    test('بلوک فراتر از ۱۰۰٪ — صفحه دوم ساخته می‌شود (قبلاً حذف بی‌صدا)', () async {
      final t = PrintFormTemplate(
        formKey: 'phase5_multi',
        page: 'a4',
        blocks: [
          PrintBlock(id: 'm1', type: 'text', x: 5, y: 5, w: 90, h: 6)
            ..value = 'صفحه یک — سربرگ فرم',
          PrintBlock(id: 'm2', type: 'text', x: 5, y: 115, w: 90, h: 8)
            ..value = 'صفحه دو — ادامه محتوا بدون حذف',
        ],
      );
      final path = await PrintFormService.build(t: t, data: const {});
      final bytes = await File(path).readAsBytes();
      expect(pdfPageCount(bytes), 2,
          reason: 'بلوک y=115 باید در صفحه دوم رندر شود نه حذف');
    });

    test('سه نوار صفحه — بلوک‌های y=10 و y=110 و y=230 → سه صفحه', () async {
      final t = PrintFormTemplate(
        formKey: 'phase5_multi3',
        page: 'a4',
        blocks: [
          PrintBlock(id: 'p1', type: 'text', x: 5, y: 10, w: 90, h: 6)
            ..value = 'نوار ۱',
          PrintBlock(id: 'p2', type: 'text', x: 5, y: 110, w: 90, h: 6)
            ..value = 'نوار ۲',
          PrintBlock(id: 'p3', type: 'text', x: 5, y: 230, w: 90, h: 6)
            ..value = 'نوار ۳',
        ],
      );
      final path = await PrintFormService.build(t: t, data: const {});
      final bytes = await File(path).readAsBytes();
      expect(pdfPageCount(bytes), 3, reason: 'سه نوار y → سه صفحه');
    });
  });

  group('UX-103 — یک‌دست‌سازی ارقام در چاپ', () {
    test('شماره فاکتور عددی با رقم فارسی چاپ می‌شود', () {
      final out = PrintFormService.interpolate(
          'شماره: {invoice_number}', const {'{invoice_number}': '1405-1001'});
      expect(out, contains('۱۴۰۵-۱۰۰۱'));
      expect(out, isNot(contains('1405')));
    });

    test('کد حرف‌دار (کد سفارش/سریال) به‌شکل فنی لاتین می‌ماند', () {
      final out = PrintFormService.interpolate(
          'کد {code} سریال {serial}',
          const {'{code}': 'RCP-14050904-001', '{serial}': 'SN-1A2B'});
      expect(out, contains('RCP-14050904-001'));
      expect(out, contains('SN-1A2B'));
      expect(out, isNot(contains('۰۰۱')));
    });

    test('مبلغ‌های فارسی‌شده قبلی دست‌نخورده (idempotent)', () {
      final out = PrintFormService.interpolate(
          'جمع: {total}', const {'{total}': '۱٬۲۳۴٬۵۶۷ تومان'});
      expect(out, contains('۱٬۲۳۴٬۵۶۷ تومان'));
    });


    test('متن بدون توکن بدون تغییر است', () {
      expect(PrintFormService.interpolate('متن ساده اقرارنامه', const {}),
          'متن ساده اقرارنامه');
    });
  });

  group('UX-104 — ممنوعیت متن راهنما در خروجی حرارتی', () {
    test('گارد ایستا: رندر حرارتی دیگر «چاپ حرارتی از سربرگ …» ندارد', () async {
      final src = await File('lib/core/services/thermal_template_render.dart')
          .readAsString();
      expect(src.contains('چاپ حرارتی از سربرگ'), isFalse,
          reason: 'متن راهنمای محل لوگو/مهر هرگز در فیش چاپ نمی‌شود');
      // بلوک‌های لوگو/مهر/امضای فروشنده بدون خروجی رد می‌شوند
      expect(src.contains('case \'logo\':'), isTrue);
      final logoIdx = src.indexOf('case \'logo\':');
      final sizedBoxIdx =
          src.indexOf('return pw.SizedBox();', logoIdx);
      expect(sizedBoxIdx, greaterThan(logoIdx),
          reason: 'بلوک لوگو در موتور حرارتی باید خروجی خالی بدهد');
    });
  });

  group('UX-106 — کنتراست تقویم در تم تاریک', () {
    test('رنگ سلول در تم تاریک تاریک است (هرگز سفید ثابت)', () {
      final dark = ThemeData.dark().colorScheme;
      final normal = CalendarPage.dayCellColor(dark,
          holiday: false, thursday: false);
      final holiday =
          CalendarPage.dayCellColor(dark, holiday: true, thursday: false);
      final thursday =
          CalendarPage.dayCellColor(dark, holiday: false, thursday: true);
      for (final c in [normal, holiday, thursday]) {
        expect(c.computeLuminance(), lessThan(0.35),
            reason: 'سلول در تم تاریک باید تاریک باشد — $c');
      }
      // سلسله‌مراتب: تعطیلات متمایز از روز عادی
      expect(holiday, isNot(equals(normal)));
    });

    test('رنگ سلول در تم روشن روشن است (رفتار قبلی حفظ)', () {
      final light = ThemeData.light().colorScheme;
      final normal = CalendarPage.dayCellColor(light,
          holiday: false, thursday: false);
      expect(normal.computeLuminance(), greaterThan(0.6));
    });

    test('گارد ایستا: صفحه تقویم دیگر رنگ سفید ثابت در سلول ندارد', () async {
      final src =
          await File('lib/features/calendar/calendar_page.dart').readAsString();
      expect(src.contains('Colors.white'), isFalse,
          reason: 'سلول تقویم باید از ColorScheme رنگ بگیرد نه سفید ثابت');
      expect(src.contains('Colors.black87'), isFalse,
          reason: 'عدد روز باید onSurface تم باشد');
    });
  });

  group('UX-107 — ارقام عربی-هندی پذیرفته می‌شوند', () {
    test('٠-٩ → 0-9', () {
      expect(toEnglishDigits('٠١٢٣٤٥٦٧٨٩'), '0123456789');
    });
    test('ارقام فارسی ۰-۹ همچنان پذیرفته می‌شوند', () {
      expect(toEnglishDigits('۵۶'), '56');
    });
    test('ترکیب عربی و فارسی در یک رشته', () {
      expect(toEnglishDigits('٣۴'), '34');
    });
    test('پارس عدد ورودی با رقم عربی موفق است (سناریوی واقعی فیلد مبلغ)', () {
      final v = int.tryParse(toEnglishDigits('١٥٠٠٠٠')) ?? 0;
      expect(v, 150000);
    });
  });

  group('UX-109 — وضعیت خالی عمومی جدول‌ها', () {
    Widget host(Widget child, {Brightness brightness = Brightness.light}) =>
        Directionality(
          textDirection: TextDirection.rtl,
          child: MaterialApp(
            theme: brightness == Brightness.dark
                ? ThemeData.dark()
                : ThemeData.light(),
            home: Scaffold(
              body: SizedBox(
                width: 600,
                height: 300,
                child: child,
              ),
            ),
          ),
        );

    testWidgets('جدول خالی — پیام «موردی برای نمایش نیست» نمایش داده می‌شود',
        (tester) async {
      await tester.pumpWidget(host(DataTablePro<Map<String, String>>(
        rows: const [],
        tableId: 'phase5-empty',
        columns: const [
          ProColumn(label: 'نام', display: _nameOf),
        ],
      )));
      await tester.pumpAndSettle();
      expect(find.byType(EmptyState), findsOneWidget);
      expect(find.text('موردی برای نمایش نیست'), findsOneWidget);
    });

    testWidgets('جدول خالی با جستجوی فعال — راهنمای تغییر فیلتر می‌دهد',
        (tester) async {
      await tester.pumpWidget(host(DataTablePro<Map<String, String>>(
        rows: const [],
        tableId: 'phase5-empty2',
        columns: const [
          ProColumn(label: 'نام', display: _nameOf),
        ],
      )));
      await tester.pumpAndSettle();
      // جستجو تایپ می‌شود → hint تغییر می‌کند
      await tester.enterText(find.byType(TextField), 'xyz');
      await tester.pumpAndSettle();
      expect(find.text('عبارت جستجو یا فیلترها را تغییر دهید'), findsOneWidget);
    });

    testWidgets('جدول پر — وضعیت خالی نمایش داده نمی‌شود', (tester) async {
      await tester.pumpWidget(host(DataTablePro<Map<String, String>>(
        rows: const [
          {'name': 'قطعه الف', 'qty': '۲'},
          {'name': 'قطعه ب', 'qty': '۱'},
        ],
        tableId: 'phase5-full',
        columns: const [
          ProColumn(label: 'نام', display: _nameOf),
          ProColumn(label: 'تعداد', display: _qtyOf, width: 90),
        ],
      )));
      await tester.pumpAndSettle();
      expect(find.byType(EmptyState), findsNothing);
      expect(find.text('قطعه الف'), findsOneWidget);
    });
  });
}
