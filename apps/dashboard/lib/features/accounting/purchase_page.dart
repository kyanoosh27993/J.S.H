/// فاکتور خرید (نسخه ۰.۱۵ — فاز ۴) — لیست + ثبت + هزینه سربار + پرداخت
/// حسابداری خودکار: بستانکار شدن فروشنده، ورود کالا به انبار، بهای تمام‌شده
library;

import 'package:flutter/material.dart';

import '../../core/db/db.dart';
import '../../core/services/app_session.dart';
import '../../shared/widgets/perm.dart';
import '../../core/repos_accounting.dart';
import '../../core/services/sync_service.dart' show SyncService;
import '../../core/services/supervisor_service.dart' show AuditRepo;
import '../../core/utils.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/data_table_pro.dart';
import '../../shared/widgets/list_page_pro.dart';

class PurchasePage extends StatefulWidget {
  const PurchasePage({super.key});
  @override
  State<PurchasePage> createState() => _PurchasePageState();
}

class _PurchasePageState extends State<PurchasePage> {
  // RT-002 (v3.6.1) — ضدف دوبار-زنی ثبت عملیات مالی
  bool _submitting = false;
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

  String _searchIdx(Map<String, Object?> r) =>
      '${r['number']} ${r['vendor_name']} ${shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now())}';

  // ═══ فرم ثبت فاکتور خرید جدید ═══
  Future<void> _newInvoice() async {
    if (!PermGuard.edit(context, AppSession.I, 'page.orders',
        sectionLabel: 'ثبت فاکتور خرید')) return;
    if (vendors.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('اول از «تعاریف پایه ← فروشندگان» یک فروشنده ثبت کنید')));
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

  // ═══ دیالوگ هزینه سربار ═══
  Future<void> _addOverhead(Map<String, Object?> inv) async {
    if (!PermGuard.edit(context, AppSession.I, 'page.orders',
        sectionLabel: 'ثبت سربار خرید')) return;
    final title = TextEditingController();
    final amount = TextEditingController();
    final payee = TextEditingController(text: '${inv['vendor_name']}');
    final fish = TextEditingController();
    String source = 'cashbox';
    int? sourceId = cashboxes.isNotEmpty
        ? cashboxes.first['id'] as int
        : (banks.isNotEmpty ? banks.first['id'] as int : null);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setD) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text('هزینه سربار — فاکتور ${inv['number']}',
                style: const TextStyle(fontSize: 15)),
            content: SizedBox(
              width: 380,
              child: ListView(shrinkWrap: true, children: [
                TextField(controller: title,
                    decoration: const InputDecoration(
                        labelText: 'عنوان هزینه (حمل، بارگیری، پست…)')),
                TextField(controller: amount,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'مبلغ (تومان)')),
                TextField(controller: payee,
                    decoration: const InputDecoration(
                        labelText: 'پرداخت به چه کسی')),
                TextField(controller: fish,
                    decoration: const InputDecoration(
                        labelText: 'شماره فیش / سند پرداخت')),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'cashbox', label: Text('صندوق')),
                    ButtonSegment(value: 'bank', label: Text('بانک')),
                  ],
                  selected: {source},
                  onSelectionChanged: (v) => setD(() {
                    source = v.first;
                    final list = source == 'bank' ? banks : cashboxes;
                    sourceId = list.isNotEmpty ? list.first['id'] as int : null;
                  }),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int?>(
                  initialValue: sourceId,
                  items: [
                    for (final s in source == 'bank' ? banks : cashboxes)
                      DropdownMenuItem(
                          value: s['id'] as int,
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                  '${s['name']} — موجودی: ${moneyToman((s['balance'] ?? 0) as num)}'))),
                  ],
                  onChanged: (v) => setD(() => sourceId = v),
                  decoration: const InputDecoration(
                      labelText: 'پرداخت از کدام منبع'),
                ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx2, false),
                  child: const Text('انصراف')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx2, true),
                  child: const Text('ثبت هزینه')),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    final amt = int.tryParse(toEnglishDigits(amount.text)) ?? 0;
    if (title.text.trim().isEmpty || amt <= 0) return;
    final srcList = source == 'bank' ? banks : cashboxes;
    String srcName = source == 'bank' ? 'بانک' : 'صندوق';
    for (final s in srcList) {
      if (s['id'] == sourceId) {
        srcName = '${s['name']}';
        break;
      }
    }
    if (_submitting) return; // RT-002 — دوبار-زنی بی‌اثر
    _submitting = true;
    try {
      await AccountingService.addOverhead(
        invoiceId: inv['id'] as int,
        title: title.text.trim(),
        amount: amt,
        payFrom: source,
        sourceId: sourceId,
        sourceName: srcName,
        payee: payee.text.trim(),
        date: DateTime.now(),
        fishNo: fish.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'سربار ثبت شد — بهای تمام‌شده اقلام به‌صورت خودکار بازمحاسبه شد')));
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    } finally {
      _submitting = false; // RT-002 — آزادسازی قفل
    }
  }

  // ═══ دیالوگ پرداخت به فروشنده ═══
  Future<void> _pay(Map<String, Object?> inv) async {
    if (!PermGuard.edit(context, AppSession.I, 'page.cashbox',
        sectionLabel: 'پرداخت به فروشنده')) return;
    final remaining = _remaining(inv);
    if (remaining <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('این فاکتور کامل تسویه شده است')));
      return;
    }
    final amount = TextEditingController(text: '$remaining');
    final fish = TextEditingController();
    String source = 'cashbox';
    int? sourceId = cashboxes.isNotEmpty
        ? cashboxes.first['id'] as int
        : (banks.isNotEmpty ? banks.first['id'] as int : null);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setD) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(
                'پرداخت به ${inv['vendor_name']} — مانده ${moneyToman(remaining)}',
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
                    final list = source == 'bank' ? banks : cashboxes;
                    sourceId = list.isNotEmpty ? list.first['id'] as int : null;
                  }),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int?>(
                  initialValue: sourceId,
                  items: [
                    for (final s in source == 'bank' ? banks : cashboxes)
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
    if (_submitting) return; // RT-002 — دوبار-زنی بی‌اثر
    _submitting = true;
    try {
      await AccountingService.payPurchaseInvoice(
        invoiceId: inv['id'] as int,
        vendorId: inv['vendor_id'] as int?,
        vendorName: '${inv['vendor_name']}',
        amount: amt,
        source: source,
        sourceId: sourceId,
        fishNo: fish.text.trim(),
        date: DateTime.now(),
        clientUuid: SyncService.newClientUuid(), // RT-002 — ایده‌مپوتنت
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'پرداخت ثبت شد — حساب فروشنده و موجودی منبع به‌صورت خودکار همگام شد')));
      _load();
    } catch (e) {
      _submitting = false;
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  // ═══ جزئیات فاکتور (اقلام + سربار + گارانتی) ═══
  Future<void> _details(Map<String, Object?> inv) async {
    final id = inv['id'] as int;
    final items = await AccountingRepo.purchaseItems(id);
    final heads = await AccountingRepo.overheads(id);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('جزئیات فاکتور خرید ${inv['number']}',
              style: const TextStyle(fontSize: 15)),
          content: SizedBox(
            width: 560,
            child: ListView(shrinkWrap: true, children: [
              Text(
                  'فروشنده: ${inv['vendor_name']} | تاریخ: ${shamsiDate(DateTime.tryParse('${inv['date']}') ?? DateTime.now())}',
                  style: const TextStyle(fontSize: 12.5)),
              const SizedBox(height: 8),
              DataTable(
                columnSpacing: 12,
                headingTextStyle:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                dataTextStyle: const TextStyle(fontSize: 12),
                columns: const [
                  DataColumn(label: Text('کالا')),
                  DataColumn(label: Text('تعداد'), numeric: true),
                  DataColumn(label: Text('واحد')),
                  DataColumn(label: Text('بای واحد'), numeric: true),
                  DataColumn(label: Text('بای تمام‌شده'), numeric: true),
                  DataColumn(label: Text('انبار مقصد')),
                  DataColumn(label: Text('گارانتی')),
                ],
                rows: [
                  for (final it in items)
                    DataRow(cells: [
                      DataCell(Text('${it['name']}')),
                      DataCell(Text(toPersianDigits('${it['qty']}'))),
                      DataCell(Text('${it['unit_name']}')),
                      DataCell(Text(moneyToman((it['unit_cost'] ?? 0) as num))),
                      DataCell(Text(moneyToman((it['cost_price'] ?? 0) as num))),
                      DataCell(FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('${it['warehouse_name'] ?? 'انبار مرکزی'}'))),
                      DataCell(Text(
                          (it['has_warranty'] == 1 || it['has_warranty'] == true)
                              ? '${toPersianDigits('${it['warranty_months']}')} ماه'
                              : '—')),
                    ]),
                ],
              ),
              if (heads.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text('هزینه‌های سربار:',
                    style: TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13)),
                for (final h in heads)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.local_shipping, size: 18),
                    title: Text('${h['title']} — ${moneyToman((h['amount'] ?? 0) as num)}',
                        style: const TextStyle(fontSize: 12.5)),
                    subtitle: Text(
                        'پرداخت به ${h['payee']} از ${h['source_name']} | فیش: ${h['fish_no']}',
                        style: const TextStyle(fontSize: 11.5)),
                  ),
              ],
              const SizedBox(height: 6),
              Text(
                  'جمع: ${moneyToman((inv['total'] ?? 0) as num)} | تخفیف: ${moneyToman((inv['discount'] ?? 0) as num)} | '
                  'سربار: ${moneyToman((inv['overhead_total'] ?? 0) as num)} | پرداخت‌شده: ${moneyToman((inv['paid'] ?? 0) as num)}',
                  style: const TextStyle(fontSize: 12.5)),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('بستن')),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // v3.5 (فاز D) — گارد عمق مسیر: کاربر لاگین‌شده بدون مجوز view انکار می‌شود
    final _me = AppSession.I.currentUser;
    final _denied = _me != null &&
        !(_me.isAdmin || _me.canView('purchase') || _me.can('page.purchase'));
    if (_denied) {
      return const DeniedAccessPage(label: 'فاکتور خرید');
    }
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.shopping_cart_rounded, size: 20),
          const SizedBox(width: 8),
          AppText('فاکتور خرید',
              style: Theme.of(context).textTheme.titleLarge),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: ListPagePro<Map<String, Object?>>(
            rows: invoices,
            tableId: 'purchase_invoices',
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
            excelTitle: 'فاکتورهای خرید',
            excelBaseName: 'purchase-invoices',
            excelRows: (rows) => excelTable(
              ['شماره', 'فروشنده', 'تاریخ', 'مبلغ', 'تخفیف', 'سربار', 'پرداخت‌شده', 'مانده', 'وضعیت'],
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
                    r['status'] == 'settled' ? 'تسویه‌شده' : 'باز',
                  ],
              ],
              ['جمع', '', '',
                '${rows.fold<int>(0, (s, r) => s + ((r['total'] ?? 0) as num).toInt())}',
                '${rows.fold<int>(0, (s, r) => s + ((r['discount'] ?? 0) as num).toInt())}',
                '${rows.fold<int>(0, (s, r) => s + ((r['overhead_total'] ?? 0) as num).toInt())}',
                '${rows.fold<int>(0, (s, r) => s + ((r['paid'] ?? 0) as num).toInt())}',
                '${rows.fold<int>(0, (s, r) => s + _remaining(r))}',
                ''],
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
              ProColumn(label: 'سربار',
                  display: (r) => moneyToman((r['overhead_total'] ?? 0) as num),
                  numeric: (r) => ((r['overhead_total'] ?? 0) as num).toInt(), width: 120),
              ProColumn(label: 'پرداخت‌شده',
                  display: (r) => moneyToman((r['paid'] ?? 0) as num),
                  numeric: (r) => ((r['paid'] ?? 0) as num).toInt(), width: 130),
              ProColumn(label: 'مانده',
                  display: (r) => moneyToman(_remaining(r)),
                  numeric: (r) => _remaining(r), width: 130),
              ProColumn(label: 'وضعیت',
                  display: (r) => r['status'] == 'settled' ? 'تسویه‌شده' : 'باز',
                  filterable: true, width: 100),
            ],
            rowAction: (r) => Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: 'جزئیات اقلام و سربار',
                icon: const Icon(Icons.list_alt, size: 19),
                onPressed: () => _details(r),
              ),
              IconButton(
                tooltip: 'هزینه سربار',
                icon: const Icon(Icons.local_shipping, size: 19),
                onPressed: () => _addOverhead(r),
              ),
              IconButton(
                tooltip: 'پرداخت به فروشنده',
                icon: const Icon(Icons.payments, size: 19),
                onPressed: () => _pay(r),
              ),
              IconButton(
                tooltip: 'حذف فاکتور',
                icon: Icon(Icons.delete_outline,
                    size: 19, color: Colors.red.shade400),
                onPressed: () async {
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
                            '«${r['number']}» حذف شود؟ گردش انبار و دفتر حساب فروشنده با این فاکتور اصلاح خودکار می‌شود.'),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('انصراف')),
                          FilledButton(
                              style: FilledButton.styleFrom(
                                  backgroundColor: Colors.red),
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('حذف')),
                        ],
                      ),
                    ),
                  );
                  if (ok == true) {
                    await AccountingRepo.deletePurchaseInvoice(r['id'] as int);
                    _load();
                  }
                },
              ),
            ]),
            onRowTap: _details,
          ),
        ),
      ]),
    );
  }
}

// ═══ دیالوگ ثبت فاکتور خرید ═══
// فاز ۷ (K-4): عمومی شد تا از تب‌های «خرید تسویه‌نشده/شده» صفحه فاکتورها هم استفاده شود
class NewPurchaseInvoiceDialog extends StatefulWidget {
  final List<Map<String, Object?>> vendors;
  final List<Map<String, Object?>> units;
  final List<Map<String, Object?>> parts;
  final List<Map<String, Object?>> cashboxes;
  final List<Map<String, Object?>> banks;
  final List<Map<String, Object?>> warehouses;

  const NewPurchaseInvoiceDialog({super.key,
    required this.vendors,
    required this.units,
    required this.parts,
    required this.cashboxes,
    required this.banks,
    required this.warehouses,
  });
  @override
  State<NewPurchaseInvoiceDialog> createState() =>
      _NewPurchaseInvoiceDialogState();
}

class _NewPurchaseInvoiceDialogState extends State<NewPurchaseInvoiceDialog> {
  // RT-002 (v3.6.1) — ضدف دوبار-زنی ثبت فاکتور خرید
  bool _saving = false;
  Map<String, Object?>? vendor;
  final numberCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  final items = <Map<String, Object?>>[];
  // پرداخت اولیه
  final payAmount = TextEditingController(text: '0');
  final payFish = TextEditingController();
  String paySource = 'cashbox';
  int? paySourceId;

  @override
  void initState() {
    super.initState();
    final list = widget.cashboxes.isNotEmpty
        ? widget.cashboxes
        : widget.banks;
    paySourceId = list.isNotEmpty ? list.first['id'] as int : null;
    numberCtrl.text =
        'PI-${DateTime.now().millisecondsSinceEpoch % 100000}';
  }

  int get _total => items.fold<int>(
      0,
      (s, it) =>
          s +
          ((it['qty'] as int) * (it['unitCost'] as int)));

  Future<void> _addItem() async {
    final name = TextEditingController();
    final qty = TextEditingController(text: '1');
    final cost = TextEditingController();
    final months = TextEditingController(text: '0');
    Map<String, Object?>? unit =
        widget.units.isNotEmpty ? widget.units.first : null;
    Map<String, Object?>? part;
    bool hasWarranty = false;
    // فاز ۶-بقایا (K-1): انبار مقصد هر قلم — پیش‌فرض انبار مرکزی
    Map<String, Object?>? destWh;
    for (final w in widget.warehouses) {
      if (w['kind'] == 'central') {
        destWh = w;
        break;
      }
    }
    destWh ??= widget.warehouses.isNotEmpty ? widget.warehouses.first : null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setD) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('قلم جدید فاکتور', style: TextStyle(fontSize: 15)),
            content: SizedBox(
              width: 380,
              child: ListView(shrinkWrap: true, children: [
                DropdownButtonFormField<Map<String, Object?>>(
                  initialValue: part,
                  items: [
                    const DropdownMenuItem(
                        value: null, child: Text('کالای جدید (بدون قطعه موجود)')),
                    for (final p in widget.parts)
                      DropdownMenuItem(
                          value: p,
                          child: Text(
                              '${p['name']} (موجودی: ${toPersianDigits('${p['qty']}')})')),
                  ],
                  onChanged: (v) => setD(() {
                    part = v;
                    if (v != null) name.text = '${v['name']}';
                    if (v != null && '${v['buy_price']}' != '0') {
                      cost.text = '${v['buy_price']}';
                    }
                  }),
                  decoration: const InputDecoration(
                      labelText: 'انتخاب از قطعات موجود (اختیاری)'),
                ),
                Row(children: [
                  Expanded(
                    child: TextField(controller: name,
                        decoration: const InputDecoration(
                            labelText: 'نام کالا / شرح')),
                  ),
                  const SizedBox(width: 6),
                  // v2.3 (مورد ۱۳) — تعریف کالا از همین فرم خرید
                  OutlinedButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('کالای جدید'),
                    onPressed: () async {
                      final created = await _quickCreatePart(ctx2, setD);
                      if (created != null) setD(() {
                        part = created;
                        name.text = '${created['name']}';
                        if ('${created['buy_price']}' != '0') {
                          cost.text = '${created['buy_price']}';
                        }
                      });
                    },
                  ),
                ]),
                Wrap(spacing: 8, children: [
                  SizedBox(
                    width: 100,
                    child: TextField(controller: qty,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'تعداد')),
                  ),
                  SizedBox(
                    width: 140,
                    child: DropdownButtonFormField<Map<String, Object?>>(
                      initialValue: unit,
                      items: [
                        for (final u in widget.units)
                          DropdownMenuItem(
                              value: u, child: Text('${u['name']}')),
                      ],
                      onChanged: (v) => setD(() => unit = v),
                      decoration: const InputDecoration(labelText: 'واحد'),
                    ),
                  ),
                ]),
                TextField(controller: cost,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'بهای هر واحد (تومان)')),
                const SizedBox(height: 6),
                // فاز ۶-بقایا (K-1): ستون انبار ردیفی — اقلام این ردیف در همان انبار ذخیره می‌شود
                DropdownButtonFormField<Map<String, Object?>>(
                  initialValue: destWh,
                  isExpanded: true,
                  items: [
                    for (final w in widget.warehouses)
                      DropdownMenuItem(
                          value: w,
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('${w['name']}'))),
                  ],
                  onChanged: (v) => setD(() => destWh = v),
                  decoration: const InputDecoration(
                      labelText: 'انبار مقصد این قلم *'),
                ),
                CheckboxListTile(
                  dense: true,
                  title: const Text('این کالا گارانتی دارد'),
                  value: hasWarranty,
                  onChanged: (v) => setD(() => hasWarranty = v ?? false),
                ),
                if (hasWarranty)
                  TextField(controller: months,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'مدت گارانتی (ماه)')),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx2, false),
                  child: const Text('انصراف')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx2, true),
                  child: const Text('افزودن')),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    final q = int.tryParse(toEnglishDigits(qty.text)) ?? 0;
    final c = int.tryParse(toEnglishDigits(cost.text)) ?? 0;
    if (name.text.trim().isEmpty || q <= 0) return;
    setState(() {
      items.add({
        'name': name.text.trim(),
        'qty': q,
        'unitId': unit?['id'],
        'unitName': unit != null ? '${unit!['name']}' : 'عدد',
        'unitCost': c,
        'partId': part?['id'],
        'has_warranty': hasWarranty ? 1 : 0,
        'warranty_months':
            hasWarranty ? (int.tryParse(toEnglishDigits(months.text)) ?? 0) : 0,
        'warehouseId': destWh?['id'] as int?,
      });
    });
  }

  /// v2.3 (مورد ۱۳) — تعریف سریع کالای جدید داخل فرم خرید؛
  /// کالا بلافاصله در جدول parts ثبت و برای این قلم انتخاب می‌شود تا
  /// موجودی و بهای تمام‌شده از همان لحظه درست کار کند
  Future<Map<String, Object?>?> _quickCreatePart(
      BuildContext ctx, StateSetter setD) async {
    final nm = TextEditingController();
    final buy = TextEditingController();
    final sell = TextEditingController();
    final ok = await showDialog<bool>(
      context: ctx,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          icon: const Icon(Icons.category_outlined),
          title: const Text('تعریف کالای جدید'),
          content: SizedBox(
            width: 320,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: nm, autofocus: true,
                  decoration: const InputDecoration(labelText: 'نام کالا *')),
              const SizedBox(height: 8),
              TextField(controller: buy, keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'قیمت خرید (تومان)')),
              const SizedBox(height: 8),
              TextField(controller: sell, keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'قیمت فروش (تومان)')),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('ثبت کالا')),
          ],
        ),
      ),
    );
    if (ok != true) return null;
    final n = nm.text.trim();
    if (n.isEmpty) return null;
    final db = await Db.instance();
    final id = await db.insert('parts', {
      'name': n,
      'buy_price': int.tryParse(toEnglishDigits(buy.text)) ?? 0,
      'sell_price': int.tryParse(toEnglishDigits(sell.text)) ?? 0,
    });
    // تازه‌سازی فهرست قطعات دیالوگ + والد
    final fresh = await db.query('parts', orderBy: 'name');
    setD(() => widget.parts
      ..clear()
      ..addAll(fresh));
    await AuditRepo.log('part_create', 'کالا «$n» از فرم خرید تعریف شد');
    return {'id': id, 'name': n, 'buy_price': buy.text, 'qty': 0};
  }

  /// زیرنویس قلم: انبار مقصد + گارانتی — همیشه داخل کادر (قاعده ۴)
  String _itemSubtitle(Map<String, Object?> it) {
    final whId = it['warehouseId'] as int?;
    final whName = _whName(whId);
    final warranty = (it['has_warranty'] == 1)
        ? ' | گارانتی ${toPersianDigits('${it['warranty_months']}')} ماه'
        : '';
    return 'انبار: $whName$warranty';
  }

  String _whName(int? id) {
    for (final w in widget.warehouses) {
      if (w['id'] == id) return '${w['name']}';
    }
    return 'انبار مرکزی';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('ثبت فاکتور خرید جدید',
          style: TextStyle(fontSize: 16)),
      content: SizedBox(
        width: 560,
        height: 460,
        child: ListView(shrinkWrap: true, children: [
          DropdownButtonFormField<Map<String, Object?>>(
            initialValue: vendor,
            isExpanded: true,
            items: [
              for (final v in widget.vendors)
                DropdownMenuItem(
                    value: v,
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('${v['name']} — ${v['phone']}'))),
            ],
            onChanged: (v) => setState(() => vendor = v),
            decoration: const InputDecoration(
                labelText: 'خرید از کدام فروشنده *'),
          ),
          const SizedBox(height: 8),
          TextField(controller: numberCtrl,
              decoration: const InputDecoration(labelText: 'شماره فاکتور')),
          const SizedBox(height: 10),
          Row(children: [
            const Text('اقلام فاکتور:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            const Spacer(),
            OutlinedButton.icon(
              icon: const Icon(Icons.add, size: 16),
              label: const Text('افزودن قلم'),
              onPressed: _addItem,
            ),
          ]),
          const Divider(height: 16),
          for (var i = 0; i < items.length; i++)
            ListTile(
              dense: true,
              leading: const Icon(Icons.inventory_2, size: 18),
              title: Text(
                  '${items[i]['name']} — ${toPersianDigits('${items[i]['qty']}')} ${items[i]['unitName']} × ${moneyToman(items[i]['unitCost'] as int)}',
                  style: const TextStyle(fontSize: 12.5)),
              subtitle: Text(
                _itemSubtitle(items[i]),
                style: TextStyle(
                    fontSize: 11,
                    color: (items[i]['has_warranty'] == 1)
                        ? Colors.teal
                        : Colors.blueGrey),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline, size: 18),
                onPressed: () => setState(() => items.removeAt(i)),
              ),
            ),
          const Divider(height: 16),
          Text('جمع فاکتور: ${moneyToman(_total)}',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          const Text('پرداخت اولیه (اختیاری):',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          Wrap(spacing: 8, runSpacing: 6, children: [
            SizedBox(
              width: 150,
              child: TextField(controller: payAmount,
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'مبلغ (تومان)')),
            ),
            SizedBox(
              width: 150,
              child: TextField(controller: payFish,
                  decoration:
                      const InputDecoration(labelText: 'شماره فیش')),
            ),
            SizedBox(
              width: 200,
              child: DropdownButtonFormField<Map<String, Object?>>(
                initialValue: _paySourceObj,
                isExpanded: true,
                items: [
                  for (final s in [...widget.cashboxes, ...widget.banks])
                    DropdownMenuItem(
                        value: s,
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                                '${s['name']} (${widget.cashboxes.contains(s) ? 'صندوق' : 'بانک'})'))),
                ],
                onChanged: (v) => setState(() {
                  paySourceId = v?['id'] as int?;
                  paySource = widget.banks.contains(v) ? 'bank' : 'cashbox';
                }),
                decoration:
                    const InputDecoration(labelText: 'از منبع'),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          TextField(controller: noteCtrl, maxLines: 2,
              decoration: const InputDecoration(labelText: 'یادداشت')),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('انصراف')),
        FilledButton.icon(
          icon: const Icon(Icons.save, size: 17),
          label: const Text('ثبت فاکتور'),
          onPressed: () async {
            if (vendor == null || items.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text('فروشنده و حداقل یک قلم لازم است')));
              return;
            }
            if (_saving) return; // RT-002 — دوبار-زنی بی‌اثر
            _saving = true;
            try {
              final pays = <Map<String, Object?>>[];
              final payAmt =
                  int.tryParse(toEnglishDigits(payAmount.text)) ?? 0;
              if (payAmt > 0) {
                pays.add({
                  'amount': payAmt,
                  'source': paySource,
                  'sourceId': paySourceId,
                  'fishNo': payFish.text.trim(),
                  'date': DateTime.now(),
                });
              }
              await AccountingService.createPurchaseInvoice(
                number: numberCtrl.text.trim(),
                vendorId: vendor!['id'] as int,
                vendorName: '${vendor!['name']}',
                date: DateTime.now(),
                note: noteCtrl.text.trim(),
                items: items,
                initialPays: pays,
              );
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text(
                      'فاکتور خرید ثبت شد — کالا به انبار اضافه و حساب فروشنده بستانکار شد')));
              Navigator.pop(context, true);
            } catch (e) {
              if (!mounted) return;
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text('خطا: $e')));
            } finally {
              _saving = false; // RT-002 — آزادسازی قفل
            }
          },
        ),
      ],
    );
  }

  Map<String, Object?>? get _paySourceObj {
    for (final s in [...widget.cashboxes, ...widget.banks]) {
      if (s['id'] == paySourceId) return s;
    }
    return null;
  }
}
