/// نسخه ۴ — فاز ۴: سربرگ‌های «برگشت از فروش» و «برگشت از خرید» در صفحه فاکتورها
/// لیست سندهای برگشت با دکمه‌های چاپ چندفرمتی (دیالوگ فاز ۱)، خروجی اکسل
/// (قانون ۶) و ابطال با ردیف‌های معکوس (حذف فیزیکی ممنوع — قانون ۵ و ۸).
library;

import 'package:flutter/material.dart';

import '../../core/db/db.dart';
import '../../core/repos_returns.dart';
import '../../core/services/app_session.dart';
import '../../core/services/doc_print_service.dart';
import '../../core/services/print_form_service.dart';
import '../../core/services/customer_signature_service.dart';
import '../../core/services/return_print_service.dart';
import '../../core/services/thermal_printer/escpos_doc_service.dart';
import '../../core/utils.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/data_table_pro.dart';
import 'return_forms.dart';

class _ReturnRow {
  final Map<String, Object?> r;
  _ReturnRow(this.r);
  int get id => (r['id'] ?? 0) as int;
  String get number => '${r['number'] ?? ''}';
  String get party => '${r['customer_name'] ?? r['vendor_name'] ?? ''}';
  int get goods => ((r['goods_amount'] ?? 0) as num).toInt();
  int get refund => ((r['refund_amount'] ?? 0) as num).toInt();
  String get refundKind => '${r['refund_kind'] ?? 'credit'}';
  String get status => '${r['status'] ?? 'active'}';
  bool get cancelled => status != 'active';
  DateTime get date =>
      DateTime.tryParse('${r['date']}') ?? DateTime.now();
  String get reason => '${r['reason'] ?? ''}';
}

/// سربرگ برگشت از فروش
class SalesReturnTab extends StatefulWidget {
  const SalesReturnTab({super.key});
  @override
  State<SalesReturnTab> createState() => _SalesReturnTabState();
}

class _SalesReturnTabState extends State<SalesReturnTab> {
  bool loading = true;
  List<_ReturnRow> all = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final db = await Db.instance();
      final rows = await db.query('sales_returns', orderBy: 'id DESC');
      if (!mounted) return;
      setState(() {
        all = rows.map(_ReturnRow.new).toList();
        loading = false;
      });
    } catch (e) {
      debugPrint('sales_return tab load error: $e');
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _cancel(_ReturnRow r) async {
    final me = AppSession.I.currentUser;
    if (!me!.can('action.invoice.edit')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('دسترسی ابطال سند برگشت برای شما مجاز نیست'),
        backgroundColor: Colors.red,
      ));
      return;
    }
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('ابطال سند برگشت ${toPersianDigits(r.number)}'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'دلیل ابطال (الزامی)',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                child: const Text('ابطال')),
          ],
        ),
      ),
    );
    if (reason == null || reason.trim().isEmpty) return;
    final err = await SalesReturnRepo.cancel(r.id, reason.trim(),
        userId: me.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(err ?? 'سند ابطال شد و همه اثرها با ردیف‌های معکوس برگشت'),
      backgroundColor: err != null ? Colors.red : null,
    ));
    _load();
  }

  Future<void> _print(_ReturnRow r) async {
    await DocPrintService.printDoc(
      context,
      docKey: 'sales_return',
      docLabel: 'سند برگشت از فروش',
      suggestedName: 'sales-return-${r.number}',
      build: (fmt, template) async {
        final doc = await SalesReturnDoc.load(r.id);
        // v3.6.5 (آیتم ۶) — اولویت فایل ورد ویرایش‌شده کاربر
        final docx = await DocPrintService.tryDocxRender(
          formKey: 'sales_return',
          format: fmt,
          template: template,
          dataBuilder: () => PrintFormService.salesReturnData(doc: doc),
          items: PrintFormService.returnItemsRows(doc.items),
          itemColumns: const ['شرح', 'تعداد', 'مبلغ واحد', 'جمع', 'واحد'],
          signatureBytes: doc.ticket == null
              ? null
              : await CustomerSignatureService.bytesForTicket(doc.ticket!),
        );
        if (docx != null) return docx;
        return DocPrintResult(
            bytes: await ReturnPrintService.buildSalesBytes(doc: doc, format: fmt));
      },
      buildThermal: (fmt, template) async {
        final doc = await SalesReturnDoc.load(r.id);
        return await EscPosDocService.fromSalesReturn(doc, format: fmt);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final active = all.where((r) => !r.cancelled).toList();
    final cancelled = all.where((r) => r.cancelled).toList();
    final sumGoods = active.fold<int>(0, (s, r) => s + r.goods);
    final sumCash =
        active.where((r) => r.refundKind == 'cash').fold<int>(0, (s, r) => s + r.refund);
    return Column(children: [
      Wrap(spacing: 8, runSpacing: 6, children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.add_circle_outline, size: 17),
          label: const Text('ثبت برگشت از فروش'),
          onPressed: () async {
            final res = await Navigator.of(context).push<Map>(
                MaterialPageRoute(
                    builder: (_) => const SalesReturnFormPage()));
            if (res != null && mounted) {
              await showReturnSuccessDialog(context,
                  kind: 'sales',
                  returnId: res['id'] as int,
                  number: '${res['number']}');
            }
            _load();
          },
        ),
        Chip(
            label: Text(
                'تعداد: ${toPersianDigits('${active.length}')}',
                style: const TextStyle(fontSize: 11.5))),
        Chip(
            label: Text('ارزش برگشتی: ${money(sumGoods)} تومان',
                style: const TextStyle(fontSize: 11.5))),
        Chip(
            label: Text('بازگشت نقدی: ${money(sumCash)} تومان',
                style: const TextStyle(fontSize: 11.5))),
        if (cancelled.isNotEmpty)
          Chip(
              label: Text(
                  'ابطالی: ${toPersianDigits('${cancelled.length}')}',
                  style: const TextStyle(fontSize: 11.5))),
      ]),
      AppText(
        'هر برگشت در یک تراکنش: ورود کالا به انبار + بستانکار حساب مشتری + '
        'بازگشت وجه + به‌روزرسانی مانده فاکتور مرجع — ابطال با ردیف‌های معکوس.',
        style: TextStyle(
            fontSize: 11, color: Theme.of(context).colorScheme.outline),
      ),
      Expanded(
        child: all.isEmpty
            ? const Center(child: Text('سند برگشتی ثبت نشده است'))
            : SingleChildScrollView(
                child: DataTablePro<_ReturnRow>(
                  rows: all,
                  tableId: 'sales_returns_v4',
                  searchIndex: (r) =>
                      '${r.number} ${r.party} ${shamsiDate(r.date)} ${r.reason}',
                  columns: [
                    ProColumn<_ReturnRow>(
                        label: 'شماره سند',
                        display: (r) => toPersianDigits(r.number),
                        width: 150),
                    ProColumn<_ReturnRow>(
                        label: 'مشتری',
                        display: (r) => r.party,
                        width: 150,
                        filterable: true),
                    ProColumn<_ReturnRow>(
                        label: 'تاریخ',
                        display: (r) => shamsiDate(r.date),
                        width: 110),
                    ProColumn<_ReturnRow>(
                        label: 'ارزش اقلام',
                        display: (r) => money(r.goods),
                        numeric: (r) => r.goods,
                        width: 130),
                    ProColumn<_ReturnRow>(
                        label: 'بازگشت وجه',
                        display: (r) =>
                            r.refund > 0
                                ? money(r.refund)
                                : 'اعتباری',
                        numeric: (r) => r.refund,
                        width: 130),
                    ProColumn<_ReturnRow>(
                        label: 'وضعیت',
                        display: (r) =>
                            r.cancelled ? 'ابطال‌شده' : 'فعال',
                        width: 100),
                    ProColumn<_ReturnRow>(
                        label: 'دلیل',
                        display: (r) => r.reason,
                        width: 160),
                  ],
                  rowAction: (r) => Wrap(spacing: 2, children: [
                    IconButton(
                      tooltip: 'چاپ / ذخیره PDF (A4/A5/فیش ۵۸/۸۰)',
                      icon: const Icon(Icons.print, size: 18),
                      onPressed: () => _print(r),
                    ),
                    IconButton(
                      tooltip: 'خروجی اکسل اقلام',
                      icon: const Icon(Icons.table_view, size: 18),
                      onPressed: () => exportReturnExcel(context,
                          kind: 'sales', returnId: r.id),
                    ),
                    if (!r.cancelled)
                      IconButton(
                        tooltip: 'ابطال سند برگشت',
                        icon: const Icon(Icons.block,
                            color: Colors.orange, size: 18),
                        onPressed: () => _cancel(r),
                      ),
                  ]),
                ),
              ),
      ),
    ]);
  }
}

/// سربرگ برگشت از خرید
class PurchaseReturnTab extends StatefulWidget {
  const PurchaseReturnTab({super.key});
  @override
  State<PurchaseReturnTab> createState() => _PurchaseReturnTabState();
}

class _PurchaseReturnTabState extends State<PurchaseReturnTab> {
  bool loading = true;
  List<_ReturnRow> all = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final db = await Db.instance();
      final rows = await db.query('purchase_returns', orderBy: 'id DESC');
      if (!mounted) return;
      setState(() {
        all = rows.map(_ReturnRow.new).toList();
        loading = false;
      });
    } catch (e) {
      debugPrint('purchase_return tab load error: $e');
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _cancel(_ReturnRow r) async {
    final me = AppSession.I.currentUser;
    if (!me!.can('action.invoice.edit')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('دسترسی ابطال سند برگشت برای شما مجاز نیست'),
        backgroundColor: Colors.red,
      ));
      return;
    }
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('ابطال سند برگشت ${toPersianDigits(r.number)}'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'دلیل ابطال (الزامی)',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                child: const Text('ابطال')),
          ],
        ),
      ),
    );
    if (reason == null || reason.trim().isEmpty) return;
    final err = await PurchaseReturnRepo.cancel(r.id, reason.trim(),
        userId: me.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(err ?? 'سند ابطال شد و همه اثرها با ردیف‌های معکوس برگشت'),
      backgroundColor: err != null ? Colors.red : null,
    ));
    _load();
  }

  Future<void> _print(_ReturnRow r) async {
    await DocPrintService.printDoc(
      context,
      docKey: 'purchase_return',
      docLabel: 'سند برگشت از خرید',
      suggestedName: 'purchase-return-${r.number}',
      build: (fmt, template) async {
        final doc = await PurchaseReturnDoc.load(r.id);
        // v3.6.5 (آیتم ۶) — اولویت فایل ورد ویرایش‌شده کاربر
        final docx = await DocPrintService.tryDocxRender(
          formKey: 'purchase_return',
          format: fmt,
          template: template,
          dataBuilder: () => PrintFormService.purchaseReturnData(doc: doc),
          items: PrintFormService.returnItemsRows(doc.items),
          itemColumns: const ['شرح', 'تعداد', 'مبلغ واحد', 'جمع', 'واحد'],
        );
        if (docx != null) return docx;
        return DocPrintResult(
            bytes: await ReturnPrintService.buildPurchaseBytes(
                doc: doc, format: fmt));
      },
      buildThermal: (fmt, template) async {
        final doc = await PurchaseReturnDoc.load(r.id);
        return await EscPosDocService.fromPurchaseReturn(doc, format: fmt);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final active = all.where((r) => !r.cancelled).toList();
    final cancelled = all.where((r) => r.cancelled).toList();
    final sumGoods = active.fold<int>(0, (s, r) => s + r.goods);
    final sumCash =
        active.where((r) => r.refundKind == 'cash').fold<int>(0, (s, r) => s + r.refund);
    return Column(children: [
      Wrap(spacing: 8, runSpacing: 6, children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.add_circle_outline, size: 17),
          label: const Text('ثبت برگشت از خرید'),
          onPressed: () async {
            final res = await Navigator.of(context).push<Map>(
                MaterialPageRoute(
                    builder: (_) => const PurchaseReturnFormPage()));
            if (res != null && mounted) {
              await showReturnSuccessDialog(context,
                  kind: 'purchase',
                  returnId: res['id'] as int,
                  number: '${res['number']}');
            }
            _load();
          },
        ),
        Chip(
            label: Text('تعداد: ${toPersianDigits('${active.length}')}',
                style: const TextStyle(fontSize: 11.5))),
        Chip(
            label: Text('ارزش برگشتی: ${money(sumGoods)} تومان',
                style: const TextStyle(fontSize: 11.5))),
        Chip(
            label: Text('وجه دریافتی نقدی: ${money(sumCash)} تومان',
                style: const TextStyle(fontSize: 11.5))),
        if (cancelled.isNotEmpty)
          Chip(
              label: Text('ابطالی: ${toPersianDigits('${cancelled.length}')}',
                  style: const TextStyle(fontSize: 11.5))),
      ]),
      AppText(
        'هر برگشت در یک تراکنش: خروج کالا از انبار + بدهکار حساب فروشنده + '
        'وجه برگشتی + وضعیت تسویه فاکتور خرید — ابطال با ردیف‌های معکوس.',
        style: TextStyle(
            fontSize: 11, color: Theme.of(context).colorScheme.outline),
      ),
      Expanded(
        child: all.isEmpty
            ? const Center(child: Text('سند برگشتی ثبت نشده است'))
            : SingleChildScrollView(
                child: DataTablePro<_ReturnRow>(
                  rows: all,
                  tableId: 'purchase_returns_v4',
                  searchIndex: (r) =>
                      '${r.number} ${r.party} ${shamsiDate(r.date)} ${r.reason}',
                  columns: [
                    ProColumn<_ReturnRow>(
                        label: 'شماره سند',
                        display: (r) => toPersianDigits(r.number),
                        width: 150),
                    ProColumn<_ReturnRow>(
                        label: 'فروشنده',
                        display: (r) => r.party,
                        width: 150,
                        filterable: true),
                    ProColumn<_ReturnRow>(
                        label: 'تاریخ',
                        display: (r) => shamsiDate(r.date),
                        width: 110),
                    ProColumn<_ReturnRow>(
                        label: 'ارزش اقلام',
                        display: (r) => money(r.goods),
                        numeric: (r) => r.goods,
                        width: 130),
                    ProColumn<_ReturnRow>(
                        label: 'وجه برگشتی',
                        display: (r) =>
                            r.refund > 0 ? money(r.refund) : 'اعتباری',
                        numeric: (r) => r.refund,
                        width: 130),
                    ProColumn<_ReturnRow>(
                        label: 'وضعیت',
                        display: (r) =>
                            r.cancelled ? 'ابطال‌شده' : 'فعال',
                        width: 100),
                    ProColumn<_ReturnRow>(
                        label: 'دلیل',
                        display: (r) => r.reason,
                        width: 160),
                  ],
                  rowAction: (r) => Wrap(spacing: 2, children: [
                    IconButton(
                      tooltip: 'چاپ / ذخیره PDF (A4/A5/فیش ۵۸/۸۰)',
                      icon: const Icon(Icons.print, size: 18),
                      onPressed: () => _print(r),
                    ),
                    IconButton(
                      tooltip: 'خروجی اکسل اقلام',
                      icon: const Icon(Icons.table_view, size: 18),
                      onPressed: () => exportReturnExcel(context,
                          kind: 'purchase', returnId: r.id),
                    ),
                    if (!r.cancelled)
                      IconButton(
                        tooltip: 'ابطال سند برگشت',
                        icon: const Icon(Icons.block,
                            color: Colors.orange, size: 18),
                        onPressed: () => _cancel(r),
                      ),
                  ]),
                ),
              ),
      ),
    ]);
  }
}
