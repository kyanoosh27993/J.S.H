/// گزارش‌های حسابداری (نسخه ۰.۱۵ — فاز ۷)
/// دفتر حساب شخص با چاپ PDF سربرگ‌دار + خروجی اکسل | بدهکاران/بستانکاران |
/// سود و زیان با بازه‌ها، سهم کاربران، مقایسه دو دوره و نمودار
library;

import 'dart:io';

import 'package:flutter/services.dart' show Uint8List;

import 'package:flutter/material.dart';
import '../../core/services/export_saver.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/repos.dart' show SettingsRepo;
import '../../core/services/attach_service.dart';
import '../../core/db/db.dart';
import '../../core/repos.dart' show SettingsRepo;
import '../../core/services/attach_service.dart';
import '../../core/repos_accounting.dart';
import '../../core/services/list_print_service.dart';
import '../../core/services/pdf_service.dart';
import '../../core/services/shop_settings_service.dart';
import '../../core/utils.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/data_table_pro.dart';
import '../../shared/widgets/shamsi_date_field.dart';
import '../../shared/widgets/list_page_pro.dart';

// ═══════════════════ دفتر حساب ═══════════════════
class LedgerPage extends StatefulWidget {
  const LedgerPage({super.key});
  @override
  State<LedgerPage> createState() => _LedgerPageState();
}

class _LedgerPageState extends State<LedgerPage> {
  bool loading = true;
  // شخص انتخاب‌شده
  List<Map<String, Object?>> persons = [];
  Map<String, Object?>? person; // {party_type, party_id, party_name}
  List<Map<String, Object?>> rows = [];
  int balance = 0;
  String query = '';
  // v2.3 (مورد ۶) — سربرگ دفتر حساب: ۰ مشتری/فروشنده، ۱ صندوق و بانک
  int ledgerMode = 0;

  @override
  void initState() {
    super.initState();
    _loadPersons();
  }

  Future<void> _loadPersons() async {
    setState(() => loading = true);
    final parties = await AccountingRepo.allParties();
    // همه مشتریان و فروشندگان حتی بدون گردش — برای جستجو
    final db = await Db.instance();
    final cust = await db.rawQuery(
        "SELECT id party_id, name party_name, 'customer' party_type FROM customers WHERE name LIKE ?",
        ['%$query%']);
    final vend = await db.rawQuery(
        "SELECT id party_id, name party_name, 'supplier' party_type FROM vendors WHERE name LIKE ?",
        ['%$query%']);
    final map = <String, Map<String, Object?>>{};
    for (final p in [...parties, ...cust, ...vend]) {
      map['${p['party_type']}#${p['party_id']}'] = p;
    }
    if (!mounted) return;
    setState(() {
      persons = map.values.toList();
      loading = false;
    });
  }

  /// v2.3 (مورد ۷) — دفتر حساب شخص از فاکتورها/تخفیف‌ها/پرداخت‌ها ساخته می‌شود
  /// تا بدهکاری بابت «پذیرش باز» هم دیده شود؛ هر ردیف با کلیک به
  /// «جدول جزئیات دفتر حساب» باز می‌شود (ریز اقلام با کاربر ثبت‌کننده)
  Future<void> _openPerson(Map<String, Object?> p) async {
    setState(() {
      person = p;
      loading = true;
    });
    final db = await Db.instance();
    final type = p['party_type'] as String;
    final pid = p['party_id'] as int;
    final out = <Map<String, Object?>>[];
    if (type == 'customer') {
      // فاکتورها و پیش‌فاکتورهای فعال مشتری — حتی پذیرش باز (بدون تحویل)
      final invs = await db.rawQuery('''
        SELECT i.*, t.code AS ticket_code
        FROM invoices i JOIN tickets t ON t.id = i.ticket_id
        WHERE (i.status IS NULL OR i.status != 'cancelled') AND t.customer_id = ?
        ORDER BY i.issued_at''', [pid]);
      for (final inv in invs) {
        final total = ((inv['total'] ?? 0) as num).toInt();
        final disc = ((inv['discount'] ?? 0) as num).toInt();
        final kind = ((inv['kind'] ?? 'final') as String) == 'pre'
            ? 'پیش‌فاکتور'
            : 'فاکتور';
        final date = '${inv['issued_at'] ?? inv['created_at'] ?? ''}';
        if (total > 0) {
          out.add({
            'date': date,
            'description':
                'بدهکاری بابت $kind ${inv['number']} — سفارش ${inv['ticket_code']}',
            'debit': total,
            'credit': 0,
            'kind': 'invoice',
            'ticket_id': inv['ticket_id'],
            'invoice_number': '${inv['number']}',
            'ref': inv,
          });
        }
        if (disc > 0) {
          out.add({
            'date': date,
            'description': 'تخفیف $kind ${inv['number']} — سفارش ${inv['ticket_code']}',
            'debit': 0,
            'credit': disc,
            'kind': 'discount',
            'ticket_id': inv['ticket_id'],
            'invoice_number': '${inv['number']}',
            'ref': inv,
          });
        }
        // پرداخت‌های همان سفارش — با مقصد و کاربر
        final pays = await db.rawQuery('''
          SELECT p.*, u.username
          FROM payments p LEFT JOIN users u ON u.id = p.user_id
          WHERE p.ticket_id = ? ORDER BY p.created_at''',
            [inv['ticket_id']]);
        for (final pay in pays) {
          out.add({
            'date': '${pay['created_at'] ?? ''}',
            'description': 'دریافت وجه از مشتری — واریز به «${pay['dest_name'] ?? pay['method'] ?? '—'}»'
                '${(pay['fish_no'] ?? '').toString().isNotEmpty ? ' — فیش ${pay['fish_no']}' : ''}',
            'debit': 0,
            'credit': ((pay['amount'] ?? 0) as num).toInt(),
            'kind': 'payment',
            'ref': pay,
            'user': '${pay['username'] ?? '—'}',
          });
        }
      }
      // دریافت‌های دستی بدون سفارش (عملیات صندوق مستقیم)
      final ops = await db.rawQuery('''
        SELECT o.*, u.username
        FROM account_ops o LEFT JOIN users u ON u.id = o.user_id
        WHERE o.party_type = 'customer' AND o.party_id = ?
          AND o.kind = 'receive' AND COALESCE(o.ref_kind,'') = 'manual'
        ORDER BY o.date''', [pid]);
      for (final o in ops) {
        out.add({
          'date': '${o['date'] ?? ''}',
          'description': 'دریافت دستی از مشتری — «${o['source_name'] ?? '—'}»',
          'debit': 0,
          'credit': ((o['amount'] ?? 0) as num).toInt(),
          'kind': 'op',
          'ref': o,
          'user': '${o['username'] ?? '—'}',
        });
      }
    } else {
      // فروشنده: فاکتورهای خرید (طلب از ما) + پرداخت‌ها
      final invs = await db.rawQuery('''
        SELECT * FROM purchase_invoices
        WHERE (status IS NULL OR status != 'cancelled') AND vendor_id = ?
        ORDER BY date''', [pid]);
      for (final inv in invs) {
        final total = ((inv['total'] ?? 0) as num).toInt();
        final disc = ((inv['discount'] ?? 0) as num).toInt();
        if (total > 0) {
          out.add({
            'date': '${inv['date'] ?? ''}',
            'description': 'فاکتور خرید ${inv['number']} — خرید کالا',
            'debit': 0,
            'credit': total,
            'kind': 'purchase',
            'ref': inv,
          });
        }
        if (disc > 0) {
          out.add({
            'date': '${inv['date'] ?? ''}',
            'description': 'تخفیف فاکتور خرید ${inv['number']}',
            'debit': disc,
            'credit': 0,
            'kind': 'discount',
            'ref': inv,
          });
        }
        final pays = await db.rawQuery('''
          SELECT o.*, u.username
          FROM account_ops o LEFT JOIN users u ON u.id = o.user_id
          WHERE o.kind = 'pay' AND o.party_type = 'supplier'
            AND o.party_id = ? AND o.ref_kind = 'purchase' AND o.ref_id = ?
          ORDER BY o.date''', [pid, inv['id']]);
        for (final pay in pays) {
          out.add({
            'date': '${pay['date'] ?? ''}',
            'description': 'پرداخت به فروشنده — از «${pay['source_name'] ?? '—'}»',
            'debit': ((pay['amount'] ?? 0) as num).toInt(),
            'credit': 0,
            'kind': 'payment',
            'ref': pay,
            'user': '${pay['username'] ?? '—'}',
          });
        }
      }
    }
    // مرتب‌سازی بر اساس تاریخ و مانده جاری (مثبت = بدهکار به ما)
    out.sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
    int run = 0;
    final rowsOut = <Map<String, Object?>>[];
    for (final r in out) {
      run += ((r['debit'] ?? 0) as num).toInt() -
          ((r['credit'] ?? 0) as num).toInt();
      rowsOut.add({...r, 'balance': run});
    }
    if (!mounted) return;
    setState(() {
      rows = rowsOut;
      balance = run;
      loading = false;
    });
  }

  /// v2.3 (مورد ۷) — جدول جزئیات دفتر حساب: ریز تک‌تک اقلام ردیف
  Future<void> _showRowDetail(Map<String, Object?> r) async {
    final kind = '${r['kind'] ?? ''}';
    final db = await Db.instance();
    final details = <Widget>[];
    if (kind == 'invoice' || kind == 'discount') {
      final tid = (r['ticket_id'] ?? 0) as int?;
      if (tid != null) {
        final items = await db.rawQuery('''
          SELECT ti.*, u.username
          FROM ticket_items ti LEFT JOIN users u ON u.id = ti.user_id
          WHERE ti.ticket_id = ? ORDER BY ti.id''', [tid]);
        for (final it in items) {
          final type = '${it['item_type'] ?? ''}';
          final label = type == 'discount'
              ? 'تخفیف'
              : type == 'damage'
                  ? 'خسارت'
                  : (type == 'piece' ? 'قطعه' : 'خدمت');
          final price = ((it['price'] ?? 0) as num).toInt();
          details.add(ListTile(
            dense: true,
            leading: Icon(
                type == 'discount'
                    ? Icons.percent
                    : type == 'damage'
                        ? Icons.warning_amber_rounded
                        : Icons.inventory_2_outlined,
                size: 17),
            title: Text('${it['description']}',
                style: const TextStyle(fontSize: 12.5)),
            subtitle: Text(
                '$label — تعداد ${toPersianDigits('${it['qty']}')} — توسط ${it['username'] ?? '—'}',
                style: const TextStyle(fontSize: 10.5)),
            trailing: Text(
                '${price < 0 ? '-' : ''}${moneyToman(price.abs())}',
                style: TextStyle(
                    fontSize: 12,
                    color: price < 0 ? Colors.green : null)),
          ));
        }
      }
    } else if (kind == 'payment' || kind == 'op') {
      final Map<String, Object?> ref = (r['ref'] ?? r) as Map<String, Object?>;
      details.add(ListTile(
        dense: true,
        leading: const Icon(Icons.receipt_long, size: 17),
        title: Text(r['description'].toString(),
            style: const TextStyle(fontSize: 12.5)),
        subtitle: Text(
            'مبلغ: ${moneyToman((ref['amount'] ?? 0) as num)} — کاربر: ${r['user'] ?? '—'}'
            '${(ref['fish_no'] ?? '').toString().isNotEmpty ? ' — فیش: ${ref['fish_no']}' : ''}',
            style: const TextStyle(fontSize: 10.5)),
      ));
    } else if (kind == 'purchase') {
      final Map<String, Object?> ref = (r['ref'] ?? r) as Map<String, Object?>;
      final items = await db.query('purchase_items',
          where: 'invoice_id = ?', whereArgs: [ref['id']]);
      for (final it in items) {
        details.add(ListTile(
          dense: true,
          leading: const Icon(Icons.inventory_2_outlined, size: 17),
          title: Text('${it['name']}',
              style: const TextStyle(fontSize: 12.5)),
          subtitle: Text(
              'تعداد ${toPersianDigits('${it['qty']}')} — بها ${moneyToman((it['unit_cost'] ?? 0) as num)}',
              style: const TextStyle(fontSize: 10.5)),
        ));
      }
    }
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          icon: const Icon(Icons.table_rows_outlined),
          title: const Text('جدول جزئیات دفتر حساب'),
          content: SizedBox(
            width: 420,
            child: details.isEmpty
                ? const Text('جزئیاتی برای این ردیف ثبت نشده است')
                : SingleChildScrollView(
                    child: Column(children: details),
                  ),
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

  /// v2.3 (مورد ۶) — دفتر حساب صندوق و بانک با جزئیات کاربر
  List<Map<String, Object?>> cashLedger = [];
  int cashBalance = 0;

  Future<void> _openCashLedger() async {
    setState(() => loading = true);
    final db = await Db.instance();
    final ops = await db.rawQuery('''
      SELECT o.*, u.username
      FROM account_ops o LEFT JOIN users u ON u.id = o.user_id
      WHERE o.source IN ('cashbox','bank','pos')
      ORDER BY o.date, o.id
    ''');
    int run = 0;
    final out = <Map<String, Object?>>[];
    for (final o in ops) {
      // دریافت از مشتری = ورود به صندوق؛ پرداخت/خرید = خروج
      final kind = '${o['kind'] ?? ''}';
      final amount = ((o['amount'] ?? 0) as num).toInt();
      final isIncome = kind == 'receive';
      run += isIncome ? amount : -amount;
      out.add({
        ...o,
        'debit': isIncome ? 0 : amount,
        'credit': isIncome ? amount : 0,
        'balance': run,
      });
    }
    if (!mounted) return;
    setState(() {
      cashLedger = out;
      cashBalance = run;
      loading = false;
    });
  }

  String get _personName => person == null
      ? ''
      : '${person!['party_name']} (${person!['party_type'] == 'supplier' ? 'فروشنده' : 'مشتری'})';

  String _searchIdx(Map<String, Object?> r) =>
      '${r['description']} ${r['party_name']} ${r['date']}';

  // ── چاپ PDF A5 با سربرگ فروشگاه ──
  Future<void> _printPdf() async {
    try {
      await PdfService.ensureFonts();
      // فاز ۱۱ — کلید سربرگ: خاموش → سربرگ فروشگاه حذف می‌شود
      final shop =
          await ShopSettingsService.applyLetterhead(await SettingsRepo.all());
      final logoBytes = await ShopSettingsService.letterheadEnabled()
          ? await ShopSettingsService.bytesOf(ShopImage.logo)
          : null;
      pw.MemoryImage? logo;
      if (logoBytes != null && logoBytes.isNotEmpty) {
        try {
          logo = pw.MemoryImage(Uint8List.fromList(logoBytes));
        } catch (_) {}
      }
      final doc = pw.Document();
      doc.addPage(pw.MultiPage(
        textDirection: pw.TextDirection.rtl,
        pageFormat: PdfPageFormat.a5,
        margin: const pw.EdgeInsets.all(20),
        header: (ctx) => pw.Column(children: [
          pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                if (logo != null) pw.Image(logo, width: 36, height: 36),
                pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(shop['name'] ?? '',
                          style: pw.TextStyle(
                              font: PdfService.boldFont, fontSize: 12)),
                      if ((shop['address'] ?? '').toString().isNotEmpty)
                        pw.Text('آدرس: ${shop['address']}',
                            style: pw.TextStyle(
                                font: PdfService.regularFont, fontSize: 8)),
                      if ((shop['mobile'] ?? '').toString().isNotEmpty)
                        pw.Text('همراه: ${toPersianDigits('${shop['mobile']}')}',
                            style: pw.TextStyle(
                                font: PdfService.regularFont, fontSize: 8)),
                    ]),
                pw.Text('دفتر حساب',
                    style: pw.TextStyle(
                        font: PdfService.boldFont, fontSize: 14)),
              ]),
          pw.Divider(),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text('حساب: $_personName',
                style: pw.TextStyle(
                    font: PdfService.boldFont, fontSize: 11)),
          ),
          pw.SizedBox(height: 6),
        ]),
        build: (ctx) => [
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            columnWidths: const {
              0: pw.FlexColumnWidth(2),
              1: pw.FlexColumnWidth(5),
              2: pw.FlexColumnWidth(2),
              3: pw.FlexColumnWidth(2),
              4: pw.FlexColumnWidth(2),
            },
            children: [
              pw.TableRow(
                decoration:
                    const pw.BoxDecoration(color: PdfColors.grey200),
                children: [
                  for (final h in ['تاریخ', 'شرح', 'بدهکار', 'بستانکار', 'مانده'])
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(3),
                      child: pw.Text(h,
                          textAlign: pw.TextAlign.center,
                          style: pw.TextStyle(
                              font: PdfService.boldFont, fontSize: 9)),
                    ),
                ],
              ),
              for (final r in rows)
                pw.TableRow(children: [
                  for (final (i, cell) in [
                    shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now()),
                    '${r['description']}',
                    ((r['debit'] ?? 0) as num).toInt() > 0
                        ? moneyToman((r['debit'] ?? 0) as num)
                        : '',
                    ((r['credit'] ?? 0) as num).toInt() > 0
                        ? moneyToman((r['credit'] ?? 0) as num)
                        : '',
                    moneyToman((r['balance'] ?? 0) as num),
                  ].indexed)
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(3),
                      child: pw.Text(cell,
                          textAlign:
                              i == 1 ? pw.TextAlign.right : pw.TextAlign.center,
                          style: pw.TextStyle(
                              font: PdfService.regularFont, fontSize: 8.5)),
                    ),
                ]),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Align(
            alignment: pw.Alignment.centerLeft,
            child: pw.Text(
                'مانده نهایی: ${balance > 0 ? 'بدهکار به ما ${moneyToman(balance)}' : balance < 0 ? 'طلبکار از ما ${moneyToman(-balance)}' : 'تسویه'}',
                style: pw.TextStyle(font: PdfService.boldFont, fontSize: 10)),
          ),
        ],
      ));
      final dir = await PdfService.receiptsDir();
      await Directory(dir).create(recursive: true);
      final path =
          '$dir/ledger_${DateTime.now().millisecondsSinceEpoch}.pdf';
      await File(path).writeAsBytes(await doc.save());
      if (!mounted) return;
      await ExportSaver.printOrSave(context, path, 'ledger.pdf');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading && person == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // v3.5 (BUG-20) — سربرگ واکنش‌گرا: عنوان+مانده در یک ردیف، سربرگ‌ها در Wrap
        // تا در عرض‌های کم (مثلا ۸۰۰px) سرریز افقی نگیرد
        Row(children: [
          const Icon(Icons.menu_book_rounded, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: AppText('دفتر حساب',
                style: Theme.of(context).textTheme.titleLarge),
          ),
          if (person != null)
            Text('مانده: ${balance > 0 ? 'بدهکار ' : balance < 0 ? 'طلبکار ' : ''}${moneyToman(balance.abs())}',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: balance > 0
                        ? Colors.red.shade600
                        : balance < 0
                            ? Colors.teal
                            : null)),
        ]),
        const SizedBox(height: 6),
        Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // v2.3 (مورد ۶) — دو سربرگ: اشخاص / صندوق و بانک
              ChoiceChip(
                  label: const Text('دفتر حساب مشتری / فروشنده'),
                  selected: ledgerMode == 0,
                  onSelected: (_) => setState(() {
                        ledgerMode = 0;
                        person = null;
                      })),
              ChoiceChip(
                  label: const Text('دفتر حساب صندوق و بانک'),
                  selected: ledgerMode == 1,
                  onSelected: (_) {
                    setState(() => ledgerMode = 1);
                    _openCashLedger();
                  }),
            ]),
        const SizedBox(height: 8),
        if (ledgerMode == 1) ...[
          // ── دفتر حساب صندوق و بانک (مورد ۶) ──
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : cashLedger.isEmpty
                    ? const Center(
                        child: Text('عملیاتی برای صندوق/بانک ثبت نشده است'))
                    : ListPagePro<Map<String, Object?>>(
                        rows: cashLedger,
                        tableId: 'ledger_cashbank',
                        searchIndex: (r) =>
                            '${r['party_name']} ${r['description'] ?? r['note'] ?? ''} ${r['source_name'] ?? ''}',
                        excelTitle: 'دفتر حساب صندوق و بانک',
                        excelBaseName: 'ledger_cashbank',
                        actions: const [],
                        excelRows: (rs) => excelTable(
                          ['تاریخ', 'عملیات', 'طرف حساب', 'صندوق/بانک', 'فیش', 'ورود', 'خروج', 'مانده', 'کاربر'],
                          [
                            for (final r in rs)
                              [
                                shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now()),
                                '${r['kind'] ?? ''}',
                                '${r['party_name'] ?? ''}',
                                '${r['source_name'] ?? ''}',
                                '${r['fish_no'] ?? ''}',
                                '${r['credit'] ?? 0}',
                                '${r['debit'] ?? 0}',
                                '${r['balance'] ?? 0}',
                                '${r['username'] ?? '—'}',
                              ],
                          ],
                          ['مانده نهایی', '', '', '', '', '', '', '$cashBalance', ''],
                        ),
                        columns: [
                          ProColumn(label: 'تاریخ',
                              display: (r) => shamsiDate(
                                  DateTime.tryParse('${r['date']}') ?? DateTime.now()),
                              width: 105),
                          ProColumn(label: 'نوع عملیات',
                              display: (r) => '${r['kind'] ?? ''}' == 'receive'
                                  ? 'دریافت وجه از مشتری'
                                  : '${r['kind'] ?? ''}' == 'pay'
                                      ? 'پرداخت'
                                      : '${r['kind'] ?? ''}',
                              filterable: true, width: 130),
                          ProColumn(label: 'طرف حساب',
                              display: (r) => '${r['party_name'] ?? '—'}', width: 150),
                          ProColumn(label: 'صندوق / بانک / پوز',
                              display: (r) => '${r['source_name'] ?? '—'}', width: 140),
                          ProColumn(label: 'فیش',
                              display: (r) => '${r['fish_no'] ?? ''}'.isEmpty
                                  ? '—'
                                  : toPersianDigits('${r['fish_no']}'),
                              width: 100),
                          ProColumn(label: 'ورود',
                              display: (r) => ((r['credit'] ?? 0) as num).toInt() > 0
                                  ? moneyToman((r['credit'] ?? 0) as num)
                                  : '',
                              numeric: (r) => ((r['credit'] ?? 0) as num).toInt(),
                              width: 120),
                          ProColumn(label: 'خروج',
                              display: (r) => ((r['debit'] ?? 0) as num).toInt() > 0
                                  ? moneyToman((r['debit'] ?? 0) as num)
                                  : '',
                              numeric: (r) => ((r['debit'] ?? 0) as num).toInt(),
                              width: 120),
                          ProColumn(label: 'مانده',
                              display: (r) => moneyToman((r['balance'] ?? 0) as num),
                              numeric: (r) => ((r['balance'] ?? 0) as num).toInt(),
                              width: 120),
                          ProColumn(label: 'کاربر ثبت‌کننده',
                              display: (r) => '${r['username'] ?? '—'}',
                              filterable: true, width: 120),
                        ],
                        onRowTap: (r) => _showRowDetail({
                          ...r,
                          'kind': 'op',
                          'ref': r,
                          'user': r['username'],
                        }),
                      ),
          ),
        ] else if (person == null) ...[
          TextField(
            decoration: const InputDecoration(
                labelText: 'جستجوی نام شخص (مشتری یا فروشنده)',
                prefixIcon: Icon(Icons.search, size: 18)),
            onSubmitted: (v) {
              query = v;
              _loadPersons();
            },
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(children: [
              for (final p in persons)
                ListTile(
                  leading: Icon(
                      p['party_type'] == 'supplier'
                          ? Icons.store
                          : Icons.person,
                      size: 20),
                  title: Text('${p['party_name']}'),
                  subtitle: Text(
                      p['party_type'] == 'supplier' ? 'فروشنده' : 'مشتری',
                      style: const TextStyle(fontSize: 11.5)),
                  trailing: p['balance'] != null
                      ? Text(
                          '${(((p['balance'] ?? 0) as num).toInt() > 0 ? 'بدهکار ' : ((p['balance'] ?? 0) as num).toInt() < 0 ? 'طلبکار ' : '')}${moneyToman(((p['balance'] ?? 0) as num).toInt().abs())}',
                          style: const TextStyle(fontSize: 12))
                      : null,
                  onTap: () => _openPerson(p),
                ),
            ]),
          ),
        ] else ...[
          Expanded(
            child: ListPagePro<Map<String, Object?>>(
              rows: rows,
              tableId: 'ledger_person',
              searchIndex: _searchIdx,
              excelTitle: 'دفتر حساب — $_personName',
              excelBaseName: 'ledger',
              excelRows: (rs) => excelTable(
                ['تاریخ', 'شرح', 'بدهکار', 'بستانکار', 'مانده'],
                [
                  for (final r in rs)
                    [
                      shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now()),
                      '${r['description']}',
                      '${(r['debit'] ?? 0)}',
                      '${(r['credit'] ?? 0)}',
                      '${(r['balance'] ?? 0)}',
                    ],
                ],
                ['مانده نهایی', '', '', '', '$balance'],
              ),
              actions: [
                TextButton.icon(
                  icon: const Icon(Icons.arrow_back, size: 16),
                  label: const Text('بازگشت به فهرست اشخاص'),
                  onPressed: () => setState(() {
                    person = null;
                    rows = [];
                  }),
                ),
              ],
              columns: [
                ProColumn(label: 'تاریخ',
                    display: (r) =>
                        shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now()),
                    width: 105),
                ProColumn(label: 'شرح', display: (r) => '${r['description']}', width: 240),
                ProColumn(label: 'بدهکار',
                    display: (r) => ((r['debit'] ?? 0) as num).toInt() > 0
                        ? moneyToman((r['debit'] ?? 0) as num)
                        : '',
                    numeric: (r) => ((r['debit'] ?? 0) as num).toInt(), width: 120),
                ProColumn(label: 'بستانکار',
                    display: (r) => ((r['credit'] ?? 0) as num).toInt() > 0
                        ? moneyToman((r['credit'] ?? 0) as num)
                        : '',
                    numeric: (r) => ((r['credit'] ?? 0) as num).toInt(), width: 120),
                ProColumn(label: 'مانده',
                    display: (r) => moneyToman((r['balance'] ?? 0) as num),
                    numeric: (r) => ((r['balance'] ?? 0) as num).toInt(), width: 120),
              ],
              onRowTap: (r) => _showRowDetail(r),
              onPrint: (_) => _printPdf(),
            ),
          ),
        ],
      ]),
    );
  }
}

// ═══════════════ بدهکاران و بستانکاران ═══════════════
class DebtorsPage extends StatefulWidget {
  const DebtorsPage({super.key});
  @override
  State<DebtorsPage> createState() => _DebtorsPageState();
}

class _DebtorsPageState extends State<DebtorsPage> {
  bool loading = true;
  List<Map<String, Object?>> rows = [];
  int mode = 0; // 0 بدهکاران، 1 بستانکاران

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// v3.6.6 (آیتم ۵) — نقشه تماس طرف‌حساب‌ها برای اکسل بدهکاران/بستانکاران
  Map<String, Map<String, String>> _partyContacts() {
    return {
      for (final c in _cachedCustomers)
        'customer#${c['id']}': {
          'phone': '${c['phone'] ?? ''}',
          'nid': '${c['national_id'] ?? ''}',
        },
      for (final v in _cachedVendors)
        'supplier#${v['id']}': {
          'phone': '${v['phone'] ?? ''}',
          'nid': '${v['national_id'] ?? ''}',
        },
    };
  }

  List<Map<String, Object?>> _cachedCustomers = const [];
  List<Map<String, Object?>> _cachedVendors = const [];

  Future<void> _load() async {
    setState(() => loading = true);
    // v3.6.6 (آیتم ۵) — کش تماس‌ها برای اکسل بدهکاران/بستانکاران
    try {
      final db0 = await Db.instance();
      _cachedCustomers = await db0.query('customers',
          columns: ['id', 'phone', 'national_id']);
      _cachedVendors = await db0.query('vendors',
          columns: ['id', 'phone', 'national_id']);
    } catch (_) {}
    final all = await AccountingRepo.allParties();
    // v2.3 (مورد ۸) — بدهی فاکتورهای باز (پیش‌فاکتور/فاکتور، حتی پذیرش بدون
    // تحویل) به فهرست بدهکاران اضافه می‌شود؛ مانده = مبلغ نهایی باقی‌مانده
    // v2.5.2 — حسابرسی عمیق: کوئری به AccountingRepo.invoiceDebtsByCustomer منتقل شد
    // با فرمول مانده نسخه ۴ (برگشت‌ها لحاظ می‌شود)
    final invDebts = await AccountingRepo.invoiceDebtsByCustomer();
    final map = <String, Map<String, Object?>>{};
    for (final r in all) {
      map['${r['party_type']}#${r['party_id']}'] = {...r, 'inv_debt': 0};
    }
    for (final r in invDebts) {
      final key = 'customer#${r['customer_id']}';
      final existing = map[key];
      if (existing != null) {
        existing['inv_debt'] = ((r['inv_debt'] ?? 0) as num).toInt();
        // بدهکاری واقعی = بزرگ‌ترِ مانده دفتر و بدهی فاکتورها
        final bal = ((existing['balance'] ?? 0) as num).toInt();
        final inv = ((r['inv_debt'] ?? 0) as num).toInt();
        existing['balance'] = bal > inv ? bal : inv;
      } else {
        map[key] = {
          'party_type': 'customer',
          'party_id': r['customer_id'],
          'party_name': r['party_name'],
          'd': 0,
          'c': 0,
          'balance': (r['inv_debt'] ?? 0) as int,
          'inv_debt': (r['inv_debt'] ?? 0) as int,
        };
      }
    }
    if (!mounted) return;
    setState(() {
      rows = map.values.toList();
      loading = false;
    });
  }

  List<Map<String, Object?>> get _filtered => rows
      .where((r) => ((r['balance'] ?? 0) as num).toInt() > 0)
      .toList();

  List<Map<String, Object?>> get _creditors => rows
      .where((r) => ((r['balance'] ?? 0) as num).toInt() < 0)
      .toList();

  /// v3.6.5 (آیتم ۳) — چاپ PDF لیست بدهکاران/بستانکاران از سرویس عمومی
  Future<void> _printList(String title, String fileName) async {
    final cur = mode == 0 ? _filtered : _creditors;
    await ListPrintService.printList(
      context,
      title: 'فهرست $title',
      fileName: fileName,
      columns: ['شخص', 'نوع', 'مجموع بدهکاری', 'مجموع بستانکاری', 'مانده'],
      rows: [
        for (final r in cur)
          [
            '${r['party_name']}',
            r['party_type'] == 'supplier' ? 'فروشنده' : 'مشتری',
            moneyToman((r['d'] ?? 0) as num),
            moneyToman((r['c'] ?? 0) as num),
            moneyToman((r['balance'] ?? 0) as num),
          ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final current = mode == 0 ? _filtered : _creditors;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.swap_vert_rounded, size: 20),
          const SizedBox(width: 8),
          AppText('بدهکاران و بستانکاران',
              style: Theme.of(context).textTheme.titleLarge),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, children: [
          ChoiceChip(
              label: const Text('بدهکاران (به ما بدهکار)'),
              selected: mode == 0,
              onSelected: (_) => setState(() => mode = 0)),
          ChoiceChip(
              label: const Text('بستانکاران (از ما طلبکار)'),
              selected: mode == 1,
              onSelected: (_) => setState(() => mode = 1)),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: ListPagePro<Map<String, Object?>>(
            rows: current,
            tableId: 'debtors_creditors',
            searchIndex: (r) => '${r['party_name']}',
            excelTitle: mode == 0 ? 'بدهکاران' : 'بستانکاران',
            excelBaseName: mode == 0 ? 'debtors' : 'creditors',
            // v3.6.5 (آیتم ۳) — چاپ PDF لیست بدهکاران/بستانکاران
            // (این لیست نمای محاسباتی دفتر است — ویرایش/حذف سطر معنی ندارد؛
            //  وارون‌سازی اسناد از خود اسناد (فاکتورها/عملیات صندوق) انجام می‌شود)
            onPrint: (_) => _printList(mode == 0 ? 'بدهکاران' : 'بستانکاران',
                mode == 0 ? 'debtors' : 'creditors'),
            // v3.6.6 (آیتم ۵) — خروجی کامل با تلفن/شناسه ملی طرف حساب
            excelRows: (rs) {
              final contacts = _partyContacts();
              return excelTable(
                const [
                  'شخص', 'نوع', 'تلفن', 'کد/شناسه ملی',
                  'بدهکاری', 'بستانکاری', 'مانده',
                ],
                [
                  for (final r in rs)
                    [
                      '${r['party_name']}',
                      r['party_type'] == 'supplier' ? 'فروشنده' : 'مشتری',
                      '${contacts['${r['party_type']}#${r['party_id']}']?['phone'] ?? ''}',
                      '${contacts['${r['party_type']}#${r['party_id']}']?['nid'] ?? ''}',
                      '${(r['d'] ?? 0)}',
                      '${(r['c'] ?? 0)}',
                      '${(r['balance'] ?? 0)}',
                    ],
                ],
              );
            },
            actions: const [],
            columns: [
              ProColumn(label: 'شخص', display: (r) => '${r['party_name']}', width: 160),
              ProColumn(label: 'نوع',
                  display: (r) => r['party_type'] == 'supplier' ? 'فروشنده' : 'مشتری',
                  filterable: true, width: 90),
              ProColumn(label: 'مجموع بدهکاری',
                  display: (r) => moneyToman((r['d'] ?? 0) as num),
                  numeric: (r) => ((r['d'] ?? 0) as num).toInt(), width: 130),
              ProColumn(label: 'مجموع بستانکاری',
                  display: (r) => moneyToman((r['c'] ?? 0) as num),
                  numeric: (r) => ((r['c'] ?? 0) as num).toInt(), width: 130),
              ProColumn(label: 'مانده',
                  display: (r) => moneyToman((r['balance'] ?? 0) as num),
                  numeric: (r) => ((r['balance'] ?? 0) as num).toInt(), width: 120),
            ],
          ),
        ),
      ]),
    );
  }
}

// ═══════════════ سود و زیان ═══════════════
class PnlPage extends StatefulWidget {
  const PnlPage({super.key});
  @override
  State<PnlPage> createState() => _PnlPageState();
}

class _PnlPageState extends State<PnlPage> {
  bool loading = true;
  Map<String, Object?>? current;
  Map<String, Object?>? compare;
  DateTime from = DateTime.now().subtract(const Duration(days: 30));
  DateTime to = DateTime.now();
  DateTime? cmpFrom;
  DateTime? cmpTo;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => loading = true);
    final c = await AccountingService.profitLoss(from, to);
    Map<String, Object?>? cmp;
    if (cmpFrom != null && cmpTo != null) {
      cmp = await AccountingService.profitLoss(cmpFrom!, cmpTo!);
    }
    if (!mounted) return;
    setState(() {
      current = c;
      compare = cmp;
      loading = false;
    });
  }

  /// v2.3 — دیالوگ مقایسه دو دوره با تقویم شمسی
  Future<(DateTime, DateTime)?> _comparePeriodDialog() async {
    DateTime? f = cmpFrom;
    DateTime? t = cmpTo;
    return showDialog<(DateTime, DateTime)>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            icon: const Icon(Icons.compare_arrows),
            title: const Text('مقایسه با دوره دیگر'),
            content: SizedBox(
              width: 340,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ShamsiDateField(
                  label: 'از تاریخ دوره دوم (شمسی)',
                  initial: f,
                  onChanged: (d) => setD(() => f = d),
                ),
                const SizedBox(height: 8),
                ShamsiDateField(
                  label: 'تا تاریخ دوره دوم (شمسی)',
                  initial: t,
                  onChanged: (d) => setD(() => t = d),
                ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('انصراف')),
              FilledButton(
                onPressed: (f != null && t != null)
                    ? () => Navigator.pop(ctx, (f!, t!))
                    : null,
                child: const Text('مقایسه'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _preset(int days) {
    setState(() {
      to = DateTime.now();
      from = DateTime.now().subtract(Duration(days: days));
      cmpFrom = null;
      cmpTo = null;
    });
    _load();
  }

  Widget _pnlTable(Map<String, Object?> r, {String label = ''}) {
    final profit = ((r['profit'] ?? 0) as num).toInt();
    return DataTable(
      columnSpacing: 14,
      headingTextStyle:
          const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
      dataTextStyle: const TextStyle(fontSize: 12.5),
      columns: const [
        DataColumn(label: Text('شرح')),
        DataColumn(label: Text('مبلغ'), numeric: true),
      ],
      rows: [
        DataRow(cells: [
          const DataCell(Text('درآمد فاکتورهای فروش')),
          DataCell(Text(moneyToman((r['revenue'] ?? 0) as num))),
        ]),
        DataRow(cells: [
          const DataCell(Text('تخفیفات')),
          DataCell(Text(moneyToman((r['discounts'] ?? 0) as num))),
        ]),
        DataRow(cells: [
          const DataCell(Text('خسارات')),
          DataCell(Text(moneyToman((r['damages'] ?? 0) as num))),
        ]),
        DataRow(cells: [
          const DataCell(Text('بهای تمام‌شده کالا')),
          DataCell(Text(moneyToman((r['cogs'] ?? 0) as num))),
        ]),
        DataRow(cells: [
          DataCell(Text('سود / زیان خالص ${label}',
              style: const TextStyle(fontWeight: FontWeight.bold))),
          DataCell(Text(moneyToman(profit),
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: profit >= 0 ? Colors.teal : Colors.red))),
        ]),
        DataRow(cells: [
          const DataCell(Text('تعداد فاکتور')),
          DataCell(Text(toPersianDigits('${r['invoiceCount']}'))),
        ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final r = current;
    if (r == null) return const SizedBox.shrink();
    final cmp = compare;
    final byUser = (r['byUser'] ?? {}) as Map<String, Map<String, int>>;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: ListView(children: [
        Row(children: [
          const Icon(Icons.trending_up_rounded, size: 20),
          const SizedBox(width: 8),
          AppText('گزارش سود و زیان',
              style: Theme.of(context).textTheme.titleLarge),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (label, days) in [
            ('امروز', 1),
            ('هفته', 7),
            ('ماه', 30),
            ('فصل', 90),
            ('۶ ماه', 180),
            ('سال', 365),
          ])
              ChoiceChip(
                label: Text(label),
                selected: false,
                onSelected: (_) => _preset(days),
              ),
          // v2.3 (مورد ۹) — انتخاب بازه با تقویم شمسی دقیقا مثل فرم پذیرش
          SizedBox(
            width: 170,
            child: ShamsiDateField(
              label: 'از تاریخ (شمسی)',
              initial: from,
              onChanged: (d) {
                if (d == null) return;
                setState(() => from = d);
                _load();
              },
            ),
          ),
          SizedBox(
            width: 170,
            child: ShamsiDateField(
              label: 'تا تاریخ (شمسی)',
              initial: to,
              onChanged: (d) {
                if (d == null) return;
                setState(() => to = d);
                _load();
              },
            ),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.compare_arrows, size: 15),
            label: Text(cmp == null
                ? 'مقایسه با دوره دیگر'
                : 'مقایسه فعال — حذف'),
            onPressed: () async {
              if (cmp != null) {
                setState(() {
                  cmpFrom = null;
                  cmpTo = null;
                });
                _load();
                return;
              }
              // v2.3 — مقایسه با دوره دیگر با تقویم شمسی
              final cmpRes = await _comparePeriodDialog();
              if (cmpRes != null) {
                setState(() {
                  cmpFrom = cmpRes.$1;
                  cmpTo = cmpRes.$2;
                });
                _load();
              }
            },
          ),
        ]),
        const SizedBox(height: 12),
        Text('دوره اصلی: ${shamsiDate(from)} تا ${shamsiDate(to)}',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
        _pnlTable(r),
        if (cmp != null) ...[
          const SizedBox(height: 12),
          Text('مقایسه با: ${shamsiDate(cmpFrom!)} تا ${shamsiDate(cmpTo!)}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          _pnlTable(cmp, label: '(دوره مقایسه)'),
          Builder(builder: (ctx) {
            final p1 = ((r['profit'] ?? 0) as num).toInt();
            final p2 = ((cmp!['profit'] ?? 0) as num).toInt();
            final diff = p1 - p2;
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Icon(
                      diff >= 0 ? Icons.trending_up : Icons.trending_down,
                      size: 20,
                      color: diff >= 0 ? Colors.teal : Colors.red),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                        'تفاوت سود نسبت به دوره مقایسه: ${diff >= 0 ? '+' : ''}${moneyToman(diff)}',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                  ),
                ]),
              ),
            );
          }),
        ],
        const SizedBox(height: 12),
        Text('نمودار مقایسه درآمد، بهای تمام‌شده و سود',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
        const SizedBox(height: 8),
        SizedBox(
          height: 180,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (label, val) in [
                ('درآمد', (r['revenue'] ?? 0) as num),
                ('بهای تمام‌شده', (r['cogs'] ?? 0) as num),
                ('سود', (r['profit'] ?? 0) as num),
                if (cmp != null) ('سود دوره مقایسه', (cmp['profit'] ?? 0) as num),
              ])
                _bar(label, val),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text('سهم هر کاربر از درآمد و سود دوره (برای KPI)',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
        const SizedBox(height: 6),
        DataTable(
          columnSpacing: 14,
          headingTextStyle:
              const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          dataTextStyle: const TextStyle(fontSize: 12),
          columns: const [
            DataColumn(label: Text('کاربر')),
            DataColumn(label: Text('درآمد'), numeric: true),
            DataColumn(label: Text('بهای تمام‌شده'), numeric: true),
            DataColumn(label: Text('تخفیف+خسارت'), numeric: true),
            DataColumn(label: Text('سود'), numeric: true),
          ],
          rows: [
            for (final e in byUser.entries)
              DataRow(cells: [
                DataCell(Text(e.key)),
                DataCell(Text(moneyToman(e.value['revenue'] ?? 0))),
                DataCell(Text(moneyToman(e.value['cogs'] ?? 0))),
                DataCell(Text(moneyToman(
                    (e.value['discount'] ?? 0) + (e.value['damage'] ?? 0)))),
                DataCell(Text(moneyToman((e.value['revenue'] ?? 0) -
                    (e.value['cogs'] ?? 0) -
                    (e.value['discount'] ?? 0) -
                    (e.value['damage'] ?? 0)))),
              ]),
          ],
        ),
        const SizedBox(height: 10),
        Text(
            'توضیح: بهای تمام‌شده هر فاکتور از ستون «هزینه» فاکتور قطعی خوانده می‌شود؛ '
            'اگر ثبت نشده باشد، میانگین موزون بهای خرید قطعات (buy_price) جایگزین می‌شود.',
            style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600)),
      ]),
    );
  }

  Widget _bar(String label, num value) {
    final maxV = value.abs().toDouble();
    final h = (maxV / 2).clamp(30.0, 150.0);
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text(label, style: const TextStyle(fontSize: 10.5)),
        const SizedBox(height: 4),
        Container(
          width: 56,
          height: h,
          decoration: BoxDecoration(
            color: value >= 0 ? Colors.teal.shade300 : Colors.red.shade300,
            borderRadius: BorderRadius.circular(6),
          ),
          alignment: Alignment.bottomCenter,
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(moneyToman(value),
              style: const TextStyle(fontSize: 8.5)),
        ),
      ],
    );
  }
}
