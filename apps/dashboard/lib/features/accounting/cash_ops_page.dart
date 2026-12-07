/// عملیات صندوق (نسخه ۰.۱۵ — فاز ۶) — دو سربرگ فاکتورهای باز خرید/فروش
/// + ثبت عملیات مالی (پرداخت/دریافت با شماره فیش از صندوق/بانک)
/// + همگام‌سازی خودکار: دفتر حساب شخص، موجودی صندوق/بانک، مانده فاکتور
library;

import 'package:flutter/material.dart';

import '../../core/db/db.dart';
import '../../core/services/app_session.dart';
import '../../shared/widgets/perm.dart';
import '../../core/repos_accounting.dart';
import '../../core/services/sync_service.dart' show SyncService;
import '../../core/repos.dart' show InvoiceRepo, PaymentRepo;
import '../../core/utils.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/data_table_pro.dart';
import '../../shared/widgets/list_page_pro.dart';

class CashOpsPage extends StatefulWidget {
  const CashOpsPage({super.key});
  @override
  State<CashOpsPage> createState() => _CashOpsPageState();
}

class _CashOpsPageState extends State<CashOpsPage> {
  // RT-002 (v3.6.1) — ضدف دوبار-زنی: ثبت هم‌زمان دوباره ممنوع
  bool _submitting = false;
  int tab = 0;
  bool loading = true;
  List<Map<String, Object?>> openPurchases = [];
  List<Map<String, Object?>> openSales = [];
  List<Map<String, Object?>> ops = [];
  List<Map<String, Object?>> cashboxes = [];
  List<Map<String, Object?>> banks = [];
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
      // v2.5.2 — حسابرسی عمیق: کوئری‌های باز به ریپو منتقل شد — پارامتری
      // (قانون ۱۲) و با فرمول مانده نسخه ۴ (برگشت‌ها لحاظ شود)
      final pRows = await AccountingRepo.openPurchaseInvoices(from: from, to: to);
      final sRows = await AccountingRepo.openSalesInvoices(from: from, to: to);
      final oRows = await AccountingRepo.accountOps(from: from, to: to);
      final c = await AccountingRepo.cashboxes();
      final b = await AccountingRepo.bankAccounts();
      if (!mounted) return;
      setState(() {
        openPurchases = pRows;
        openSales = sRows;
        ops = oRows;
        cashboxes = c;
        banks = b;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => loading = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  int _purRemaining(Map<String, Object?> r) =>
      ((r['total'] ?? 0) as num).toInt() -
      ((r['discount'] ?? 0) as num).toInt() -
      ((r['paid'] ?? 0) as num).toInt();

  int _saleRemaining(Map<String, Object?> r) {
    final total = ((r['total'] ?? 0) as num).toInt();
    final paid = ((r['paid'] ?? 0) as num).toInt();
    final disc = ((r['discount'] ?? 0) as num).toInt();
    return total - disc - paid > 0 ? total - disc - paid : 0;
  }

  // ═══ ثبت عملیات مالی — پرداخت به فروشنده ═══
  Future<void> _payPurchase(Map<String, Object?> r) async {
    if (!PermGuard.edit(context, AppSession.I, 'page.cashbox',
        sectionLabel: 'پرداخت به خرید')) return;
    final remaining = _purRemaining(r);
    final fish = TextEditingController();
    final amount = TextEditingController(text: '$remaining');
    String source = cashboxes.isNotEmpty ? 'cashbox' : 'bank';
    int? sourceId = (source == 'cashbox'
            ? cashboxes
            : banks)
        .isNotEmpty
        ? ((source == 'cashbox' ? cashboxes : banks).first['id'] as int)
        : null;
    final ok = await _opDialog(
      title: 'پرداخت به ${r['vendor_name']} — مانده ${moneyToman(remaining)}',
      amountCtrl: amount,
      fishCtrl: fish,
      onSource: (s) => source = s,
      currentSource: source,
      sourceId: () => sourceId,
      onSourceId: (v) => sourceId = v,
    );
    if (!ok) return;
    final amt = int.tryParse(toEnglishDigits(amount.text)) ?? 0;
    if (amt <= 0) return;
    if (_submitting) return; // RT-002 — دوبار-زنی بی‌اثر
    _submitting = true;
    try {
      await AccountingService.payPurchaseInvoice(
        invoiceId: r['id'] as int,
        vendorId: r['vendor_id'] as int?,
        vendorName: '${r['vendor_name']}',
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
      _err(e);
    } finally {
      _submitting = false; // RT-002 — آزادسازی قفل ضد دوبار-زنی
    }
  }

  // ═══ ثبت عملیات مالی — دریافت از مشتری ═══
  Future<void> _receiveSale(Map<String, Object?> r) async {
    if (!PermGuard.edit(context, AppSession.I, 'page.cashbox',
        sectionLabel: 'دریافت فروش')) return;
    final remaining = _saleRemaining(r);
    if (remaining <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('این فاکتور کامل تسویه شده است')));
      return;
    }
    final fish = TextEditingController();
    final amount = TextEditingController(text: '$remaining');
    String source = cashboxes.isNotEmpty ? 'cashbox' : 'bank';
    int? sourceId = (source == 'cashbox'
            ? cashboxes
            : banks)
        .isNotEmpty
        ? ((source == 'cashbox' ? cashboxes : banks).first['id'] as int)
        : null;
    final ok = await _opDialog(
      title: 'دریافت از ${r['customer_name']} — مانده ${moneyToman(remaining)}',
      amountCtrl: amount,
      fishCtrl: fish,
      onSource: (s) => source = s,
      currentSource: source,
      sourceId: () => sourceId,
      onSourceId: (v) => sourceId = v,
    );
    if (!ok) return;
    final amt = int.tryParse(toEnglishDigits(amount.text)) ?? 0;
    if (amt <= 0) return;
    if (_submitting) return; // RT-002 — دوبار-زنی بی‌اثر
    _submitting = true;
    try {
      await AccountingService.receiveFromCustomer(
        customerId: r['customer_id'] as int?,
        customerName: '${r['customer_name']}',
        amount: amt,
        source: source,
        sourceId: sourceId,
        fishNo: fish.text.trim(),
        date: DateTime.now(),
        ticketId: r['tid'] as int,
        invoiceId: r['id'] as int,
        note: 'فاکتور ${r['number']}',
        clientUuid: SyncService.newClientUuid(), // RT-002 — ایده‌مپوتنت
      );
      // همگام‌سازی ستون paid/remaining فاکتور موجود
      final db = await Db.instance();
      final row = await db.query('invoices',
          where: 'id=?', whereArgs: [r['id']], limit: 1);
      if (row.isNotEmpty) {
        // نسخه ۴ — مانده با فرمول فاز ۲ (برگشت از فروش لحاظ می‌شود) —
        // قبلاً فرمول قدیم مانده برگشتی/وجه برگشتی را پاک می‌کرد
        final r0 = row.first;
        final paid = ((r0['paid'] ?? 0) as num).toInt() + amt;
        final remaining = InvoiceRepo.remainingOf(
          total: ((r0['total'] ?? 0) as num).toInt(),
          discount: ((r0['discount'] ?? 0) as num).toInt(),
          paid: paid,
          returned: ((r0['returned'] ?? 0) as num).toInt(),
          refunded: ((r0['refunded'] ?? 0) as num).toInt(),
        ).clamp(0, 1 << 62);
        await db.update('invoices', {
          'paid': paid,
          'remaining': remaining,
        }, where: 'id=?', whereArgs: [r['id']]);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'دریافت ثبت شد — حساب مشتری و موجودی منبع به‌صورت خودکار همگام شد')));
      _load();
    } catch (e) {
      _err(e);
    } finally {
      _submitting = false; // RT-002 — آزادسازی قفل ضد دوبار-زنی
    }
  }

  // دیالوگ مشترک پرداخت/دریافت
  Future<bool> _opDialog({
    required String title,
    required TextEditingController amountCtrl,
    required TextEditingController fishCtrl,
    required void Function(String) onSource,
    required String currentSource,
    required int? Function() sourceId,
    required void Function(int?) onSourceId,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setD) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(title, style: const TextStyle(fontSize: 14.5)),
            content: SizedBox(
              width: 380,
              child: ListView(shrinkWrap: true, children: [
                TextField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'مبلغ (تومان)')),
                TextField(
                    controller: fishCtrl,
                    decoration: const InputDecoration(
                        labelText: 'شماره فیش واریزی / سند *')),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'cashbox', label: Text('صندوق')),
                    ButtonSegment(value: 'bank', label: Text('بانک')),
                  ],
                  selected: {currentSource},
                  onSelectionChanged: (v) {
                    onSource(v.first);
                    final list =
                        v.first == 'bank' ? banks : cashboxes;
                    onSourceId(
                        list.isNotEmpty ? list.first['id'] as int : null);
                    setD(() {});
                  },
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int?>(
                  initialValue: sourceId(),
                  items: [
                    for (final s in currentSource == 'bank' ? banks : cashboxes)
                      DropdownMenuItem(
                          value: s['id'] as int,
                          child: Text(
                              '${s['name']} — موجودی: ${moneyToman((s['balance'] ?? 0) as num)}')),
                  ],
                  onChanged: (v) {
                    onSourceId(v);
                    setD(() {});
                  },
                  decoration:
                      const InputDecoration(labelText: 'منبع پرداخت/دریافت'),
                ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx2, false),
                  child: const Text('انصراف')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx2, true),
                  child: const Text('ثبت عملیات')),
            ],
          ),
        ),
      ),
    );
    return res == true;
  }

  void _err(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('خطا: $e'), backgroundColor: Colors.red));
  }

  // حذف (برگشت) عملیات ثبت‌شده — فقط عملیات دستی/رهگیری‌پذیر
  Future<void> _reverseOp(Map<String, Object?> op) async {
    if (!PermGuard.delete(context, AppSession.I, 'page.cashbox',
        sectionLabel: 'حذف عملیات مالی')) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف عملیات مالی', style: TextStyle(fontSize: 15)),
          content: Text(
              'عملیات «${op['kind'] == 'pay' ? 'پرداخت' : 'دریافت'} ${moneyToman((op['amount'] ?? 0) as num)}» حذف و اثر آن از موجودی منبع و دفتر حساب شخص برگشت داده شود؟'),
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
      await AccountingService.reverseOp(op);
      // FIN-008 (v3.6.1) — همگام‌سازی فاکتور فروش از مرجع درست:
      // op → ردیف payments (ticket_id) → فاکتور قطعی همان سفارش؛
      // paid از جمع پرداخت‌های باقی‌مانده بازمحاسبه می‌شود (نه کسر کور
      // از ref_id — که بین ticket_id و invoice_id برخورد می‌ساخت)
      if (op['kind'] == 'receive' && op['ref_kind'] == 'sale') {
        final db = await Db.instance();
        final payRow = await db.query('payments',
            where: 'op_id = ?', whereArgs: [op['id']], limit: 1);
        final tid = payRow.isEmpty ? null : (payRow.first['ticket_id'] as int?);
        if (tid != null) {
          final invRows = await db.query('invoices',
              where: 'ticket_id = ? AND kind = ?',
              whereArgs: [tid, 'final'],
              limit: 1);
          if (invRows.isNotEmpty) {
            final iid = invRows.first['id'] as int;
            final paidSum = await PaymentRepo.paidSum(tid);
            final r0 = invRows.first;
            final remaining = InvoiceRepo.remainingOf(
              total: ((r0['total'] ?? 0) as num).toInt(),
              discount: ((r0['discount'] ?? 0) as num).toInt(),
              paid: paidSum,
              returned: ((r0['returned'] ?? 0) as num).toInt(),
              refunded: ((r0['refunded'] ?? 0) as num).toInt(),
            ).clamp(0, 1 << 62);
            await db.update('invoices', {
              'paid': paidSum,
              'remaining': remaining,
            }, where: 'id=?', whereArgs: [iid]);
          }
        }
      }
      _load();
    } catch (e) {
      _err(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    const tabs = [
      'فاکتورهای باز خرید',
      'فاکتورهای باز فروش',
      'عملیات ثبت‌شده',
    ];
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.account_balance_wallet_rounded, size: 20),
          const SizedBox(width: 8),
          AppText('عملیات صندوق و بانک',
              style: Theme.of(context).textTheme.titleLarge),
          const Spacer(),
          // موجودی سریع منابع
          for (final c in cashboxes.take(2))
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Tooltip(
                message: 'موجودی صندوق',
                child: Chip(
                  avatar: const Icon(Icons.payments, size: 15),
                  label: Text('${c['name']}: ${moneyToman((c['balance'] ?? 0) as num)}',
                      style: const TextStyle(fontSize: 11)),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, children: [
          for (var i = 0; i < tabs.length; i++)
            ChoiceChip(
                label: Text(tabs[i]),
                selected: tab == i,
                onSelected: (_) => setState(() => tab = i)),
        ]),
        const SizedBox(height: 6),
        Expanded(child: tab == 0
            ? _purchasesList()
            : tab == 1
                ? _salesList()
                : _opsList()),
      ]),
    );
  }

  Widget _purchasesList() {
    return ListPagePro<Map<String, Object?>>(
      rows: openPurchases,
      tableId: 'cashops_purchase',
      searchIndex: (r) => '${r['number']} ${r['vendor_name']}',
      from: from,
      to: to,
      onRangeChanged: (f, t) {
        setState(() {
          from = f;
          to = t;
        });
        _load();
      },
      excelTitle: 'فاکتورهای باز خرید',
      excelBaseName: 'open-purchase',
      // v3.6.6 (آیتم ۵) — ستون وضعیت هم اضافه شد
      excelRows: (rs) => excelTable(
        const ['شماره', 'فروشنده', 'تاریخ', 'مبلغ', 'مانده', 'وضعیت'],
        [
          for (final r in rs)
            [
              '${r['number']}', '${r['vendor_name']}',
              shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now()),
              '${(r['total'] ?? 0)}', '${_purRemaining(r)}',
              '${r['status'] == 'settled' ? 'تسویه‌شده' : 'باز'}',
            ],
        ],
        ['جمع', '', '', '${rs.fold<int>(0, (s, r) => s + ((r['total'] ?? 0) as num).toInt())}',
         '${rs.fold<int>(0, (s, r) => s + _purRemaining(r))}', ''],
      ),
      actions: const [],
      columns: [
        ProColumn(label: 'شماره', display: (r) => '${r['number']}', width: 110),
        ProColumn(label: 'فروشنده', display: (r) => '${r['vendor_name']}', width: 140),
        ProColumn(label: 'تاریخ',
            display: (r) => shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now()),
            width: 110),
        ProColumn(label: 'مبلغ',
            display: (r) => moneyToman((r['total'] ?? 0) as num),
            numeric: (r) => ((r['total'] ?? 0) as num).toInt(), width: 130),
        ProColumn(label: 'مانده',
            display: (r) => moneyToman(_purRemaining(r)),
            numeric: (r) => _purRemaining(r), width: 130),
      ],
      rowAction: (r) => Row(mainAxisSize: MainAxisSize.min, children: [
        FilledButton.icon(
          icon: const Icon(Icons.payment, size: 16),
          label: const Text('ثبت پرداخت'),
          onPressed: () => _payPurchase(r),
        ),
      ]),
      onRowTap: _payPurchase,
    );
  }

  Widget _salesList() {
    return ListPagePro<Map<String, Object?>>(
      rows: openSales,
      tableId: 'cashops_sales',
      searchIndex: (r) => '${r['number']} ${r['customer_name']} ${r['ticket_code']}',
      from: from,
      to: to,
      onRangeChanged: (f, t) {
        setState(() {
          from = f;
          to = t;
        });
        _load();
      },
      excelTitle: 'فاکتورهای باز فروش',
      excelBaseName: 'open-sales',
      excelRows: (rs) => excelTable(
        ['شماره سند', 'مشتری', 'سفارش', 'تاریخ', 'مبلغ', 'مانده'],
        [
          for (final r in rs)
            [
              '${r['number']}', '${r['customer_name']}', '${r['ticket_code']}',
              shamsiDate(DateTime.tryParse('${r['issued_at']}') ?? DateTime.now()),
              '${(r['total'] ?? 0)}', '${_saleRemaining(r)}',
            ],
        ],
        ['جمع', '', '', '', '${rs.fold<int>(0, (s, r) => s + ((r['total'] ?? 0) as num).toInt())}',
         '${rs.fold<int>(0, (s, r) => s + _saleRemaining(r))}'],
      ),
      actions: const [],
      columns: [
        ProColumn(label: 'شماره سند', display: (r) => '${r['number']}', width: 110),
        ProColumn(label: 'مشتری', display: (r) => '${r['customer_name']}', width: 140),
        ProColumn(label: 'سفارش', display: (r) => '${r['ticket_code']}', width: 100),
        ProColumn(label: 'تاریخ',
            display: (r) => shamsiDate(DateTime.tryParse('${r['issued_at']}') ?? DateTime.now()),
            width: 110),
        ProColumn(label: 'مبلغ',
            display: (r) => moneyToman((r['total'] ?? 0) as num),
            numeric: (r) => ((r['total'] ?? 0) as num).toInt(), width: 130),
        ProColumn(label: 'مانده',
            display: (r) => moneyToman(_saleRemaining(r)),
            numeric: (r) => _saleRemaining(r), width: 130),
      ],
      rowAction: (r) => Row(mainAxisSize: MainAxisSize.min, children: [
        FilledButton.icon(
          icon: const Icon(Icons.download_for_offline, size: 16),
          label: const Text('ثبت دریافت'),
          onPressed: () => _receiveSale(r),
        ),
      ]),
      onRowTap: _receiveSale,
    );
  }

  Widget _opsList() {
    return ListPagePro<Map<String, Object?>>(
      rows: ops,
      tableId: 'cashops_ops',
      searchIndex: (r) =>
          '${r['party_name']} ${r['note']} ${r['fish_no']} ${r['source_name']}',
      from: from,
      to: to,
      onRangeChanged: (f, t) {
        setState(() {
          from = f;
          to = t;
        });
        _load();
      },
      excelTitle: 'عملیات مالی ثبت‌شده',
      excelBaseName: 'account-ops',
      excelRows: (rs) => excelTable(
        ['تاریخ', 'نوع', 'شخص', 'مبلغ', 'منبع', 'فیش', 'شرح'],
        [
          for (final r in rs)
            [
              shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now()),
              r['kind'] == 'pay' ? 'پرداخت' : 'دریافت',
              '${r['party_name']}',
              '${(r['amount'] ?? 0)}',
              '${r['source_name']}',
              '${r['fish_no']}',
              '${r['note']}',
            ],
        ],
        ['جمع', '', '', '${rs.fold<int>(0, (s, r) => s + ((r['amount'] ?? 0) as num).toInt())}', '', '', ''],
      ),
      actions: const [],
      columns: [
        ProColumn(label: 'تاریخ',
            display: (r) => shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now()),
            width: 105),
        ProColumn(label: 'نوع',
            display: (r) => r['kind'] == 'pay' ? 'پرداخت' : 'دریافت',
            filterable: true, width: 85),
        ProColumn(label: 'شخص', display: (r) => '${r['party_name']}', width: 140),
        ProColumn(label: 'مبلغ',
            display: (r) => moneyToman((r['amount'] ?? 0) as num),
            numeric: (r) => ((r['amount'] ?? 0) as num).toInt(), width: 125),
        ProColumn(label: 'منبع', display: (r) => '${r['source_name']}', width: 110),
        ProColumn(label: 'فیش', display: (r) => '${r['fish_no']}', width: 95),
        ProColumn(label: 'شرح', display: (r) => '${r['note']}', width: 200),
      ],
      rowAction: (r) => Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: 'حذف/برگشت عملیات',
          icon: Icon(Icons.undo, size: 19, color: Colors.red.shade400),
          onPressed: () => _reverseOp(r),
        ),
      ]),
    );
  }
}
