/// نسخه ۴ — فاز ۱: تست زیرساخت چاپ چندفرمتی
///   ۱) فرمت‌های صفحه: A4/A5/فیش ۵۸ (رول ۵۷mm)/فیش ۸۰ — قانون ۲ و RTL
///   ۲) به‌خاطرسپاری آخرین انتخاب هر سند (print_last.<doc>)
///   ۳) ساخت PDF واقعی رسید پذیرش در هر ۴ فرمت (بایت غیرخالی + امضای %PDF)
///   ۴) دیالوگ «قالب و مقصد چاپ»: انتخاب فرمت + مقصد + تایید بدون کرش
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/services/print_targets.dart';
import 'package:jsh_service_dashboard/core/services/receipt_print_service.dart';
import 'package:jsh_service_dashboard/shared/widgets/print_target_dialog.dart';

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
    tempDir = await Directory.systemTemp.createTemp('jsh_v4_phase1');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
  });

  Ticket ticket() => Ticket(
        code: 'RCP-14051001-001',
        customerId: 1,
        deviceId: 1,
        intakeDate: DateTime(2026, 11, 1, 10, 30),
        dueDate: DateTime(2026, 11, 5),
        dueTime: '18:00',
        defect: 'صفحه لمس کار نمی‌کند',
        estimateAmount: 2500000,
        depositAmount: 500000,
      );

  Customer customer() => Customer(
        name: 'محمد قویدل',
        fatherName: 'علی',
        phone: '09351234568',
        nationalId: '1234567890',
      );

  Device device() => Device(
        customerId: 1,
        model: 'POCO X7 Pro',
        category: 'موبایل',
        serial: 'SN123456789',
      );

  final items = <TicketItem>[
    TicketItem(ticketId: 1, kind: 'part', description: 'دیسپلی اورجینال', qty: 1, price: 1800000),
    TicketItem(ticketId: 1, kind: 'service', description: 'دستمزد تعمیر', qty: 1, price: 200000),
  ];

  final shop = <String, String>{
    'name': 'مرکز تعمیرات نمونه',
    'address': 'تهران — خیابان نمونه، پلاک ۱۲',
    'phone': '02112345678',
    'mobile': '09121112233',
  };

  group('فرمت‌های صفحه چاپ', () {
    test('فیش ۵۸ = رول ۵۷mm و فیش ۸۰ = رول ۸۰mm — عرض درست، ارتفاع بی‌نهایت', () {
      expect(PrintFormat.t58.pageFormat.width, closeTo(57 * PdfPageFormat.mm, 0.01));
      expect(PrintFormat.t80.pageFormat.width, closeTo(80 * PdfPageFormat.mm, 0.01));
      expect(PrintFormat.t58.pageFormat.height, PdfPageFormat.roll57.height);
      expect(PrintFormat.t80.pageFormat.height, PdfPageFormat.roll80.height);
      expect(PrintFormat.a4.pageFormat.width, PdfPageFormat.a4.width);
      expect(PrintFormat.a5.pageFormat.width, PdfPageFormat.a5.width);
    });

    test('بازخوانی از کلید — fromKey هر چهار فرمت را می‌شناسد', () {
      expect(PrintFormat.fromKey('A4'), PrintFormat.a4);
      expect(PrintFormat.fromKey('A5'), PrintFormat.a5);
      expect(PrintFormat.fromKey('58'), PrintFormat.t58);
      expect(PrintFormat.fromKey('80'), PrintFormat.t80);
      expect(PrintFormat.fromKey(''), null);
      expect(PrintFormat.fromKey(null), null);
    });

    test('به‌خاطرسپاری آخرین انتخاب سند — ذخیره و بازخوانی', () async {
      expect(await PrintTargets.last('intake_receipt'), null);
      await PrintTargets.remember('intake_receipt', PrintFormat.t80);
      expect(await PrintTargets.last('intake_receipt'), PrintFormat.t80);
      await PrintTargets.remember('intake_receipt', PrintFormat.a4);
      expect(await PrintTargets.last('intake_receipt'), PrintFormat.a4);
    });
  });

  group('ساخت PDF رسید در چهار فرمت', () {
    Future<void> expectValidPdf(PrintFormat f) async {
      final bytes = await ReceiptPrintService.buildBytes(
        shop: shop,
        ticket: ticket(),
        customer: customer(),
        device: device(),
        items: items,
        format: f,
        selectedAccessories: ['قاب', 'شارژر'],
      );
      expect(bytes, isNotEmpty, reason: '${f.key} خروجی خالی');
      final s = String.fromCharCodes(bytes.take(5));
      expect(s.startsWith('%PDF-'), true, reason: 'خروجی ${f.key} فایل PDF نیست');
    }

    test('A4 — رسید یک‌صفحه‌ای با جدول اقلام و اقرارنامه', () async {
      await expectValidPdf(PrintFormat.a4);
    });

    test('A5 — همان موتور سه‌برگی قبلی (رفتار دست‌نخورده)', () async {
      await expectValidPdf(PrintFormat.a5);
    });

    test('فیش حرارتی ۵۸mm — چیدمان رول تک‌ستونی RTL', () async {
      await expectValidPdf(PrintFormat.t58);
    });

    test('فیش حرارتی ۸۰mm — چیدمان رول تک‌ستونی RTL', () async {
      await expectValidPdf(PrintFormat.t80);
    });

    test('فیش بدون اقلام و بدون متعلقات هم بدون خطا ساخته می‌شود', () async {
      final bytes = await ReceiptPrintService.buildBytes(
        shop: shop,
        ticket: ticket(),
        customer: customer(),
        device: device(),
        items: const [],
        format: PrintFormat.t58,
        withLogo: false,
        withStamp: false,
        withSignature: false,
        selectedAccessories: const [],
      );
      expect(bytes, isNotEmpty);
    });
  });

  testWidgets('دیالوگ قالب و مقصد چاپ — انتخاب فیش ۸۰ + ذخیره PDF + تایید فوری', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    PrintTargetDecision? decision;
    // initialFormat داده می‌شود تا خواندن تنظیمات (sqflite) در fake async
    // اجرا نشود — رفتار خواندن/نوشتن تنظیمات در تست‌های ساده بالا پوشش داده شده.
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () async {
                decision = await showDialog<PrintTargetDecision>(
                  context: ctx,
                  builder: (_) => PrintTargetDialog(
                    docKey: 'intake_receipt',
                    docLabel: 'رسید پذیرش',
                    initialFormat: PrintFormat.a5,
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // هر چهار فرمت پیشنهاد شده است
    expect(find.text('A4 — کاغذ معمولی'), findsOneWidget);
    expect(find.text('A5 — نصف A4'), findsOneWidget);
    expect(find.text('فیش حرارتی ۵۸mm'), findsOneWidget);
    expect(find.text('فیش حرارتی ۸۰mm'), findsOneWidget);

    // انتخاب فیش ۸۰ و مقصد ذخیره PDF — تایید فوری (خروجی قبل از هر I/O)
    await tester.tap(find.text('فیش حرارتی ۸۰mm'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ذخیره PDF در مسیر دلخواه'));
    await tester.pumpAndSettle();
    // «به‌خاطرسپاری» خاموش — تا تست به I/O واقعی وابسته نباشد (پوشش آن در تست ساده بالا)
    final rememberTile = tester.widget<CheckboxListTile>(
        find.widgetWithText(CheckboxListTile, 'به‌خاطرسپاری برای دفعه بعد'));
    rememberTile.onChanged!(false);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ادامه'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    expect(decision, isNotNull);
    expect(decision!.format, PrintFormat.t80);
    expect(decision!.directPrint, false);
  });

  testWidgets('دیالوگ — فرمت داده‌شده به‌عنوان پیش‌فرض انتخاب شده است', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Builder(builder: (ctx) => Center(
          child: FilledButton(
            onPressed: () async {
              await showDialog<PrintTargetDecision>(
                context: ctx,
                builder: (_) => PrintTargetDialog(
                  docKey: 'intake_receipt',
                  docLabel: 'رسید پذیرش',
                  initialFormat: PrintFormat.t58,
                ),
              );
            },
            child: const Text('open'),
          ),
        )),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    final chip = tester.widget<ChoiceChip>(
        find.ancestor(of: find.text('فیش حرارتی ۵۸mm'), matching: find.byType(ChoiceChip)));
    expect(chip.selected, true, reason: 'فیش ۵۸ به‌عنوان انتخاب قبلی باید پیش‌فرض باشد');
  });
}
