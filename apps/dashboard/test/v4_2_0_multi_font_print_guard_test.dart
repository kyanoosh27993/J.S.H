/// R10/PRN-006 (4.2.0) — گارد فونت چندگانه چاپ PDF
///
/// قاعدهٔ محصول: موتور چاپ pdf برای شکل‌دهی فارسی از «اشکال نمایشی»
/// (Presentation Forms-B) استفاده می‌کند؛ فونت چاپی کاربر باید هم حروف
/// پایه و هم گلیف اشکال نمایشی را داشته باشد وگرنه خروجی چاپی خراب
/// می‌شود. این گارد ثابت می‌کند:
///   ۱) پوشش‌سنجی: فونت پوشش‌دار قبول / لاتین‌تنها رد / فارسیِ بدون
///      اشکال نمایشی رد (مخطرترین حالت) / بایت خراب رد بدون کرش
///   ۲) تفکیک: فونت متن کاربر، فونت اعداد جدا، بولد هم‌خانواده،
///      fallback وزیرمتن با دلیل، کلید پیکربندی، خاموشی toggle
///   ۳) سند واقعی: رسید پذیرش A4 با فونت‌های کاربر ساخته می‌شود؛
///      فونت بی‌پوشش هرگز به چاپ نمی‌رسد
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/services/pdf_service.dart';
import 'package:jsh_service_dashboard/core/services/print_font_service.dart';
import 'package:jsh_service_dashboard/core/services/print_targets.dart';
import 'package:jsh_service_dashboard/core/services/receipt_print_service.dart';
import 'package:jsh_service_dashboard/core/theme/theme_config.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late String coveredFont; // DejaVu — پوشش کامل چاپ (فونت «کاربر» در تست)
  late String coveredFont2; // نسخهٔ دوم با نام خانوادهٔ متفاوت
  late String latinOnlyFont; // فقط لاتین — باید رد شود
  late String faNoFormsFont; // حروف فارسی بدون اشکال نمایشی — باید رد شود
  late String corruptFont; // بایت خراب
  late String boldSiblingDir; // Foo-Regular.ttf + Foo-Bold.ttf

  Future<String> _copyAssetTo(String asset, String fileName) async {
    final data = await rootBundle.load(asset);
    final f = File('${tempDir.path}/$fileName');
    await f.writeAsBytes(data.buffer.asUint8List(), flush: true);
    return f.path;
  }

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_r10_fonts');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    coveredFont = await _copyAssetTo(
        'assets/fonts/DejaVuSans.ttf', 'user_covered.ttf');
    coveredFont2 = await _copyAssetTo(
        'assets/fonts/DejaVuSans.ttf', 'user_covered2.ttf');
    for (final f in [
      'latin_only.ttf',
      'fa_base_no_forms.ttf',
    ]) {
      await File('test/fixtures/fonts/$f')
          .copy('${tempDir.path}/$f');
    }
    latinOnlyFont = '${tempDir.path}/latin_only.ttf';
    faNoFormsFont = '${tempDir.path}/fa_base_no_forms.ttf';
    final corrupt = File('${tempDir.path}/corrupt.ttf');
    await corrupt.writeAsBytes(
        Uint8List.fromList(List.generate(256, (i) => i)), flush: true);
    corruptFont = corrupt.path;
    // بولد هم‌خانواده — Foo-Regular.ttf + Foo-Bold.ttf (هر دو DejaVu)
    boldSiblingDir = '${tempDir.path}/boldfamily';
    await Directory(boldSiblingDir).create(recursive: true);
    final dv = await File(coveredFont).readAsBytes();
    await File('$boldSiblingDir/Foo-Regular.ttf').writeAsBytes(dv, flush: true);
    await File('$boldSiblingDir/Foo-Bold.ttf').writeAsBytes(dv, flush: true);
  });

  tearDownAll(() async {
    ThemeConfig.notifier.value = ThemeConfig();
    PdfService.invalidatePrintFonts();
    await tempDir.delete(recursive: true);
  });

  void setCfg({String? text, String? number, bool? printUses}) {
    ThemeConfig.notifier.value = ThemeConfig(
      textFontPath: text ?? '',
      numberFontPath: number ?? '',
      printUsesThemeFonts: printUses ?? true,
    );
  }

  Future<Uint8List> simplePdf() async {
    await PdfService.ensureFonts();
    final doc = pw.Document();
    doc.addPage(pw.Page(
        build: (c) => pw.Column(children: [
              pw.Text('سلام رسید تستی ۱٬۲۰۰٬۰۰۰ تومان',
                  style: pw.TextStyle(font: PdfService.regularFont)),
              pw.Text('مبلغ: ۵۰۰٬۰۰۰ تومان',
                  style: pw.TextStyle(font: PdfService.numberFont)),
            ])));
    return doc.save();
  }

  group('۱) پوشش‌سنجی گلیف چاپ', () {
    test('فونت‌های داخل برنامه (وزیرمتن/دوجاوو) — پوشش کامل', () async {
      final vazir =
          (await rootBundle.load('assets/fonts/Vazirmatn-Regular.ttf'))
              .buffer
              .asUint8List();
      final dv = await File(coveredFont).readAsBytes();
      expect(PrintFontService.hasPrintCoverage(vazir), isTrue);
      expect(PrintFontService.hasPrintCoverage(dv), isTrue);
    });

    test('فونت لاتین‌تنها — رد (حروف فارسی ندارد)', () async {
      final b = await File(latinOnlyFont).readAsBytes();
      expect(PrintFontService.hasPrintCoverage(b), isFalse);
    });

    test('فارسیِ بدون اشکال نمایشی — رد (موتور pdf با Presentation Forms شکل‌دهی می‌کند)',
        () async {
      final b = await File(faNoFormsFont).readAsBytes();
      // حروف پایه هست — ولی اشکال نمایشی نیست
      expect(PrintFontService.hasPrintCoverage(b), isFalse);
    });

    test('بایت خراب — بدون کرش، بدون پوشش', () async {
      final b = await File(corruptFont).readAsBytes();
      expect(PrintFontService.hasPrintCoverage(b), isFalse);
    });
  });

  group('۲) تفکیک فونت چاپ', () {
    test('فونت متن پوشش‌دار — استفاده از فایل کاربر + PDF معتبر', () async {
      setCfg(text: coveredFont);
      PdfService.invalidatePrintFonts();
      final bytes = await simplePdf();
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      // همان نمونهٔ تفکیک‌شده روی PdfService اعمال شده است
      final res = await PrintFontService.resolve(
        textFontPath: coveredFont,
        numberFontPath: '',
        bundledRegular: PdfService.regularFont,
        bundledBold: PdfService.boldFont,
      );
      expect(res.textSource, coveredFont);
      expect(identical(res.regular, PdfService.regularFont), isTrue);
    });

    test('فونت بدون پوشش — fallback وزیرمتن با دلیل روشن', () async {
      setCfg(text: latinOnlyFont);
      PdfService.invalidatePrintFonts();
      final bytes = await simplePdf();
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      final res = await PrintFontService.resolve(
        textFontPath: latinOnlyFont,
        numberFontPath: '',
        bundledRegular: PdfService.regularFont,
        bundledBold: PdfService.boldFont,
      );
      expect(res.textSource, isEmpty, reason: 'فونت لاتین نباید اعمال شود');
      expect(res.fallbackReasons, isNotEmpty);
    });

    test('فارسی بدون اشکال نمایشی — fallback (خطرناک‌ترین حالت)', () async {
      setCfg(text: faNoFormsFont);
      PdfService.invalidatePrintFonts();
      await simplePdf();
      final res = await PrintFontService.resolve(
        textFontPath: faNoFormsFont,
        numberFontPath: '',
        bundledRegular: PdfService.regularFont,
        bundledBold: PdfService.boldFont,
      );
      expect(res.textSource, isEmpty);
      expect(res.fallbackReasons, isNotEmpty);
    });

    test('فونت اعداد جدا از فونت متن', () async {
      setCfg(text: coveredFont, number: coveredFont2);
      PdfService.invalidatePrintFonts();
      await PdfService.ensureFonts();
      expect(identical(PdfService.numberFont, PdfService.regularFont), isFalse,
          reason: 'فونت اعداد باید فایل جدا باشد');
      expect(identical(PdfService.numberBoldFont, PdfService.boldFont), isFalse);
    });

    test('بدون فونت اعداد — همان فونت متن', () async {
      setCfg(text: coveredFont);
      PdfService.invalidatePrintFonts();
      await PdfService.ensureFonts();
      expect(identical(PdfService.numberFont, PdfService.regularFont), isTrue);
    });

    test('بولد هم‌خانواده — Foo-Regular.ttf → Foo-Bold.ttf', () async {
      expect(PrintFontService.findBoldSibling('$boldSiblingDir/Foo-Regular.ttf'),
          '$boldSiblingDir/Foo-Bold.ttf');
      setCfg(text: '$boldSiblingDir/Foo-Regular.ttf');
      PdfService.invalidatePrintFonts();
      await PdfService.ensureFonts();
      final res = await PrintFontService.resolve(
        textFontPath: '$boldSiblingDir/Foo-Regular.ttf',
        numberFontPath: '',
        bundledRegular: PdfService.regularFont,
        bundledBold: PdfService.boldFont,
      );
      expect(res.boldSource, '$boldSiblingDir/Foo-Bold.ttf');
    });

    test('فایل غایب — fallback بدون کرش', () async {
      setCfg(text: '${tempDir.path}/not_there.ttf');
      PdfService.invalidatePrintFonts();
      final bytes = await simplePdf();
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });

    test('خاموشی «اعمال فونت در چاپ» — وزیرمتن حتی با مسیر تنظیم‌شده',
        () async {
      setCfg(text: coveredFont, printUses: false);
      PdfService.invalidatePrintFonts();
      await PdfService.ensureFonts();
      expect(identical(PdfService.numberFont, PdfService.regularFont), isTrue);
      // فونت متن هم نباید فایل کاربر باشد — تفکیک باید غیرفعال مانده باشد
      final a = await simplePdf();
      setCfg(text: '');
      PdfService.invalidatePrintFonts();
      final b = await simplePdf();
      expect(a.length, b.length, reason: 'پیکربندی خاموش = همان وزیرمتن');
    });

    test('تغییر پیکربندی بدون invalidate دستی — تفکیک دوباره با کلید تازه',
        () async {
      setCfg(text: coveredFont);
      PdfService.invalidatePrintFonts();
      await PdfService.ensureFonts();
      final fontA = PdfService.regularFont;
      setCfg(text: '');
      // بدون invalidatePrintFonts — کلید تغییر کرده است
      await PdfService.ensureFonts();
      expect(identical(PdfService.regularFont, fontA), isFalse,
          reason: 'فونت باید دوباره تفکیک شود');
    });
  });

  group('۳) سند واقعی با فونت کاربر', () {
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

    test('رسید پذیرش A4 با فونت متن و اعداد کاربر — PDF معتبر و متفاوت از وزیرمتن',
        () async {
      setCfg(text: coveredFont, number: coveredFont2);
      PdfService.invalidatePrintFonts();
      final withUser = await ReceiptPrintService.buildBytes(
        shop: const {
          'name': 'تعمیرگاه تست',
          'phone': '09130000000',
          'mobile': '09130000000',
          'address': 'کرمان',
        },
        ticket: ticket(),
        customer: Customer(
            name: 'محمد قویدل',
            fatherName: 'علی',
            phone: '09351234568',
            nationalId: '1234567890'),
        device: Device(
            customerId: 1, model: 'POCO X7 Pro', category: 'موبایل',
            serial: 'SN123456789'),
        items: [
          TicketItem(
              ticketId: 1,
              kind: 'service',
              description: 'تعویض تاچ',
              price: 1500000,
              qty: 1),
        ],
        format: PrintFormat.a4,
        selectedAccessories: const ['شارژر'],
      );
      expect(String.fromCharCodes(withUser.take(5)), '%PDF-');

      setCfg(text: '');
      PdfService.invalidatePrintFonts();
      final withVazir = await ReceiptPrintService.buildBytes(
        shop: const {
          'name': 'تعمیرگاه تست',
          'phone': '09130000000',
          'mobile': '09130000000',
          'address': 'کرمان',
        },
        ticket: ticket(),
        customer: Customer(
            name: 'محمد قویدل',
            fatherName: 'علی',
            phone: '09351234568',
            nationalId: '1234567890'),
        device: Device(
            customerId: 1, model: 'POCO X7 Pro', category: 'موبایل',
            serial: 'SN123456789'),
        items: [
          TicketItem(
              ticketId: 1,
              kind: 'service',
              description: 'تعویض تاچ',
              price: 1500000,
              qty: 1),
        ],
        format: PrintFormat.a4,
        selectedAccessories: const ['شارژر'],
      );
      expect(withUser.length != withVazir.length, isTrue,
          reason: 'فونت متفاوت باید خروجی متفاوت بسازد');
    });

    test('رسید با فونت بی‌پوشش — fallback وزیرمتن بدون کرش', () async {
      setCfg(text: latinOnlyFont, number: faNoFormsFont);
      PdfService.invalidatePrintFonts();
      final bytes = await ReceiptPrintService.buildBytes(
        shop: const {
          'name': 'تعمیرگاه تست',
          'phone': '09130000000',
          'mobile': '09130000000',
          'address': 'کرمان',
        },
        ticket: ticket(),
        customer: Customer(
            name: 'محمد قویدل',
            fatherName: 'علی',
            phone: '09351234568',
            nationalId: '1234567890'),
        device: Device(
            customerId: 1, model: 'POCO X7 Pro', category: 'موبایل',
            serial: 'SN123456789'),
        items: const [],
        format: PrintFormat.t58,
      );
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
  });
}
