/// صفحه سفارشات — فاز ۵ (بند ۱۲)
/// لیست همه سفارشات پذیرش‌شده با کلیه جزئیات؛ صدور پیش‌فاکتور برای سفارشات
/// قبل از تحویل و فاکتور فروش برای تحویل‌شده‌ها؛ جستجو/فیلتر؛ QR سند؛
/// باز کردن سند با تایپ شماره (بند ۶ جدید).
library;


import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../../core/services/export_saver.dart';

import '../../core/constants.dart';
import '../../core/services/mobile_link_service.dart';
import '../../core/services/pair_service.dart';
import '../../core/db/db.dart';
import '../../core/services/xlsx_export_service.dart';
import '../../core/models.dart';
import '../../core/repos.dart';
import '../../core/services/a5_receipt_service.dart';
import '../../core/services/app_session.dart';
import '../../core/services/attach_service.dart';
import '../../core/services/print_form_service.dart';
import '../../core/services/auth_service.dart' show kRoleCreator;
import '../../core/utils.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/data_table_pro.dart';
import '../../shared/widgets/persian_number_field.dart';
import '../../shared/widgets/qr_box.dart';
import '../tickets/ticket_detail.dart';
import 'barcode_scanner.dart';

/// نتیجه دیالوگ کادر هزینه/تخفیف/خسارت — بند ۱۲
typedef _Financials = ({
  int cost,
  int discount,
  int damage,
  int? damageUserId,
  String note,
});

/// کادر هزینه/تخفیف/خسارت + انتخاب کاربر خسارت‌زننده (بند ۱۲)
/// فقط هنگام صدور فاکتور قطعی یا «اصلاح مبالغ» نمایش داده می‌شود.
Future<_Financials?> showFinancialsDialog(
  BuildContext context, {
  int cost = 0,
  int discount = 0,
  int damage = 0,
  int? damageUserId,
  String note = '',
}) async {
  final costCtrl = TextEditingController(text: '$cost');
  final discCtrl = TextEditingController(text: '$discount');
  final dmgCtrl = TextEditingController(text: '$damage');
  final noteCtrl = TextEditingController(text: note);
  int? dmgUser = damageUserId;
  final users = (await UserRepo.list())
      .where((u) => ((u['is_active'] ?? 1) as int) == 1 &&
          (u['role'] ?? '') != kRoleCreator)
      .toList();
  return showDialog<_Financials>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: StatefulBuilder(
        builder: (ctx, sbSet) => AlertDialog(
          title: const Text('هزینه، تخفیف و خسارت (بند ۱۲)'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PersianNumberField(
                    label: 'هزینه (تومان)', controller: costCtrl, hint: '0'),
                const SizedBox(height: 8),
                PersianNumberField(
                    label: 'تخفیف (تومان)', controller: discCtrl, hint: '0'),
                const SizedBox(height: 8),
                PersianNumberField(
                    label: 'خسارت (تومان)', controller: dmgCtrl, hint: '0'),
                const SizedBox(height: 8),
                DropdownButtonFormField<int?>(
                  value: dmgUser,
                  decoration: const InputDecoration(
                    labelText: 'کاربر خسارت‌زننده (در صورت وارد کردن خسارت)',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                        value: null, child: Text('— بدون کاربر —')),
                    for (final u in users)
                      DropdownMenuItem<int?>(
                        value: u['id'] as int?,
                        child: Text(
                            '${(u['display_name'] ?? '') as String} (${u['username']})'),
                      ),
                  ],
                  onChanged: (v) => sbSet(() => dmgUser = v),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: noteCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'یادداشت سود (اختیاری)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف')),
            FilledButton(
              onPressed: () {
                int parse(TextEditingController c) => int.tryParse(
                        toEnglishDigits(c.text).replaceAll(',', '')) ??
                    0;
                Navigator.pop(
                  ctx,
                  (
                    cost: parse(costCtrl),
                    discount: parse(discCtrl),
                    damage: parse(dmgCtrl),
                    damageUserId:
                        parse(dmgCtrl) > 0 ? dmgUser : null,
                    note: noteCtrl.text.trim(),
                  ),
                );
              },
              child: const Text('ثبت'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// چاپ/PDF رسید سفارش — بند ۱۰.۷۱ (بدون دیالوگ؛ برگ مشتری)
/// v0.14.3 — پیش‌فرض چاپ، فرم‌های فایل ورد است (رسید سپردن/تعهد/تحویل/تست)
/// که بدون هیچ قالب سفارشی هم کار می‌کنند؛ اگر کاربر قالب شخصی ساخته باشد
/// همان جانمایی شخصی استفاده می‌شود. [formKey] یکی از کلیدهای PrintFormService.forms.
Future<void> printTicketReceipt(BuildContext context, Ticket t,
    {String formKey = 'intake'}) async {
  final mess = ScaffoldMessenger.of(context);
  try {
    final customer = await CustomerRepo.byId(t.customerId);
    final device = await DeviceRepo.byId(t.deviceId);
    if (customer == null || device == null) {
      throw Exception('مشتری یا دستگاه سفارش یافت نشد');
    }
    final path = await PrintFormService.buildForTicket(
      formKey: formKey,
      ticket: t,
      customer: customer,
      device: device,
    );
    await ExportSaver.printOrSave(context, path,
        'receipt-${t.code}-${PrintFormService.forms[formKey] ?? formKey}.pdf');
  } catch (e) {
    mess.showSnackBar(SnackBar(
      content: Text('خطا در ساخت PDF: $e'),
      backgroundColor: Colors.red,
    ));
  }
}

/// چاپ رسید سه‌برگی کلاسیک A5 — برگ مشتری (مسیر قدیمی برای انتخاب کاربر)
Future<void> printTicketA5Sheets(BuildContext context, Ticket t) async {
  final mess = ScaffoldMessenger.of(context);
  try {
    final shop = await SettingsRepo.all();
    final customer = await CustomerRepo.byId(t.customerId);
    final device = await DeviceRepo.byId(t.deviceId);
    if (customer == null || device == null) {
      throw Exception('مشتری یا دستگاه سفارش یافت نشد');
    }
    final items = await TicketItemRepo.byTicket(t.id!);
    final path = await A5ReceiptService.build(
      shop: shop,
      ticket: t,
      customer: customer,
      device: device,
      items: items,
      sheets: (true, false, false),
    );
    await ExportSaver.printOrSave(context, path, 'receipt-${t.code}-A5.pdf');
  } catch (e) {
    mess.showSnackBar(SnackBar(
      content: Text('خطا در ساخت PDF: $e'),
      backgroundColor: Colors.red,
    ));
  }
}

/// منوی انتخاب فرم چاپ — v0.14.3: چهار فرم فایل ورد + رسید سه‌برگی کلاسیک
Future<void> showPrintMenu(BuildContext context, Ticket t) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('چاپ فرم سفارش',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          ),
          for (final e in const [
            MapEntry('intake', 'رسید سپردن دستگاه (فرم کارگاه)'),
            MapEntry('intake_commitment', 'رسید تعهد سفارش تعمیرات گوشی'),
            MapEntry('delivery', 'رسید تحویل گوشی'),
            MapEntry('test_ok', 'فرم تست کامل گوشی'),
          ])
            ListTile(
              leading: const Icon(Icons.picture_as_pdf, size: 19),
              title: Text(e.value, style: const TextStyle(fontSize: 13)),
              onTap: () => Navigator.pop(ctx, e.key),
            ),
          const Divider(height: 8),
          ListTile(
            leading: const Icon(Icons.copy_all, size: 19),
            title: const Text('رسید سه‌برگی کلاسیک (A5)',
                style: TextStyle(fontSize: 13)),
            onTap: () => Navigator.pop(ctx, 'a5'),
          ),
          const SizedBox(height: 6),
        ]),
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'a5') {
    await printTicketA5Sheets(context, t);
  } else {
    await printTicketReceipt(context, t, formKey: choice);
  }
}

/// نسخه ۳ — فاز ۳ (بند ۵ گزارش کاربر): خروجی اکسل کامل سفارش‌ها
/// همه جزئیات ریز: کد سفارش، تاریخ و ساعت ثبت، کاربر ثبت‌کننده و مسئول،
/// مشخصات کامل مشتری (نام/پدر/تلفن/کدملی/برچسب)، دستگاه (مدل/دسته/سریال)،
/// اعلام خرابی، وضعیت ظاهری، برآورد، بیعانه، پترن قفل، لوازم همراه، وضعیت،
/// شماره سند و نوع آن، تعداد و جمع اقلام
Future<void> exportOrdersExcelFull(BuildContext context, List<Ticket> tickets) async {
  final mess = ScaffoldMessenger.of(context);
  try {
    // نگاشت کامل مشتریان و دستگاه‌ها — کوئری تجمیعی (قاعده ۱۱)
    final db = await Db.instance();
    final custMap = {
      for (final r in await db.query('customers'))
        (r['id'] as int): Customer.fromMap(r)
    };
    final devMap = {
      for (final r in await db.query('devices'))
        (r['id'] as int): Device.fromMap(r)
    };

    final invoices = await InvoiceRepo.allByTicketMap();
    final sums = await TicketItemRepo.sumsForAllTickets();
    final users = <int, String>{};
    try {
      for (final u in await UserRepo.list()) {
        users[u['id'] as int] = ((u['display_name'] ?? '') as String)
                .isNotEmpty
            ? (u['display_name'] as String)
            : (u['username'] as String);
      }
    } catch (_) {}
    String userOf(int? id) => id == null ? '' : (users[id] ?? 'کاربر #$id');

    const statusFa = {
      'intake': 'پذیرش',
      'diagnosis': 'عیب‌یابی',
      'waiting_part': 'انتظار قطعه',
      'repairing': 'در حال تعمیر',
      'ready': 'آماده تحویل',
      'delivered': 'تحویل شده',
      'cancelled': 'ابطال شده',
    };

    final header = [
      'ردیف', 'کد سفارش', 'تاریخ و ساعت ثبت', 'کاربر ثبت‌کننده',
      'نام مشتری', 'نام پدر', 'تلفن', 'کد ملی', 'برچسب مشتری',
      'مدل دستگاه', 'دسته', 'شماره سریال', 'عیب اعلامی (اعلام خرابی)',
      'وضعیت ظاهری', 'قیمت احتمالی (تومان)', 'بیعانه (تومان)',
      'پترن قفل', 'لوازم همراه', 'وضعیت سفارش', 'تاریخ پذیرش',
      'تاریخ و ساعت تحویل', 'کاربر مسئول', 'شماره سند', 'نوع سند',
      'جمع اقلام (تومان)',
    ];
    final rows = <List<String>>[];
    var i = 1;
    for (final t in tickets) {
      final c = custMap[t.customerId];
      final d = devMap[t.deviceId];
      final inv = invoices[t.id];
      final invKind = inv == null
          ? ''
          : (inv['kind'] == 'pre' ? 'پیش‌فاکتور' : 'فاکتور فروش');
      final due = t.dueUnknown
          ? 'بعد از بررسی اعلام می‌گردد'
          : '${shamsiDate(t.dueDate)} — ${toPersianDigits(t.dueTime)}';
      rows.add([
        '$i',
        t.code,
        t.createdAt.isEmpty
            ? ''
            : (DateTime.tryParse(t.createdAt) == null
                ? ''
                : shamsiDateTime(DateTime.tryParse(t.createdAt)!)),
        userOf(t.createdBy),
        c?.name ?? '',
        c?.fatherName ?? '',
        c?.phone ?? '',
        c?.nationalId ?? '',
        c?.tag ?? '',
        d?.model ?? '',
        d?.category ?? '',
        d?.serial ?? '',
        t.defect,
        t.phoneState,
        t.estimateAmount > 0 ? '${t.estimateAmount}' : '',
        t.depositAmount > 0 ? '${t.depositAmount}' : '',
        t.lockPattern,
        t.accessories.join('، '),
        statusFa[t.status] ?? t.status,
        shamsiDate(t.intakeDate),
        due,
        userOf(t.assignedTo),
        inv == null ? '' : '${inv['number'] ?? ''}',
        invKind,
        '${sums[t.id] ?? 0}',
      ]);
      i++;
    }
    final bytes = XlsxExportService.build(
      'خروجی کامل سفارش‌ها — ${toPersianDigits(shamsiDate(DateTime.now()))}',
      header,
      rows,
      sheetName: 'سفارش‌ها',
    );
    final path = await ExportSaver.saveBytes(
        context, bytes, 'orders-full-${DateTime.now().millisecondsSinceEpoch}.xlsx');
    if (path != null) {
      mess.showSnackBar(SnackBar(content: Text('خروجی اکسل کامل ذخیره شد: $path')));
    }
  } catch (e) {
    mess.showSnackBar(SnackBar(
      content: Text('خطا در خروجی اکسل: $e'),
      backgroundColor: Colors.red,
    ));
  }
}

class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key});

  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  bool loading = true;
  List<Ticket> tickets = [];
  Map<int, String> customerNames = {};
  Map<int, Map<String, Object?>> invoicesByTicket = {};

  // بند ۱۰.۶۰ — نتیجه اسکن بارکد برای جستجو (null = بدون فیلتر اسکن)
  String? scanQuery;

  // قابلیت‌های موبایل (اسکنر) فقط روی اندروید
  bool get _isMobile => !kIsWeb && Platform.isAndroid;

  /// بند ۱۰.۶۰ — اسکن بارکد و فیلتر همان جدول (مثل تایپ در کادر جستجو)؛
  /// کادر جستجو داخل DataTablePro است، پس فیلتر از بیرون روی سطرها اعمال می‌شود.
  Future<void> _scanAndFilter() async {
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const BarcodeScannerPage()),
    );
    if (!mounted) return;
    final c = (code ?? '').trim();
    if (c.isEmpty) return;
    setState(() => scanQuery = c);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('جستجو با بارکد: ${toPersianDigits(c)}'),
    ));
  }

  /// سطرهای نمایان با فیلتر اسکن — شامل تبدیل ارقام فارسی/انگلیسی
  List<Ticket> get _visibleTickets {
    final q = scanQuery?.trim();
    if (q == null || q.isEmpty) return tickets;
    final qEn = toEnglishDigits(q);
    return tickets.where((t) {
      final idx = '${t.code} ${customerNames[t.customerId] ?? ''}';
      return idx.contains(q) || idx.contains(qEn);
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // یک ردیف خراب نباید کل صفحه را خالی کند (بند ۲۰ نسخه ۳)
    try {
      await _loadData();
    } catch (e) {
      debugPrint('orders _load error: $e');
    }
  }

  Future<void> _loadData() async {
    final ts = await TicketRepo.all();
    final cNames = await CustomerRepo.nameMap();
    final invoices = await InvoiceRepo.allByTicketMap();
    if (!mounted) return;
    setState(() {
      tickets = ts;
      customerNames = cNames;
      invoicesByTicket = invoices;
      loading = false;
    });
  }

  /// صدور سند — پیش‌فاکتور برای قبل از تحویل، فاکتور فروش برای تحویل‌شده (بند ۱۲)
  Future<void> _issue(Ticket t) async {
    final me = AppSession.I.currentUser;
    if (!me!.can('action.invoice.edit')) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('دسترسی صدور فاکتور برای شما مجاز نیست'),
        backgroundColor: Colors.red,
      ));
      return;
    }
    final isDelivered = t.status == TicketStatus.delivered;
    final kind = isDelivered ? InvoiceRepo.kindFinal : InvoiceRepo.kindPre;
    // بند ۱۲ — فاکتور قطعی: کادر هزینه/تخفیف/خسارت + کاربر خسارت‌زننده
    _Financials? fin;
    if (isDelivered) {
      fin = await showFinancialsDialog(context);
      if (fin == null) return; // انصراف از صدور
    }
    final id = await InvoiceRepo.createFromTicket(
      ticket: t,
      kind: kind,
      cost: fin?.cost,
      discount: fin?.discount ?? 0,
      damage: fin?.damage,
      damageUserId: fin?.damageUserId,
      profitNote: fin?.note,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(isDelivered
          ? 'فاکتور فروش صادر شد (شناسه ${toPersianDigits('$id')})'
          : 'پیش‌فاکتور صادر شد (شناسه ${toPersianDigits('$id')})'),
    ));
    _load();
  }

  /// باز کردن سند با تایپ شماره — بند ۶ جدید
  Future<void> _lookupByNumber() async {
    final ctrl = TextEditingController();
    final q = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('باز کردن سند با شماره'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'شماره فاکتور یا کد سفارش (بند ۶ جدید)',
              hintText: 'مثلاً 14050905-0001 یا RCP-20261126-001',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
          actions: [
            // v0.12.5 — اسکن QR فاکتور با دوربین گوشیِ متصل (سرور پورت 3000)
            StreamBuilder<String>(
              stream: MobileLinkService.scanEvents.stream,
              builder: (ctx, snap) {
                final got = snap.data?.trim();
                if (got != null && got.isNotEmpty) {
                  // اسکن رسید → بستن دیالوگ با همان کد
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (ctx.mounted) Navigator.pop(ctx, got);
                  });
                }
                return TextButton.icon(
                  onPressed: null,
                  icon: Icon(
                      got == null || got.isEmpty
                          ? Icons.phonelink_ring
                          : Icons.check_circle,
                      size: 18,
                      color: got == null || got.isEmpty
                          ? null
                          : Colors.green),
                  label: Text(
                      got == null || got.isEmpty
                          ? 'منتظر اسکن QR از دوربین گوشی…'
                          : 'دریافت شد: $got',
                      style: const TextStyle(fontSize: 12)),
                );
              },
            ),
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, ctrl.text),
                child: const Text('باز کردن')),
          ],
        ),
      ),
    );
    if (q == null || q.trim().isEmpty) return;
    // نسخه ۳ — بند ۱۱: QR سند (JSH-DOC|RCP:…|PRE:…) — همه توکن‌ها امتحان می‌شوند
    var tokens = PairService.parseDocQr(q);
    if (tokens.isEmpty) tokens = [q];
    Map<String, Object?>? invoice;
    for (final tk in tokens) {
      invoice = await InvoiceRepo.findByNumberOrCode(tk);
      if (invoice != null) break;
    }
    if (!mounted) return;
    if (invoice == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('سندی با شماره «${toPersianDigits(q.trim())}» یافت نشد'),
        backgroundColor: Colors.red,
      ));
      return;
    }
    final ticketId = invoice['ticket_id'] as int;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => TicketDetailPage(ticketId: ticketId),
    ));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final me = AppSession.I.currentUser;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('سفارشات پذیرش‌شده',
                  style: Theme.of(context).textTheme.titleLarge),
              TextButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('به‌روزرسانی'),
              ),
              OutlinedButton.icon(
                onPressed: _lookupByNumber,
                icon: const Icon(Icons.search, size: 18),
                label: const Text('باز کردن با شماره / QR'),
              ),
              // نسخه ۳ — فاز ۳ (بند ۵): خروجی اکسل کامل با همه جزئیات
              OutlinedButton.icon(
                onPressed: loading
                    ? null
                    : () => exportOrdersExcelFull(context, tickets),
                icon: const Icon(Icons.grid_on, size: 18),
                label: const Text('خروجی اکسل کامل'),
              ),
              // بند ۱۰.۶۰ — جستجوی بارکدی؛ فقط موبایل
              if (_isMobile)
                OutlinedButton.icon(
                  onPressed: _scanAndFilter,
                  icon: const Icon(Icons.qr_code_scanner, size: 18),
                  label: const Text('اسکن بارکد جستجو'),
                ),
              if (scanQuery != null && scanQuery!.trim().isNotEmpty)
                FilterChip(
                  label: Text(
                      'فیلتر اسکن: ${toPersianDigits(scanQuery!.trim())}',
                      style: const TextStyle(fontSize: 12)),
                  onSelected: null,
                  onDeleted: () => setState(() => scanQuery = null),
                ),
              AppText(
                'کاربر: ${me?.bestName ?? '-'}',
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.outline),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : tickets.isEmpty
                    ? const Center(child: Text('سفارشی ثبت نشده است'))
                    : SingleChildScrollView(
                        child: DataTablePro<Ticket>(
                          // بند ۱۰.۶۰ — سطرها با نتیجه اسکن بارکد فیلتر شده‌اند
                          rows: _visibleTickets,
                          tableId: 'orders',
                          searchIndex: (t) =>
                              '${t.code} ${customerNames[t.customerId] ?? ''}',
                          onRowTap: (t) async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    TicketDetailPage(ticketId: t.id!),
                              ),
                            );
                            _load();
                          },
                          columns: [
                            ProColumn<Ticket>(
                              label: 'کد سفارش',
                              display: (t) => t.code,
                              width: 150,
                            ),
                            ProColumn<Ticket>(
                              label: 'مشتری',
                              display: (t) =>
                                  customerNames[t.customerId] ?? '-',
                              width: 150,
                              filterable: true,
                            ),
                            ProColumn<Ticket>(
                              label: 'وضعیت',
                              display: (t) => statusLabel(t.status),
                              width: 100,
                              filterable: true,
                            ),
                            ProColumn<Ticket>(
                              label: 'پذیرش',
                              display: (t) => shamsiDate(t.intakeDate),
                              width: 100,
                            ),
                            ProColumn<Ticket>(
                              label: 'موعد',
                              display: (t) => t.dueUnknown
                                  ? 'بعد از بررسی'
                                  : shamsiDate(t.dueDate),
                              width: 100,
                            ),
                            ProColumn<Ticket>(
                              label: 'سند',
                              display: (t) {
                                final inv = invoicesByTicket[t.id];
                                if (inv == null) return '—';
                                return '${(inv['kind'] ?? '') == InvoiceRepo.kindFinal ? 'فاکتور' : 'پیش‌فاکتور'} ${toPersianDigits((inv['number'] ?? '') as String)}';
                              },
                              width: 190,
                            ),
                          ],
                          rowAction: (t) => Wrap(
                            spacing: 6,
                            children: [
                              QrBox(
                                  data:
                                      '${t.code} ${(invoicesByTicket[t.id]?['number'] ?? '')}'),
                              // بند ۱۰.۷۱ + v0.14.3 — منوی چاپ فرم‌های ورد + رسید سه‌برگی
                              IconButton(
                                tooltip: 'چاپ/PDF فرم‌های سفارش',
                                icon: const Icon(Icons.picture_as_pdf,
                                    size: 18),
                                onPressed: () => showPrintMenu(context, t),
                              ),
                              if (me?.can('action.invoice.edit') ?? false)
                                IconButton(
                                  tooltip: t.status == TicketStatus.delivered
                                      ? 'صدور فاکتور فروش'
                                      : 'صدور پیش‌فاکتور',
                                  icon: Icon(
                                    t.status == TicketStatus.delivered
                                        ? Icons.receipt
                                        : Icons.request_quote_outlined,
                                    size: 18,
                                  ),
                                  onPressed: () => _issue(t),
                                ),
                            ],
                          ),
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}
