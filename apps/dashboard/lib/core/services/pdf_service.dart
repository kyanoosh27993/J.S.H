/// سرویس PDF — رسید پذیرش با سربرگ فروشگاه، فرم دیجیتال F-12-1
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../constants.dart';
import '../models.dart';
import '../theme/theme_config.dart';
import '../utils.dart';
import 'print_font_service.dart';
import 'shop_settings_service.dart';

class PdfService {
  static pw.Font? _regular;
  static pw.Font? _bold;
  static pw.Font? _symbol;

  /// R10/PRN-006 — فونت‌های اعداد چاپ (فونت اعداد منتخب کاربر یا همان متن)
  static pw.Font? _numberRegular;
  static pw.Font? _numberBold;
  static String _fontsKey = '';

  /// فونت‌های عمومی برای سرویس‌های PDF دیگر (فرم A5)
  /// R10/PRN-006 — این فونت‌ها دیگر ثابت نیستند: اگر کاربر در تنظیمات تم
  /// فونت متن انتخاب کرده باشد و پوشش گلیف چاپ را داشته باشد، همان اعمال
  /// می‌شود (fallback امن همیشه وزیرمتن برنامه است).
  static pw.Font get regularFont => _regular!;
  static pw.Font get boldFont => _bold!;

  /// فونت اعداد/مبالغ چاپ — پیش‌فرض همان فونت متن
  static pw.Font get numberFont => _numberRegular ?? _regular!;
  static pw.Font get numberBoldFont => _numberBold ?? _bold!;

  /// استایل آماده مبالغ چاپ با فونت اعداد
  static pw.TextStyle moneyStyle(
      {double fontSize = 10, bool bold = false, PdfColor? color}) {
    return pw.TextStyle(
        font: bold ? numberBoldFont : numberFont,
        fontSize: fontSize,
        color: color);
  }

  /// v0.14.3 — فونت نشانه‌ها (تیک ✓ و مربع‌ها) — وزیرمتن این نویسه‌ها را ندارد
  static pw.Font get symbolFont => _symbol ?? _regular!;
  static bool get fontsReady => _regular != null;
  static Future<void> ensureFonts() => _ensureFonts();

  /// باطل‌سازی کش فونت چاپ — پس از تغییر فونت در تنظیمات تم
  static void invalidatePrintFonts() {
    PrintFontService.invalidate();
    _fontsKey = '';
    _regular = null;
    _numberRegular = null;
    _numberBold = null;
  }

  static Future<void> _ensureFonts() async {
    // R10/PRN-006 — کلید فونت‌ها: اگر تنظیمات تغییر نکرده و بارگذاری شده،
    // همان نتیجه قبلی معتبر است (بدون I/O مجدد دارایی‌ها)
    final cfg = ThemeConfig.notifier.value;
    final key =
        '${cfg.printUsesThemeFonts ? 1 : 0}|${cfg.textFontPath}|${cfg.numberFontPath}';
    if (_regular != null && _fontsKey == key) return;

    // وزیرمتن داخلی همیشه پایه fallback است
    final regData =
        await rootBundle.load('assets/fonts/Vazirmatn-Regular.ttf');
    final boldData = await rootBundle.load('assets/fonts/Vazirmatn-Bold.ttf');
    final vazirRegular = pw.Font.ttf(regData);
    final vazirBold = pw.Font.ttf(boldData);

    // فونت‌های منتخب کاربر (بدون I/O دیتابیس؛ فقط حافظه تم)
    pw.Font regular = vazirRegular;
    pw.Font bold = vazirBold;
    if (cfg.printUsesThemeFonts &&
        (cfg.textFontPath.trim().isNotEmpty ||
            cfg.numberFontPath.trim().isNotEmpty)) {
      final res = await PrintFontService.resolve(
        textFontPath: cfg.textFontPath,
        numberFontPath: cfg.numberFontPath,
        bundledRegular: vazirRegular,
        bundledBold: vazirBold,
      );
      regular = res.regular;
      bold = res.bold;
      _numberRegular = res.numberRegular;
      _numberBold = res.numberBold;
    } else {
      _numberRegular = null;
      _numberBold = null;
    }
    _regular = regular;
    _bold = bold;
    _fontsKey = key;

    // فونت نشانه اختیاری است — اگر نبود، بدون کرش با فونت فارسی ادامه می‌دهیم
    try {
      final symData = await rootBundle.load('assets/fonts/DejaVuSans.ttf');
      _symbol = pw.Font.ttf(symData);
    } catch (_) {
      _symbol = null;
    }
  }

  static Future<pw.MemoryImage?> _logo() async {
    try {
      final data = await rootBundle.load(AppInfo.logoAsset);
      return pw.MemoryImage(data.buffer.asUint8List());
    } catch (_) {
      return null;
    }
  }

  /// حسابرسی (قاعده ۱۰): بایت‌های امضای خراب هرگز نباید PDF را کرش کنند —
  /// فقط PNG یا JPEG معتبر پذیرفته می‌شود.
  static pw.MemoryImage? _safeImage(Uint8List bytes) {
    if (bytes.length < 8) return null;
    final isPng = bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47;
    final isJpeg = bytes[0] == 0xFF && bytes[1] == 0xD8;
    if (!isPng && !isJpeg) return null;
    try {
      return pw.MemoryImage(bytes);
    } catch (_) {
      return null;
    }
  }

  /// مسیر پوشه رسیدها
  static Future<String> receiptsDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = p.join(docs.path, 'receipts');
    await Directory(dir).create(recursive: true);
    return dir;
  }

  /// PDF رسید پذیرش (فرم سپردن دیجیتال — مطابق فرم کاغذی فروشگاه)
  static Future<String> buildIntakeReceipt({
    required Map<String, String> shop,
    required Ticket ticket,
    required Customer customer,
    required Device device,
    required Uint8List signatureBytes,
  }) async {
    await _ensureFonts();
    // فاز ۱۱ — کلید سربرگ: خاموش → سربرگ فروشگاه در رسید هم حذف می‌شود
    final lhOn = await ShopSettingsService.letterheadEnabled();
    final shop2 = lhOn ? shop : await ShopSettingsService.applyLetterhead(shop);
    final logo = lhOn ? await _logo() : null;
    final doc = pw.Document();

    final accessories = ticket.accessories.isEmpty
        ? 'ثبت نشده'
        : ticket.accessories.join('، ');

    pw.Widget row(String label, String value) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 3),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(
                width: 130,
                child: pw.Text(label,
                    style: pw.TextStyle(font: _bold, fontSize: 10)),
              ),
              pw.Expanded(
                child: pw.Container(
                  padding:
                      const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey400, width: 0.5),
                  ),
                  child: pw.Text(value,
                      style: pw.TextStyle(font: _regular, fontSize: 10)),
                ),
              ),
            ],
          ),
        );

    // کد QR رسید — فقط کد تیکت (هماهنگ با فرم A5)
    pw.Widget? qr;
    if (ticket.code.isNotEmpty) {
      qr = pw.Container(
        width: 40,
        height: 40,
        padding: const pw.EdgeInsets.all(2),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.grey400, width: 0.6),
        ),
        child: pw.BarcodeWidget(
          barcode: pw.Barcode.qrCode(),
          data: ticket.code,
          color: PdfColors.black,
        ),
      );
    }
    final signatureImage = _safeImage(signatureBytes);
    doc.addPage(
      pw.MultiPage(
        textDirection: pw.TextDirection.rtl,
        pageFormat: PdfPageFormat.a5,
        margin: const pw.EdgeInsets.all(24),
        build: (ctx) => [
          // سربرگ فروشگاه
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              if (logo != null) pw.Image(logo, width: 46, height: 46),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(shop2['name'] ?? '',
                      style: pw.TextStyle(font: _bold, fontSize: 14)),
                  pw.Text(
                      'آدرس: ${shop2['address'] ?? ''} — تلفن: ${toPersianDigits(shop2['phone'] ?? '')}',
                      style: pw.TextStyle(font: _regular, fontSize: 8)),
                ],
              ),
              if (qr != null) qr!,
            ],
          ),
          pw.Divider(color: PdfColors.grey600),
          pw.Center(
            child: pw.Text('رسید پذیرش / سپردن دستگاه',
                style: pw.TextStyle(font: _bold, fontSize: 13)),
          ),
          pw.SizedBox(height: 6),
          row('شماره رسید', toPersianDigits(ticket.code)),
          row('تاریخ ورود', shamsiDate(ticket.intakeDate)),
          row('تاریخ و ساعت تحویل',
              '${shamsiDate(ticket.dueDate)} — ${toPersianDigits(ticket.dueTime)}'),
          row('نام مشتری', customer.name),
          row('نام پدر', customer.fatherName),
          row('شماره ملی', toPersianDigits(customer.nationalId)),
          row('تلفن', toPersianDigits(customer.phone)),
          row('مدل دستگاه', device.model),
          row('شماره سریال', toPersianDigits(device.serial)),
          row('عیب دستگاه اعلامی', ticket.defect),
          row('وضعیت تلفنی دستگاه', ticket.phoneState.isEmpty ? '-' : ticket.phoneState),
          row('قیمت احتمالی', moneyToman(ticket.estimateAmount)),
          row('بیعانه دریافتی', moneyToman(ticket.depositAmount)),
          row('لوازم همراه', accessories),
          pw.SizedBox(height: 8),
          // متن اقرارنامه فرم کاغذی
          pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey500, width: 0.7),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                    'توجه: آورنده قبض، صحت گوشی شناخته می‌شود و متعلقات تحویل داده شده به مشتری همان است که در بالا آمده است.',
                    style: pw.TextStyle(font: _bold, fontSize: 8.5)),
                pw.SizedBox(height: 4),
                pw.Text(
                    'اینجانب ${customer.name} فرزند ${customer.fatherName} به شماره ملی ${customer.nationalId} در صورت بروز هرگونه مشکل و خاموش شدن گوشی خود نسبت به این فروشگاه هیچ‌گونه ادعایی ندارم.',
                    style: pw.TextStyle(font: _regular, fontSize: 8.5)),
                pw.SizedBox(height: 4),
                pw.Text(
                    'دستگاه حداکثر تا ۳۰ روز بعد از تاریخ ورود نزد فروشگاه می‌ماند؛ در غیر این صورت فروشگاه مسئول نگهداری آن نخواهد بود.',
                    style: pw.TextStyle(font: _regular, fontSize: 8.5)),
              ],
            ),
          ),
          pw.SizedBox(height: 10),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(children: [
                if (signatureBytes.isNotEmpty)
                  if (signatureImage != null)
                    pw.Image(signatureImage, width: 90, height: 36),
                pw.Text('امضای مشتری',
                    style: pw.TextStyle(font: _regular, fontSize: 8)),
              ]),
              pw.Column(children: [
                pw.SizedBox(height: 30),
                pw.Text('امضای فروشنده',
                    style: pw.TextStyle(font: _regular, fontSize: 8)),
              ]),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Text(
              'پشتیبانی برنامه: ${VendorInfo.companyName} — ${toPersianDigits(VendorInfo.supportPhone)} — ${VendorInfo.email}',
              style: pw.TextStyle(font: _regular, fontSize: 7,
                  color: PdfColors.grey700)),
        ],
      ),
    );

    final path = p.join(await receiptsDir(), '${ticket.code}.pdf');
    await File(path).writeAsBytes(await doc.save());
    return path;
  }

  /// فاز ۷ (K-4) — چاپ PDF فاکتور خرید با سربرگ فروشگاه
  /// (سربرگ فقط از تنظیمات فروشگاه — لوگو/نام/آدرس/تلفن؛ قانون سراسری ۷)
  static Future<String> buildPurchaseInvoicePdf({
    required Map<String, String> shop,
    required Map<String, Object?> inv,
    required List<Map<String, Object?>> items,
    List<Map<String, Object?>> overheads = const [],
    Uint8List? logoBytes,
  }) async {
    await ensureFonts();
    // فاز ۱۱ — کلید سربرگ: خاموش → سربرگ و لوگو حذف می‌شود
    final lhOn = await ShopSettingsService.letterheadEnabled();
    final shop2 = lhOn ? shop : await ShopSettingsService.applyLetterhead(shop);
    if (!lhOn) logoBytes = null;
    final doc = pw.Document();
    pw.MemoryImage? logo;
    if (logoBytes != null && logoBytes.isNotEmpty) {
      try {
        logo = pw.MemoryImage(logoBytes);
      } catch (_) {}
    }
    final total = ((inv['total'] ?? 0) as num).toInt();
    final discount = ((inv['discount'] ?? 0) as num).toInt();
    final paid = ((inv['paid'] ?? 0) as num).toInt();
    final overhead = ((inv['overhead_total'] ?? 0) as num).toInt();
    final remaining = total - discount - paid;
    final settled = remaining <= 0;
    final date = DateTime.tryParse('${inv['date']}') ?? DateTime.now();

    doc.addPage(pw.MultiPage(
      textDirection: pw.TextDirection.rtl,
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(24),
      header: (ctx) => pw.Column(children: [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            if (logo != null) pw.Image(logo, width: 46, height: 46),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(shop2['name'] ?? '',
                    style: pw.TextStyle(
                        font: boldFont, fontSize: 14)),
                if ((shop2['address'] ?? '').toString().isNotEmpty)
                  pw.Text('آدرس: ${shop2['address']}',
                      style: pw.TextStyle(
                          font: regularFont, fontSize: 8.5)),
                if ((shop2['mobile'] ?? '').toString().isNotEmpty)
                  pw.Text('همراه: ${toPersianDigits('${shop2['mobile']}')}',
                      style: pw.TextStyle(
                          font: regularFont, fontSize: 8.5)),
                if ((shop2['phone'] ?? '').toString().isNotEmpty)
                  pw.Text('تلفن: ${toPersianDigits('${shop2['phone']}')}',
                      style: pw.TextStyle(
                          font: regularFont, fontSize: 8.5)),
              ],
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text('فاکتور خرید',
                    style: pw.TextStyle(
                        font: boldFont, fontSize: 16)),
                pw.Text(
                    'شماره: ${toPersianDigits('${inv['number']}')}',
                    style: pw.TextStyle(
                        font: regularFont, fontSize: 10)),
                pw.Text('تاریخ: ${shamsiDate(date)}',
                    style: pw.TextStyle(
                        font: regularFont, fontSize: 10)),
              ],
            ),
          ],
        ),
        pw.Divider(color: PdfColors.grey600, height: 8),
      ]),
      build: (ctx) => [
        pw.Text('فروشنده: ${inv['vendor_name']}',
            style: pw.TextStyle(font: boldFont, fontSize: 11)),
        pw.SizedBox(height: 6),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          columnWidths: const {
            0: pw.FixedColumnWidth(24),
            1: pw.FlexColumnWidth(4),
            2: pw.FlexColumnWidth(1.2),
            3: pw.FlexColumnWidth(1.4),
            4: pw.FlexColumnWidth(2),
            5: pw.FlexColumnWidth(2),
            6: pw.FlexColumnWidth(1.8),
            7: pw.FlexColumnWidth(1.6),
          },
          children: [
            pw.TableRow(
              decoration:
                  const pw.BoxDecoration(color: PdfColors.grey200),
              children: [
                for (final h in [
                  '#',
                  'کالا',
                  'تعداد',
                  'واحد',
                  'فی واحد (تومان)',
                  'فی کل (تومان)',
                  'انبار مقصد',
                  'گارانتی',
                ])
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: pw.Text(h,
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(
                            font: boldFont, fontSize: 9)),
                  ),
              ],
            ),
            for (final (i, it) in items.indexed)
              pw.TableRow(children: [
                for (final (j, cell) in [
                  toPersianDigits('${i + 1}'),
                  '${it['name']}',
                  toPersianDigits('${it['qty']}'),
                  '${it['unit_name']}',
                  moneyToman((it['unit_cost'] ?? 0) as num),
                  moneyToman(
                      ((it['unit_cost'] ?? 0) as num).toInt() *
                          ((it['qty'] ?? 1) as num).toInt()),
                  '${it['warehouse_name'] ?? 'انبار مرکزی'}',
                  ((it['has_warranty'] ?? 0) == 1 ||
                          (it['has_warranty'] ?? false) == true)
                      ? '${toPersianDigits('${it['warranty_months']}')} ماه'
                      : '—',
                ].indexed)
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: pw.Text(cell,
                        textAlign: j == 1
                            ? pw.TextAlign.right
                            : pw.TextAlign.center,
                        style: pw.TextStyle(
                            font: regularFont, fontSize: 8.5)),
                  ),
              ]),
          ],
        ),
        if (overheads.isNotEmpty) ...[
          pw.SizedBox(height: 8),
          pw.Text('هزینه‌های سربار:',
              style: pw.TextStyle(font: boldFont, fontSize: 10.5)),
          for (final h in overheads)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 2),
              child: pw.Text(
                  '${h['title']} — ${moneyToman((h['amount'] ?? 0) as num)} تومان (پرداخت به ${h['payee']} از ${h['source_name']})',
                  style: pw.TextStyle(
                      font: regularFont, fontSize: 9)),
            ),
        ],
        pw.SizedBox(height: 10),
        pw.Container(
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.grey400, width: 0.5),
            color: PdfColors.grey50,
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              _sumRow('جمع اقلام', total),
              _sumRow('تخفیف', discount),
              _sumRow('هزینه‌های سربار', overhead),
              _sumRow('پرداخت‌شده', paid),
              _sumRow(
                  settled ? 'وضعیت: تسویه‌شده' : 'مانده', remaining),
            ],
          ),
        ),
        if ('${inv['note'] ?? ''}'.trim().isNotEmpty) ...[
          pw.SizedBox(height: 8),
          pw.Text('یادداشت: ${inv['note']}',
              style: pw.TextStyle(font: regularFont, fontSize: 9.5)),
        ],
        pw.SizedBox(height: 18),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('امضای فروشنده: ............................',
                style: pw.TextStyle(font: regularFont, fontSize: 9)),
            pw.Text('امضای خریدار: ............................',
                style: pw.TextStyle(font: regularFont, fontSize: 9)),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Text(
            'پشتیبانی برنامه: ${VendorInfo.companyName} — ${toPersianDigits(VendorInfo.supportPhone)}',
            style: pw.TextStyle(
                font: regularFont,
                fontSize: 7,
                color: PdfColors.grey700)),
      ],
    ));

    final path = p.join(await receiptsDir(),
        'purchase_${inv['number']}-${DateTime.now().millisecondsSinceEpoch}.pdf');
    await File(path).writeAsBytes(await doc.save());
    return path;
  }

  static pw.Widget _sumRow(String label, int value) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(label,
                style: pw.TextStyle(font: boldFont, fontSize: 10)),
            pw.Text('${money(value)} تومان',
                style: pw.TextStyle(font: regularFont, fontSize: 10)),
          ],
        ),
      );
}
