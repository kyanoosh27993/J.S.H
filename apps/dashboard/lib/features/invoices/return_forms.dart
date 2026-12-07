/// نسخه ۴ — فاز ۴: فرم ثبت «برگشت از فروش» و «برگشت از خرید»
/// انتخاب سند مرجع با جستجوی زنده، قلم‌به‌قلم با سقف تعداد فروخته/خریداری‌شده
/// (منهای برگشت‌های قبلی فعال)، دلیل الزامی، بازگشت وجه اعتباری/نقدی با
/// مقصد (صندوق/پوز/بانک) و فیش، تاریخ شمسی (قانون ۱۴) — پس از ثبت، دیالوگ
/// موفقیت با دکمه چاپ سند در ۴ فرمت (DocPrintService) و خروجی اکسل اقلام.
/// هسته مالی با SalesReturnRepo/PurchaseReturnRepo در یک تراکنش کامل می‌شود.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/db/db.dart';
import '../../core/models.dart';
import '../../core/repos.dart';
import '../../core/repos_accounting.dart';
import '../../core/repos_returns.dart';
import '../../core/services/app_session.dart';
import '../../shared/widgets/perm.dart';
import '../../core/services/doc_print_service.dart';
import '../../core/services/print_form_service.dart';
import '../../core/services/customer_signature_service.dart';
import '../../core/services/return_print_service.dart';
import '../../core/services/thermal_printer/escpos_doc_service.dart';
import '../../core/services/xlsx_export_service.dart';
import '../../core/utils.dart';
import '../../shared/widgets/shamsi_date_field.dart';

// ═══════════════════ انتخاب سند مرجع (جستجوی زنده) ═══════════════════

/// دیالوگ جستجوی فاکتور فروش قطعی فعال — خروجی ردیف invoices + اطلاعات سفارش
class _SalesInvoicePick {
  final Map<String, Object?> inv;
  final int ticketId;
  final String ticketCode;
  final int customerId;
  final String customerName;
  _SalesInvoicePick(this.inv, this.ticketId, this.ticketCode, this.customerId,
      this.customerName);
}

Future<_SalesInvoicePick?> _pickSalesInvoice(BuildContext context) async {
  final db = await Db.instance();
  final rows = await db.rawQuery('''
    SELECT i.id, i.number, i.total, i.discount, i.paid, i.returned, i.refunded,
           t.id AS ticket_id, t.code AS ticket_code, t.customer_id AS customer_id,
           COALESCE(c.name, '—') AS customer_name
    FROM invoices i
    JOIN tickets t ON t.id = i.ticket_id
    LEFT JOIN customers c ON c.id = t.customer_id
    WHERE i.kind = 'final' AND i.status = 'active'
    ORDER BY i.id DESC
  ''');
  if (!context.mounted) return null;
  String query = '';
  return showDialog<_SalesInvoicePick>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: StatefulBuilder(
        builder: (ctx, setD) {
          List<Map<String, Object?>> filtered() {
            if (query.trim().isEmpty) return rows;
            final q = query.trim().toLowerCase();
            return rows.where((r) {
              final s = '${r['number']} ${r['ticket_code']} ${r['customer_name']}'
                  .toLowerCase();
              return s.contains(q);
            }).toList();
        }

          return AlertDialog(
            title: const Text('انتخاب فاکتور فروش مرجع',
                style: TextStyle(fontSize: 15)),
            content: SizedBox(
              width: 480,
              height: 420,
              child: Column(children: [
                TextField(
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'جستجو: شماره سند / کد سفارش / نام مشتری',
                    prefixIcon: Icon(Icons.search, size: 20),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setD(() => query = v),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: filtered().isEmpty
                      ? const Center(child: Text('فاکتوری یافت نشد'))
                      : ListView.builder(
                          itemCount: filtered().length,
                          itemBuilder: (_, i) {
                            final r = filtered()[i];
                            final returned =
                                ((r['returned'] ?? 0) as num).toInt();
                            return ListTile(
                              dense: true,
                              leading: const Icon(Icons.receipt_long,
                                  size: 20),
                              title: Text(
                                  '${r['number']} — ${r['customer_name']}',
                                  style: const TextStyle(fontSize: 13)),
                              subtitle: Text(
                                  'سفارش ${r['ticket_code']} — جمع ${moneyToman(((r['total'] ?? 0) as num).toInt())}'
                                  '${returned > 0 ? ' — برگشتی ${moneyToman(returned)}' : ''}',
                                  style: const TextStyle(fontSize: 11.5)),
                              onTap: () => Navigator.pop(
                                  ctx,
                                  _SalesInvoicePick(
                                      r,
                                      (r['ticket_id'] ?? 0) as int,
                                      '${r['ticket_code']}',
                                      (r['customer_id'] ?? 0) as int,
                                      '${r['customer_name']}')),
                            );
                          },
                        ),
                ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('انصراف')),
            ],
          );
        },
      ),
    ),
  );
}

/// دیالوگ جستجوی فاکتور خرید فعال
Future<Map<String, Object?>?> _pickPurchaseInvoice(BuildContext context) async {
  final db = await Db.instance();
  final rows = await db.rawQuery('''
    SELECT id, number, vendor_id, vendor_name, total, discount, paid, returned, refunded, date
    FROM purchase_invoices
    WHERE (status IS NULL OR status != 'cancelled')
    ORDER BY id DESC
  ''');
  if (!context.mounted) return null;
  String query = '';
  return showDialog<Map<String, Object?>>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: StatefulBuilder(
        builder: (ctx, setD) {
          List<Map<String, Object?>> filtered() {
            if (query.trim().isEmpty) return rows;
            final q = query.trim().toLowerCase();
            return rows.where((r) {
              final s = '${r['number']} ${r['vendor_name']}'.toLowerCase();
              return s.contains(q);
            }).toList();
          }

          return AlertDialog(
            title: const Text('انتخاب فاکتور خرید مرجع',
                style: TextStyle(fontSize: 15)),
            content: SizedBox(
              width: 480,
              height: 420,
              child: Column(children: [
                TextField(
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'جستجو: شماره سند / نام فروشنده',
                    prefixIcon: Icon(Icons.search, size: 20),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setD(() => query = v),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: filtered().isEmpty
                      ? const Center(child: Text('فاکتوری یافت نشد'))
                      : ListView.builder(
                          itemCount: filtered().length,
                          itemBuilder: (_, i) {
                            final r = filtered()[i];
                            final returned =
                                ((r['returned'] ?? 0) as num).toInt();
                            return ListTile(
                              dense: true,
                              leading:
                                  const Icon(Icons.local_shipping, size: 20),
                              title: Text('${r['number']} — ${r['vendor_name']}',
                                  style: const TextStyle(fontSize: 13)),
                              subtitle: Text(
                                  '${shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now())} — جمع ${moneyToman(((r['total'] ?? 0) as num).toInt())}'
                                  '${returned > 0 ? ' — برگشتی ${moneyToman(returned)}' : ''}',
                                  style: const TextStyle(fontSize: 11.5)),
                              onTap: () => Navigator.pop(ctx, r),
                            );
                          },
                        ),
                ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('انصراف')),
            ],
          );
        },
      ),
    ),
  );
}

// ═══════════════════ مقصد بازگشت وجه ═══════════════════

class _RefundDest {
  String source = 'cashbox'; // cashbox | pos | bank
  int? sourceId;
  String sourceName = '';
  String fishNo = '';
}

Future<_RefundDest?> _editRefundDest(
    BuildContext context, _RefundDest initial) async {
  final dest = _RefundDest()
    ..source = initial.source
    ..sourceId = initial.sourceId
    ..sourceName = initial.sourceName
    ..fishNo = initial.fishNo;
  final fishCtrl = TextEditingController(text: initial.fishNo);
  // حساب‌های مقصد یک‌بار پیش از باز کردن دیالوگ بارگذاری می‌شود —
  // هیچ FutureBuilder بازسازی‌شونده در درون دیالوگ نیست.
  final cashboxes = await AccountingRepo.cashboxes();
  final banks = await AccountingRepo.bankAccounts();
  if (!context.mounted) return null;
  return showDialog<_RefundDest>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: StatefulBuilder(
        builder: (ctx, setD) {
          List<Map<String, Object?>> accountsOf(String src) =>
              src == 'bank' ? banks : cashboxes;
          return AlertDialog(
            title: const Text('مقصد بازگشت وجه', style: TextStyle(fontSize: 15)),
            content: SizedBox(
              width: 380,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'cashbox', label: Text('صندوق')),
                    ButtonSegment(value: 'pos', label: Text('پوز')),
                    ButtonSegment(value: 'bank', label: Text('بانک')),
                  ],
                  selected: {dest.source},
                  onSelectionChanged: (s) => setD(() {
                    dest.source = s.first;
                    dest.sourceId = null;
                    dest.sourceName = '';
                  }),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: dest.source == 'bank'
                        ? 'حساب بانکی'
                        : 'صندوق/کارخوان',
                    border: const OutlineInputBorder(),
                  ),
                  value: dest.sourceId,
                  items: [
                    for (final a in accountsOf(dest.source))
                      DropdownMenuItem(
                        value: a['id'] as int,
                        child: Text('${a['name']}',
                            style: const TextStyle(fontSize: 12.5)),
                      ),
                  ],
                  onChanged: (v) => setD(() {
                    dest.sourceId = v;
                    dest.sourceName = accountsOf(dest.source)
                        .firstWhere((a) => a['id'] == v,
                            orElse: () => {'name': ''})['name'] as String? ?? '';
                  }),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: fishCtrl,
                  decoration: const InputDecoration(
                    labelText: 'شماره فیش (اختیاری)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => dest.fishNo = v.trim(),
                ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('انصراف')),
              FilledButton(
                  onPressed: () {
                    dest.fishNo = fishCtrl.text.trim();
                    Navigator.pop(ctx, dest);
                  },
                  child: const Text('تایید')),
            ],
          );
        },
      ),
    ),
  );
}

// ═══════════════════ دیالوگ موفقیت با چاپ ═══════════════════

/// دیالوگ موفقیت ثبت برگشت با دکمه چاپ — توسط فراخواننده (سربرگ برگشت)
/// باز می‌شود تا context صفحه والد استفاده شود (نه صفحه بسته‌شده فرم).
Future<void> showReturnSuccessDialog(
  BuildContext context, {
  required String kind, // sales | purchase
  required int returnId,
  required String number,
}) async {
  await showDialog(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        icon: const Icon(Icons.check_circle, color: Colors.green, size: 40),
        title: Text('سند برگشت $number ثبت شد',
            style: const TextStyle(fontSize: 15)),
        content: const Text(
            'انبار، دفتر حساب، صندوق و مانده فاکتور مرجع به‌صورت خودکار و در یک '
            'تراکنش به‌روز شد. اکنون می‌توانید سند را در قالب دلخواه چاپ یا ذخیره کنید.',
            style: TextStyle(fontSize: 12.5, height: 1.8)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('بستن')),
          FilledButton.icon(
            icon: const Icon(Icons.print_rounded, size: 18),
            label: const Text('چاپ / ذخیره PDF سند برگشت'),
            onPressed: () async {
              Navigator.pop(ctx);
              await DocPrintService.printDoc(
                context,
                docKey: kind == 'sales' ? 'sales_return' : 'purchase_return',
                docLabel:
                    kind == 'sales' ? 'سند برگشت از فروش' : 'سند برگشت از خرید',
                suggestedName: 'return-$number',
                build: (fmt, template) async {
                  if (kind == 'sales') {
                    final doc = await SalesReturnDoc.load(returnId);
                    // v3.6.5 (آیتم ۶) — اولویت فایل ورد ویرایش‌شده کاربر
                    final docx = await DocPrintService.tryDocxRender(
                      formKey: 'sales_return',
                      format: fmt,
                      template: template,
                      dataBuilder: () =>
                          PrintFormService.salesReturnData(doc: doc),
                      items: PrintFormService.returnItemsRows(doc.items),
                      itemColumns: const ['شرح', 'تعداد', 'مبلغ واحد', 'جمع', 'واحد'],
                      signatureBytes: doc.ticket == null
                          ? null
                          : await CustomerSignatureService.bytesForTicket(
                              doc.ticket!),
                    );
                    if (docx != null) return docx;
                    return DocPrintResult(
                        bytes: await ReturnPrintService.buildSalesBytes(
                            doc: doc, format: fmt));
                  }
                  final doc = await PurchaseReturnDoc.load(returnId);
                  final docx2 = await DocPrintService.tryDocxRender(
                    formKey: 'purchase_return',
                    format: fmt,
                    template: template,
                    dataBuilder: () =>
                        PrintFormService.purchaseReturnData(doc: doc),
                    items: PrintFormService.returnItemsRows(doc.items),
                    itemColumns: const ['شرح', 'تعداد', 'مبلغ واحد', 'جمع', 'واحد'],
                  );
                  if (docx2 != null) return docx2;
                  return DocPrintResult(
                      bytes: await ReturnPrintService.buildPurchaseBytes(
                          doc: doc, format: fmt));
                },
                buildThermal: (fmt, template) async {
                  if (kind == 'sales') {
                    final doc = await SalesReturnDoc.load(returnId);
                    return await EscPosDocService.fromSalesReturn(doc,
                        format: fmt);
                  }
                  final doc = await PurchaseReturnDoc.load(returnId);
                  return await EscPosDocService.fromPurchaseReturn(doc,
                      format: fmt);
                },
              );
            },
          ),
        ],
      ),
    ),
  );
}

// ═══════════════════ فرم برگشت از فروش ═══════════════════

class SalesReturnFormPage extends StatefulWidget {
  const SalesReturnFormPage({super.key});
  @override
  State<SalesReturnFormPage> createState() => _SalesReturnFormPageState();
}

class _SalesReturnFormPageState extends State<SalesReturnFormPage> {
  _SalesInvoicePick? _pick;
  List<TicketItem> _soldItems = [];
  Map<int, int> _returnedBefore = {};
  final Map<int, int> _qty = {}; // ticketItemId → تعداد برگشت
  final _reasonCtrl = TextEditingController();
  final _refundCtrl = TextEditingController();
  DateTime _date = DateTime.now();
  String _refundKind = 'credit';
  _RefundDest _dest = _RefundDest();
  bool _busy = false;

  int get _goodsValue => _soldItems.fold<int>(
      0, (s, it) => s + (_qty[it.id] ?? 0) * it.price);
  int get _netPaid {
    if (_pick == null) return 0;
    final inv = _pick!.inv;
    final paid = ((inv['paid'] ?? 0) as num).toInt();
    final refunded = ((inv['refunded'] ?? 0) as num).toInt();
    return paid - refunded;
  }

  int _capOf(TicketItem it) {
    final before = _returnedBefore[it.id] ?? 0;
    return (it.qty - before).clamp(0, it.qty);
  }

  Future<void> _chooseInvoice() async {
    final pick = await _pickSalesInvoice(context);
    if (pick == null) return;
    setState(() {
      _busy = true;
      _pick = null;
      _soldItems = [];
      _qty.clear();
    });
    try {
      final ticketId = (pick.inv['ticket_id'] ?? pick.ticketId) as int;
      final items = await TicketItemRepo.byTicket(ticketId);
      final returned = await SalesReturnRepo.activeReturnedQtyByTicket(ticketId);
      if (!mounted) return;
      setState(() {
        _pick = pick;
        // فقط اقلام فیزیکی/خدماتی — تخفیف و خسارت برگشت کالا نیستند
        _soldItems =
            items.where((it) => it.type != 'discount' && it.type != 'damage').toList();
        _returnedBefore = returned;
        _qty.clear();
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('خطا در بارگذاری اقلام: $e'),
          backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _register() async {
    if (_pick == null) {
      _snack('ابتدا فاکتور فروش مرجع را انتخاب کنید');
      return;
    }
    final selected =
        _soldItems.where((it) => (_qty[it.id] ?? 0) > 0).toList();
    if (selected.isEmpty) {
      _snack('هیچ قلمی برای برگشت انتخاب نشده است');
      return;
    }
    if (_reasonCtrl.text.trim().isEmpty) {
      _snack('دلیل برگشت الزامی است');
      return;
    }
    if (_refundKind == 'cash') {
      final amt = int.tryParse(_refundCtrl.text.trim()) ?? -1;
      if (amt < 0) {
        _snack('مبلغ بازگشت وجه نقدی نامعتبر است');
        return;
      }
      if (_dest.sourceId == null) {
        _snack('مقصد بازگشت وجه (صندوق/پوز/بانک) را انتخاب کنید');
        return;
      }
    }
    final me = AppSession.I.currentUser;
    setState(() => _busy = true);
    try {
      final invId = (_pick!.inv['id'] ?? 0) as int;
      final ticketId = (_pick!.inv['ticket_id'] ?? 0) as int;
      // انبار هر قلم برگشتی = انبار حرکت فروش همان قطعه؛ نبود آن، انبار مرکزی
      // (inventory_moves.warehouse_id با NOT NULL — قانون همگام‌سازی انبار)
      final dbWh = await Db.instance();
      final centralWh = await AccountingRepo.defaultCentralWarehouse();
      final whOf = <int, int>{};
      for (final it in selected) {
        if (it.partId != null) {
          final mv = await dbWh.rawQuery(
              "SELECT warehouse_id FROM inventory_moves "
              "WHERE ref_kind='sale' AND ref_id=? AND part_id=? "
              'AND COALESCE(is_deleted,0)=0 ORDER BY id DESC LIMIT 1',
              [ticketId, it.partId]);
          whOf[it.id!] =
              ((mv.isNotEmpty ? mv.first['warehouse_id'] : null) as int?) ??
                  centralWh;
        }
      }
      final id = await SalesReturnRepo.create(
        ticketId: ticketId,
        invoiceId: invId,
        customerId: _pick!.customerId,
        customerName: _pick!.customerName,
        reason: _reasonCtrl.text.trim(),
        date: _date,
        refundKind: _refundKind,
        refundAmount:
            _refundKind == 'cash' ? (int.tryParse(_refundCtrl.text.trim()) ?? 0) : 0,
        refundSource: _dest.source,
        refundSourceId: _dest.sourceId,
        fishNo: _dest.fishNo,
        items: [
          for (final it in selected)
            SalesReturnItemInput(
              ticketItemId: it.id,
              partId: it.partId,
              name: it.description,
              qty: _qty[it.id]!,
              price: it.price,
              warehouseId: it.partId != null ? whOf[it.id!] : null,
              unitName: it.kind == 'part' ? 'عدد' : 'خدمت',
            ),
        ],
        userId: me?.id,
      );
      if (!mounted) return;
      final number =
          await _returnNumber('sales_returns', id);
      if (!mounted) return;
      Navigator.of(context).pop({'id': id, 'number': number});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('ثبت برگشت ناموفق: $e'),
          backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String> _returnNumber(String table, int id) async {
    final db = await Db.instance();
    final r = await db.query(table,
        columns: ['number'], where: 'id = ?', whereArgs: [id], limit: 1);
    return '${r.isNotEmpty ? r.first['number'] ?? '' : ''}';
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    // RBAC-003 (v3.6.1) — گارد عمق مسیر fail-closed: بدون نشست هم انکار است
    // (قبلاً کاربر بدون نشست از این گارد عبور می‌کرد — بای‌پس null)
    final _me = AppSession.I.currentUser;
    final _denied = _me == null ||
        !(_me.isAdmin || _me.canView('invoices') || _me.can('page.invoices'));
    if (_denied) {
      return const DeniedAccessPage(label: 'فرم برگشت از فروش');
    }
    final refundCap = _goodsValue < _netPaid ? _goodsValue : _netPaid;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('ثبت برگشت از فروش')),
        body: _busy && _pick == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  // ── انتخاب سند مرجع ──
                  Row(children: [
                    Expanded(
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'فاکتور فروش مرجع',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        child: Text(
                          _pick == null
                              ? '— انتخاب کنید —'
                              : '${_pick!.inv['number']} — ${_pick!.customerName} (سفارش ${_pick!.ticketCode})',
                          style: TextStyle(
                              fontSize: 13,
                              color: _pick == null
                                  ? Theme.of(context).hintColor
                                  : null),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.search, size: 18),
                      label: const Text('انتخاب فاکتور'),
                      onPressed: _busy ? null : _chooseInvoice,
                    ),
                  ]),
                  const SizedBox(height: 12),
                  // ── اقلام فروخته‌شده با سقف برگشت ──
                  Text('اقلام فروخته‌شده (سقف برگشت = فروخته‌شده منهای برگشتی قبلی)',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 6),
                  if (_pick != null && _soldItems.isEmpty)
                    const Text('این سفارش قلم قابل برگشتی ندارد',
                        style: TextStyle(fontSize: 12.5)),
                  for (final it in _soldItems)
                    _itemRow(it, _capOf(it)),
                  if (_pick != null && _soldItems.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                          'ارزش اقلام برگشتی: ${moneyToman(_goodsValue)}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12.5)),
                    ),
                  ],
                  const Divider(height: 20),
                  // ── بازگشت وجه ──
                  Text('بازگشت وجه',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'credit', label: Text('اعتباری به حساب مشتری')),
                      ButtonSegment(value: 'cash', label: Text('بازگشت نقدی')),
                    ],
                    selected: {_refundKind},
                    onSelectionChanged: (s) => setState(() {
                      _refundKind = s.first;
                      if (_refundKind == 'cash') {
                        // پیش‌فرض: کل ارزش اقلام برگشتی تا سقف مجاز
                        _refundCtrl.text =
                            '${refundCap > 0 ? refundCap : ''}';
                      } else {
                        _refundCtrl.clear();
                      }
                    }),
                  ),
                  if (_refundKind == 'cash') ...[
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: TextFormField(
                          controller: _refundCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          decoration: InputDecoration(
                            labelText:
                                'مبلغ بازگشت نقدی (سقف: ${moneyToman(refundCap)})',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.account_balance, size: 18),
                        label: Text(_dest.sourceId == null
                            ? 'مقصد وجه'
                            : '${_dest.source == 'bank' ? 'بانک' : 'صندوق/پوز'}${_dest.sourceName.isNotEmpty ? ': ${_dest.sourceName}' : ''}'),
                        onPressed: () async {
                          final d = await _editRefundDest(context, _dest);
                          if (d != null) setState(() => _dest = d);
                        },
                      ),
                    ]),
                    const SizedBox(height: 6),
                    Text('توضیح: مبلغ نقدی از صندوق/پوز/بانک انتخابی خارج و به '
                        'فاکتور به‌عنوان «بازگشتی» ثبت می‌شود؛ مابقی به حساب '
                        'مشتری اعتباری می‌شود.',
                        style: TextStyle(
                            fontSize: 11,
                            color: Theme.of(context).colorScheme.outline)),
                  ],
                  const Divider(height: 20),
                  // ── تاریخ + دلیل ──
                  ShamsiDateField(
                    label: 'تاریخ سند برگشت',
                    initial: _date,
                    onChanged: (d) {
                      if (d != null) setState(() => _date = d);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _reasonCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'دلیل برگشت (الزامی)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    icon: const Icon(Icons.undo_rounded, size: 18),
                    label: const Text('ثبت برگشت از فروش'),
                    onPressed: _busy ? null : _register,
                  ),
                  const SizedBox(height: 24),
                ],
              ),
      ),
    );
  }

  Widget _itemRow(TicketItem it, int cap) {
    final q = _qty[it.id] ?? 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Expanded(
          child: Text('${it.description} — ${moneyToman(it.price)}',
              style: const TextStyle(fontSize: 12.5),
              overflow: TextOverflow.ellipsis),
        ),
        Text('فروخته: ${toPersianDigits('${it.qty}')}',
            style: TextStyle(
                fontSize: 11, color: Theme.of(context).colorScheme.outline)),
        const SizedBox(width: 8),
        Text(
            'سقف برگشت: ${toPersianDigits('$cap')}',
            style: TextStyle(
                fontSize: 11,
                color: cap == 0
                    ? Theme.of(context).colorScheme.outline
                    : Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.bold)),
        const SizedBox(width: 8),
        // شرینک‌توفیت — کنترل تعداد در عرض کم هم سرریز نمی‌کند
        SizedBox(
          width: 118,
          child: Row(children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.remove_circle_outline, size: 18),
              onPressed: q <= 0
                  ? null
                  : () => setState(() => _qty[it.id!] = q - 1),
            ),
            Text(toPersianDigits('$q'),
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.bold)),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.add_circle_outline, size: 18),
              onPressed: q >= cap
                  ? null
                  : () => setState(() => _qty[it.id!] = q + 1),
            ),
          ]),
        ),
      ]),
    );
  }
}

// ═══════════════════ فرم برگشت از خرید ═══════════════════

class PurchaseReturnFormPage extends StatefulWidget {
  const PurchaseReturnFormPage({super.key});
  @override
  State<PurchaseReturnFormPage> createState() =>
      _PurchaseReturnFormPageState();
}

class _PurchaseReturnFormPageState extends State<PurchaseReturnFormPage> {
  Map<String, Object?>? _inv;
  List<Map<String, Object?>> _items = [];
  Map<int, int> _returnedBefore = {};
  final Map<int, int> _qty = {}; // purchase_item id → تعداد
  final _reasonCtrl = TextEditingController();
  final _refundCtrl = TextEditingController();
  DateTime _date = DateTime.now();
  String _refundKind = 'credit';
  _RefundDest _dest = _RefundDest();
  bool _busy = false;

  int get _goodsValue {
    if (_inv == null) return 0;
    return _items.fold<int>(
        0,
        (s, it) =>
            s +
            (_qty[(it['id'] as int)] ?? 0) *
                ((it['unit_cost'] ?? 0) as num).toInt());
  }

  int get _netPaid {
    if (_inv == null) return 0;
    final paid = ((_inv!['paid'] ?? 0) as num).toInt();
    final refunded = ((_inv!['refunded'] ?? 0) as num).toInt();
    return paid - refunded;
  }

  int _capOf(Map<String, Object?> it) {
    final id = it['id'] as int;
    final purchased = ((it['qty'] ?? 1) as num).toInt();
    final before = _returnedBefore[id] ?? 0;
    return (purchased - before).clamp(0, purchased);
  }

  Future<void> _chooseInvoice() async {
    final inv = await _pickPurchaseInvoice(context);
    if (inv == null) return;
    setState(() {
      _busy = true;
      _inv = null;
      _items = [];
      _qty.clear();
    });
    try {
      final db = await Db.instance();
      final items = await db.query('purchase_items',
          where: 'invoice_id = ?', whereArgs: [inv['id']], orderBy: 'id');
      final returned =
          await PurchaseReturnRepo.activeReturnedQtyByInvoice(inv['id'] as int);
      if (!mounted) return;
      setState(() {
        _inv = inv;
        _items = items;
        _returnedBefore = returned;
        _qty.clear();
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('خطا در بارگذاری اقلام: $e'),
          backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _register() async {
    if (_inv == null) {
      _snack('ابتدا فاکتور خرید مرجع را انتخاب کنید');
      return;
    }
    final selected =
        _items.where((it) => (_qty[it['id'] as int] ?? 0) > 0).toList();
    if (selected.isEmpty) {
      _snack('هیچ قلمی برای برگشت انتخاب نشده است');
      return;
    }
    if (_reasonCtrl.text.trim().isEmpty) {
      _snack('دلیل برگشت الزامی است');
      return;
    }
    if (_refundKind == 'cash') {
      final amt = int.tryParse(_refundCtrl.text.trim()) ?? -1;
      if (amt < 0) {
        _snack('مبلغ بازگشت وجه نقدی نامعتبر است');
        return;
      }
      if (_dest.sourceId == null) {
        _snack('مقصد بازگشت وجه (صندوق/پوز/بانک) را انتخاب کنید');
        return;
      }
    }
    final me = AppSession.I.currentUser;
    setState(() => _busy = true);
    try {
      // انبار مقصد هر قلم برگشتی از خود قلم خرید؛ نبود آن، انبار مرکزی
      final centralWh = await AccountingRepo.defaultCentralWarehouse();
      final id = await PurchaseReturnRepo.create(
        invoiceId: _inv!['id'] as int,
        vendorId: _inv!['vendor_id'] as int?,
        vendorName: '${_inv!['vendor_name'] ?? ''}',
        reason: _reasonCtrl.text.trim(),
        date: _date,
        refundKind: _refundKind,
        refundAmount:
            _refundKind == 'cash' ? (int.tryParse(_refundCtrl.text.trim()) ?? 0) : 0,
        refundSource: _dest.source,
        refundSourceId: _dest.sourceId,
        fishNo: _dest.fishNo,
        items: [
          for (final it in selected)
            PurchaseReturnItemInput(
              purchaseItemId: it['id'] as int,
              partId: it['part_id'] as int?,
              name: '${it['name']}',
              qty: _qty[it['id'] as int]!,
              price: ((it['unit_cost'] ?? 0) as num).toInt(),
              warehouseId:
                  (it['warehouse_id'] as int?) ?? centralWh,
              unitName: '${it['unit_name'] ?? 'عدد'}',
            ),
        ],
        userId: me?.id,
      );
      if (!mounted) return;
      final number = await _returnNumber('purchase_returns', id);
      if (!mounted) return;
      Navigator.of(context).pop({'id': id, 'number': number});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('ثبت برگشت ناموفق: $e'),
          backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String> _returnNumber(String table, int id) async {
    final db = await Db.instance();
    final r = await db.query(table,
        columns: ['number'], where: 'id = ?', whereArgs: [id], limit: 1);
    return '${r.isNotEmpty ? r.first['number'] ?? '' : ''}';
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    // RBAC-003 (v3.6.1) — گارد عمق مسیر fail-closed: بدون نشست هم انکار است
    final _me = AppSession.I.currentUser;
    final _denied = _me == null ||
        !(_me.isAdmin || _me.canView('purchase') || _me.can('page.purchase'));
    if (_denied) {
      return const DeniedAccessPage(label: 'فرم برگشت از خرید');
    }
    final refundCap = _goodsValue < _netPaid ? _goodsValue : _netPaid;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('ثبت برگشت از خرید')),
        body: _busy && _inv == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Row(children: [
                    Expanded(
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'فاکتور خرید مرجع',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        child: Text(
                          _inv == null
                              ? '— انتخاب کنید —'
                              : '${_inv!['number']} — ${_inv!['vendor_name']}',
                          style: TextStyle(
                              fontSize: 13,
                              color: _inv == null
                                  ? Theme.of(context).hintColor
                                  : null),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.search, size: 18),
                      label: const Text('انتخاب فاکتور'),
                      onPressed: _busy ? null : _chooseInvoice,
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Text('اقلام خریداری‌شده (سقف برگشت = خریداری‌شده منهای برگشتی قبلی)',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 6),
                  if (_inv != null && _items.isEmpty)
                    const Text('این فاکتور قلمی ندارد',
                        style: TextStyle(fontSize: 12.5)),
                  for (final it in _items)
                    _itemRow(it, _capOf(it)),
                  if (_inv != null && _items.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                          'ارزش اقلام برگشتی: ${moneyToman(_goodsValue)}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12.5)),
                    ),
                  ],
                  const Divider(height: 20),
                  Text('بازگشت وجه از فروشنده',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'credit', label: Text('اعتباری به حساب فروشنده')),
                      ButtonSegment(value: 'cash', label: Text('دریافت نقدی')),
                    ],
                    selected: {_refundKind},
                    onSelectionChanged: (s) => setState(() {
                      _refundKind = s.first;
                      if (_refundKind == 'cash') {
                        _refundCtrl.text =
                            '${refundCap > 0 ? refundCap : ''}';
                      } else {
                        _refundCtrl.clear();
                      }
                    }),
                  ),
                  if (_refundKind == 'cash') ...[
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: TextFormField(
                          controller: _refundCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          decoration: InputDecoration(
                            labelText:
                                'مبلغ دریافتی نقدی از فروشنده (سقف: ${moneyToman(refundCap)})',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.account_balance, size: 18),
                        label: Text(_dest.sourceId == null
                            ? 'مقصد وجه'
                            : '${_dest.source == 'bank' ? 'بانک' : 'صندوق/پوز'}${_dest.sourceName.isNotEmpty ? ': ${_dest.sourceName}' : ''}'),
                        onPressed: () async {
                          final d = await _editRefundDest(context, _dest);
                          if (d != null) setState(() => _dest = d);
                        },
                      ),
                    ]),
                    const SizedBox(height: 6),
                    Text('توضیح: وجه دریافتی از فروشنده به صندوق/پوز/بانک انتخابی '
                        'وارد و روی فاکتور «برگشتی» ثبت می‌شود؛ مابقی به حساب '
                        'فروشنده اعتباری می‌شود.',
                        style: TextStyle(
                            fontSize: 11,
                            color: Theme.of(context).colorScheme.outline)),
                  ],
                  const Divider(height: 20),
                  ShamsiDateField(
                    label: 'تاریخ سند برگشت',
                    initial: _date,
                    onChanged: (d) {
                      if (d != null) setState(() => _date = d);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _reasonCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'دلیل برگشت (الزامی)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    icon: const Icon(Icons.undo_rounded, size: 18),
                    label: const Text('ثبت برگشت از خرید'),
                    onPressed: _busy ? null : _register,
                  ),
                  const SizedBox(height: 24),
                ],
              ),
      ),
    );
  }

  Widget _itemRow(Map<String, Object?> it, int cap) {
    final id = it['id'] as int;
    final q = _qty[id] ?? 0;
    final cost = ((it['unit_cost'] ?? 0) as num).toInt();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Expanded(
          child: Text('${it['name']} — ${moneyToman(cost)}',
              style: const TextStyle(fontSize: 12.5),
              overflow: TextOverflow.ellipsis),
        ),
        Text('خریداری: ${toPersianDigits('${it['qty'] ?? 1}')}',
            style: TextStyle(
                fontSize: 11, color: Theme.of(context).colorScheme.outline)),
        const SizedBox(width: 8),
        Text('سقف برگشت: ${toPersianDigits('$cap')}',
            style: TextStyle(
                fontSize: 11,
                color: cap == 0
                    ? Theme.of(context).colorScheme.outline
                    : Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.bold)),
        const SizedBox(width: 8),
        SizedBox(
          width: 118,
          child: Row(children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.remove_circle_outline, size: 18),
              onPressed: q <= 0
                  ? null
                  : () => setState(() => _qty[id] = q - 1),
            ),
            Text(toPersianDigits('$q'),
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.bold)),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.add_circle_outline, size: 18),
              onPressed: q >= cap
                  ? null
                  : () => setState(() => _qty[id] = q + 1),
            ),
          ]),
        ),
      ]),
    );
  }
}

// ═══════════════════ خروجی اکسل اقلام سند برگشت ═══════════════════

/// خروجی اکسل اقلام یک سند برگشت — قانون ۶ (دیالوگ ذخیره)
Future<void> exportReturnExcel(BuildContext context,
    {required String kind, required int returnId}) async {
  final mess = ScaffoldMessenger.of(context);
  try {
    final db = await Db.instance();
    final table = kind == 'sales' ? 'sales_returns' : 'purchase_returns';
    final itemsTable =
        kind == 'sales' ? 'sales_return_items' : 'purchase_return_items';
    final head = (await db
            .query(table, where: 'id = ?', whereArgs: [returnId], limit: 1))
        .first;
    final items = await db.query(itemsTable,
        where: 'return_id = ?', whereArgs: [returnId], orderBy: 'id');
    final number = '${head['number'] ?? ''}';
    final rows = [
      for (final it in items)
        [
          '${it['name'] ?? ''}',
          '${((it['qty'] ?? 1) as num).toInt()}',
          '${((it['unit_name'] ?? 'عدد'))}',
          '${((it['price'] ?? 0) as num).toInt()}',
          '${((it['qty'] ?? 1) as num).toInt() * ((it['price'] ?? 0) as num).toInt()}',
        ],
    ];
    final goods = ((head['goods_amount'] ?? 0) as num).toInt();
    await saveXlsxReport(
      baseName: kind == 'sales' ? 'sales-return' : 'purchase-return',
      title: 'اقلام سند برگشت $number',
      header: const ['شرح کالا', 'تعداد', 'واحد', 'بهای واحد', 'جمع'],
      rows: rows,
      sumRow: [
        'جمع',
        '${items.fold<int>(0, (s, it) => s + ((it['qty'] ?? 1) as num).toInt())}',
        '',
        '',
        '$goods',
      ],
    );
  } catch (e) {
    mess.showSnackBar(SnackBar(
        content: Text('خطا در خروجی اکسل: $e'),
        backgroundColor: Colors.red));
  }
}
