/// نسخه ۴ — فاز ۴ + فاز ۵: لوله چاپ عمومی همه اسناد — دیالوگ «قالب و مقصد چاپ»
/// (فاز ۱) → ساخت PDF در فرمت انتخابی (A4/A5/فیش ۵۸/فیش ۸۰) → چاپ مستقیم
/// یا ذخیره در مسیر دلخواه کاربر (قانون ۶: دیالوگ ذخیره، هرگز بازکردن مسیر)
/// یا — فاز ۵ — ارسال مستقیم بایت ESC/POS به پرینتر حرارتی (بلوتوث/USB/شبکه).
/// قالب انتخابی (پیش‌فرض/سفارشی طراح) هم از دیالوگ می‌آید.
/// این سرویس تنها نقطه اتصال دکمه‌های چاپ همه اسناد است:
///   رسید پذیرش | رسید تعهد مشتری | فرم تحویل کالا | پیش‌فاکتور فروش |
///   فاکتور فروش | فاکتور خرید | برگشت از فروش | برگشت از خرید
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../models.dart';
import '../repos.dart';
import 'docx_template_service.dart'; // v3.6.5 — قالب‌های ورد
import 'print_form_service.dart';
import 'print_targets.dart';
import '../../shared/widgets/print_target_dialog.dart';
import 'receipt_print_service.dart';
import 'thermal_template_render.dart';
import 'thermal_printer/escpos_doc_service.dart';
import 'thermal_printer/thermal_device_dialog.dart';

/// خروجی چاپ چندفرمتی — بایت PDF یا مسیر فایل ساخته‌شده
class DocPrintResult {
  const DocPrintResult({this.bytes, this.path});
  final Uint8List? bytes;
  final String? path;
}

class DocPrintService {
  /// R3-PRN-002 (4.0.1) — اگر چاپ از فایل ورد به موتور داخلی افتاد، دلیلش
  /// اینجا ثبت می‌شود تا UI به کاربر بنر غیرمسدودکننده بدهد (سکوت ممنوع)
  static String? lastDocxFallbackNote;
  /// چاپ چندفرمتی هر سند — دیالوگ انتخاب فرمت/مقصد → ساخت → چاپ یا ذخیره PDF
  /// یا ارسال ESC/POS به پرینتر حرارتی.
  /// [build] خروجی PDF سند را در فرمت انتخابی می‌سازد (بایت یا مسیر فایل).
  /// [buildThermal] فاز ۵ — بایت ESC/POS فیش را می‌سازد (اختیاری؛ اگر نبود
  /// مقصد حرارتی به PDF پنجره چاپ برمی‌گردد).
  /// خروجی: true اگر سند ساخته و ارسال/ذخیره شد، false اگر کاربر لغو کرد.
  static Future<bool> printDoc(
    BuildContext context, {
    required String docKey,
    required String docLabel,
    required Future<DocPrintResult?> Function(PrintFormat format, String template) build,
    Future<List<int>?> Function(PrintFormat format, String template)? buildThermal,
    String suggestedName = 'document.pdf',
  }) async {
    final decision = await PrintTargetDialog.show(
      context,
      docKey: docKey,
      docLabel: docLabel,
      // فاز ۵ — مقصد حرارتی فقط وقتی سازنده فیش وصل است؛ انتخاب قالب از رجیستری
      thermal: buildThermal != null,
      withTemplates: true,
    );
    if (decision == null || !context.mounted) return false;
    final mess = ScaffoldMessenger.of(context);
    try {
      // فاز ۵ — مقصد پرینتر حرارتی ESC/POS
      if (decision.destination == PrintDestination.thermalDevice) {
        final bytes = buildThermal != null
            ? await buildThermal(decision.format, decision.template)
            : null;
        if (bytes == null || bytes.isEmpty) {
          mess.showSnackBar(const SnackBar(
            content: Text('ساخت فیش حرارتی ناموفق بود'),
            backgroundColor: Colors.red,
          ));
          return false;
        }
        return await sendThermalBytes(context, bytes, docLabel: docLabel);
      }

      final result = await build(decision.format, decision.template);
      if (result == null) {
        mess.showSnackBar(const SnackBar(
          content: Text('ساخت سند ناموفق بود'),
          backgroundColor: Colors.red,
        ));
        return false;
      }
      final name =
          '${suggestedName.replaceAll('.pdf', '')}-${decision.format.key}.pdf';
      if (decision.directPrint) {
        final bytes = result.bytes ?? await File(result.path!).readAsBytes();
        await Printing.layoutPdf(onLayout: (_) async => bytes);
        mess.showSnackBar(SnackBar(
            content: Text(
                '$docLabel (${decision.format.label}) برای چاپ ارسال شد')));
        return true;
      }
      final bytes = result.bytes ?? await File(result.path!).readAsBytes();
      final loc = await getSaveLocation(
          suggestedName: name,
          acceptedTypeGroups: const [
            XTypeGroup(label: 'PDF', extensions: ['pdf'])
          ]);
      if (loc == null) return false;
      await File(loc.path).writeAsBytes(bytes, flush: true);
      mess.showSnackBar(
          SnackBar(content: Text('PDF ذخیره شد: ${loc.path}')));
      return true;
    } catch (e) {
      mess.showSnackBar(SnackBar(
        content: Text('خطا در چاپ $docLabel: $e'),
        backgroundColor: Colors.red,
      ));
      return false;
    }
  }

  // ── قالب مؤثر بر اساس انتخاب کاربر ──
  /// 'custom' → قالب ذخیره‌شده طراح (اگر نبود پیش‌فرض)
  /// 'default' → همیشه قالب پیش‌فرض داخلی
  static Future<PrintFormTemplate?> _resolveTemplate(
      String formKey, String template) async {
    if (template == 'custom') return PrintFormService.resolve(formKey);
    return PrintFormService.defaultTemplate(formKey);
  }

  // ═══ v3.6.5 (آیتم ۶) — اولویت فایل ورد ویرایش‌شده ═══
  /// اگر کاربر فایل ورد قالب (قالب×کاغذ) را ویرایش کرده باشد، همان فایل مبنای
  /// چاپ است — «با تغییر هرکدام، دقیقاً فرم مربوط به آن در برنامه تغییر کند».
  /// انتخاب صریح «پیش‌فرض» در دیالوگ چاپ، فایل ورد را نادیده می‌گیرد؛
  /// خطای فایل ورد هم بدون کرش به موتور داخلی برمی‌گردد.
  static Future<DocPrintResult?> tryDocxRender({
    required String formKey,
    required PrintFormat format,
    required String template,
    required Future<Map<String, String>> Function() dataBuilder,
    List<List<String>> items = const [],
    List<String> itemColumns = const ['شرح', 'تعداد', 'مبلغ واحد', 'جمع'],
    Uint8List? signatureBytes,
    Uint8List? patternGraphicBytes,
  }) async {
    // v3.7 بند ۵ — گزینه «پیش‌فرض داخلی» حذف شد؛ چاپ این قالب‌ها فقط و فقط
    // بر اساس فایل ورد انجام می‌شود (حتی مقدار قدیمی ذخیره‌شده 'default').
    try {
      // اگر فایل ورد غایب است (حذف توسط کاربر) همان قالب به‌صورت وردی
      // خودکار بازتولید می‌شود — قالب دیتابیسی/داخلی جایگزین نمی‌شود.
      final path0 = await DocxTemplateService.docxPath(formKey, format);
      if (!File(path0).existsSync()) {
        await DocxTemplateService.exportOne(formKey);
      }
      final file = File(await DocxTemplateService.docxPath(formKey, format));
      final bytes = await file.readAsBytes();
      final pdf = await DocxTemplateService.renderDocxBytes(
        docxBytes: bytes,
        format: format,
        data: await dataBuilder(),
        items: items,
        itemColumns: itemColumns,
        signatureBytes: signatureBytes,
        patternGraphicBytes: patternGraphicBytes,
      );
      // v3.6.6 (آیتم ۹) — ردپای مسیر ورد برای عیب‌یابی پشتیبانی
      lastDocxFallbackNote = null; // R3-PRN-002 — مسیر ورد سالم بود
      debugPrint('docx-print: $formKey/${format.key} از فایل ورد کاربر رندر شد');
      return DocPrintResult(bytes: pdf);
    } catch (e) {
      // فایل ورد کاربر خراب/ناخوانا → موتور داخلی چاپ می‌کند
      // v3.6.6 (آیتم ۹) — سکوت قبلی عیب‌یابی را ناممکن می‌کرد
      // R3-PRN-002 — سکوت ممنوع: دلیل fallback برای UI ثبت می‌شود
      lastDocxFallbackNote =
          'قالب وردی خوانده نشد و موتور داخلی چاپ کرد — فایل قالب را بازبینی کنید';
      debugPrint('docx-print: fallback به موتور داخلی برای '
          '$formKey/${format.key} — $e');
      return null;
    }
  }

  /// چاپ چندفرمتی فرم‌های توکن‌محور سفارش — رسید پذیرش/رسید تعهد مشتری/
  /// فرم تحویل کالا/فرم تست — در ۴ فرمت + فیش ESC/POS.
  /// A4/A5 همان موتور فعلی PrintFormService؛ فیش‌های رول PDF با
  /// ThermalTemplateRender؛ مقصد حرارتی با EscPosDocService.
  static Future<bool> printTicketForm(
    BuildContext context,
    Ticket t, {
    required String formKey,
  }) async {
    final label = PrintFormService.forms[formKey] ?? formKey;
    return printDoc(
      context,
      docKey: 'ticket.$formKey',
      docLabel: label,
      suggestedName: 'ticket-${t.code}-$formKey',
      build: (fmt, template) async {
        final customer = await CustomerRepo.byId(t.customerId);
        final device = await DeviceRepo.byId(t.deviceId);
        if (customer == null || device == null) {
          throw Exception('مشتری یا دستگاه سفارش یافت نشد');
        }
        // v3.6.5 (آیتم ۶) — اولویت فایل ورد کاربر (همه فرمت‌ها)
        // v3.7 بند ۱۶ — جدول خدمات/قطعات برای همه فرم‌های پذیرش
        final docxItems = t.id != null &&
                const ['intake', 'intake_commitment', 'delivery', 'test_ok']
                    .contains(formKey)
            ? await PrintFormService.invoiceItemsRows(t.id!)
            : const <List<String>>[];
        Uint8List? custSig;
        try {
          if (t.signaturePath.isNotEmpty) {
            custSig = await File(t.signaturePath).readAsBytes();
          }
        } catch (_) {}
        // v3.7 بند ۱۱ — پترن گرافیکی ذخیره‌شده هنگام پذیرش
        Uint8List? patPng;
        try {
          if (t.lockPatternPng.isNotEmpty) {
            patPng = base64Decode(t.lockPatternPng);
          }
        } catch (_) {}
        final docx = await tryDocxRender(
          formKey: formKey,
          format: fmt,
          template: template,
          dataBuilder: () => PrintFormService.intakeData(
              ticket: t, customer: customer, device: device),
          items: docxItems,
          signatureBytes: custSig,
          patternGraphicBytes: patPng,
        );
        if (docx != null) return docx;
        if (fmt == PrintFormat.a4 || fmt == PrintFormat.a5) {
          // موتور فعلی — با احترام به انتخاب قالب کاربر
          if (template == 'default') {
            final path = await PrintFormService.buildForTicket(
              formKey: formKey,
              ticket: t,
              customer: customer,
              device: device,
              forceDefault: true,
            );
            return DocPrintResult(path: path);
          }
          final path = await PrintFormService.buildForTicket(
            formKey: formKey,
            ticket: t,
            customer: customer,
            device: device,
          );
          return DocPrintResult(path: path);
        }
        final tpl = await _resolveTemplate(formKey, template);
        if (tpl == null) throw Exception('قالب چاپ «$formKey» یافت نشد');
        final data = await PrintFormService.intakeData(
            ticket: t, customer: customer, device: device);
        final items = formKey == 'intake' && t.id != null
            ? await PrintFormService.invoiceItemsRows(t.id!)
            : const <List<String>>[];
        Uint8List? sig;
        try {
          if (t.signaturePath.isNotEmpty) {
            sig = await File(t.signaturePath).readAsBytes();
          }
        } catch (_) {}
        final bytes = await ThermalTemplateRender.build(
            t: tpl, data: data, items: items, format: fmt, signatureBytes: sig);
        return DocPrintResult(bytes: bytes);
      },
      buildThermal: (fmt, template) async {
        final customer = await CustomerRepo.byId(t.customerId);
        final device = await DeviceRepo.byId(t.deviceId);
        if (customer == null || device == null) {
          throw Exception('مشتری یا دستگاه سفارش یافت نشد');
        }
        return await EscPosDocService.fromTicketForm(
            formKey: formKey,
            ticket: t,
            customer: customer,
            device: device,
            format: fmt);
      },
    );
  }

  /// چاپ چندفرمتی رسید پذیرش (A4/A5/فیش ۵۸/۸۰) — همان ReceiptPrintService فاز ۱
  /// v3.6.6 (آیتم ۹) — اگر کاربر فایل ورد رسید پذیرش را ویرایش کرده باشد،
  /// چاپ از همان فایل ورد انجام می‌شود (مسیر tryDocxRender).
  static Future<bool> printIntakeReceipt(BuildContext context, Ticket t) async {
    return printDoc(
      context,
      docKey: 'intake_receipt',
      docLabel: 'رسید پذیرش',
      suggestedName: 'intake-receipt-${t.code}',
      build: (fmt, template) async {
        final shop = await SettingsRepo.all();
        final customer = await CustomerRepo.byId(t.customerId);
        final device = await DeviceRepo.byId(t.deviceId);
        if (customer == null || device == null) {
          throw Exception('مشتری یا دستگاه سفارش یافت نشد');
        }
        // v3.6.6 (آیتم ۹) — اولویت فایل ورد کاربر
        // v3.7 بند ۱۱ — پترن گرافیکی ذخیره‌شده هنگام پذیرش
        Uint8List? patPng;
        try {
          if (t.lockPatternPng.isNotEmpty) {
            patPng = base64Decode(t.lockPatternPng);
          }
        } catch (_) {}
        final docx = await tryDocxRender(
          formKey: 'intake',
          format: fmt,
          template: template,
          dataBuilder: () => PrintFormService.intakeData(
              ticket: t, customer: customer, device: device),
          items: await PrintFormService.invoiceItemsRows(t.id ?? 0),
          patternGraphicBytes: patPng,
        );
        if (docx != null) return docx;
        final items = await TicketItemRepo.byTicket(t.id!);
        final bytes = await ReceiptPrintService.buildBytes(
          shop: shop,
          ticket: t,
          customer: customer,
          device: device,
          items: items,
          format: fmt,
        );
        return DocPrintResult(bytes: bytes);
      },
      buildThermal: (fmt, template) async {
        final customer = await CustomerRepo.byId(t.customerId);
        final device = await DeviceRepo.byId(t.deviceId);
        if (customer == null || device == null) {
          throw Exception('مشتری یا دستگاه سفارش یافت نشد');
        }
        final items = await TicketItemRepo.byTicket(t.id!);
        return await EscPosDocService.fromIntakeReceipt(
            ticket: t,
            customer: customer,
            device: device,
            items: items,
            format: fmt);
      },
    );
  }

  /// چاپ چندفرمتی فاکتور فروش/پیش‌فاکتور — قالب سفارشی یا پیش‌فرض در
  /// A4/A5 با موتور فعلی؛ فیش رول PDF با ThermalTemplateRender؛
  /// مقصد حرارتی با EscPosDocService.
  static Future<bool> printSalesInvoice(
    BuildContext context, {
    required Map<String, Object?> inv,
    required Ticket t,
    required String formKey, // invoice_pre | invoice_final
  }) async {
    final label = PrintFormService.forms[formKey] ?? formKey;
    return printDoc(
      context,
      docKey: formKey,
      docLabel: label,
      suggestedName: 'invoice-${inv['number'] ?? ''}',
      build: (fmt, template) async {
        final customer = await CustomerRepo.byId(t.customerId);
        final device = await DeviceRepo.byId(t.deviceId);
        if (customer == null || device == null) {
          throw Exception('مشتری یا دستگاه سفارش یافت نشد');
        }
        // v3.6.5 (آیتم ۶) — اولویت فایل ورد ویرایش‌شده کاربر
        final docx = await tryDocxRender(
          formKey: formKey,
          format: fmt,
          template: template,
          dataBuilder: () => PrintFormService.invoiceData(
              inv: inv, ticket: t, customer: customer, device: device),
          items: await PrintFormService.invoiceItemsRows(t.id!),
        );
        if (docx != null) return docx;
        if (fmt == PrintFormat.a4 || fmt == PrintFormat.a5) {
          final tpl = await _resolveTemplate(formKey, template);
          if (tpl != null) {
            final data = await PrintFormService.invoiceData(
                inv: inv, ticket: t, customer: customer, device: device);
            final items = await PrintFormService.invoiceItemsRows(t.id!);
            final path = await PrintFormService.build(
                t: tpl, data: data, items: items);
            return DocPrintResult(path: path);
          }
          // بدون قالب — رسید سفارش در همان فرمت انتخابی (بدون دیالوگ دوم)
          final shop = await SettingsRepo.all();
          final items = await TicketItemRepo.byTicket(t.id!);
          final bytes = await ReceiptPrintService.buildBytes(
            shop: shop,
            ticket: t,
            customer: customer,
            device: device,
            items: items,
            format: fmt,
          );
          return DocPrintResult(bytes: bytes);
        }
        final tpl = await _resolveTemplate(formKey, template);
        if (tpl == null) throw Exception('قالب چاپ «$formKey» یافت نشد');
        final data = await PrintFormService.invoiceData(
            inv: inv, ticket: t, customer: customer, device: device);
        final items = await PrintFormService.invoiceItemsRows(t.id!);
        final bytes = await ThermalTemplateRender.build(
            t: tpl, data: data, items: items, format: fmt);
        return DocPrintResult(bytes: bytes);
      },
      buildThermal: (fmt, template) async {
        final customer = await CustomerRepo.byId(t.customerId);
        final device = await DeviceRepo.byId(t.deviceId);
        if (customer == null || device == null) {
          throw Exception('مشتری یا دستگاه سفارش یافت نشد');
        }
        return await EscPosDocService.fromSalesInvoice(
            inv: inv,
            ticket: t,
            customer: customer,
            device: device,
            formKey: formKey,
            format: fmt);
      },
    );
  }

  /// چاپ چندفرمتی فاکتور خرید — قالب خرید (purchase_invoice/purchase_pre)
  /// در A4/A5 با موتور فعلی؛ فیش رول PDF با ThermalTemplateRender؛
  /// مقصد حرارتی با EscPosDocService.
  static Future<bool> printPurchaseInvoice(
    BuildContext context, {
    required Map<String, Object?> inv,
    required List<Map<String, Object?>> items,
    List<Map<String, Object?>> overheads = const [],
    required bool settled,
  }) async {
    final formKey = settled ? 'purchase_invoice' : 'purchase_pre';
    final label = PrintFormService.forms[formKey] ?? formKey;
    return printDoc(
      context,
      docKey: formKey,
      docLabel: label,
      suggestedName: 'purchase-invoice-${inv['number'] ?? ''}',
      build: (fmt, template) async {
        final shop = await SettingsRepo.all();
        // v3.6.5 (آیتم ۶) — اولویت فایل ورد ویرایش‌شده کاربر
        final docx = await tryDocxRender(
          formKey: formKey,
          format: fmt,
          template: template,
          dataBuilder: () => PrintFormService.purchaseData(
              inv: inv, items: items, overheads: overheads, shop: shop),
          items: PrintFormService.purchaseItemsRows(items),
          itemColumns: const ['شرح', 'تعداد', 'مبلغ واحد', 'جمع', 'انبار'],
        );
        if (docx != null) return docx;
        if (fmt == PrintFormat.a4 || fmt == PrintFormat.a5) {
          if (template == 'custom' && await PrintFormService.exists(formKey)) {
            final data = await PrintFormService.purchaseData(
                inv: inv, items: items, overheads: overheads, shop: shop);
            final tpl = (await PrintFormService.load(formKey))!;
            final path = await PrintFormService.build(
                t: tpl,
                data: data,
                items: PrintFormService.purchaseItemsRows(items),
                tableTitle: 'اقلام خرید');
            return DocPrintResult(path: path);
          }
          final path = await PrintFormService.buildForPurchase(
            formKey: formKey,
            inv: inv,
            items: items,
            overheads: overheads,
            shop: shop,
          );
          return DocPrintResult(path: path);
        }
        final tpl = await _resolveTemplate(formKey, template);
        if (tpl == null) throw Exception('قالب چاپ «$formKey» یافت نشد');
        final data = await PrintFormService.purchaseData(
            inv: inv, items: items, overheads: overheads, shop: shop);
        final rows = PrintFormService.purchaseItemsRows(items);
        final bytes = await ThermalTemplateRender.build(
            t: tpl, data: data, items: rows, format: fmt);
        return DocPrintResult(bytes: bytes);
      },
      buildThermal: (fmt, template) async {
        return await EscPosDocService.fromPurchaseInvoice(
            inv: inv,
            items: items,
            overheads: overheads,
            settled: settled,
            format: fmt);
      },
    );
  }
}
