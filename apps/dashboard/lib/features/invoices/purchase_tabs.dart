/// فاز ۷ (K-4) — تب‌های «خرید تسویه‌نشده» و «خرید تسویه‌شده» در صفحه فاکتورها
/// مطابق عکس «لیست خرید از فروشندگان»: نوار ابزار (بازه تاریخ شمسی | ثبت فاکتور جدید |
/// خروجی اکسل | چاپ PDF کل لیست) + سه ستون عملیات (چاپ PDF | اکسل | پرینت)
/// + کلیک سطر → مدیریت فاکتور: تسویه / اصلاح سند / تغییر گارانتی اقلام /
/// تغییر انبار ذخیره اقلام / حذف (با مجوز).
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import '../../core/services/export_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Uint8List;

import '../../core/db/db.dart';
import '../../core/repos.dart' show SettingsRepo;
import '../../core/repos_accounting.dart';
import '../../core/services/app_session.dart';
import '../../core/services/attach_service.dart';
import '../../core/services/pdf_service.dart';
import '../../core/services/print_form_service.dart';
import '../../core/services/shop_settings_service.dart';
import '../../core/services/xlsx_export_service.dart';
import '../../core/utils.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/data_table_pro.dart';
import '../../shared/widgets/list_page_pro.dart';
import '../../shared/widgets/perm.dart';
import '../accounting/purchase_page.dart' show NewPurchaseInvoiceDialog;

class PurchaseTabView extends StatefulWidget {
  /// true = تب «خرید تسویه‌شده» / false = تب «خرید تسویه‌نشده»
  final bool settled;
  const PurchaseTabView({super.key, required this.settled});

  @override
  State<PurchaseTabView> createState() => _PurchaseTabViewState();
}

class _PurchaseTabViewState extends State<PurchaseTabView> {
  bool loading = true;
  List<Map<String, Object?>> invoices = [];
  List<Map<String, Object?>> vendors = [];
  List<Map<String, Object?>> units = [];
  List<Map<String, Object?>> parts = [];
  List<Map<String, Object?>> cashboxes = [];
  List<Map<String, Object?>> banks = [];
  List<Map<String, Object?>> warehouses = [];
  DateTime? from;
  DateTime? to;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      final list = await AccountingRepo.purchaseInvoices(from: from, to: to);
      final v = await AccountingRepo.vendors();
      final u = await AccountingRepo.units();
      final pt =
          (await (await Db.instance()).query('parts', orderBy: 'name')).toList();
      final c = await AccountingRepo.cashboxes();
      final b = await AccountingRepo.bankAccounts();
      final w = await AccountingRepo.warehouses();
      if (!mounted) return;
      setState(() {
        invoices = list;
        vendors = v;
        units = u;
        parts = pt;
        cashboxes = c;
        banks = b;
        warehouses = w;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => loading = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  int _remaining(Map<String, Object?> r) =>
      ((r['total'] ?? 0) as num).toInt() -
      ((r['discount'] ?? 0) as num).toInt() -
      ((r['paid'] ?? 0) as num).toInt();

  bool _isSettled(Map<String, Object?> r) =>
      r['status'] == 'settled' || _remaining(r) <= 0;

  String _searchIdx(Map<String, Object?> r) =>
      '${r['number']} ${r['vendor_name']} ${shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now())}';

  // ═══ چاپ PDF / پرینت یک فاکتور ═══
  Future<void> _printPdf(Map<String, Object?> r,
      {required bool forPrint}) async {
    try {
      final id = r['id'] as int;
      final items = await AccountingRepo.purchaseItems(id);
      final heads = await AccountingRepo.overheads(id);
      final shop = await SettingsRepo.all();
      // فاز ۱۱ — اول با موتور قالب چاپ (قالب سفارشی یا پیش‌فرض خرید)
      try {
        final tplKey = widget.settled ? 'purchase_invoice' : 'purchase_pre';
        final path = await PrintFormService.buildForPurchase(
          formKey: tplKey,
          inv: r,
          items: items,
          overheads: heads,
          shop: shop,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(forPrint
              ? 'PDF با قالب «${PrintFormService.forms[tplKey]}» ساخته شد — در برنامه PDF گزینه Print را بزنید'
              : 'PDF با قالب «${PrintFormService.forms[tplKey]}» ذخیره شد: $path'),
        ));
        await ExportSaver.saveGenerated(context, path, 'purchase-invoice.pdf');
        return;
      } catch (_) {
        // خطا در قالب — به PDF سربرگ‌دار پیش‌فرض برمی‌گردیم
      }
      Uint8List? logoBytes;
      try {
        final b = await ShopSettingsService.bytesOf(ShopImage.logo);
        if (b != null && b.isNotEmpty) logoBytes = Uint8List.fromList(b);
      } catch (_) {}
      final path = await PdfService.buildPurchaseInvoicePdf(
        shop: shop,
        inv: r,
        items: items,
        overheads: heads,
        logoBytes: logoBytes,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(forPrint
            ? 'PDF برای پرینت ساخته شد — در پنجره برنامه PDF گزینه Print را بزنید'
            : 'PDF ذخیره شد: $path'),
      ));
      await ExportSaver.saveGenerated(context, path, 'purchase-invoice.pdf');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  // ═══ اکسل یک فاکتور (اقلام) — قانون سراسری ۶: دیالوگ ذخیره در دسکتاپ ═══
  Future<void> _rowExcel(Map<String, Object?> r) async {
    try {
      final id = r['id'] as int;
      final items = await AccountingRepo.purchaseItems(id);
      final heads = await AccountingRepo.overheads(id);
      final header = [
        'کالا', 'تعداد', 'واحد', 'فی واحد', 'فی کل', 'انبار مقصد', 'گارانتی'
      ];
      final rows = [
        for (final it in items)
          [
            '${it['name']}',
            '${it['qty']}',
            '${it['unit_name']}',
            '${(it['unit_cost'] ?? 0)}',
            '${((it['unit_cost'] ?? 0) as num).toInt() * ((it['qty'] ?? 1) as num).toInt()}',
            '${it['warehouse_name'] ?? 'انبار مرکزی'}',
            ((it['has_warranty'] ?? 0) == 1 ||
                    (it['has_warranty'] ?? false) == true)
                ? '${it['warranty_months']} ماه'
                : '-',
          ],
      ];
      final overheadSum =
          heads.fold<int>(0, (s, h) => s + ((h['amount'] ?? 0) as num).toInt());
      final sumRow = [
        'جمع اقلام', '', '',
        '${(r['total'] ?? 0)}',
        '${overheadSum > 0 ? 'سربار: $overheadSum' : ''}',
        'پرداخت‌شده: ${r['paid'] ?? 0}',
        'مانده: ${_remaining(r)}',
      ];
      final base = 'purchase-invoice-${r['number']}';
      final title = 'اقلام فاکتور خرید ${r['number']} — ${r['vendor_name']}';
      String path;
      if (!Platform.isAndroid && !Platform.isIOS) {
        final loc = await getSaveLocation(
          suggestedName:
              '$base-${DateTime.now().millisecondsSinceEpoch}.xlsx',
          acceptedTypeGroups: const [
            XTypeGroup(label: 'Excel', extensions: ['xlsx'])
          ],
        );
        if (loc == null) return; // کاربر لغو کرد
        final bytes = XlsxExportService.build(title, header, rows,
            sumRow: sumRow);
        await File(loc.path).writeAsBytes(bytes, flush: true);
        path = loc.path;
      } else {
        path = await saveXlsxReport(
            baseName: base, title: title, header: header, rows: rows, sumRow: sumRow);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('اکسل ذخیره شد: $path')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  // ═══ ثبت فاکتور خرید جدید ═══
  Future<void> _newInvoice() async {
    if (!PermGuard.edit(context, AppSession.I, 'page.orders',
        sectionLabel: 'ثبت فاکتور خرید')) return;
    if (vendors.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('اول از «تعاریف پایه ← فروشندگان» یک فروشنده ثبت کنید')));
      return;
    }
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: NewPurchaseInvoiceDialog(
          vendors: vendors,
          units: units,
          parts: parts,
          cashboxes: cashboxes,
          banks: banks,
          warehouses: warehouses,
        ),
      ),
    );
    if (result == true) _load();
  }

  // ═══ مدیریت فاکتور از کلیک سطر: تسویه/اصلاح/حذف/گارانتی/انبار ═══
  Future<void> _manage(Map<String, Object?> r) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: _ManageDialog(
          inv: r,
          warehouses: warehouses,
          onChanged: _load,
        ),
      ),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final rows =
        invoices.where((r) => _isSettled(r) == widget.settled).toList();
    final remainingSum =
        rows.fold<int>(0, (s, r) => s + _remaining(r));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 4, children: [
        Chip(
          label: AppText(
            '${toPersianDigits('${rows.length}')} فاکتور — جمع مانده: ${moneyToman(remainingSum)}',
            style: const TextStyle(fontSize: 11.5),
          ),
        ),
      ]),
      const SizedBox(height: 6),
      Expanded(
        child: ListPagePro<Map<String, Object?>>(
          rows: rows,
          tableId: widget.settled ? 'purchase_settled' : 'purchase_unsettled',
          searchIndex: _searchIdx,
          from: from,
          to: to,
          onRangeChanged: (f, t) {
            setState(() {
              from = f;
              to = t;
            });
            _load();
          },
          excelTitle:
              widget.settled ? 'خرید تسویه‌شده' : 'خرید تسویه‌نشده',
          excelBaseName:
              widget.settled ? 'purchase-settled' : 'purchase-unsettled',
          excelRows: (rows) => excelTable(
            ['شماره', 'فروشنده', 'تاریخ', 'مبلغ', 'تخفیف', 'سربار', 'پرداخت‌شده', 'مانده'],
            [
              for (final r in rows)
                [
                  '${r['number']}',
                  '${r['vendor_name']}',
                  shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now()),
                  '${(r['total'] ?? 0)}',
                  '${(r['discount'] ?? 0)}',
                  '${(r['overhead_total'] ?? 0)}',
                  '${(r['paid'] ?? 0)}',
                  '${_remaining(r)}',
                ],
            ],
            ['جمع', '', '',
              '${rows.fold<int>(0, (s, r) => s + ((r['total'] ?? 0) as num).toInt())}',
              '${rows.fold<int>(0, (s, r) => s + ((r['discount'] ?? 0) as num).toInt())}',
              '${rows.fold<int>(0, (s, r) => s + ((r['overhead_total'] ?? 0) as num).toInt())}',
              '${rows.fold<int>(0, (s, r) => s + ((r['paid'] ?? 0) as num).toInt())}',
              '${rows.fold<int>(0, (s, r) => s + _remaining(r))}'],
          ),
          actions: [
            FilledButton.icon(
              icon: const Icon(Icons.add, size: 17),
              label: const Text('ثبت فاکتور خرید جدید'),
              onPressed: _newInvoice,
            ),
          ],
          columns: [
            ProColumn(label: 'شماره',
                display: (r) => '${r['number']}', width: 110),
            ProColumn(label: 'فروشنده',
                display: (r) => '${r['vendor_name']}', width: 140),
            ProColumn(label: 'تاریخ',
                display: (r) =>
                    shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now()),
                width: 110),
            ProColumn(label: 'مبلغ',
                display: (r) => moneyToman((r['total'] ?? 0) as num),
                numeric: (r) => ((r['total'] ?? 0) as num).toInt(), width: 130),
            ProColumn(label: 'تخفیف',
                display: (r) => moneyToman((r['discount'] ?? 0) as num),
                numeric: (r) => ((r['discount'] ?? 0) as num).toInt(), width: 110),
            ProColumn(label: 'پرداخت‌شده',
                display: (r) => moneyToman((r['paid'] ?? 0) as num),
                numeric: (r) => ((r['paid'] ?? 0) as num).toInt(), width: 130),
            ProColumn(label: 'مانده',
                display: (r) => moneyToman(_remaining(r)),
                numeric: (r) => _remaining(r), width: 130),
          ],
          // ── سه ستون عملیات (K-4 — عکس «لیست خرید از فروشندگان») ──
          actionColumns: [
            ProActionColumn<Map<String, Object?>>(
              label: 'چاپ PDF',
              width: 62,
              builder: (r) => IconButton(
                tooltip: 'چاپ PDF با سربرگ فروشگاه',
                icon: const Icon(Icons.picture_as_pdf, size: 18),
                onPressed: () => _printPdf(r, forPrint: false),
              ),
            ),
            ProActionColumn<Map<String, Object?>>(
              label: 'اکسل',
              width: 52,
              builder: (r) => IconButton(
                tooltip: 'خروجی اکسل اقلام این فاکتور',
                icon: const Icon(Icons.table_view, size: 18),
                onPressed: () => _rowExcel(r),
              ),
            ),
            ProActionColumn<Map<String, Object?>>(
              label: 'پرینت',
              width: 52,
              builder: (r) => IconButton(
                tooltip: 'پرینت فاکتور خرید',
                icon: const Icon(Icons.print, size: 18),
                onPressed: () => _printPdf(r, forPrint: true),
              ),
            ),
          ],
          onRowTap: _manage,
          rowAction: (r) => IconButton(
            tooltip: 'مدیریت: تسویه / اصلاح / حذف / گارانتی و انبار اقلام',
            icon: const Icon(Icons.manage_accounts, size: 19),
            onPressed: () => _manage(r),
          ),
        ),
      ),
    ]);
  }
}

// ═══ دیالوگ مدیریت فاکتور خرید ═══
class _ManageDialog extends StatefulWidget {
  final Map<String, Object?> inv;
  final List<Map<String, Object?>> warehouses;
  final VoidCallback onChanged;
  const _ManageDialog({
    required this.inv,
    required this.warehouses,
    required this.onChanged,
  });
  @override
  State<_ManageDialog> createState() => _ManageDialogState();
}

class _ManageDialogState extends State<_ManageDialog> {
  List<Map<String, Object?>> items = [];

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  Future<void> _loadItems() async {
    final list = await AccountingRepo.purchaseItems(widget.inv['id'] as int);
    if (!mounted) return;
    setState(() => items = list);
  }

  int _remaining() =>
      ((widget.inv['total'] ?? 0) as num).toInt() -
      ((widget.inv['discount'] ?? 0) as num).toInt() -
      ((widget.inv['paid'] ?? 0) as num).toInt();

  String _msg(Object e) => '$e'.replaceFirst('Exception: ', '');

  // ── تسویه به فروشنده ──
  Future<void> _settle() async {
    if (!PermGuard.edit(context, AppSession.I, 'page.cashbox',
        sectionLabel: 'پرداخت به فروشنده')) return;
    final remaining = _remaining();
    if (remaining <= 0) return;
    final amount = TextEditingController(text: '$remaining');
    final fish = TextEditingController();
    String source = 'cashbox';
    int? sourceId;
    final cbs = await AccountingRepo.cashboxes();
    final bks = await AccountingRepo.bankAccounts();
    sourceId = cbs.isNotEmpty
        ? cbs.first['id'] as int
        : (bks.isNotEmpty ? bks.first['id'] as int : null);
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setD) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(
                'پرداخت به ${widget.inv['vendor_name']} — مانده ${moneyToman(remaining)}',
                style: const TextStyle(fontSize: 14.5)),
            content: SizedBox(
              width: 360,
              child: ListView(shrinkWrap: true, children: [
                TextField(controller: amount,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'مبلغ پرداخت (تومان)')),
                TextField(controller: fish,
                    decoration: const InputDecoration(
                        labelText: 'شماره فیش واریزی / سند')),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'cashbox', label: Text('صندوق')),
                    ButtonSegment(value: 'bank', label: Text('بانک')),
                  ],
                  selected: {source},
                  onSelectionChanged: (v) => setD(() {
                    source = v.first;
                    final list = source == 'bank' ? bks : cbs;
                    sourceId = list.isNotEmpty ? list.first['id'] as int : null;
                  }),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int?>(
                  initialValue: sourceId,
                  items: [
                    for (final s in source == 'bank' ? bks : cbs)
                      DropdownMenuItem(
                          value: s['id'] as int,
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                  '${s['name']} — موجودی: ${moneyToman((s['balance'] ?? 0) as num)}'))),
                  ],
                  onChanged: (v) => setD(() => sourceId = v),
                  decoration: const InputDecoration(
                      labelText: 'از کدام منبع پرداخت شود'),
                ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx2, false),
                  child: const Text('انصراف')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx2, true),
                  child: const Text('ثبت پرداخت')),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    final amt = int.tryParse(toEnglishDigits(amount.text)) ?? 0;
    if (amt <= 0) return;
    try {
      await AccountingService.payPurchaseInvoice(
        invoiceId: widget.inv['id'] as int,
        vendorId: widget.inv['vendor_id'] as int?,
        vendorName: '${widget.inv['vendor_name']}',
        amount: amt,
        source: source,
        sourceId: sourceId,
        fishNo: fish.text.trim(),
        date: DateTime.now(),
      );
      widget.onChanged();
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('پرداخت ثبت شد — دفتر فروشنده و منبع مالی همگام شد')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_msg(e))));
    }
  }

  // ── اصلاح سند (شماره/تاریخ/تخفیف/یادداشت) ──
  Future<void> _editMeta() async {
    if (!PermGuard.edit(context, AppSession.I, 'page.orders',
        sectionLabel: 'اصلاح فاکتور خرید')) return;
    final number =
        TextEditingController(text: '${widget.inv['number']}');
    final discount =
        TextEditingController(text: '${widget.inv['discount'] ?? 0}');
    final note = TextEditingController(text: '${widget.inv['note'] ?? ''}');
    DateTime date =
        DateTime.tryParse('${widget.inv['date']}') ?? DateTime.now();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setD) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text('اصلاح فاکتور خرید ${widget.inv['number']}',
                style: const TextStyle(fontSize: 15)),
            content: SizedBox(
              width: 360,
              child: ListView(shrinkWrap: true, children: [
                TextField(controller: number,
                    decoration: const InputDecoration(labelText: 'شماره فاکتور')),
                TextField(controller: discount,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'تخفیف (تومان) — دفتر فروشنده خودکار اصلاح می‌شود')),
                TextField(controller: note,
                    decoration: const InputDecoration(labelText: 'یادداشت')),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today, size: 16),
                  label: Text('تاریخ: ${shamsiDate(date)}'),
                  onPressed: () async {
                    final d = await showDatePicker(
                        context: ctx2,
                        initialDate: date,
                        firstDate: DateTime(2015),
                        lastDate: DateTime(2040));
                    if (d != null) setD(() => date = d);
                  },
                ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx2, false),
                  child: const Text('انصراف')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx2, true),
                  child: const Text('ذخیره')),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    try {
      await AccountingRepo.updatePurchaseInvoiceMeta(
        id: widget.inv['id'] as int,
        number: toEnglishDigits(number.text),
        date: date,
        discount: int.tryParse(toEnglishDigits(discount.text)) ?? 0,
        note: note.text.trim(),
        userId: AppSession.I.currentUser?.id,
      );
      widget.onChanged();
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('فاکتور اصلاح شد و در لاگ مدیر ثبت شد')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_msg(e))));
    }
  }

  // ── ویرایش گارانتی و انبار ذخیره یک قلم ──
  Future<void> _editItem(Map<String, Object?> it) async {
    final monthsCtrl =
        TextEditingController(text: '${it['warranty_months'] ?? 0}');
    bool hasW =
        (it['has_warranty'] ?? 0) == 1 || (it['has_warranty'] ?? false) == true;
    int? whId = it['warehouse_id'] as int?;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setD) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text('قلم «${it['name']}» — گارانتی و انبار ذخیره',
                style: const TextStyle(fontSize: 14.5)),
            content: SizedBox(
              width: 340,
              child: ListView(shrinkWrap: true, children: [
                SwitchListTile(
                  value: hasW,
                  onChanged: (v) => setD(() => hasW = v),
                  title: const Text('این قلم گارانتی دارد'),
                ),
                if (hasW)
                  TextField(controller: monthsCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'مدت گارانتی (ماه)')),
                const SizedBox(height: 8),
                DropdownButtonFormField<int?>(
                  initialValue: whId,
                  items: [
                    for (final w in widget.warehouses)
                      DropdownMenuItem(
                          value: w['id'] as int,
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('${w['name']}'))),
                  ],
                  onChanged: (v) => setD(() => whId = v),
                  decoration: const InputDecoration(
                      labelText:
                          'انبار ذخیره — گردش انبار همگام می‌شود'),
                ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx2, false),
                  child: const Text('انصراف')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx2, true),
                  child: const Text('ذخیره قلم')),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    try {
      await AccountingRepo.updatePurchaseItemFlags(
        itemId: it['id'] as int,
        invoiceId: widget.inv['id'] as int,
        hasWarranty: hasW,
        warrantyMonths:
            int.tryParse(toEnglishDigits(monthsCtrl.text)) ?? 0,
        warehouseId: whId,
        userId: AppSession.I.currentUser?.id,
      );
      await _loadItems();
      widget.onChanged();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('قلم ذخیره شد — گردش انبار و لاگ به‌روزرسانی شد')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_msg(e))));
    }
  }

  // ── حذف فاکتور خرید ──
  Future<void> _delete() async {
    if (!PermGuard.delete(context, AppSession.I, 'page.orders',
        sectionLabel: 'حذف فاکتور خرید')) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف فاکتور خرید',
              style: TextStyle(fontSize: 15)),
          content: Text(
              '«${widget.inv['number']}» حذف شود؟ گردش انبار و دفتر حساب فروشنده با این فاکتور اصلاح خودکار می‌شود.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف')),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حذف')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await AccountingRepo.deletePurchaseInvoice(widget.inv['id'] as int);
      widget.onChanged();
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('فاکتور خرید حذف شد')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_msg(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final inv = widget.inv;
    return AlertDialog(
      title: Text('مدیریت فاکتور خرید ${inv['number']}',
          style: const TextStyle(fontSize: 15)),
      content: SizedBox(
        width: 560,
        child: ListView(shrinkWrap: true, children: [
          Text(
              'فروشنده: ${inv['vendor_name']} | تاریخ: ${shamsiDate(DateTime.tryParse('${inv['date']}') ?? DateTime.now())} | '
              'مانده: ${moneyToman(_remaining())}',
              style: const TextStyle(fontSize: 12.5)),
          const SizedBox(height: 8),
          const Text('اقلام — برای ویرایش گارانتی/انبار روی قلم بزنید:',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
          for (final it in items)
            ListTile(
              dense: true,
              leading: const Icon(Icons.inventory_2, size: 18),
              title: Text(
                  '${it['name']} × ${toPersianDigits('${it['qty']}')} ${it['unit_name']}',
                  style: const TextStyle(fontSize: 12.5)),
              subtitle: Text(
                  'انبار: ${it['warehouse_name'] ?? 'انبار مرکزی'} | '
                  'گارانتی: ${((it['has_warranty'] ?? 0) == 1 || (it['has_warranty'] ?? false) == true) ? '${toPersianDigits('${it['warranty_months']}')} ماه' : 'ندارد'}',
                  style: const TextStyle(fontSize: 11.5)),
              trailing: IconButton(
                icon: const Icon(Icons.edit, size: 18),
                tooltip: 'ویرایش گارانتی و انبار ذخیره این قلم',
                onPressed: () => _editItem(it),
              ),
            ),
        ]),
      ),
      actions: [
        if (_remaining() > 0)
          FilledButton.icon(
            icon: const Icon(Icons.payments, size: 17),
            label: const Text('تسویه / پرداخت'),
            onPressed: _settle,
          ),
        OutlinedButton.icon(
          icon: const Icon(Icons.edit_note, size: 17),
          label: const Text('اصلاح سند'),
          onPressed: _editMeta,
        ),
        OutlinedButton.icon(
          icon: Icon(Icons.delete_outline,
              size: 17, color: Colors.red.shade400),
          label: const Text('حذف'),
          onPressed: _delete,
        ),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('بستن')),
      ],
    );
  }
}
