/// گزارش‌های حسابداری (نسخه ۰.۱۵ — فاز ۷)
/// دفتر حساب شخص با چاپ PDF سربرگ‌دار + خروجی اکسل | بدهکاران/بستانکاران |
/// سود و زیان با بازه‌ها، سهم کاربران، مقایسه دو دوره و نمودار
library;

import 'dart:io';

import 'package:flutter/services.dart' show Uint8List;

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/repos.dart' show SettingsRepo;
import '../../core/services/attach_service.dart';
import '../../core/db/db.dart';
import '../../core/repos.dart' show SettingsRepo;
import '../../core/services/attach_service.dart';
import '../../core/repos_accounting.dart';
import '../../core/services/pdf_service.dart';
import '../../core/services/shop_settings_service.dart';
import '../../core/utils.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/data_table_pro.dart';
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

  Future<void> _openPerson(Map<String, Object?> p) async {
    setState(() {
      person = p;
      loading = true;
    });
    final rowsL =
        await AccountingRepo.ledgerOf(p['party_type'] as String, p['party_id'] as int);
    int run = 0;
    final out = <Map<String, Object?>>[];
    for (final r in rowsL) {
      run += ((r['debit'] ?? 0) as num).toInt() -
          ((r['credit'] ?? 0) as num).toInt();
      final m = {...r, 'balance': run};
      out.add(m);
    }
    if (!mounted) return;
    setState(() {
      rows = out;
      balance = run;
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
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('PDF دفتر حساب ذخیره شد')));
      await AttachService.openSystem(path);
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
        Row(children: [
          const Icon(Icons.menu_book_rounded, size: 20),
          const SizedBox(width: 8),
          AppText('دفتر حساب', style: Theme.of(context).textTheme.titleLarge),
          if (person != null) ...[
            const Spacer(),
            Text('مانده: ${balance > 0 ? 'بدهکار ' : balance < 0 ? 'طلبکار ' : ''}${moneyToman(balance.abs())}',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: balance > 0
                        ? Colors.red.shade600
                        : balance < 0
                            ? Colors.teal
                            : null)),
          ],
        ]),
        const SizedBox(height: 8),
        if (person == null) ...[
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
                          '${((p['balance'] as num).toInt() > 0 ? 'بدهکار ' : (p['balance'] as num).toInt() < 0 ? 'طلبکار ' : '')}${moneyToman(((p['balance'] ?? 0) as num).toInt().abs())}',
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

  Future<void> _load() async {
    setState(() => loading = true);
    final all = await AccountingRepo.allParties();
    if (!mounted) return;
    setState(() {
      rows = all;
      loading = false;
    });
  }

  List<Map<String, Object?>> get _filtered => rows
      .where((r) => ((r['balance'] ?? 0) as num).toInt() > 0)
      .toList();

  List<Map<String, Object?>> get _creditors => rows
      .where((r) => ((r['balance'] ?? 0) as num).toInt() < 0)
      .toList();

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
            excelRows: (rs) => excelTable(
              ['شخص', 'نوع', 'بدهکاری', 'بستانکاری', 'مانده'],
              [
                for (final r in rs)
                  [
                    '${r['party_name']}',
                    r['party_type'] == 'supplier' ? 'فروشنده' : 'مشتری',
                    '${(r['d'] ?? 0)}',
                    '${(r['c'] ?? 0)}',
                    '${(r['balance'] ?? 0)}',
                  ],
              ],
            ),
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
          OutlinedButton.icon(
            icon: const Icon(Icons.date_range, size: 15),
            label: Text(
                'بازه: ${shamsiDate(from)} تا ${shamsiDate(to)}'),
            onPressed: () async {
              final picked = await showDateRangePicker(
                context: context,
                firstDate: DateTime(2015),
                lastDate: DateTime(2030),
                initialDateRange: DateTimeRange(start: from, end: to),
              );
              if (picked != null) {
                setState(() {
                  from = picked.start;
                  to = picked.end;
                });
                _load();
              }
            },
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
              final picked = await showDateRangePicker(
                context: context,
                firstDate: DateTime(2015),
                lastDate: DateTime(2030),
              );
              if (picked != null) {
                setState(() {
                  cmpFrom = picked.start;
                  cmpTo = picked.end;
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
