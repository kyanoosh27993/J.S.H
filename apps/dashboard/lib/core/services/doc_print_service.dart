/// نسخه ۴ — فاز ۴: لوله چاپ عمومی همه اسناد — دیالوگ «قالب و مقصد چاپ»
/// (فاز ۱) → ساخت PDF در فرمت انتخابی (A4/A5/فیش ۵۸/فیش ۸۰) → چاپ مستقیم
/// یا ذخیره در مسیر دلخواه کاربر (قانون ۶: دیالوگ ذخیره، هرگز بازکردن مسیر).
/// این سرویس تنها نقطه اتصال دکمه‌های چاپ همه اسناد است:
///   رسید پذیرش | رسید تعهد مشتری | فرم تحویل کالا | پیش‌فاکتور فروش |
///   فاکتور فروش | فاکتور خرید | برگشت از فروش | برگشت از خرید
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../models.dart';
import '../repos.dart';
import 'print_form_service.dart';
import 'print_targets.dart';
import '../../shared/widgets/print_target_dialog.dart';
import 'receipt_print_service.dart';
import 'thermal_template_render.dart';

/// خروجی چاپ چندفرمتی — بایت PDF یا مسیر فایل ساخته‌شده
class DocPrintResult {
  const DocPrintResult({this.bytes, this.path});
  final Uint8List? bytes;
  final String? path;
}

class DocPrintService {
  /// چاپ چندفرمتی هر سند — دیالوگ انتخاب فرمت/مقصد → ساخت → چاپ یا ذخیره PDF.
  /// [build] خروجی واقعی سند را در فرمت انتخابی می‌سازد (بایت یا مسیر فایل).
  /// خروجی: true اگر سند ساخته و ارسال/ذخیره شد، false اگر کاربر لغو کرد.
  static Future<bool> printDoc(
    BuildContext context, {
    required String docKey,
    required String docLabel,
    required Future<DocPrintResult?> Function(PrintFormat format) build,
    String suggestedName = 'document.pdf',
  }) async {
    final decision = await PrintTargetDialog.show(
      context,
      docKey: docKey,
      docLabel: docLabel,
    );
    if (decision == null || !context.mounted) return false;
    final mess = ScaffoldMessenger.of(context);
    try {
      final result = await build(decision.format);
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

  /// چاپ چندفرمتی فرم‌های توکن‌محور سفارش — رسید پذیرش/رسید تعهد مشتری/
  /// فرم تحویل کالا/فرم تست — در ۴ فرمت.
  /// A4/A5 همان موتور فعلی PrintFormService (قالب سفارشی یا پیش‌فرض ورد)؛
  /// فیش‌های حرارتی با ThermalTemplateRender از همان قالب و داده واقعی.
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
      build: (fmt) async {
        final customer = await CustomerRepo.byId(t.customerId);
        final device = await DeviceRepo.byId(t.deviceId);
        if (customer == null || device == null) {
          throw Exception('مشتری یا دستگاه سفارش یافت نشد');
        }
        if (fmt == PrintFormat.a4 || fmt == PrintFormat.a5) {
          // موتور فعلی — هیچ رفتاری تغییر نمی‌کند
          final path = await PrintFormService.buildForTicket(
            formKey: formKey,
            ticket: t,
            customer: customer,
            device: device,
          );
          return DocPrintResult(path: path);
        }
        final tpl = await PrintFormService.resolve(formKey);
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
    );
  }

  /// چاپ چندفرمتی رسید پذیرش (A4/A5/فیش ۵۸/۸۰) — همان ReceiptPrintService فاز ۱
  static Future<bool> printIntakeReceipt(BuildContext context, Ticket t) async {
    return printDoc(
      context,
      docKey: 'intake_receipt',
      docLabel: 'رسید پذیرش',
      suggestedName: 'intake-receipt-${t.code}',
      build: (fmt) async {
        final shop = await SettingsRepo.all();
        final customer = await CustomerRepo.byId(t.customerId);
        final device = await DeviceRepo.byId(t.deviceId);
        if (customer == null || device == null) {
          throw Exception('مشتری یا دستگاه سفارش یافت نشد');
        }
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
    );
  }

  /// چاپ چندفرمتی فاکتور فروش/پیش‌فاکتور — قالب سفارشی یا پیش‌فرض در
  /// A4/A5 با موتور فعلی؛ فیش حرارتی با ThermalTemplateRender.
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
      build: (fmt) async {
        final customer = await CustomerRepo.byId(t.customerId);
        final device = await DeviceRepo.byId(t.deviceId);
        if (customer == null || device == null) {
          throw Exception('مشتری یا دستگاه سفارش یافت نشد');
        }
        if (fmt == PrintFormat.a4 || fmt == PrintFormat.a5) {
          final tpl = await PrintFormService.load(formKey);
          if (tpl != null) {
            final data = await PrintFormService.invoiceData(
                inv: inv, ticket: t, customer: customer, device: device);
            final items = await PrintFormService.invoiceItemsRows(t.id!);
            final path = await PrintFormService.build(
                t: tpl, data: data, items: items);
            return DocPrintResult(path: path);
          }
          // بدون قالب سفارشی — رسید سفارش در همان فرمت انتخابی (بدون دیالوگ دوم)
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
        final tpl = await PrintFormService.resolve(formKey);
        if (tpl == null) throw Exception('قالب چاپ «$formKey» یافت نشد');
        final data = await PrintFormService.invoiceData(
            inv: inv, ticket: t, customer: customer, device: device);
        final items = await PrintFormService.invoiceItemsRows(t.id!);
        final bytes = await ThermalTemplateRender.build(
            t: tpl, data: data, items: items, format: fmt);
        return DocPrintResult(bytes: bytes);
      },
    );
  }

  /// چاپ چندفرمتی فاکتور خرید — قالب خرید (purchase_invoice/purchase_pre)
  /// در A4/A5 با موتور فعلی؛ فیش حرارتی با ThermalTemplateRender.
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
      build: (fmt) async {
        final shop = await SettingsRepo.all();
        if (fmt == PrintFormat.a4 || fmt == PrintFormat.a5) {
          final path = await PrintFormService.buildForPurchase(
            formKey: formKey,
            inv: inv,
            items: items,
            overheads: overheads,
            shop: shop,
          );
          return DocPrintResult(path: path);
        }
        final tpl = await PrintFormService.resolve(formKey);
        if (tpl == null) throw Exception('قالب چاپ «$formKey» یافت نشد');
        final data = await PrintFormService.purchaseData(
            inv: inv, items: items, overheads: overheads, shop: shop);
        final rows = PrintFormService.purchaseItemsRows(items);
        final bytes = await ThermalTemplateRender.build(
            t: tpl, data: data, items: rows, format: fmt);
        return DocPrintResult(bytes: bytes);
      },
    );
  }
}
