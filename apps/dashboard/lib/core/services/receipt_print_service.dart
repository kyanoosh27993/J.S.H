/// نسخه ۴ — فاز ۱: ساخت رسید پذیرش در چهار فرمت (A4 / A5 / فیش ۵۸ / فیش ۸۰)
/// - A5: همان موتور سه‌برگی قبلی (A5ReceiptService) — هیچ رفتاری تغییر نمی‌کند
/// - A4: چیدمان یک‌صفحه‌ای با سربرگ سه‌خانه‌ای + جدول اقلام + اقرارنامه
/// - فیش‌های حرارتی: چیدمان رول تک‌ستونی RTL با عرض ۵۷mm/۸۰mm و ارتفاع
///   بر اساس محتوا (بدون فضای خالی) — قانون شرینک‌توفیت و RTL رعایت می‌شود.
/// همه داده‌ها از همان منابع پذیرش می‌آید (بند ۱: بدون مقدار ثابت).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models.dart';
import '../utils.dart';
import 'a5_receipt_service.dart';
import 'customer_signature_service.dart';
import 'pdf_service.dart';
import 'print_targets.dart';
import 'shop_settings_service.dart';

class ReceiptPrintService {
  static Future<Uint8List> buildBytes({
    required Map<String, String> shop,
    required Ticket ticket,
    required Customer customer,
    required Device device,
    required List<TicketItem> items,
    required PrintFormat format,
    bool withLogo = true,
    bool withStamp = true,
    bool withSignature = true,
    List<String>? selectedAccessories,
  }) async {
    if (format == PrintFormat.a5) {
      return A5ReceiptService.buildBytes(
        shop: shop,
        ticket: ticket,
        customer: customer,
        device: device,
        items: items,
        sheets: (true, true, false),
        withLogo: withLogo,
        withStamp: withStamp,
        withSignature: withSignature,
        selectedAccessories: selectedAccessories,
      );
    }
    await PdfService.ensureFonts();
    final lhOn = await ShopSettingsService.letterheadEnabled();
    if (!lhOn) shop = await ShopSettingsService.applyLetterhead(shop);
    final logoBytes = (withLogo && lhOn)
        ? await ShopSettingsService.bytesOf(ShopImage.logo)
        : null;
    final stampBytes =
        withStamp ? await ShopSettingsService.bytesOf(ShopImage.stamp) : null;
    // v3.6.5 (آیتم ۴ — قانون ۱۷): کادر «امضای مشتری» فقط امضای خودِ مشتری
    // (ثبت‌شده روی پذیرش: عکس/قلم لمسی/اثر انگشت) را می‌گیرد؛ خالی می‌ماند اگر
    // ثبت نشده — تصویر امضای فروشگاه هرگز اینجا نمی‌نشیند. امضای فروشگاه
    // فقط در کادر فروشگاه (زیر مهر) چاپ می‌شود.
    final custSigBytes = await CustomerSignatureService.bytesForTicket(ticket);
    final shopSigBytes = withSignature
        ? await ShopSettingsService.bytesOf(ShopImage.signature)
        : null;
    final selected = selectedAccessories ?? ticket.accessories;
    final remaining = ticket.estimateAmount - ticket.depositAmount;
    final totalItems = items.fold<int>(0, (s, i) => s + i.price * i.qty);
    final thermal =
        format == PrintFormat.t58 || format == PrintFormat.t80;

    pw.Widget? img(List<int>? bytes, {double w = 46}) {
      if (bytes == null) return null;
      try {
        return pw.Image(pw.MemoryImage(Uint8List.fromList(bytes)),
            width: w, height: w);
      } catch (_) {
        return null;
      }
    }

    pw.Widget qrBox({double size = 40}) {
      if (ticket.code.isEmpty) return pw.SizedBox();
      // نسخه ۲.۵.۱ — QR بدون کادر (قانون صاحب برنامه: هیچ خط‌کشی در چاپ)
      return pw.SizedBox(
        width: size,
        height: size,
        child: pw.BarcodeWidget(
          barcode: pw.Barcode.qrCode(),
          data: ticket.code,
          color: PdfColors.black,
        ),
      );
    }

    pw.Widget header({double nameSize = 11}) => thermal
        ? pw.Column(children: [
            if (img(logoBytes, w: 30) != null)
              pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 3),
                  child: img(logoBytes, w: 30)!),
            pw.Text(shop['name'] ?? '',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: PdfService.boldFont, fontSize: nameSize)),
            if ((shop['address'] ?? '').isNotEmpty)
              pw.Text('آدرس: ${shop['address']}',
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(font: PdfService.regularFont, fontSize: 6.5)),
            pw.Text(
                (shop['mobile'] ?? '').isNotEmpty
                    ? 'همراه: ${toPersianDigits(shop['mobile']!)}'
                    : 'تلفن: ${toPersianDigits(shop['phone']!)}',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: PdfService.regularFont, fontSize: 6.5)),
          ])
        : pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Row(children: [
                  img(logoBytes, w: 52) ?? pw.SizedBox(width: 52),
                  pw.SizedBox(width: 6),
                  pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(shop['name'] ?? '',
                            style: pw.TextStyle(
                                font: PdfService.boldFont, fontSize: 13)),
                        if ((shop['address'] ?? '').isNotEmpty)
                          pw.Text('آدرس: ${shop['address']}',
                              style: pw.TextStyle(
                                  font: PdfService.regularFont, fontSize: 7.5)),
                        pw.Text(
                            (shop['mobile'] ?? '').isNotEmpty
                                ? 'همراه: ${toPersianDigits(shop['mobile']!)}'
                                : 'تلفن: ${toPersianDigits(shop['phone']!)}',
                            style: pw.TextStyle(
                                font: PdfService.regularFont, fontSize: 7.5)),
                      ]),
                ]),
              ),
              pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
                pw.Text('رسید پذیرش',
                    style: pw.TextStyle(
                        font: PdfService.boldFont, fontSize: 12)),
                pw.Text('کد: ${toPersianDigits(ticket.code)}',
                    style: pw.TextStyle(
                        font: PdfService.regularFont, fontSize: 8.5)),
                pw.Text('تاریخ: ${shamsiDate(ticket.intakeDate)}',
                    style: pw.TextStyle(
                        font: PdfService.regularFont, fontSize: 8.5)),
                qrBox(size: 40),
              ]),
            ],
          );

    pw.Widget infoRow(String k, String v) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 1),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(k,
                  style: pw.TextStyle(
                      font: PdfService.boldFont,
                      fontSize: thermal ? 7.5 : 8.5)),
              pw.Flexible(
                child: pw.Text(v,
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(
                        font: PdfService.regularFont,
                        fontSize: thermal ? 7.5 : 8.5)),
              ),
            ],
          ),
        );

    final infoRows = <pw.Widget>[
      if (thermal) infoRow('کد رسید', toPersianDigits(ticket.code)),
      if (thermal) infoRow('تاریخ ورود', shamsiDate(ticket.intakeDate)),
      infoRow('مشتری', customer.name),
      if (customer.phone.isNotEmpty)
        infoRow('تلفن', toPersianDigits(customer.phone)),
      infoRow('دستگاه', '${device.category} ${device.model}'),
      if (device.serial.isNotEmpty)
        infoRow('شماره سریال', toPersianDigits(device.serial)),
      if (ticket.lockPattern.isNotEmpty)
        infoRow('کد حفاظتی', toPersianDigits(ticket.lockPattern)),
      infoRow('مشکل اعلامی', ticket.defect.isEmpty ? '—' : ticket.defect),
      // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل در همه فرمت‌ها از جمله فیش رول
      infoRow(
          'تحویل',
          ticket.dueDate == null
              ? 'پس از بررسی اعلام می‌شود'
              : '${shamsiDate(ticket.dueDate!)} ${toPersianDigits(ticket.dueTime)}'),
    ];

    pw.Widget itemsBlock() {
      if (thermal) {
        if (items.isEmpty) return pw.SizedBox();
        return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Divider(),
              pw.Text('اقلام اعلامی:',
                  style: pw.TextStyle(
                      font: PdfService.boldFont, fontSize: 7.5)),
              for (final it in items)
                pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Flexible(
                          child: pw.Text(
                              '${it.description} × ${toPersianDigits('${it.qty}')}',
                              style: pw.TextStyle(
                                  font: PdfService.regularFont,
                                  fontSize: 7.5))),
                      pw.Text(moneyToman(it.price * it.qty),
                          style: pw.TextStyle(
                              font: PdfService.numberFont, fontSize: 7.5)),
                    ]),
            ]);
      }
      return pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          children: [
            pw.TableRow(decoration: const pw.BoxDecoration(color: PdfColors.grey100), children: [
              _cell('ردیف', bold: true),
              _cell('شرح', bold: true),
              _cell('تعداد', bold: true),
              _cell('بها (تومان)', bold: true),
            ]),
            for (var i = 0; i < items.length; i++)
              pw.TableRow(children: [
                _cell(toPersianDigits('${i + 1}')),
                _cell('${items[i].description}'),
                _moneyCell(toPersianDigits('${items[i].qty}')),
                _moneyCell(moneyToman(items[i].price * items[i].qty)),
              ]),
            if (items.isEmpty)
              pw.TableRow(children: [
                _cell(toPersianDigits('1')),
                _cell('—'),
                _cell('—'),
                _cell('—'),
              ]),
          ]);
    }

    pw.Widget amountRow(String k, String v) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 0.5),
          child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Text(k,
                style: pw.TextStyle(
                    font: PdfService.boldFont, fontSize: thermal ? 7.5 : 9)),
            // R10/PRN-006 — مبالغ با فونت اعداد چاپ
            pw.Text(v,
                style: pw.TextStyle(
                    font: PdfService.numberFont,
                    fontSize: thermal ? 7.5 : 9)),
          ]),
        );

    pw.Widget oathBlock() => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 4),
          child: pw.Column(children: [
            pw.Text(
              'اقرارنامه مشتری: ${customer.nationalId.isEmpty ? '' : 'به کد ملی ${toPersianDigits(customer.nationalId)} '}'
              'در صورت بروز هرگونه مشکل و خاموش شدن دستگاه خود یا ارائه رمز/الگو، تعمیرات را به فروشگاه واگذار می‌کنم و '
              'در صورت تأمین قطعات تا سقف ${moneyToman(ticket.estimateAmount)} فروشگاه متعهد به انجام تعمیر است. '
              'دستگاه تحویل‌شده فاقد عیب ظاهری است؛ پس از تحویل، مسئولیت نگهداری با مشتری است.',
              textAlign: pw.TextAlign.justify,
              style: pw.TextStyle(
                  font: PdfService.regularFont, fontSize: thermal ? 6.5 : 7.5, lineSpacing: 2.5),
            ),
            if (selected.isNotEmpty)
              // نسخه ۳.۲.۱ — اقلام همراه وسط‌چین (هم‌راستا با چک‌لیست فرم‌ها)
              pw.Align(
                alignment: pw.Alignment.center,
                child: pw.Text('متعلقات همراه: ${selected.join('، ')}',
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                        font: PdfService.regularFont,
                        fontSize: thermal ? 6.5 : 7.5)),
              ),
          ]),
        );

    pw.Widget footerBlock() => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 6),
          child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Column(children: [
                  if (img(stampBytes, w: thermal ? 34 : 52) != null)
                    img(stampBytes, w: thermal ? 34 : 52)!,
                  if (img(shopSigBytes, w: thermal ? 30 : 44) != null)
                    img(shopSigBytes, w: thermal ? 30 : 44)!,
                  pw.Text('مهر و امضای فروشگاه',
                      style: pw.TextStyle(
                          font: PdfService.regularFont,
                          fontSize: thermal ? 6 : 7)),
                ]),
                pw.Column(children: [
                  if (img(custSigBytes, w: thermal ? 34 : 52) != null)
                    img(custSigBytes, w: thermal ? 34 : 52)!,
                  pw.Text('امضای مشتری',
                      style: pw.TextStyle(
                          font: PdfService.regularFont,
                          fontSize: thermal ? 6 : 7)),
                ]),
              ]),
        );

    final doc = pw.Document();
    // بدنه مشترک — برای MultiPage (A4/A5) و Page تک‌صفحه‌ای فیش رول یکی است
    final body = <pw.Widget>[
        header(nameSize: thermal ? (format == PrintFormat.t58 ? 11 : 13) : 13),
        pw.Divider(),
        ...infoRows,
        pw.Divider(),
        itemsBlock(),
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 4),
          child: pw.Column(children: [
            if (thermal) ...[
              amountRow('برآورد', moneyToman(ticket.estimateAmount)),
              amountRow('بیعانه', moneyToman(ticket.depositAmount)),
              amountRow('جمع اقلام', moneyToman(totalItems)),
              amountRow('مانده', moneyToman(remaining < 0 ? 0 : remaining)),
            ] else
              pw.Table(
                  border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
                  children: [
                    pw.TableRow(children: [
                      _cell('برآورد', bold: true),
                      _cell('بیعانه', bold: true),
                      _cell('جمع اقلام', bold: true),
                      _cell('مانده', bold: true),
                    ]),
                    pw.TableRow(children: [
                      _moneyCell(moneyToman(ticket.estimateAmount)),
                      _moneyCell(moneyToman(ticket.depositAmount)),
                      _moneyCell(moneyToman(totalItems)),
                      _moneyCell(moneyToman(remaining < 0 ? 0 : remaining)),
                    ]),
                  ]),
          ]),
        ),
        oathBlock(),
        footerBlock(),
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 3),
          child: pw.Text(
              '${shop['name'] ?? ''} — ${toPersianDigits(shamsiDateTime(ticket.intakeDate))}',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                  font: PdfService.regularFont, fontSize: thermal ? 6 : 7)),
        ),
    ];
    // فیش رول: pw.Page با ارتفاع بی‌نهایت — ارتفاع صفحه از محتوا محاسبه می‌شود
    // (MultiPage ارتفاع بی‌نهایت نمی‌پذیرد). A4/A5 همان MultiPage چندصفحه‌ای.
    if (thermal) {
      doc.addPage(pw.Page(
        pageFormat: format.pageFormat,
        textDirection: pw.TextDirection.rtl,
        build: (_) => pw.Column(children: body),
      ));
    } else {
      doc.addPage(pw.MultiPage(
        pageFormat: format.pageFormat,
        textDirection: pw.TextDirection.rtl,
        maxPages: 6,
        build: (_) => body,
      ));
    }
    return doc.save();
  }

  /// R10/PRN-006 — سلول مبلغ با فونت اعداد چاپ
  static pw.Widget _moneyCell(String text, {bool bold = false}) => pw.Padding(
        padding: const pw.EdgeInsets.all(3),
        child: pw.Text(text,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
                font:
                    bold ? PdfService.numberBoldFont : PdfService.numberFont,
                fontSize: 8)),
      );

  static pw.Widget _cell(String text, {bool bold = false}) => pw.Padding(
        padding: const pw.EdgeInsets.all(3),
        child: pw.Text(text,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
                font: bold ? PdfService.boldFont : PdfService.regularFont,
                fontSize: 8)),
      );

  /// ذخیره PDF در مسیر دلخواه کاربر — قانون ۶ (دیالوگ ذخیره، هرگز بازکردن مسیر)
  static Future<String?> saveToUserPath(Uint8List bytes, String name) async {
    final loc = await getSaveLocation(
        suggestedName: name.endsWith('.pdf') ? name : '$name.pdf',
        acceptedTypeGroups: const [XTypeGroup(label: 'PDF', extensions: ['pdf'])]);
    if (loc == null) return null;
    final f = File(loc.path);
    await f.writeAsBytes(bytes, flush: true);
    return loc.path;
  }
}
