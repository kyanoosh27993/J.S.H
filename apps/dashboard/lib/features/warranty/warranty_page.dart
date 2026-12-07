/// ماژول گارانتی — فاز ۲ + فاز ۶ (بند ۱۵) + فاز ۹ (بند ۲۵، K-6)
/// دفتر گارانتی قلم‌به‌قلم: هر قلم گارانتی‌دار سفارش‌های تحویل‌شده و
/// رکوردهای warranty_records در یک فهرست گروه‌بندی‌شده بر پایه سفارش؛
/// روز باقیمانده رنگ‌بندی‌شده، دو تب «فعال» و «منقضی/غیرفعال» (بند ۲۵:
/// منقضی‌ها در تب غیرفعال)، برگه اقدام هر ردیف: مشاهده سفارش / مشاهده فاکتور /
/// کاهش یا ابطال گارانتی / افزایش مدت — ثبت در warranty_adjusts + حسابرسی.
/// فاز ۹ (K-6): دو لیست جدا «فروخته‌شده ما / خریداری‌شده از فروشنده» +
/// اقلام گارانتی‌دار فاکتورهای ابطالی در هیچ لیستی (فلگ status) +
/// هشدار «گارانتی ما > گارانتی فروشنده» با تایید کاربر و لاگ (در فرم اقلام سفارش).
library;

import 'package:flutter/material.dart';

import '../../core/db/db.dart';
import '../../core/models.dart';
import '../../core/repos.dart';
import '../../core/services/app_session.dart';
import '../../core/services/xlsx_export_service.dart'; // v3.6.6 (آیتم ۵)
import '../../core/services/export_saver.dart';
import '../../core/services/list_print_service.dart'; // v3.6.5 — چاپ گارانتی (آیتم ۳)
import '../../core/theme/theme_config.dart';
import '../../core/utils.dart';
import '../../core/warranty.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/shamsi_date_field.dart';
import '../tickets/ticket_detail.dart';

/// یک ردیف دفتر گارانتی — یا گارانتی سطح سفارش (warranty_records) یا
/// گارانتی یک قلم خاص (ticket_items با warranty_months>0)
class _LedgerRow {
  final int ticketId;
  final String ticketCode;
  final String customerName;
  final String itemName; // سطح سفارش: «گارانتی کل سفارش»
  final bool isOrderLevel;
  final int? itemId;
  final DateTime start;
  final DateTime baseEnd; // تاریخ پایان محاسبه‌شده (پیش از تنظیم‌ها)
  final WarrantyAdjust? adjust; // آخرین تنظیم حاکم — فاز ۹ بند ۲۵
  final int months;

  _LedgerRow({
    required this.ticketId,
    required this.ticketCode,
    required this.customerName,
    required this.itemName,
    required this.isOrderLevel,
    required this.itemId,
    required this.start,
    required this.baseEnd,
    required this.months,
    this.adjust,
  });

  /// تاریخ پایان نمایشی — آخرین تنظیم بر محاسبه اولیه مقدم است
  DateTime get end => adjust?.newEnd ?? baseEnd;

  /// گارانتی ابطال‌شده = غیرفعال
  bool get voided => adjust?.action == 'void';

  int get daysLeft => end.difference(DateTime.now()).inDays;

  /// بند ۲۵ — غیرفعال: ابطال‌شده یا تاریخ گذشته (به تب «منقضی/غیرفعال» می‌رود)
  bool get inactive => voided || daysLeft < 0;

  String get daysFa {
    if (voided) return 'ابطال‌شده';
    if (daysLeft < 0) return 'منقضی — ${toPersianDigits('${-daysLeft}')} روز پیش';
    return toPersianDigits('$daysLeft');
  }

  String get statusFa {
    if (voided) return 'ابطال‌شده';
    if (daysLeft < 0) return 'منقضی';
    if (daysLeft <= 30) return 'نزدیک انقضا';
    return 'فعال';
  }
}

/// فاز ۹ (K-6) — یک ردیف گارانتی خرید از فروشنده (لیست «خریداری‌شده از فروشنده»)
class _PurchaseWRow {
  final String invoiceNumber;
  final String vendorName;
  final DateTime date;
  final String itemName;
  final int qty;
  final int months;
  final int unitCost;
  _PurchaseWRow({
    required this.invoiceNumber,
    required this.vendorName,
    required this.date,
    required this.itemName,
    required this.qty,
    required this.months,
    required this.unitCost,
  });
  DateTime get end =>
      DateTime(date.year, date.month + months, date.day);
  int get daysLeft => end.difference(DateTime.now()).inDays;
  String get daysFa {
    if (daysLeft < 0) return 'منقضی — ${toPersianDigits('${-daysLeft}')} روز پیش';
    return '${toPersianDigits('$daysLeft')} روز';
  }

  String get statusFa {
    if (daysLeft < 0) return 'منقضی';
    if (daysLeft <= 30) return 'نزدیک انقضا';
    return 'فعال';
  }
}

class WarrantyPage extends StatefulWidget {
  const WarrantyPage({super.key});

  @override
  State<WarrantyPage> createState() => _WarrantyPageState();
}

class _WarrantyPageState extends State<WarrantyPage> {
  List<_LedgerRow> allRows = [];
  List<_PurchaseWRow> purchaseRows = []; // فاز ۹ (K-6)
  bool loading = true;
  bool showInactive = false; // بند ۲۵ — تب فعال / منقضی و غیرفعال
  bool showPurchase = false; // فاز ۹ — دو لیست جدا
  String query = '';
  int defaultMonths = 6;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final tickets = await TicketRepo.all();
    final cNames = await CustomerRepo.nameMap();
    final out = <_LedgerRow>[];

    // فاز ۹ (K-6) — اقلام گارانتی‌دار فاکتورهای ابطال‌شده در هیچ لیست
    // گارانتی نمی‌آیند: سفارشی که همه فاکتورهایش ابطالی‌اند حذف می‌شود
    final db = await Db.instance();
    final invRows =
        await db.query('invoices', columns: ['ticket_id', 'status']);
    final hasAnyInvoice = <int>{};
    final hasActiveInvoice = <int>{};
    for (final r in invRows) {
      final tid = (r['ticket_id'] ?? 0) as int;
      if (tid <= 0) continue;
      hasAnyInvoice.add(tid);
      if ('${r['status']}' != 'cancelled') hasActiveInvoice.add(tid);
    }
    bool excludedByCancel(int ticketId) =>
        hasAnyInvoice.contains(ticketId) && !hasActiveInvoice.contains(ticketId);
    // نسخه ۴ — فاز ۲: قلم‌های کاملاً برگشتی (برگشت از فروش فعال) از
    // لیست «فروخته‌شده ما» خارج می‌شوند — کالا نزد فروشگاه است نه مشتری
    final retRows = await db.rawQuery('''
      SELECT sri.ticket_item_id AS tid, SUM(sri.qty) AS q
      FROM sales_return_items sri
      JOIN sales_returns sr ON sr.id = sri.return_id
      WHERE sr.status = 'active' AND COALESCE(sri.ticket_item_id, 0) > 0
      GROUP BY sri.ticket_item_id
    ''');
    final returnedQty = <int, int>{
      for (final r in retRows) (r['tid'] as int): ((r['q'] ?? 0) as num).toInt(),
    };
    // بند ۲۵ — فرمول شروع قلم، همان فرمول WarrantyRepo.upsertForTicket است:
    // شروع = لحظه تحویل (آخرین به‌روزرسانی وضعیت سفارش = updatedAt هنگام
    // ثبت وضعیت delivered) و پایان = ماه شروع + ماه‌های گارانتی قلم.
    // نکته تست فاز ۴: منبع شمارش اقلام گارانتی‌دار (ticket_items) باید
    // تأیید شود — گارانتی قلم فقط از اقلام تحویل‌شده ساخته می‌شود.
    for (final t in tickets) {
      if (t.status != 'delivered') continue;
      if (excludedByCancel(t.id!)) continue; // فاز ۹ — فاکتور ابطالی
      final its = await TicketItemRepo.byTicket(t.id!);
      // PROD-004 (v3.6.1) — شروع گارانتی قلم از گذار واقعی تحویل
      final start = await WarrantyRepo.deliveryStartOf(t.id!,
          fallbackUpdatedAt: t.updatedAt);
      final adjusts = await WarrantyAdjustRepo.forTicket(t.id!);
      WarrantyAdjust? adjustOf(int? itemId) {
        // آخرین تنظیم هر (ticket, item) — ردیف‌ها به ترتیب id ثبت شده‌اند
        WarrantyAdjust? latest;
        for (final a in adjusts) {
          if (a.itemId == itemId) latest = a;
        }
        return latest;
      }

      // گارانتی سطح سفارش — رکورد warranty_records در لحظه تحویل ساخته می‌شود
      final rec = await WarrantyRepo.forTicket(t.id!);
      if (rec != null) {
        out.add(_LedgerRow(
          ticketId: t.id!,
          ticketCode: t.code,
          customerName: cNames[t.customerId] ?? '—',
          itemName: 'گارانتی کل سفارش',
          isOrderLevel: true,
          itemId: null,
          start: rec.startDate,
          baseEnd: rec.endDate,
          months: rec.months,
          adjust: adjustOf(null),
        ));
      }
      // گارانتی قلم‌به‌قلم — هر قلم با warranty_months>0
      for (final it in its) {
        if (it.warrantyMonths <= 0) continue;
        // نسخه ۴ — قلم کاملاً برگشتی گارانتی ندارد (کالا برگشته)
        if (it.id != null &&
            (returnedQty[it.id!] ?? 0) >= it.qty) continue;
        out.add(_LedgerRow(
          ticketId: t.id!,
          ticketCode: t.code,
          customerName: cNames[t.customerId] ?? '—',
          itemName: it.description,
          isOrderLevel: false,
          itemId: it.id,
          start: start,
          baseEnd: DateTime(start.year, start.month + it.warrantyMonths, start.day),
          months: it.warrantyMonths,
          adjust: adjustOf(it.id),
        ));
      }
    }

    // گروه‌بندی بر پایه سفارش: مرتب بر کد سفارش، روزهای باقیمانده صعودی
    out.sort((a, b) {
      final c = a.ticketCode.compareTo(b.ticketCode);
      if (c != 0) return c;
      return a.daysLeft.compareTo(b.daysLeft);
    });

    // فاز ۹ (K-6) — لیست گارانتی‌های خریداری‌شده از فروشنده
    // (اقلام گارانتی‌دار فاکتورهای خرید؛ فاکتور حذف‌شده اصلاً ردیف ندارد)
    // نسخه ۴ — فاز ۳: قلم‌های کاملاً برگشتی به فروشنده از این لیست خارج می‌شوند
    final pretRows = await db.rawQuery('''
      SELECT pri.purchase_item_id AS pid, SUM(pri.qty) AS q
      FROM purchase_return_items pri
      JOIN purchase_returns pr ON pr.id = pri.return_id
      WHERE pr.status = 'active' AND COALESCE(pri.purchase_item_id, 0) > 0
      GROUP BY pri.purchase_item_id
    ''');
    final purReturnedQty = <int, int>{
      for (final r in pretRows) (r['pid'] as int): ((r['q'] ?? 0) as num).toInt(),
    };
    final purRows = await db.rawQuery('''
      SELECT pi.id AS item_id, pi.name AS item_name, pi.qty, pi.warranty_months,
             pi.unit_cost, pin.number, pin.vendor_name, pin.date
      FROM purchase_items pi
      JOIN purchase_invoices pin ON pin.id = pi.invoice_id
      WHERE pi.has_warranty = 1 AND pi.warranty_months > 0
      ORDER BY pin.date DESC, pi.id DESC
    ''');
    final pur = [
      for (final r in purRows)
        // نسخه ۴ — قلم کاملاً برگشتی به فروشنده گارانتی ندارد (کالا برگشته)
        if ((purReturnedQty[(r['item_id'] as int)] ?? 0) <
            ((r['qty'] ?? 1) as num).toInt())
          _PurchaseWRow(
            invoiceNumber: '${r['number']}',
            vendorName: '${r['vendor_name']}',
            date: DateTime.tryParse('${r['date']}') ?? DateTime.now(),
            itemName: '${r['item_name']}',
            qty: ((r['qty'] ?? 1) as num).toInt(),
            months: ((r['warranty_months'] ?? 0) as num).toInt(),
            unitCost: ((r['unit_cost'] ?? 0) as num).toInt(),
          ),
    ];

    final months = await WarrantyRepo.defaultMonths();
    if (!mounted) return;
    setState(() {
      allRows = out;
      purchaseRows = pur;
      defaultMonths = months;
      loading = false;
    });
  }

  List<_LedgerRow> get _filtered {
    final q = toEnglishDigits(query.trim().toLowerCase());
    return allRows.where((r) {
      if (r.inactive != showInactive) return false;
      if (q.isEmpty) return true;
      return '${r.ticketCode} ${r.customerName} ${r.itemName} ${r.statusFa}'
          .toLowerCase()
          .contains(q);
    }).toList();
  }

  /// گروه‌بندی ردیف‌ها بر پایه سفارش — سربرگ هر گروه: کد سفارش و مشتری
  Map<String, List<_LedgerRow>> get _grouped {
    final map = <String, List<_LedgerRow>>{};
    for (final r in _filtered) {
      map.putIfAbsent('${r.ticketCode} — ${r.customerName}', () => []).add(r);
    }
    return map;
  }

  int get _nActive =>
      allRows.where((r) => !r.inactive && !r.voided && r.daysLeft > 30).length;
  int get _nExpiring => allRows
      .where((r) => !r.inactive && !r.voided && r.daysLeft <= 30)
      .length;
  int get _nInactive => allRows.where((r) => r.inactive).length;

  int get _userId => AppSession.I.currentUser?.id ?? 0;

  // ── برگه اقدام ردیف (بند ۲۵) ──────────────────────────────────────────

  Future<void> _rowActions(_LedgerRow r) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.receipt_long),
                title: const Text('مشاهده سفارش'),
                onTap: () => Navigator.pop(ctx, 'ticket'),
              ),
              ListTile(
                leading: const Icon(Icons.request_quote),
                title: const Text('مشاهده فاکتور'),
                onTap: () => Navigator.pop(ctx, 'invoice'),
              ),
              ListTile(
                leading: const Icon(Icons.picture_as_pdf),
                title: const Text('چاپ PDF گارانتی'),
                onTap: () => Navigator.pop(ctx, 'print'),
              ),
              ListTile(
                leading: Icon(Icons.content_cut,
                    color: Theme.of(ctx).colorScheme.error),
                title: const Text('کاهش/ابطال گارانتی'),
                onTap: () => Navigator.pop(ctx, 'reduce'),
              ),
              ListTile(
                leading: const Icon(Icons.update),
                title: const Text('افزایش مدت'),
                onTap: () => Navigator.pop(ctx, 'extend'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'ticket':
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => TicketDetailPage(ticketId: r.ticketId),
        ));
        _load();
        break;
      case 'invoice':
        await _showInvoice(r);
        break;
      case 'print':
        // v3.6.5 (آیتم ۳) — چاپ PDF مشخصات گارانتی
        await ListPrintService.printList(
          context,
          title: 'سند گارانتی — ${r.itemName}',
          fileName: 'warranty_${r.ticketId}${r.itemId ?? ''}',
          columns: ['مورد', 'مقدار'],
          rows: [
            ['سفارش', toPersianDigits(r.ticketCode)],
            ['مشتری', r.customerName],
            ['کالا', r.itemName],
            ['مدت گارانتی', '${toPersianDigits('${r.months}')} ماه'],
            ['شروع', shamsiDate(r.start)],
            ['پایان', shamsiDate(r.baseEnd)],
            ['وضعیت', r.voided ? 'ابطال‌شده' : 'فعال'],
          ],
        );
        break;
      case 'reduce':
        await _reduceOrVoid(r);
        break;
      case 'extend':
        await _extendMonths(r);
        break;
    }
  }

  /// مشاهده فاکتور — فاکتورها سربرگ سراسری هستند؛ اطلاعات سند سفارش در
  /// دیالوگ از InvoiceRepo.mainForTicket نشان داده می‌شود.
  Future<void> _showInvoice(_LedgerRow r) async {
    final inv = await InvoiceRepo.mainForTicket(r.ticketId);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('سند سفارش ${toPersianDigits(r.ticketCode)}'),
          content: inv == null
              ? const Text('برای این سفارش سندی صادر نشده است.')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('شماره: ${toPersianDigits((inv['number'] ?? '') as String)}'),
                    Text(
                        'نوع: ${(inv['kind'] ?? '') == InvoiceRepo.kindPre ? 'پیش‌فاکتور' : 'فاکتور قطعی'}'),
                    Text('جمع: ${moneyToman((inv['total'] ?? 0) as int)}'),
                    Text('مانده: ${moneyToman((inv['remaining'] ?? 0) as int)}'),
                    if ((inv['status'] ?? '') == 'cancelled')
                      Text('وضعیت: ابطال‌شده — دلیل: ${(inv['cancel_reason'] ?? '') as String}',
                          style: const TextStyle(color: Colors.red)),
                  ],
                ),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('خب')),
          ],
        ),
      ),
    );
  }

  /// کاهش مدت یا ابطال کامل — تاریخ پایان جدید + دلیل، ثبت در
  /// warranty_adjusts با action reduce/void + لاگ حسابرسی warranty_adjust
  Future<void> _reduceOrVoid(_LedgerRow r) async {
    final reasonCtrl = TextEditingController();
    DateTime? newEnd;
    var voidIt = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text('کاهش/ابطال گارانتی ${toPersianDigits(r.ticketCode)}'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('کاهش مدت'), icon: Icon(Icons.content_cut, size: 16)),
                      ButtonSegment(value: true, label: Text('ابطال کامل'), icon: Icon(Icons.block, size: 16)),
                    ],
                    selected: {voidIt},
                    onSelectionChanged: (s) => setD(() => voidIt = s.first),
                  ),
                  const SizedBox(height: 10),
                  Text(
                      'پایان فعلی: ${shamsiDate(r.end)}',
                      style: const TextStyle(fontSize: 12.5)),
                  const SizedBox(height: 10),
                  if (!voidIt) ...[
                    SizedBox(
                      width: 220,
                      child: ShamsiDateField(
                        label: 'تاریخ پایان جدید (شمسی)',
                        initial: r.end,
                        onChanged: (d) => newEnd = d,
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                  TextField(
                    controller: reasonCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'دلیل (ثبت در گزارش فعالیت‌ها)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('انصراف')),
              FilledButton(
                onPressed: () {
                  if (!voidIt && newEnd == null) return;
                  Navigator.pop(ctx, true);
                },
                child: const Text('ثبت'),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final reason = reasonCtrl.text.trim();
    await WarrantyAdjustRepo.add(
      ticketId: r.ticketId,
      itemId: r.itemId,
      oldEnd: r.end,
      newEnd: voidIt ? DateTime.now() : newEnd!,
      action: voidIt ? 'void' : 'reduce',
      reason: reason,
      userId: _userId,
    );
    _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(voidIt
            ? 'گارانتی ${toPersianDigits(r.ticketCode)} ابطال شد'
            : 'تاریخ پایان گارانتی ${toPersianDigits(r.ticketCode)} به ${shamsiDate(newEnd!)} تغییر کرد'),
      ));
    }
  }

  /// افزایش مدت — افزودن ماه به پایان فعلی، ثبت در warranty_adjusts (extend)
  Future<void> _extendMonths(_LedgerRow r) async {
    final ctrl = TextEditingController(text: '$defaultMonths');
    final months = await showDialog<int>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('افزایش مدت گارانتی ${toPersianDigits(r.ticketCode)}'),
          content: TextField(
            controller: ctrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
                labelText: 'چند ماه افزوده شود؟'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: () => Navigator.pop(
                    ctx, int.tryParse(toEnglishDigits(ctrl.text))),
                child: const Text('افزودن')),
          ],
        ),
      ),
    );
    if (months == null || months <= 0 || !mounted) return;
    final base = r.end;
    await WarrantyAdjustRepo.add(
      ticketId: r.ticketId,
      itemId: r.itemId,
      oldEnd: base,
      newEnd: DateTime(base.year, base.month + months, base.day),
      action: 'extend',
      reason: 'افزایش $months ماه',
      userId: _userId,
    );
    _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'گارانتی ${toPersianDigits(r.ticketCode)} $months ماه افزایش یافت')));
    }
  }

  // ── رابط کاربری ────────────────────────────────────────────────────────

  /// v3.6.6 (آیتم ۵) — خروجی اکسل دفتر گارانتی (پیش‌تر اصلاً وجود نداشت)
  Future<void> _exportExcel() async {
    try {
      if (showPurchase) {
        final rows = _purchaseFiltered;
        final bytes = await XlsxExportService.buildAsync(
          'گارانتی‌های خریداری‌شده از فروشنده',
          const ['ردیف', 'کد خرید', 'فروشنده', 'کالا', 'شروع', 'پایان', 'مدت (ماه)'],
          [
            for (var i = 0; i < rows.length; i++)
              [
                '${i + 1}',
                '${rows[i].invoiceNumber}',
                '${rows[i].vendorName}',
                '${rows[i].itemName}',
                shamsiDate(rows[i].date),
                shamsiDate(rows[i].end),
                '${rows[i].months}',
              ]
          ],
        );
        final path = await ExportSaver.saveBytes(context, bytes, 'warranty-purchase.xlsx');
        if (path != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('اکسل ذخیره شد: $path')));
        }
        return;
      }
      final rows = _filtered;
      final bytes = await XlsxExportService.buildAsync(
        'دفتر گارانتی',
        const [
          'ردیف', 'کد سفارش', 'مشتری', 'قلم', 'نوع',
          'شروع گارانتی', 'پایان پایه', 'مدت (ماه)', 'وضعیت',
        ],
        [
          for (var i = 0; i < rows.length; i++)
            [
              '${i + 1}',
              rows[i].ticketCode,
              rows[i].customerName,
              rows[i].itemName,
              rows[i].isOrderLevel ? 'کل سفارش' : 'قلم',
              shamsiDate(rows[i].start),
              shamsiDate(rows[i].baseEnd),
              '${rows[i].months}',
              rows[i].inactive ? 'منقضی/غیرفعال' : 'فعال',
            ]
        ],
      );
      final path = await ExportSaver.saveBytes(context, bytes, 'warranty.xlsx');
      if (path != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('اکسل ذخیره شد: $path')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('خطا در ساخت اکسل: $e'),
        backgroundColor: Colors.red,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = AppThemeScope.of(context);
    final p = cfg.palette;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // قاعده ۴ — سربرگ Wrap است تا در عرض باریک هم سرریز نکند
            Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AppText('دفتر گارانتی — قلم‌به‌قلم (بند ۲۵)',
                    style: Theme.of(context).textTheme.titleLarge),
                // فاز ۹ (K-6) — دو لیست جدا: فروخته‌شده ما / خریداری‌شده از فروشنده
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                        value: false,
                        label: Text('فروخته‌شده ما'),
                        icon: Icon(Icons.sell_outlined, size: 15)),
                    ButtonSegment(
                        value: true,
                        label: Text('خریداری‌شده از فروشنده'),
                        icon: Icon(Icons.storefront_outlined, size: 15)),
                  ],
                  selected: {showPurchase},
                  onSelectionChanged: (s) =>
                      setState(() => showPurchase = s.first),
                ),
                // v3.6.6 (آیتم ۵) — خروجی اکسل دفتر گارانتی
                OutlinedButton.icon(
                  onPressed: _exportExcel,
                  icon: const Icon(Icons.table_view, size: 17),
                  label: const Text('خروجی اکسل'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (!showPurchase) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _chip('فعال', _nActive, p.success),
                  _chip('نزدیک انقضا', _nExpiring, p.warning),
                  _chip('منقضی/غیرفعال', _nInactive, p.danger),
                  SizedBox(
                    width: 200,
                    child: TextField(
                      onChanged: (v) => setState(() => query = v),
                      decoration: const InputDecoration(
                        isDense: true,
                        prefixIcon: Icon(Icons.search, size: 18),
                        hintText: 'جستجوی سفارش/مشتری/قلم',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'به‌روزرسانی',
                    icon: const Icon(Icons.refresh, size: 18),
                    onPressed: () {
                      setState(() => loading = true);
                      _load();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('فعال')),
                  ButtonSegment(value: true, label: Text('منقضی/غیرفعال')),
                ],
                selected: {showInactive},
                onSelectionChanged: (s) => setState(() => showInactive = s.first),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: AppText(
                  'هنگام تحویل، گارانتی کل سفارش و هر قلم گارانتی‌دار جدا ثبت می‌شود؛ '
                  'کلیک روی هر ردیف: مشاهده سفارش، مشاهده فاکتور، کاهش/ابطال یا افزایش مدت '
                  '(تاریخ پایان آخرین تنظیم حاکم است). اقلام گارانتی‌دار فاکتورهای ابطالی '
                  'در هیچ لیستی نمی‌آیند (فاز ۹).',
                  style: TextStyle(
                      fontSize: 12, height: 1.7, color: p.textSecondary),
                ),
              ),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : _buildLedger(p),
              ),
            ] else ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'به‌روزرسانی',
                    icon: const Icon(Icons.refresh, size: 18),
                    onPressed: () {
                      setState(() => loading = true);
                      _load();
                    },
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: AppText(
                  'گارانتی‌هایی که فروشنده به ما داده است (اقلام گارانتی‌دار فاکتورهای خرید) — '
                  'پایان گارانتی از تاریخ خرید + مدت؛ اقلام فاکتورهای حذف‌شده در لیست نیستند.',
                  style: TextStyle(
                      fontSize: 12, height: 1.7, color: p.textSecondary),
                ),
              ),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : _buildPurchaseList(p),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLedger(p) {
    final groups = _grouped;
    if (groups.isEmpty) {
      return Center(
        child: AppText(
          showInactive
              ? 'مورد منقضی یا ابطال‌شده‌ای نیست — همه گارانتی‌ها فعال‌اند'
              : 'قلم گارانتی‌داری فعال نیست — گارانتی در جزئیات سفارش و هنگام تحویل ثبت می‌شود',
          style: TextStyle(color: p.textSecondary, fontSize: 13),
        ),
      );
    }
    return ListView(
      children: [
        for (final e in groups.entries) ...[
          // سربرگ گروه سفارش
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: p.surfaceAlt,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: p.border, width: 0.7),
            ),
            child: Row(
              children: [
                Icon(Icons.receipt_long,
                    size: 15, color: p.textSecondary),
                const SizedBox(width: 6),
                AppText(e.key,
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.bold)),
                const Spacer(),
                AppNumText(
                    '${toPersianDigits('${e.value.length}')} قلم',
                    style: TextStyle(fontSize: 11.5, color: p.textSecondary)),
              ],
            ),
          ),
          for (final r in e.value) _ledgerCard(r, p),
        ],
      ],
    );
  }

  Widget _ledgerCard(_LedgerRow r, p) {
    // رنگ روز باقیمانده — سبز فعال، کهربایی نزدیک انقضا، قرمز منقضی، خاکستری ابطال
    final color = r.voided
        ? Colors.grey
        : r.daysLeft < 0
            ? p.danger
            : r.daysLeft <= 30
                ? p.warning
                : p.success;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: () => _rowActions(r),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              Icon(
                r.isOrderLevel ? Icons.inventory_2 : Icons.widgets,
                size: 17,
                color: p.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText(r.itemName,
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600)),
                    if (r.adjust != null)
                      Text(
                        '${r.adjust!.actionFa}: ${shamsiDate(r.adjust!.oldEnd)} ← ${shamsiDate(r.adjust!.newEnd)}'
                        '${r.adjust!.reason.isEmpty ? '' : ' — ${r.adjust!.reason}'}',
                        style: TextStyle(
                            fontSize: 10.5,
                            color: r.voided
                                ? Colors.grey
                                : p.textSecondary,
                            fontStyle: FontStyle.italic),
                      ),
                  ],
                ),
              ),
              Expanded(
                flex: 2,
                child: Text('شروع: ${shamsiDate(r.start)}',
                    style: const TextStyle(fontSize: 11.5)),
              ),
              Expanded(
                flex: 2,
                child: Text('پایان: ${shamsiDate(r.end)}',
                    style: const TextStyle(fontSize: 11.5)),
              ),
              Expanded(
                flex: 2,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border:
                        Border.all(color: color.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    '${r.daysFa} — ${r.statusFa}',
                    style: TextStyle(
                        fontSize: 11, fontWeight: FontWeight.bold,
                        color: color),
                  ),
                ),
              ),
              const Icon(Icons.more_vert, size: 16, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(String label, int n, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Chip(
        backgroundColor: color.withValues(alpha: 0.14),
        side: BorderSide(color: color.withValues(alpha: 0.4)),
        avatar: Icon(
            n > 0 ? Icons.circle : Icons.radio_button_unchecked,
            size: 12,
            color: color),
        label: AppNumText('$label: ${toPersianDigits('$n')}',
            style: TextStyle(fontSize: 11.5, color: color)),
      ),
    );
  }

  // ── فاز ۹ (K-6) — لیست گارانتی‌های خریداری‌شده از فروشنده ──
  List<_PurchaseWRow> get _purchaseFiltered {
    final q = toEnglishDigits(query.trim().toLowerCase());
    if (q.isEmpty) return purchaseRows;
    return purchaseRows
        .where((r) => '${r.invoiceNumber} ${r.vendorName} ${r.itemName}'
            .toLowerCase()
            .contains(q))
        .toList();
  }

  Widget _buildPurchaseList(p) {
    final rows = _purchaseFiltered;
    if (rows.isEmpty) {
      return Center(
        child: AppText(
          'گارانتی خریداری‌شده از فروشنده ثبت نشده — در فاکتور خرید برای هر قلم گارانتی و مدت آن را ثبت کنید',
          style: TextStyle(color: p.textSecondary, fontSize: 13),
        ),
      );
    }
    return ListView(
      children: [
        for (final r in rows) _purchaseCard(r, p),
      ],
    );
  }

  Widget _purchaseCard(_PurchaseWRow r, p) {
    final color = r.daysLeft < 0
        ? p.danger
        : r.daysLeft <= 30
            ? p.warning
            : p.success;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            Icon(Icons.storefront_outlined, size: 17, color: p.textSecondary),
            const SizedBox(width: 8),
            Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppText(r.itemName,
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w600)),
                  Text(
                      'فروشنده: ${r.vendorName} | فاکتور: ${toPersianDigits(r.invoiceNumber)} | '
                      '${toPersianDigits('${r.qty}')} عدد — ${r.months} ماه گارانتی فروشنده',
                      style: TextStyle(
                          fontSize: 10.5, color: p.textSecondary)),
                ],
              ),
            ),
            Expanded(
              flex: 2,
              child: Text('خرید: ${shamsiDate(r.date)}',
                  style: const TextStyle(fontSize: 11.5)),
            ),
            Expanded(
              flex: 2,
              child: Text('پایان: ${shamsiDate(r.end)}',
                  style: const TextStyle(fontSize: 11.5)),
            ),
            Expanded(
              flex: 2,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: color.withValues(alpha: 0.45)),
                ),
                child: Text(
                  '${r.daysFa} — ${r.statusFa}',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: color),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
