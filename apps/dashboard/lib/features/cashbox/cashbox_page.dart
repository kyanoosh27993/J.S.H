/// صندوق — فاز ۵ (بند ۱۴) + فاز ۸ (K-5)
/// سربرگ ۱: سفارشات تسویه‌نشده (پیش‌فاکتورها) — تسویه مانده، تخفیف نقدی/درصدی،
/// افزودن قلم؛ سربرگ ۲: فاکتورهای تسویه‌شده با وضعیت تحویل («تسویه‌شده و
/// تحویل‌شده»/«تسویه‌شده ولی تحویل‌نشده») + «X روز مانده از گارانتی».
/// قوانین فاز ۸: سند تسویه‌وتحویل‌شده حذف/تغییر نمی‌شود؛ برگشت تحویل فقط با
/// مجوز «برگشت وضعیت» + ثبت دلیل الزامی (لاگ ticket_status_log + audit).
library;

import 'package:flutter/material.dart';

import '../../core/db/db.dart';
import '../../core/repos_accounting.dart';
import '../../core/models.dart';
import '../../core/repos.dart';
import '../../core/services/app_session.dart';
import '../../core/services/delivery_service.dart';
import '../../core/utils.dart';
import '../../shared/widgets/data_table_pro.dart';
import '../../shared/widgets/glass_surface.dart';
import '../../shared/widgets/persian_number_field.dart';
import '../../shared/widgets/receive_money_dialog.dart';
import '../../shared/widgets/warehouse_item_picker.dart';
import '../orders/orders_page.dart' show printTicketReceipt;

class _CashRow {
  final Ticket ticket;
  final String customer;
  final Map<String, Object?>? invoice;
  final DateTime? warrantyEnd;
  final int itemsSum; // v2.3 — جمع اقلام سفارش (برای ردیف‌های بدون سند)
  _CashRow(this.ticket, this.customer, this.invoice, this.itemsSum,
      {this.warrantyEnd});
  // v2.2 — برای ثبت دریافت وجه با مقصد دقیق
  int? get customerId => ticket.customerId;
  String get customerName => customer;
  int get total {
    final invTotal = ((invoice?['total'] ?? 0) as int);
    if (invTotal > 0) return invTotal;
    // v2.3 (مورد ۱۰) — سفارش بدون سند: جمع اقلام یا برآورد — هرکدام بزرگ‌تر
    return itemsSum > ticket.estimateAmount
        ? itemsSum
        : ticket.estimateAmount;
  }
  int get paid => (invoice?['paid'] ?? 0) as int;
  int get discount => (invoice?['discount'] ?? 0) as int;
  int get remaining => total - discount - paid;
  bool get settled => remaining <= 0;
  String get number => (invoice?['number'] ?? '') as String;
  int get invoiceId => (invoice?['id'] ?? 0) as int;
  // فاز ۸ (K-5) — وضعیت تحویل و قفل سند
  bool get delivered => ticket.status == 'delivered';
  bool get locked => delivered && settled;
  /// «X روز مانده از گارانتی» — منفی یعنی گارانتی تمام شده
  int get warrantyDaysLeft =>
      warrantyEnd == null ? 0 : warrantyEnd!.difference(DateTime.now()).inDays;
}

class CashboxPage extends StatefulWidget {
  const CashboxPage({super.key});

  @override
  State<CashboxPage> createState() => _CashboxPageState();
}

class _CashboxPageState extends State<CashboxPage> {
  bool loading = true;
  List<_CashRow> rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final tickets = await TicketRepo.all();
    final cNames = await CustomerRepo.nameMap();
    // بند ۲۳ — فاکتور ابطالی هرگز در صندوق دیده نمی‌شود
    final invoices = await InvoiceRepo.activeByTicketMap();
    // فاز ۸ (K-5) — تاریخ پایان گارانتی هر سفارش برای «X روز مانده»
    final db = await Db.instance();
    final warrantyRows = await db.query('warranty_records');
    final warrantyEnds = <int, DateTime>{};
    for (final w in warrantyRows) {
      final tid = (w['ticket_id'] ?? 0) as int;
      final end = DateTime.tryParse('${w['end_date']}');
      if (tid > 0 && end != null) warrantyEnds[tid] = end;
    }
    // v2.3 (مورد ۱۰) — جمع اقلام هر سفارش برای ردیف‌های بدون سند مالی
    final itemSums = <int, int>{};
    final sumRows = await db.rawQuery(
        'SELECT ticket_id, SUM(price * qty) s FROM ticket_items '
        "WHERE COALESCE(item_type,'') <> 'damage' GROUP BY ticket_id");
    for (final r in sumRows) {
      final tid = (r['ticket_id'] ?? 0) as int;
      itemSums[tid] = ((r['s'] ?? 0) as num).toInt();
    }
    final out = <_CashRow>[];
    for (final t in tickets) {
      final inv = invoices[t.id];
      out.add(_CashRow(
        t,
        cNames[t.customerId] ?? '-',
        inv,
        itemSums[t.id] ?? 0,
        warrantyEnd: warrantyEnds[t.id],
      ));
    }
    if (!mounted) return;
    setState(() {
      rows = out;
      loading = false;
    });
  }

  /// فرم تسویه حساب — بازطراحی صندوق (بند ۲۴)
  /// کلیک روی ردیف، برگه تسویه با سربرگ سند، فیلد مبلغ با جداسازی سه‌رقمی،
  /// دکمه‌های سریع و چاپ را باز می‌کند. دسترسی: action.ticket.settle
  /// فاز ۸: سند تسویه‌وتحویل‌شده قفل است — فقط پس از برگشت تحویل باز می‌شود
  Future<void> _openSettleSheet(_CashRow r0) async {
    if (r0.locked) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'سند «تسویه‌شده و تحویل‌شده» قابل تغییر نیست — ابتدا تحویل را برگشت بزنید'),
        backgroundColor: Colors.orange,
      ));
      return;
    }
    final me = AppSession.I.currentUser;
    if (!me!.can('action.ticket.settle')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('دسترسی تسویه برای شما مجاز نیست'),
        backgroundColor: Colors.red,
      ));
      return;
    }
    var row = r0;
    if (row.invoiceId == 0) {
      // هنوز سندی ندارد — پیش‌فاکتور بساز
      await InvoiceRepo.createFromTicket(
          ticket: row.ticket, kind: InvoiceRepo.kindPre);
      final db = await Db.instance();
      final invoices = await InvoiceRepo.allByTicketMap();
      final inv = invoices[row.ticket.id];
      if (inv != null) {
        final sumRows = await db.rawQuery(
            'SELECT COALESCE(SUM(price * qty), 0) s FROM ticket_items '
            "WHERE ticket_id = ? AND COALESCE(item_type,'') <> 'damage'",
            [row.ticket.id]);
        row = _CashRow(row.ticket, row.customer, inv,
            ((sumRows.first['s'] ?? 0) as num).toInt());
      }
    }
    if (!mounted) return;
    final amountCtrl = TextEditingController(text: '${row.remaining}');
    Future<void> refreshRow(StateSetter sbSet) async {
      final invoices = await InvoiceRepo.allByTicketMap();
      final inv = invoices[row.ticket.id];
      sbSet(() {
        if (inv != null) {
          row = _CashRow(row.ticket, row.customer, inv, row.itemsSum);
        }
        amountCtrl.text = '${row.remaining > 0 ? row.remaining : 0}';
      });
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, sbSet) => Padding(
            padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('فرم تسویه حساب (بند ۲۴)',
                      style: Theme.of(ctx).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  // سربرگ سند — شماره/جمع/پرداخت‌شده/مانده (§۱۳ سطح شیشه‌ای)
                  GlassSurface(
                    padding: const EdgeInsets.all(10),
                    radius: 10,
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 4,
                      children: [
                        Text('سند: ${row.number.isEmpty ? '—' : toPersianDigits(row.number)}',
                            style: const TextStyle(fontSize: 12.5)),
                        Text('جمع: ${money(row.total)}',
                            style: const TextStyle(fontSize: 12.5)),
                        Text('پرداخت‌شده: ${money(row.paid)}',
                            style: const TextStyle(fontSize: 12.5)),
                        Text('مانده: ${money(row.remaining)}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: row.remaining > 0
                                  ? Colors.red
                                  : Colors.green,
                            )),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  // مبلغ وصول با جداسازی سه‌رقمی حین تایپ (بند ۲۴)
                  PersianNumberField(
                    label: 'مبلغ وصول (تومان)',
                    controller: amountCtrl,
                    hint: '${row.remaining > 0 ? row.remaining : 0}',
                    groupThousands: true,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.done_all, size: 18),
                        label: const Text('تسویه کامل'),
                        onPressed: () => sbSet(() =>
                            amountCtrl.text = '${row.remaining > 0 ? row.remaining : 0}'),
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.percent, size: 18),
                        label: const Text('تخفیف نقدی'),
                        onPressed: () async {
                          await _discountAmount(row);
                          refreshRow(sbSet);
                        },
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.percent, size: 18),
                        label: const Text('تخفیف درصدی'),
                        onPressed: () async {
                          await _discountPercent(row);
                          refreshRow(sbSet);
                        },
                      ),
                      if (row.invoiceId > 0)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.approval, size: 18),
                          label: const Text('تاییدیه‌های تخفیف'),
                          onPressed: () async {
                            await _discountApprovalsDialog(row);
                            refreshRow(sbSet);
                          },
                        ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.playlist_add, size: 18),
                        label: const Text('افزودن قلم'),
                        onPressed: () async {
                          await _addItem(row);
                          refreshRow(sbSet);
                        },
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.playlist_remove, size: 18),
                        label: const Text('کسر قلم'),
                        onPressed: () async {
                          await _removeItem(row);
                          refreshRow(sbSet);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.picture_as_pdf, size: 18),
                      label: const Text('چاپ'),
                      onPressed: () => printTicketReceipt(ctx, row.ticket),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.payments, size: 18),
                        label: const Text('ثبت وصول'),
                        onPressed: () async {
                          // نسخه ۳ — فاز ۹ (بند ۱۷): تایید قلم‌ها در تسویه —
                          // پیش از دریافت وجه، اقلام سفارش قلم‌به‌قلم تایید می‌شود
                          final itemsOk = await _confirmItems(ctx, row);
                          if (!itemsOk) return;
                          // v2.2 (مورد ۵) — دریافت وجه با انتخاب دقیق مقصد:
                          // کدام صندوق نقدی / کدام پوز / کدام بانک
                          final res = await showDialog<ReceiveMoneyResult>(
                            context: ctx,
                            builder: (_) => ReceiveMoneyDialog(
                              customerName: row.customerName,
                              prefillAmount: row.remaining > 0
                                  ? row.remaining
                                  : int.tryParse(toEnglishDigits(
                                          amountCtrl.text)) ??
                                      0,
                              titleSuffix: 'تسویه فاکتور',
                            ),
                          );
                          if (res == null || res.amount <= 0) return;
                          await AccountingService.receiveFromCustomer(
                            customerId: row.customerId,
                            customerName: row.customerName,
                            amount: res.amount,
                            source: res.source,
                            sourceId: res.sourceId,
                            fishNo: res.fishNo,
                            date: DateTime.now(),
                            ticketId: row.ticket.id,
                            invoiceId: row.invoiceId,
                            note: 'تسویه از صندوق',
                            userId: me.id,
                            paymentKind: 'final',
                          );
                          await InvoiceRepo.refreshForTicket(row.ticket.id!);
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    amountCtrl.dispose();
    _load();
  }

  /// تخفیف نقدی (بند ۲۴) — فاز ۸: قفل روی سند تسویه‌وتحویل‌شده
  Future<void> _discountAmount(_CashRow r) async {
    if (r.locked) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('سند تسویه‌شده و تحویل‌شده قابل تغییر نیست'),
        backgroundColor: Colors.orange,
      ));
      return;
    }
    final ctrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final value = await showDialog<int>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تخفیف نقدی — تاییدیه'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            PersianNumberField(
                label: 'مبلغ (تومان)', controller: ctrl, hint: '0'),
            const SizedBox(height: 8),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(
                labelText: 'توضیح تاییدیه (دلیل تخفیف)',
                hintText: 'مثال: تخفیف وفاداری مشتری',
              ),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف')),
            FilledButton(
              onPressed: () => Navigator.pop(
                  ctx,
                  int.tryParse(
                          toEnglishDigits(ctrl.text).replaceAll(',', '')) ??
                      0),
              child: const Text('تایید و اعمال'),
            ),
          ],
        ),
      ),
    );
    if (value == null || value <= 0 || r.invoiceId == 0) return;
    await InvoiceRepo.applyDiscount(r.invoiceId,
        amount: value,
        ticketId: r.ticket.id,
        note: noteCtrl.text.trim());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تخفیف اعمال شد')));
    _load();
  }

  /// تخفیف درصدی (بند ۲۴) — فاز ۸: قفل روی سند تسویه‌وتحویل‌شده
  Future<void> _discountPercent(_CashRow r) async {
    if (r.locked) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('سند تسویه‌شده و تحویل‌شده قابل تغییر نیست'),
        backgroundColor: Colors.orange,
      ));
      return;
    }
    final ctrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final value = await showDialog<double>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تخفیف درصدی — تاییدیه'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            PersianNumberField(
                label: 'درصد', controller: ctrl, hint: '0', allowDecimal: true),
            const SizedBox(height: 8),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(
                labelText: 'توضیح تاییدیه (دلیل تخفیف)',
                hintText: 'مثال: تخفیف وفاداری مشتری',
              ),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف')),
            FilledButton(
              onPressed: () => Navigator.pop(
                  ctx,
                  double.tryParse(
                          toEnglishDigits(ctrl.text).replaceAll(',', '')) ??
                      0),
              child: const Text('تایید و اعمال'),
            ),
          ],
        ),
      ),
    );
    if (value == null || value <= 0 || r.invoiceId == 0) return;
    await InvoiceRepo.applyDiscount(r.invoiceId,
        percent: value,
        ticketId: r.ticket.id,
        note: noteCtrl.text.trim());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تخفیف اعمال شد')));
    _load();
  }

  // ═══ نسخه ۳ — فاز ۹ (بند ۱۷): تایید قلم‌ها در تسویه ═══
  /// نمایش اقلام سفارش قلم‌به‌قلم + تیک تایید الزامی پیش از دریافت وجه
  Future<bool> _confirmItems(BuildContext ctx, _CashRow r) async {
    final db = await Db.instance();
    final items = await db.query('ticket_items',
        where: 'ticket_id = ?', whereArgs: [r.ticket.id], orderBy: 'id');
    var confirmed = false;
    final ok = await showDialog<bool>(
      context: ctx,
      barrierDismissible: false,
      builder: (dctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (sctx, setD) => AlertDialog(
            icon: const Icon(Icons.fact_check_outlined),
            title: const Text('تایید قلم‌های سفارش پیش از تسویه'),
            content: SizedBox(
              width: 460,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (items.isEmpty)
                  const Text('قلمی برای این سفارش ثبت نشده است.')
                else
                  Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: Theme.of(sctx)
                          .colorScheme.outlineVariant),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SingleChildScrollView(
                      child: DataTable(
                        columnSpacing: 14,
                        headingRowHeight: 34,
                        dataRowMinHeight: 30,
                        dataRowMaxHeight: 34,
                        columns: const [
                          DataColumn(label: Text('شرح', style: TextStyle(fontSize: 12))),
                          DataColumn(label: Text('نوع', style: TextStyle(fontSize: 12))),
                          DataColumn(label: Text('تعداد', style: TextStyle(fontSize: 12))),
                          DataColumn(label: Text('قیمت', style: TextStyle(fontSize: 12))),
                          DataColumn(label: Text('جمع', style: TextStyle(fontSize: 12))),
                        ],
                        rows: [
                          for (final it in items)
                            DataRow(cells: [
                              DataCell(SizedBox(
                                  width: 190,
                                  child: Text('${it['description']}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12)))),
                              DataCell(Text(
                                  '${it['kind'] == 'part' ? 'قطعه' : 'خدمت'}',
                                  style: const TextStyle(fontSize: 12))),
                              DataCell(Text(toPersianDigits('${it['qty']}'),
                                  style: const TextStyle(fontSize: 12))),
                              DataCell(Text(money((it['price'] ?? 0) as int),
                                  style: const TextStyle(fontSize: 12))),
                              DataCell(Text(money(
                                  ((it['price'] ?? 0) as int) *
                                      ((it['qty'] ?? 1) as int)),
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold))),
                            ]),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                Wrap(spacing: 14, runSpacing: 4, children: [
                  Text('جمع سند: ${money(r.total)}',
                      style: const TextStyle(fontSize: 12.5)),
                  Text('تخفیف: ${money(r.discount)}',
                      style: const TextStyle(fontSize: 12.5)),
                  Text('پرداخت‌شده: ${money(r.paid)}',
                      style: const TextStyle(fontSize: 12.5)),
                  Text('مانده: ${money(r.remaining)}',
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: r.remaining > 0 ? Colors.red : Colors.green)),
                ]),
                const SizedBox(height: 8),
                CheckboxListTile(
                  value: confirmed,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text(
                      'قلم‌ها را بررسی کردم و تایید می‌کنم',
                      style: TextStyle(fontSize: 12.5)),
                  onChanged: (v) => setD(() => confirmed = v ?? false),
                ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(sctx, false),
                  child: const Text('انصراف')),
              FilledButton(
                onPressed: confirmed
                    ? () => Navigator.pop(sctx, true)
                    : null,
                child: const Text('ادامه و دریافت وجه'),
              ),
            ],
          ),
        ),
      ),
    );
    return ok == true;
  }

  // ═══ نسخه ۳ — فاز ۹ (بند ۱۷): تاییدیه تخفیف — نمایش/اصلاح/حذف ═══
  Future<void> _discountApprovalsDialog(_CashRow r) async {
    await showDialog<void>(
      context: context,
      builder: (dctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          icon: const Icon(Icons.approval),
          title: const Text('تاییدیه‌های تخفیف این سند'),
          content: SizedBox(
            width: 480,
            child: FutureBuilder<List<Map<String, Object?>>>(
              future: InvoiceRepo.listDiscountApprovals(ticketId: r.ticket.id),
              builder: (fctx, snap) {
                final list = snap.data ?? const [];
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(
                      child: CircularProgressIndicator(strokeWidth: 2));
                }
                if (list.isEmpty) {
                  return const Text(
                      'تاییدیه‌ای ثبت نشده است — هر تخفیف نقدی/درصدی که '
                      'با دکمه «تایید و اعمال» ثبت شود، اینجا فهرست می‌شود.');
                }
                return SingleChildScrollView(
                  child: Column(children: [
                    for (final a in list)
                      Card(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        child: ListTile(
                          dense: true,
                          leading: Icon(
                              '${a['kind']}' == 'percent'
                                  ? Icons.percent
                                  : Icons.payments_outlined,
                              size: 20),
                          title: Text(
                              '${'${a['kind']}' == 'percent' ? toPersianDigits((a['percent'] ?? 0).toString()) + '٪' : money((a['amount'] ?? 0) as int)}'
                              '  —  ${toPersianDigits('${(a['created_at'] ?? '').toString().split('T').first}')}',
                              style: const TextStyle(fontSize: 12.5)),
                          subtitle: Text(
                              'تاییدکننده: ${a['user_name'] ?? '—'}'
                              '${'${a['note']}'.isEmpty ? '' : ' | ${a['note']}'}',
                              style: const TextStyle(fontSize: 11.5)),
                          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              tooltip: 'اصلاح تاییدیه',
                              icon: const Icon(Icons.edit_outlined, size: 19),
                              onPressed: () async {
                                Navigator.pop(dctx);
                                await _editDiscountApproval(a);
                              },
                            ),
                            IconButton(
                              tooltip: 'حذف تاییدیه (برگشت تخفیف)',
                              icon: Icon(Icons.delete_outline,
                                  size: 19, color: Colors.red.shade400),
                              onPressed: () async {
                                Navigator.pop(dctx);
                                await _deleteDiscountApproval(a);
                              },
                            ),
                          ]),
                        ),
                      ),
                  ]),
                );
              },
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dctx),
                child: const Text('بستن')),
          ],
        ),
      ),
    );
  }

  Future<void> _editDiscountApproval(Map<String, Object?> a) async {
    if (r_locked(a)) {
      _lockSnack();
      return;
    }
    final id = a['id'] as int;
    final isPercent = '${a['kind']}' == 'percent';
    final ctrl = TextEditingController(
        text: isPercent
            ? '${a['percent'] ?? 0}'
            : '${a['amount'] ?? 0}');
    final noteCtrl = TextEditingController(text: '${a['note'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('اصلاح تاییدیه تخفیف'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            PersianNumberField(
              label: isPercent ? 'درصد جدید' : 'مبلغ جدید (تومان)',
              controller: ctrl,
              hint: '0',
              allowDecimal: isPercent,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(labelText: 'توضیح'),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('اصلاح')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    if (isPercent) {
      final v = double.tryParse(toEnglishDigits(ctrl.text).replaceAll(',', '')) ?? 0;
      if (v <= 0) return;
      await InvoiceRepo.updateDiscountApproval(id, percent: v, note: noteCtrl.text.trim());
    } else {
      final v = int.tryParse(toEnglishDigits(ctrl.text).replaceAll(',', '')) ?? 0;
      if (v <= 0) return;
      await InvoiceRepo.updateDiscountApproval(id, amount: v, note: noteCtrl.text.trim());
    }
    _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تاییدیه اصلاح شد')));
  }

  Future<void> _deleteDiscountApproval(Map<String, Object?> a) async {
    if (r_locked(a)) {
      _lockSnack();
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف تاییدیه تخفیف'),
          content: const Text(
              'با حذف تاییدیه، تخفیف فاکتور به مقدار پیش از این تاییدیه '
              'برمی‌گردد و در لاگ حسابرسی ثبت می‌شود. ادامه؟'),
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
    await InvoiceRepo.deleteDiscountApproval(a['id'] as int);
    _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تاییدیه حذف شد و تخفیف برگشت')));
  }

  /// قفل سند بر اساس invoice/ticket تاییدیه — سند تسویه‌وتحویل‌شده تغییر نمی‌کند
  bool r_locked(Map<String, Object?> a) {
    final tid = a['ticket_id'] as int?;
    if (tid == null) return false;
    for (final row in rows) {
      if (row.ticket.id == tid) return row.locked;
    }
    return false;
  }

  void _lockSnack() {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('سند تسویه‌شده و تحویل‌شده قابل تغییر نیست'),
      backgroundColor: Colors.orange,
    ));
  }

  /// افزودن قلم به سفارش از صندوق (بند ۱۴) — فاز ۸: قفل روی سند تسویه‌وتحویل‌شده
  Future<void> _addItem(_CashRow r) async {
    if (r.locked) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('سند تسویه‌شده و تحویل‌شده قابل تغییر نیست'),
        backgroundColor: Colors.orange,
      ));
      return;
    }
    // v2.2 (مورد ۹ گزارش کاربر) — افزودن قطعه فقط از انبار:
    // انبار → کالای موجود → قیمت فروش (≥ قیمت خرید) + تخفیف قلم
    // خدمات دستی همچنان از صفحه سفارش قابل ثبت است
    final pick = await showDialog<WarehouseItemPick>(
      context: context,
      builder: (_) => const WarehouseItemPicker(),
    );
    if (pick == null) return;
    final effective =
        ((pick.unitPrice * pick.qty - pick.discount) / pick.qty).round();
    // PROD-001 (v3.6.1) — اول خروج انبار با گارد موجودی، سپس ثبت قلم
    try {
      await AccountingService.consumePart(
        partId: pick.partId,
        name: pick.name,
        qty: pick.qty,
        costPrice: pick.buyPrice,
        date: DateTime.now(),
        ticketId: r.ticket.id!,
        warehouseId: pick.warehouseId,
        userId: AppSession.I.currentUser?.id,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('$e'),
        backgroundColor: Colors.red,
      ));
      return;
    }
    await TicketItemRepo.insert(TicketItem(
      ticketId: r.ticket.id!,
      kind: 'part',
      type: 'piece',
      partId: pick.partId,
      description: pick.name,
      qty: pick.qty,
      price: effective,
      userId: AppSession.I.currentUser?.id,
    ));
    await InvoiceRepo.refreshForTicket(r.ticket.id!);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('قلم افزوده و فاکتور به‌روز شد')));
    _load();
  }

  /// کسر قلم از سند — بازطراحی صندوق (بند ۲۴) — فاز ۸: قفل روی سند تسویه‌وتحویل‌شده
  Future<void> _removeItem(_CashRow r) async {
    if (r.locked) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('سند تسویه‌شده و تحویل‌شده قابل تغییر نیست — ابتدا تحویل را برگشت بزنید'),
        backgroundColor: Colors.orange,
      ));
      return;
    }
    final items = await TicketItemRepo.byTicket(r.ticket.id!);
    if (!mounted) return;
    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('قلمی برای کسر ثبت نشده است')));
      return;
    }
    final selected = await showDialog<int>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('کسر قلم از سند'),
          content: SizedBox(
            width: 340,
            height: 280,
            child: ListView(
              children: [
                for (final it in items)
                  ListTile(
                    dense: true,
                    title: Text(it.description),
                    subtitle: Text(
                        '${toPersianDigits('${it.qty}')} × ${money(it.price)}'),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete,
                          size: 18, color: Colors.red),
                      onPressed: () => Navigator.pop(ctx, it.id),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف')),
          ],
        ),
      ),
    );
    if (selected == null) return;
    await TicketItemRepo.delete(selected);
    await InvoiceRepo.refreshForTicket(r.ticket.id!);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('قلم کسر و فاکتور به‌روز شد')));
    _load();
  }

  /// فاز ۸ (K-5) — برگشت تحویل با مجوز + ثبت دلیل الزامی (لاگ کامل)
  Future<void> _undoDeliver(_CashRow r) async {
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('برگشت تحویل سفارش'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'دلیل برگشت (الزامی)',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('برگشت تحویل'),
            ),
          ],
        ),
      ),
    );
    if (reason == null || reason.trim().isEmpty) return;
    final res = await DeliveryService.undoDeliver(r.ticket, reason: reason);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(res.message),
      backgroundColor: res.ok ? null : Colors.red,
    ));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final unsettled = rows.where((r) => !r.settled).toList();
    final settled = rows.where((r) => r.settled).toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTabController(
        length: 2,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('صندوق',
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(width: 12),
                  TextButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('به‌روزرسانی'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const TabBar(
                tabs: [
                  Tab(text: 'تسویه‌نشده (پیش‌فاکتورها)'),
                  Tab(text: 'فاکتورهای تسویه‌شده'),
                ],
              ),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : TabBarView(children: [
                        _table(unsettled, 'cashbox_unsettled'),
                        _table(settled, 'cashbox_settled'),
                      ]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _table(List<_CashRow> list, String tableId) {
    if (list.isEmpty) {
      return const Center(child: Text('ردیفی نیست'));
    }
    return SingleChildScrollView(
      child: DataTablePro<_CashRow>(
        rows: list,
        tableId: tableId,
        searchIndex: (r) => '${r.ticket.code} ${r.customer} ${r.number}',
        onRowTap: (r) => _openSettleSheet(r),
        columns: [
          ProColumn<_CashRow>(
            label: 'کد سفارش',
            display: (r) => r.ticket.code,
            width: 150,
          ),
          ProColumn<_CashRow>(
            label: 'مشتری',
            display: (r) => r.customer,
            width: 150,
            filterable: true,
          ),
          ProColumn<_CashRow>(
            label: 'شماره سند',
            display: (r) => r.number.isEmpty ? '—' : toPersianDigits(r.number),
            width: 170,
          ),
          ProColumn<_CashRow>(
            label: 'جمع',
            display: (r) => money(r.total),
            numeric: (r) => r.total,
            width: 130,
          ),
          ProColumn<_CashRow>(
            label: 'تخفیف',
            display: (r) => money(r.discount),
            numeric: (r) => r.discount,
            width: 110,
          ),
          ProColumn<_CashRow>(
            label: 'پرداخت‌شده',
            display: (r) => money(r.paid),
            numeric: (r) => r.paid,
            width: 130,
          ),
          ProColumn<_CashRow>(
            label: 'مانده',
            display: (r) => money(r.remaining),
            numeric: (r) => r.remaining,
            width: 130,
          ),
          ProColumn<_CashRow>(
            label: 'وضعیت',
            // فاز ۸ (K-5) — وضعیت ترکیبی تسویه/تحویل
            display: (r) => r.settled
                ? (r.delivered
                    ? 'تسویه‌شده و تحویل‌شده'
                    : 'تسویه‌شده ولی تحویل‌نشده')
                : 'بدهکار',
            width: 170,
            filterable: true,
          ),
          ProColumn<_CashRow>(
            label: 'گارانتی',
            // فاز ۸ — «X روز مانده از گارانتی» (برای سندهای گارانتی‌دار)
            display: (r) => r.warrantyEnd == null
                ? '—'
                : r.warrantyDaysLeft >= 0
                    ? '${toPersianDigits('${r.warrantyDaysLeft}')} روز مانده'
                    : 'منقضی',
            width: 120,
          ),
          ProColumn<_CashRow>(
            label: 'عملیات',
            display: (r) => '',
            width: 150,
          ),
        ],
        rowAction: (r) => Wrap(
          spacing: 4,
          children: [
            // بند ۱۰.۷۱ — چاپ/PDF رسید از لیست صندوق
            IconButton(
              tooltip: 'چاپ/PDF رسید',
              icon: const Icon(Icons.picture_as_pdf, size: 18),
              onPressed: () => printTicketReceipt(context, r.ticket),
            ),
            if (!r.settled) ...[
              IconButton(
                tooltip: 'فرم تسویه (بند ۲۴)',
                icon: const Icon(Icons.payments, size: 18),
                onPressed: () => _openSettleSheet(r),
              ),
              IconButton(
                tooltip: 'تخفیف نقدی',
                icon: const Icon(Icons.money_off, size: 18),
                onPressed: () => _discountAmount(r),
              ),
              IconButton(
                tooltip: 'تخفیف درصدی',
                icon: const Icon(Icons.percent, size: 18),
                onPressed: () => _discountPercent(r),
              ),
              IconButton(
                tooltip: 'افزودن قلم',
                icon: const Icon(Icons.playlist_add, size: 18),
                onPressed: () => _addItem(r),
              ),
              IconButton(
                tooltip: 'کسر قلم',
                icon: const Icon(Icons.playlist_remove, size: 18),
                onPressed: () => _removeItem(r),
              ),
            ] else ...[
              if (r.delivered)
                IconButton(
                  tooltip: 'برگشت تحویل با مجوز و ثبت دلیل (فاز ۸)',
                  icon: const Icon(Icons.undo, size: 18, color: Colors.orange),
                  onPressed: () => _undoDeliver(r),
                )
              else
                const Icon(Icons.check_circle, size: 18, color: Colors.green),
            ],
          ],
        ),
      ),
    );
  }
}
