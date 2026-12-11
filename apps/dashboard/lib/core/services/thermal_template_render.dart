/// نسخه ۴ — فاز ۴: رندر حرارتی قالب‌های توکن‌محور (فیش ۵۸ / فیش ۸۰)
/// قالب‌های طراحی‌شده در طراح قالب (PrintFormTemplate با بلوک‌های درصدی)
/// برای کاغذ A4/A5 چیده می‌شوند؛ این سرویس همان بلوک‌ها را با همان ترتیب
/// (مرتب بر اساس y) به چیدمان رول تک‌ستونی RTL می‌بَرد — بدون هیچ تغییری
/// در موتور فعلی A4/A5 (قانون: برنامه دچار اخلال نشود).
/// همه داده‌ها از توکن‌های همان قالب می‌آید (بند ۱: بدون مقدار ثابت) و
/// ارتفاع صفحه از محتوا تعیین می‌شود (بدون فضای خالی).
library;

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../utils.dart';
import 'pdf_service.dart';
import 'print_form_service.dart' show PrintBlock, PrintFormTemplate, PrintFormService;
import 'print_targets.dart';

class ThermalTemplateRender {
  /// ساخت PDF رول حرارتی از یک قالب توکن‌محور + داده واقعی سند
  static Future<Uint8List> build({
    required PrintFormTemplate t,
    required Map<String, String> data,
    List<List<String>> items = const [],
    required PrintFormat format,
    Uint8List? signatureBytes,
  }) async {
    await PdfService.ensureFonts();
    final double pageWidth = format.pageFormat.width;
    // اندازه فونت حرارتی — هر بلوک اندازه مخصوص خودش را دارد
    double fsOf(PrintBlock b, {double min = 6.5, double max = 9.5}) =>
        (b.fontSize * 0.85).clamp(min, max);

    pw.Font _font(PrintBlock b) => b.bold ? PdfService.boldFont : PdfService.regularFont;

    pw.Widget row(String k, String v, double fs, {bool numeric = false}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 0.8),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(k, style: pw.TextStyle(font: PdfService.boldFont, fontSize: fs)),
              pw.Flexible(
                child: pw.Text(v,
                    textAlign: pw.TextAlign.right,
                    // R10/PRN-006 — مبالغ با فونت اعداد چاپ
                    style: pw.TextStyle(
                        font: numeric
                            ? PdfService.numberFont
                            : PdfService.regularFont,
                        fontSize: fs)),
              ),
            ],
          ),
        );

    pw.Widget interpText(String s, double fs, {bool bold = false, pw.TextAlign? ta}) {
      final interpolated = PrintFormService.interpolate(s, data);
      return interpolated.contains('✓')
          ? PrintFormService.mixedSymbolText(interpolated,
              pw.TextStyle(font: bold ? PdfService.boldFont : PdfService.regularFont,
                  fontSize: fs, lineSpacing: fs * 0.55))
          : pw.Text(interpolated,
              textAlign: ta ?? pw.TextAlign.right,
              style: pw.TextStyle(font: bold ? PdfService.boldFont : PdfService.regularFont,
                  fontSize: fs, lineSpacing: fs * 0.55));
    }

    // داده QR سند — همان منطق موتور A4/A5 (JSH-DOC|RCP|PRE|INV)
    String docQr() {
      final parts = <String>[];
      final code = data['{code}'] ?? '';
      final inv = data['{invoice_number}'] ?? '';
      final pre = (data['{pre_invoice_number}'] ?? '').isNotEmpty
          ? data['{pre_invoice_number}']!
          : inv;
      if (code.isNotEmpty) parts.add('RCP:$code');
      if (pre.isNotEmpty) parts.add('PRE:$pre');
      if (inv.isNotEmpty && inv != pre) parts.add('INV:$inv');
      return parts.isEmpty ? '' : 'JSH-DOC|${parts.join('|')}';
    }

    pw.Widget blockWidget(PrintBlock b) {
      final fs = fsOf(b);
      switch (b.type) {
        case 'logo':
        case 'stamp':
        case 'sign_seller':
          // UX-104 (v3.6.1) — متن راهنما هرگز در خروجی حرارتی چاپ نمی‌شود
          // (قانون طلایی: صفرِ محتوای استاتیک) — لوگو/مهر/امضای فروشنده در
          // فیش رول معنا ندارد؛ بلوک بدون هیچ خروجی رد می‌شود.
          return pw.SizedBox();
        case 'sign_customer':
          if (signatureBytes != null && signatureBytes.isNotEmpty) {
            try {
              return pw.Center(
                  child: pw.Image(pw.MemoryImage(signatureBytes),
                      width: fs * 8, height: fs * 5, fit: pw.BoxFit.contain));
            } catch (_) {}
          }
          return pw.Container(
            height: fs * 5,
            alignment: pw.Alignment.bottomCenter,
            padding: const pw.EdgeInsets.only(bottom: 2),
            child: pw.Text('امضای مشتری',
                style: pw.TextStyle(font: PdfService.regularFont, fontSize: fs - 1)),
          );
        case 'qr':
          final qrData = docQr().isNotEmpty ? docQr() : (data['{code}'] ?? '');
          if (qrData.isEmpty) return pw.SizedBox();
          return pw.Center(
            child: pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: qrData,
                width: fs * 9,
                height: fs * 9,
                color: PdfColors.black),
          );
        case 'lh_top':
          // سربرگ حرارتی — نام فروشگاه + آدرس/تماس + تاریخ و شماره سند
          final lines = <pw.Widget>[
            pw.Text(data['{shop_name}'] ?? '',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: PdfService.boldFont, fontSize: fs + 2)),
            if ((data['{shop_address}'] ?? '').isNotEmpty)
              pw.Text(data['{shop_address}']!,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(font: PdfService.regularFont, fontSize: fs - 2)),
            pw.Text(
                'تلفن: ${toPersianDigits(data['{shop_phone}'] ?? '')}'
                '${(data['{shop_mobile}'] ?? '').isNotEmpty ? ' — همراه: ${toPersianDigits(data['{shop_mobile}']!)}' : ''}',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: PdfService.regularFont, fontSize: fs - 2)),
            pw.Divider(height: 4),
          ];
          if ((data['{intake_date}'] ?? '').isNotEmpty) {
            lines.add(row('تاریخ', data['{intake_date}']!, fs));
          }
          if ((data['{code}'] ?? '').isNotEmpty) {
            lines.add(row('شماره سفارش', data['{code}']!, fs));
          }
          if ((data['{pre_invoice_number}'] ?? '').isNotEmpty) {
            lines.add(row('شماره پیش‌فاکتور', data['{pre_invoice_number}']!, fs));
          }
          if ((data['{invoice_number}'] ?? '').isNotEmpty) {
            lines.add(row('شماره سند', data['{invoice_number}']!, fs));
          }
          return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: lines);
        case 'lh_bottom':
          // پانویس حرارتی — QR سند + محل مهر/امضا
          final widgets = <pw.Widget>[pw.Divider(height: 4)];
          final qrData = docQr();
          if (qrData.isNotEmpty) {
            widgets.add(pw.Center(
                child: pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(),
                    data: qrData,
                    width: fs * 8,
                    height: fs * 8,
                    color: PdfColors.black)));
          }
          widgets.add(pw.Text(
              '${data['{shop_address}'] ?? ''} ${(data['{shop_phone}'] ?? '').isNotEmpty || (data['{shop_mobile}'] ?? '').isNotEmpty ? '— تلفن: ${toPersianDigits(data['{shop_phone}'] ?? data['{shop_mobile}'] ?? '')}' : ''}',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: PdfService.regularFont, fontSize: fs - 2)));
          return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: widgets);
        case 'text':
          return pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 1.2),
            child: interpText(b.value, fs, bold: b.bold),
          );
        case 'field':
          final resolved = data[b.value] ?? '';
          return pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 1),
            child: pw.Text(resolved,
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(font: _font(b), fontSize: fs)),
          );
        case 'lfield':
          return row(b.label,
              PrintFormService.interpolate(data[b.value] ?? '', data), fs);
        case 'pattern':
          final raw = data['{pattern}'] ?? '';
          final patternValid =
              RegExp(r'^\d{1,2}(-\d{1,2})*$').hasMatch(raw.trim());
          if (!patternValid) {
            // v3.7 بند ۱۲ — گوشی بدون پترن در فیش رول هم «پترن ندارد»
            return row('پترن قفل', 'پترن ندارد', fs);
          }
          final order = raw
              .split('-')
              .map((e) => int.tryParse(e.trim()) ?? 0)
              .where((e) => e >= 1 && e <= 9)
              .toList();
          final nums = toPersianDigits(order.join(' - '));
          return row('پترن قفل', nums, fs);
        case 'checklist':
          // v3.7 بند ۱۵ — فقط اقلام انتخاب‌شده در فیش چاپ می‌شوند
          final selAcc = (data['{accessories}'] ?? '')
              .split('|')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList();
          if (selAcc.isEmpty) return pw.SizedBox();
          return pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
            child: pw.Text(
                'لوازم همراه: ${selAcc.map((a) => '✓ $a').join('، ')}',
                style: pw.TextStyle(font: PdfService.regularFont, fontSize: fs)),
          );
        case 'workshop_table':
          // جدول کارگاه — فشرده رول: ردیف | شرح × تعداد | مبلغ + جمع به حروف
          final sum =
              items.fold<int>(0, (s, r) => s + (int.tryParse(r[3]) ?? 0));
          return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Divider(height: 4),
                for (var i = 0; i < items.length; i++)
                  row(
                      '${toPersianDigits('${i + 1}')} — '
                      '${(int.tryParse(items[i][1]) ?? 0) > 1 ? '${items[i][0]} × ${toPersianDigits(items[i][1])}' : items[i][0]}',
                      money(int.tryParse(items[i][3]) ?? 0),
                      fs,
                      numeric: true),
                if (items.isEmpty) row('اقلام', '—', fs),
                row('جمع به حروف', '${numberToPersianWords(sum)} تومان', fs),
                if (sum > 0)
                  row('جمع', money(sum), fs, numeric: true),
                pw.Divider(height: 4),
              ]);
        case 'items_table':
          // جدول اقلام رول — شرح × تعداد | جمع (قیمت واحد در صورت عرض کافی)
          final cols = b.columns.split(',').map((e) => e.trim()).toList();
          final showPrice = format != PrintFormat.t58 &&
              (cols.contains('price'));
          return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                if (b.tableTitle.isNotEmpty)
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                    child: pw.Text(b.tableTitle,
                        style: pw.TextStyle(
                            font: PdfService.boldFont, fontSize: fs)),
                  ),
                if (items.isEmpty)
                  row(b.tableTitle.isEmpty ? 'اقلام' : b.tableTitle, '—', fs)
                else
                  for (final r in items)
                    row(
                      '${r[0]}${(int.tryParse(r[1]) ?? 1) > 1 ? ' × ${toPersianDigits(r[1])}' : ''}'
                      '${showPrice ? ' — ${moneyToman(int.tryParse(r[2]) ?? 0)}' : ''}',
                      moneyToman(int.tryParse(r[3]) ?? 0),
                      fs,
                      numeric: true),
                pw.Divider(height: 4),
              ]);
        case 'totals':
          final lines = <pw.Widget>[];
          pw.Widget line(String l, String v) => row(l, v, fs + 0.5);
          if ((data['{total}'] ?? '').isNotEmpty) lines.add(line('جمع کل', data['{total}']!));
          if ((data['{discount}'] ?? '').isNotEmpty) lines.add(line('تخفیف', data['{discount}']!));
          if ((data['{tax}'] ?? '').isNotEmpty) lines.add(line('مالیات بر ارزش افزوده', data['{tax}']!));
          if ((data['{net}'] ?? '').isNotEmpty) lines.add(line('مبلغ نهایی', data['{net}']!));
          if ((data['{paid}'] ?? '').isNotEmpty) lines.add(line('پرداخت‌شده', data['{paid}']!));
          if ((data['{remaining}'] ?? '').isNotEmpty) lines.add(line('مانده', data['{remaining}']!));
          return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: lines);
        default:
          return pw.SizedBox();
      }
    }

    // بلوک‌ها به ترتیب y قالب — چیدمان جریانی تک‌ستونی
    final blocks = [...t.blocks]..sort((a, b) => a.y.compareTo(b.y));
    final body = <pw.Widget>[
      for (final b in blocks)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 1.5),
          child: blockWidget(b),
        ),
    ];

    final doc = pw.Document();
    doc.addPage(pw.Page(
      pageFormat: format.pageFormat,
      textDirection: pw.TextDirection.rtl,
      margin: pw.EdgeInsets.fromLTRB(
          pageWidth * 0.05, 6, pageWidth * 0.05, 8),
      build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: body),
    ));
    return doc.save();
  }
}
