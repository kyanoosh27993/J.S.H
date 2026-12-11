/// نسخه ۴ — فاز ۴: سند چاپ «برگشت از فروش» و «برگشت از خرید» در چهار فرمت
/// (A4 / A5 / فیش حرارتی ۵۸ / فیش ۸۰) — دقیقاً با ساختار ReceiptPrintService
/// فاز ۱: A4/A5 چندصفحه‌ای با سربرگ، فیش رول تک‌ستونی RTL با ارتفاع از محتوا.
/// همه داده‌ها از جدول‌های واقعی sales_returns/purchase_returns و اقلامشان
/// می‌آید (بند ۱: بدون مقدار ثابت) — وضعیت ابطال هم در سند اعلام می‌شود.
library;

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../db/db.dart';
import '../models.dart';
import '../repos.dart';
import '../utils.dart';
import 'customer_signature_service.dart';
import 'pdf_service.dart';
import 'print_targets.dart';
import 'shop_settings_service.dart';

/// برچسب فارسی روش بازگشت وجه — مشترک دو نوع سند
String refundKindFa(String kind, {bool purchase = false}) {
  if (kind == 'cash') {
    return purchase ? 'بازگشت نقدی وجه از فروشنده' : 'بازگشت نقدی به مشتری';
  }
  return purchase ? 'اعتباری به حساب فروشنده' : 'اعتباری به حساب مشتری';
}

String refundSourceFa(String source) {
  switch (source) {
    case 'pos':
      return 'کارخوان (پوز)';
    case 'bank':
      return 'حساب بانکی';
    default:
      return 'صندوق';
  }
}

/// داده سند برگشت از فروش — از sales_returns + اقلام + مشتری + سفارش مرجع
class SalesReturnDoc {
  SalesReturnDoc({
    required this.row,
    required this.items,
    this.customer,
    this.ticket,
    required this.invoiceNumber,
  });
  final Map<String, Object?> row;
  final List<Map<String, Object?>> items;
  final Customer? customer;
  final Ticket? ticket;
  final String invoiceNumber;

  static Future<SalesReturnDoc> load(int returnId) async {
    final db = await Db.instance();
    final rows =
        await db.query('sales_returns', where: 'id = ?', whereArgs: [returnId], limit: 1);
    if (rows.isEmpty) throw Exception('سند برگشت یافت نشد');
    final r = rows.first;
    final items = await db.query('sales_return_items',
        where: 'return_id = ?', whereArgs: [returnId], orderBy: 'id');
    Customer? customer;
    final cid = r['customer_id'] as int?;
    if (cid != null) customer = await CustomerRepo.byId(cid);
    Ticket? ticket;
    final tid = (r['ticket_id'] ?? 0) as int;
    if (tid > 0) ticket = await TicketRepo.byId(tid);
    String invNumber = '';
    final invId = r['invoice_id'] as int?;
    if (invId != null) {
      final inv = await db.query('invoices',
          columns: ['number'], where: 'id = ?', whereArgs: [invId], limit: 1);
      if (inv.isNotEmpty) invNumber = '${inv.first['number'] ?? ''}';
    }
    return SalesReturnDoc(
      row: r,
      items: items,
      customer: customer,
      ticket: ticket,
      invoiceNumber: invNumber,
    );
  }
}

/// داده سند برگشت از خرید — از purchase_returns + اقلام + فاکتور مرجع
class PurchaseReturnDoc {
  PurchaseReturnDoc({
    required this.row,
    required this.items,
    required this.invoiceNumber,
  });
  final Map<String, Object?> row;
  final List<Map<String, Object?>> items;
  final String invoiceNumber;

  static Future<PurchaseReturnDoc> load(int returnId) async {
    final db = await Db.instance();
    final rows = await db
        .query('purchase_returns', where: 'id = ?', whereArgs: [returnId], limit: 1);
    if (rows.isEmpty) throw Exception('سند برگشت یافت نشد');
    final r = rows.first;
    final items = await db.query('purchase_return_items',
        where: 'return_id = ?', whereArgs: [returnId], orderBy: 'id');
    String invNumber = '';
    final invId = (r['invoice_id'] ?? 0) as int;
    if (invId > 0) {
      final inv = await db.query('purchase_invoices',
          columns: ['number'], where: 'id = ?', whereArgs: [invId], limit: 1);
      if (inv.isNotEmpty) invNumber = '${inv.first['number'] ?? ''}';
    }
    return PurchaseReturnDoc(row: r, items: items, invoiceNumber: invNumber);
  }
}

class ReturnPrintService {
  // ── ساخت سند برگشت از فروش ──
  static Future<Uint8List> buildSalesBytes({
    required SalesReturnDoc doc,
    required PrintFormat format,
  }) async {
    Map<String, String> shop = await SettingsRepo.all();
    await PdfService.ensureFonts();
    final lhOn = await ShopSettingsService.letterheadEnabled();
    if (!lhOn) shop = await ShopSettingsService.applyLetterhead(shop);
    final logoBytes =
        lhOn ? await ShopSettingsService.bytesOf(ShopImage.logo) : null;
    final stampBytes = await ShopSettingsService.bytesOf(ShopImage.stamp);
    // v3.6.5 (آیتم ۴ — قانون ۱۷): امضای طرف (مشتری/فروشنده) از مرجع واقعی
    // می‌آید نه از تنظیمات فروشگاه؛ امضای فروشگاه فقط کادر فروشگاه
    final partySigBytes = doc.ticket == null
        ? null
        : await CustomerSignatureService.bytesForTicket(doc.ticket!);
    final shopSigBytes = await ShopSettingsService.bytesOf(ShopImage.signature);
    final r = doc.row;
    final date = DateTime.tryParse('${r['date']}') ?? DateTime.now();
    final goods = ((r['goods_amount'] ?? 0) as num).toInt();
    final refundKind = '${r['refund_kind'] ?? 'credit'}';
    final refundAmount = ((r['refund_amount'] ?? 0) as num).toInt();
    final refundSource = '${r['refund_source'] ?? 'cashbox'}';
    final fishNo = '${r['fish_no'] ?? ''}';
    final cancelled = '${r['status'] ?? 'active'}' != 'active';

    return _build(
      format: format,
      title: 'سند برگشت از فروش',
      number: '${r['number'] ?? ''}',
      date: date,
      partyTitle: 'مشتری',
      partyName: doc.customer?.name ?? '${r['customer_name'] ?? ''}',
      partyPhone: doc.customer?.phone ?? '',
      refTitle: 'فاکتور مرجع',
      refNumber: doc.invoiceNumber,
      orderCode: doc.ticket?.code ?? '',
      items: [
        for (final it in doc.items)
          [
            '${it['name'] ?? ''}',
            '${((it['qty'] ?? 1) as num).toInt()}',
            '${((it['price'] ?? 0) as num).toInt()}',
            '${((it['qty'] ?? 1) as num).toInt() * ((it['price'] ?? 0) as num).toInt()}',
          ],
      ],
      goods: goods,
      refundKind: refundKind,
      refundAmount: refundAmount,
      refundSource: refundSource,
      fishNo: fishNo,
      reason: '${r['reason'] ?? ''}',
      cancelled: cancelled,
      cancelReason: '${r['cancel_reason'] ?? ''}',
      shop: shop,
      logo: logoBytes,
      stamp: stampBytes,
      sig: partySigBytes,
      shopSig: shopSigBytes,
      partySigLabel: 'امضای مشتری',
      qrData: 'JSH-SRT|${r['number'] ?? ''}|${doc.invoiceNumber}',
    );
  }

  // ── ساخت سند برگشت از خرید ──
  static Future<Uint8List> buildPurchaseBytes({
    required PurchaseReturnDoc doc,
    required PrintFormat format,
  }) async {
    Map<String, String> shop = await SettingsRepo.all();
    await PdfService.ensureFonts();
    final lhOn = await ShopSettingsService.letterheadEnabled();
    if (!lhOn) shop = await ShopSettingsService.applyLetterhead(shop);
    final logoBytes =
        lhOn ? await ShopSettingsService.bytesOf(ShopImage.logo) : null;
    final stampBytes = await ShopSettingsService.bytesOf(ShopImage.stamp);
    // v3.6.5 — برگشت از خرید: امضای فروشنده ثبت‌شده نداریم → کادر خالی می‌ماند
    // (قانون ۲۰: بدون مقدار ثابت/کادر راهنما) — امضای فروشگاه فقط کادر فروشگاه
    final shopSigBytes = await ShopSettingsService.bytesOf(ShopImage.signature);
    final r = doc.row;
    final date = DateTime.tryParse('${r['date']}') ?? DateTime.now();
    final goods = ((r['goods_amount'] ?? 0) as num).toInt();
    final refundKind = '${r['refund_kind'] ?? 'credit'}';
    final refundAmount = ((r['refund_amount'] ?? 0) as num).toInt();
    final refundSource = '${r['refund_source'] ?? 'cashbox'}';
    final fishNo = '${r['fish_no'] ?? ''}';
    final cancelled = '${r['status'] ?? 'active'}' != 'active';

    return _build(
      format: format,
      title: 'سند برگشت از خرید',
      number: '${r['number'] ?? ''}',
      date: date,
      partyTitle: 'فروشنده',
      partyName: '${r['vendor_name'] ?? ''}',
      partyPhone: '',
      refTitle: 'فاکتور خرید مرجع',
      refNumber: doc.invoiceNumber,
      orderCode: '',
      items: [
        for (final it in doc.items)
          [
            '${it['name'] ?? ''}',
            '${((it['qty'] ?? 1) as num).toInt()}',
            '${((it['price'] ?? 0) as num).toInt()}',
            '${((it['qty'] ?? 1) as num).toInt() * ((it['price'] ?? 0) as num).toInt()}',
          ],
      ],
      goods: goods,
      refundKind: refundKind,
      refundAmount: refundAmount,
      refundSource: refundSource,
      fishNo: fishNo,
      reason: '${r['reason'] ?? ''}',
      cancelled: cancelled,
      cancelReason: '${r['cancel_reason'] ?? ''}',
      shop: shop,
      logo: logoBytes,
      stamp: stampBytes,
      sig: null,
      shopSig: shopSigBytes,
      partySigLabel: 'امضای فروشنده',
      qrData: 'JSH-PRT|${r['number'] ?? ''}|${doc.invoiceNumber}',
    );
  }

  // ── بدنه مشترک دو سند ──
  static Future<Uint8List> _build({
    required PrintFormat format,
    required String title,
    required String number,
    required DateTime date,
    required String partyTitle,
    required String partyName,
    required String partyPhone,
    required String refTitle,
    required String refNumber,
    required String orderCode,
    required List<List<String>> items,
    required int goods,
    required String refundKind,
    required int refundAmount,
    required String refundSource,
    required String fishNo,
    required String reason,
    required bool cancelled,
    required String cancelReason,
    required Map<String, String> shop,
    required List<int>? logo,
    required List<int>? stamp,
    required List<int>? sig,
    required List<int>? shopSig,
    required String partySigLabel,
    required String qrData,
  }) async {
    final thermal = format == PrintFormat.t58 || format == PrintFormat.t80;

    pw.Widget? img(List<int>? bytes, {double w = 46}) {
      if (bytes == null || bytes.isEmpty) return null;
      try {
        return pw.Image(pw.MemoryImage(Uint8List.fromList(bytes)),
            width: w, height: w);
      } catch (_) {
        return null;
      }
    }

    pw.Widget header() => thermal
        ? pw.Column(children: [
            if (img(logo, w: 30) != null)
              pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 3),
                  child: img(logo, w: 30)!),
            pw.Text(shop['name'] ?? '',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                    font: PdfService.boldFont,
                    fontSize: format == PrintFormat.t58 ? 11 : 13)),
            if ((shop['address'] ?? '').isNotEmpty)
              pw.Text('آدرس: ${shop['address']}',
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                      font: PdfService.regularFont, fontSize: 6.5)),
            pw.Text(
                (shop['mobile'] ?? '').isNotEmpty
                    ? 'همراه: ${toPersianDigits(shop['mobile']!)}'
                    : 'تلفن: ${toPersianDigits(shop['phone'] ?? '')}',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                    font: PdfService.regularFont, fontSize: 6.5)),
          ])
        : pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Row(children: [
                  img(logo, w: 52) ?? pw.SizedBox(width: 52),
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
                                  font: PdfService.regularFont,
                                  fontSize: 7.5)),
                        pw.Text(
                            (shop['mobile'] ?? '').isNotEmpty
                                ? 'همراه: ${toPersianDigits(shop['mobile']!)}'
                                : 'تلفن: ${toPersianDigits(shop['phone'] ?? '')}',
                            style: pw.TextStyle(
                                font: PdfService.regularFont,
                                fontSize: 7.5)),
                      ]),
                ]),
              ),
              pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(title,
                        style: pw.TextStyle(
                            font: PdfService.boldFont, fontSize: 12)),
                    pw.Text('شماره: ${toPersianDigits(number)}',
                        style: pw.TextStyle(
                            font: PdfService.regularFont, fontSize: 8.5)),
                    pw.Text('تاریخ: ${shamsiDate(date)}',
                        style: pw.TextStyle(
                            font: PdfService.regularFont, fontSize: 8.5)),
                    if (qrData.isNotEmpty)
                      pw.BarcodeWidget(
                          barcode: pw.Barcode.qrCode(),
                          data: qrData,
                          width: 40,
                          height: 40,
                          color: PdfColors.black),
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
      if (thermal) ...[
        infoRow('شماره سند', toPersianDigits(number)),
        infoRow('تاریخ', shamsiDate(date)),
      ],
      infoRow(partyTitle, partyName.isEmpty ? '—' : partyName),
      if (partyPhone.isNotEmpty)
        infoRow('تلفن', toPersianDigits(partyPhone)),
      if (refNumber.isNotEmpty) infoRow(refTitle, toPersianDigits(refNumber)),
      if (orderCode.isNotEmpty) infoRow('کد سفارش', orderCode),
    ];

    pw.Widget itemsBlock() {
      if (thermal) {
        if (items.isEmpty) return pw.SizedBox();
        return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Divider(),
              pw.Text('اقلام برگشتی:',
                  style: pw.TextStyle(
                      font: PdfService.boldFont, fontSize: 7.5)),
              for (final it in items)
                pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Flexible(
                          child: pw.Text(
                              '${it[0]} × ${toPersianDigits(it[1])}',
                              style: pw.TextStyle(
                                  font: PdfService.regularFont,
                                  fontSize: 7.5))),
                      pw.Text(moneyToman(int.tryParse(it[3]) ?? 0),
                          style: pw.TextStyle(
                              font: PdfService.numberFont,
                              fontSize: 7.5)),
                    ]),
            ]);
      }
      return pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          children: [
            pw.TableRow(
                decoration:
                    const pw.BoxDecoration(color: PdfColors.grey100),
                children: [
                  _cell('ردیف', bold: true),
                  _cell('شرح کالا', bold: true),
                  _cell('تعداد', bold: true),
                  _cell('بهای واحد', bold: true),
                  _cell('جمع', bold: true),
                ]),
            for (var i = 0; i < items.length; i++)
              pw.TableRow(children: [
                _cell(toPersianDigits('${i + 1}')),
                _cell(items[i][0]),
                _cell(toPersianDigits(items[i][1])),
                _moneyCell(moneyToman(int.tryParse(items[i][2]) ?? 0)),
                _moneyCell(moneyToman(int.tryParse(items[i][3]) ?? 0)),
              ]),
            if (items.isEmpty)
              pw.TableRow(children: [
                _cell(toPersianDigits('1')),
                _cell('—'),
                _cell('—'),
                _cell('—'),
                _cell('—'),
              ]),
          ]);
    }

    pw.Widget amountRow(String k, String v) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 0.5),
          child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(k,
                    style: pw.TextStyle(
                        font: PdfService.boldFont,
                        fontSize: thermal ? 7.5 : 9)),
                // R10/PRN-006 — مبالغ با فونت اعداد چاپ
                pw.Text(v,
                    style: pw.TextStyle(
                        font: PdfService.numberFont,
                        fontSize: thermal ? 7.5 : 9)),
              ]),
        );

    final amounts = <pw.Widget>[
      amountRow('ارزش اقلام برگشتی', moneyToman(goods)),
      amountRow(
          'بازگشت وجه — ${refundKindFa(refundKind, purchase: title.contains('خرید'))}',
          refundAmount > 0 ? moneyToman(refundAmount) : '—'),
      if (refundKind == 'cash' && refundAmount > 0)
        amountRow('مقصد وجه',
            '${refundSourceFa(refundSource)}${fishNo.isNotEmpty ? ' — فیش ${toPersianDigits(fishNo)}' : ''}'),
      if (refundKind != 'cash')
        amountRow('اثر حساب', 'اعتبار حساب ${partyTitle} به همین ارزش افزایش می‌یابد'),
    ];

    pw.Widget reasonBlock() => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 4),
          child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Text('دلیل برگشت: $reason',
                    textAlign: pw.TextAlign.justify,
                    style: pw.TextStyle(
                        font: PdfService.regularFont,
                        fontSize: thermal ? 6.5 : 7.5,
                        lineSpacing: 2.5)),
                if (cancelled)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 3),
                    child: pw.Text(
                        '⚠ این سند ابطال شده است${cancelReason.isNotEmpty ? ' — دلیل ابطال: $cancelReason' : ''}',
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(
                            font: PdfService.boldFont,
                            fontSize: thermal ? 7 : 9,
                            color: PdfColors.red600)),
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
                  if (img(stamp, w: thermal ? 34 : 52) != null)
                    img(stamp, w: thermal ? 34 : 52)!,
                  if (img(shopSig, w: thermal ? 30 : 44) != null)
                    img(shopSig, w: thermal ? 30 : 44)!,
                  pw.Text('مهر و امضای فروشگاه',
                      style: pw.TextStyle(
                          font: PdfService.regularFont,
                          fontSize: thermal ? 6 : 7)),
                ]),
                pw.Column(children: [
                  if (img(sig, w: thermal ? 34 : 52) != null)
                    img(sig, w: thermal ? 34 : 52)!,
                  pw.Text(partySigLabel,
                      style: pw.TextStyle(
                          font: PdfService.regularFont,
                          fontSize: thermal ? 6 : 7)),
                ]),
              ]),
        );

    final body = <pw.Widget>[
      header(),
      pw.Divider(),
      ...infoRows,
      pw.Divider(),
      itemsBlock(),
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 4),
        child: thermal
            ? pw.Column(children: amounts)
            : pw.Table(
                border:
                    pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
                children: [
                  pw.TableRow(children: [
                    _cell('ارزش اقلام برگشتی', bold: true),
                    _cell('بازگشت وجه', bold: true),
                    _cell('مقصد / وضعیت', bold: true),
                  ]),
                  pw.TableRow(children: [
                    _moneyCell(moneyToman(goods)),
                    _moneyCell(refundAmount > 0 ? moneyToman(refundAmount) : '—'),
                    _cell(
                        '${refundKindFa(refundKind, purchase: title.contains('خرید'))}'
                        '${refundKind == 'cash' ? ' (${refundSourceFa(refundSource)})' : ''}'),
                  ]),
                ]),
      ),
      reasonBlock(),
      footerBlock(),
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 3),
        child: pw.Text(
            '${shop['name'] ?? ''} — ${toPersianDigits(shamsiDateTime(date))}',
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
                font: PdfService.regularFont,
                fontSize: thermal ? 6 : 7)),
      ),
    ];

    final doc = pw.Document();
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
}
