/// گزارش‌ساز — v2.3 (گزارش کاربر، مورد ۳)
/// قابلیت‌های سبک Crystal Reports داخل برنامه:
///   • انتخاب منبع داده با دسترسی کامل به دیتای برنامه (۱۲ منبع)
///   • انتخاب فیلدها + فیلتر بازه تاریخ + فیلتر جستجوی متنی + مرتب‌سازی
///   • گروه‌بندی و جمع ستونی + سطر جمع کل
///   • ذخیره/ویرایش/حذف قالب گزارش + درون‌ریزی/برون‌بری JSON قالب
///   • پیش‌نمایش داخل برنامه + خروجی PDF سربرگ‌دار + خروجی اکسل
/// قالب‌های قبلی فرم‌های چاپ دست‌نخورده می‌مانند و از اینجا فقط گزارش‌ساخته
/// می‌شود؛ هیچ رفتار فعلی تغییر نمی‌کند.
library;

import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart' as pdf;
import 'package:pdf/widgets.dart' as pw;

import '../../shared/widgets/shamsi_calendar.dart'; // قانون تقویم بند ۱۴
import '../../core/db/db.dart';
import '../../core/services/app_session.dart';
import '../../core/services/export_saver.dart';
import '../../core/services/report_sql.dart'; // v3.7.1 — موتور SQL گزارش‌ساز
import '../../core/services/supervisor_service.dart' show AuditRepo;
import '../../core/services/xlsx_export_service.dart';
import '../../core/utils.dart';

class ReportDataSource {
  final String key;
  final String title;
  final String sql;
  final String? dateColumn;
  final List<(String, String)> fields; // (column, label)
  const ReportDataSource(this.key, this.title, this.sql, this.fields,
      {this.dateColumn});
}

class ReportBuilderPage extends StatefulWidget {
  const ReportBuilderPage({super.key});
  @override
  State<ReportBuilderPage> createState() => _ReportBuilderPageState();
}

class _ReportBuilderPageState extends State<ReportBuilderPage> {
  List<ReportDataSource> sources = [];
  String sourceKey = 'tickets';
  Set<String> picked = {};
  DateTime? from;
  DateTime? to;
  String filterCol = '';
  final filterCtrl = TextEditingController();
  String sortCol = '';
  bool sortAsc = false;
  int groupColIdx = -1; // ایندکس فیلد انتخاب‌شده برای گروه‌بندی
  int sumColIdx = -1; // ایندکس فیلد عددی برای جمع
  List<Map<String, Object?>> result = [];
  bool running = false;
  List<Map<String, Object?>> templates = [];

  @override
  void initState() {
    super.initState();
    _buildSources();
    _resetPick();
    _loadTemplates();
  }

  ReportDataSource get src =>
      sources.firstWhere((s) => s.key == sourceKey, orElse: () => sources.first);

  void _buildSources() {
    sources = [
      // v3.6.6 (آیتم ۱۰) — تاریخ فیلتر روی intake_date (تاریخ کسب‌وکاری و
      // همیشه پر)؛ ستون created_at در نصب‌های قدیمی خالی یا ناموجود بود و
      // همین باعث خطای «no such column: t.created_at» و خالی بودن گزارش می‌شد.
      const ReportDataSource('tickets', 'سفارش‌ها (پذیرش‌ها)', '''
        SELECT t.code, t.status, t.estimate_amount, t.intake_date, t.created_at, c.name AS customer
        FROM tickets t LEFT JOIN customers c ON c.id = t.customer_id
        ORDER BY t.id DESC''', [
        ('code', 'کد سفارش'),
        ('customer', 'مشتری'),
        ('status', 'وضعیت'),
        ('estimate_amount', 'برآورد'),
        ('intake_date', 'تاریخ پذیرش'),
        ('created_at', 'تاریخ ثبت'),
      ], dateColumn: 't.intake_date'),
      const ReportDataSource('ticket_items', 'اقلام و خدمات سفارش‌ها', '''
        SELECT ti.description, ti.kind, ti.item_type, ti.qty, ti.price, ti.created_at, t.code
        FROM ticket_items ti JOIN tickets t ON t.id = ti.ticket_id
        ORDER BY ti.id DESC''', [
        ('t.code', 'کد سفارش'),
        ('description', 'شرح قلم'),
        ('kind', 'دسته'),
        ('item_type', 'نوع'),
        ('qty', 'تعداد'),
        ('price', 'قیمت واحد'),
        ('created_at', 'تاریخ'),
      ], dateColumn: 'ti.created_at'),
      const ReportDataSource('invoices', 'فاکتورها و پیش‌فاکتورها', '''
        SELECT i.number, i.kind, i.total, i.discount, i.paid, i.remaining, i.issued_at
        FROM invoices i WHERE COALESCE(i.status,'') <> 'cancelled'
        ORDER BY i.id DESC''', [
        ('number', 'شماره سند'),
        ('kind', 'نوع'),
        ('total', 'جمع'),
        ('discount', 'تخفیف'),
        ('paid', 'پرداخت‌شده'),
        ('remaining', 'مانده'),
        ('issued_at', 'تاریخ صدور'),
      ], dateColumn: 'i.issued_at'),
      const ReportDataSource('payments', 'دریافت‌های وجه', '''
        SELECT p.amount, p.kind, p.dest_name, p.fish_no, p.created_at, t.code
        FROM payments p LEFT JOIN tickets t ON t.id = p.ticket_id
        ORDER BY p.id DESC''', [
        ('t.code', 'کد سفارش'),
        ('amount', 'مبلغ'),
        ('kind', 'نوع'),
        ('dest_name', 'مقصد واریز'),
        ('fish_no', 'فیش'),
        ('created_at', 'تاریخ'),
      ], dateColumn: 'p.created_at'),
      const ReportDataSource('parts', 'کالاها و موجودی', '''
        SELECT p.name, p.barcode, p.buy_price, p.sell_price, p.qty, p.min_qty
        FROM parts p ORDER BY p.name''', [
        ('name', 'کالا'),
        ('barcode', 'بارکد'),
        ('buy_price', 'قیمت خرید'),
        ('sell_price', 'قیمت فروش'),
        ('qty', 'موجودی'),
        ('min_qty', 'حداقل'),
      ]),
      const ReportDataSource('inventory', 'گردش انبار', '''
        SELECT im.date, im.kind, im.item_name, im.qty, im.cost_price, im.item_name,
               w.name AS warehouse
        FROM inventory_moves im LEFT JOIN warehouses w ON w.id = im.warehouse_id
        ORDER BY im.id DESC''', [
        ('date', 'تاریخ'),
        ('kind', 'ورود/خروج'),
        ('item_name', 'کالا'),
        ('qty', 'تعداد'),
        ('cost_price', 'بها واحد'),
        ('warehouse', 'انبار'),
      ], dateColumn: 'im.date'),
      const ReportDataSource('purchases', 'فاکتورهای خرید', '''
        SELECT pi.number, pi.vendor_name, pi.total, pi.discount, pi.paid, pi.status, pi.date
        FROM purchase_invoices pi ORDER BY pi.id DESC''', [
        ('number', 'شماره'),
        ('vendor_name', 'فروشنده'),
        ('total', 'جمع'),
        ('discount', 'تخفیف'),
        ('paid', 'پرداخت‌شده'),
        ('status', 'وضعیت'),
        ('date', 'تاریخ'),
      ], dateColumn: 'pi.date'),
      // v3.6.6 (آیتم ۱۰) — ستون date در purchase_items وجود ندارد؛ تاریخ
      // از سند خرید (p2.date) می‌آید — قبلاً «no such column: pi2.date» می‌داد.
      const ReportDataSource('purchase_items', 'اقلام فاکتورهای خرید', '''
        SELECT pi2.name, pi2.qty, pi2.unit_cost, p2.date AS date, p2.vendor_name, w.name AS warehouse
        FROM purchase_items pi2
        LEFT JOIN purchase_invoices p2 ON p2.id = pi2.invoice_id
        LEFT JOIN warehouses w ON w.id = pi2.warehouse_id
        ORDER BY pi2.id DESC''', [
        ('name', 'کالا'),
        ('qty', 'تعداد'),
        ('unit_cost', 'بها واحد'),
        ('date', 'تاریخ'),
        ('vendor_name', 'فروشنده'),
        ('warehouse', 'انبار مقصد'),
      ], dateColumn: 'p2.date'),
      const ReportDataSource('account_ops', 'عملیات صندوق و بانک', '''
        SELECT a.date, a.kind, a.party_name, a.amount, a.source_name, a.fish_no,
               u.username AS user_name
        FROM account_ops a LEFT JOIN users u ON u.id = a.user_id
        ORDER BY a.id DESC''', [
        ('date', 'تاریخ'),
        ('kind', 'نوع عملیات'),
        ('party_name', 'طرف حساب'),
        ('amount', 'مبلغ'),
        ('source_name', 'صندوق/بانک'),
        ('fish_no', 'فیش'),
        ('user_name', 'کاربر'),
      ], dateColumn: 'a.date'),
      const ReportDataSource('ledger_customers', 'دفتر حساب مشتریان/فروشندگان', '''
        SELECT l.date, l.party_type, l.party_name, l.description, l.debit, l.credit,
               u.username AS user_name
        FROM ledger l LEFT JOIN users u ON u.id = l.user_id
        ORDER BY l.id DESC''', [
        ('date', 'تاریخ'),
        ('party_type', 'نوع طرف'),
        ('party_name', 'طرف حساب'),
        ('description', 'شرح'),
        ('debit', 'بدهکار'),
        ('credit', 'بستانکار'),
        ('user_name', 'کاربر'),
      ], dateColumn: 'l.date'),
      const ReportDataSource('warranty', 'گارانتی‌ها', '''
        SELECT w.start_date, w.end_date, t.code, c.name AS customer
        FROM warranty_records w
        LEFT JOIN tickets t ON t.id = w.ticket_id
        LEFT JOIN customers c ON c.id = t.customer_id
        ORDER BY w.id DESC''', [
        ('t.code', 'کد سفارش'),
        ('customer', 'مشتری'),
        ('start_date', 'شروع'),
        ('end_date', 'پایان'),
      ], dateColumn: 'w.start_date'),
      const ReportDataSource('audit', 'لاگ حسابرسی (LOGFILE)', '''
        SELECT a.created_at, a.action, a.detail, u.username
        FROM audit_log a LEFT JOIN users u ON u.id = a.user_id
        ORDER BY a.id DESC''', [
        ('created_at', 'تاریخ و ساعت'),
        ('action', 'عملیات'),
        ('detail', 'جزئیات'),
        ('username', 'کاربر'),
      ], dateColumn: 'a.created_at'),
    ];
    _resetPick();
  }

  void _resetPick() {
    picked = src.fields.take(6).map((f) => f.$1).toSet();
    filterCol = '';
    sortCol = src.fields.first.$1;
    groupColIdx = -1;
    sumColIdx = -1;
  }

  Future<void> _loadTemplates() async {
    try {
      final db = await Db.instance();
      final rows = await db.query('report_templates', orderBy: 'id DESC');
      if (!mounted) return;
      setState(() => templates = rows);
    } catch (_) {}
  }

  Map<String, Object?> _config() => {
        'source': sourceKey,
        'fields': picked.toList(),
        'from': from?.toIso8601String(),
        'to': to?.toIso8601String(),
        'filterCol': filterCol,
        'filterText': filterCtrl.text,
        'sortCol': sortCol,
        'sortAsc': sortAsc,
        'groupIdx': groupColIdx,
        'sumIdx': sumColIdx,
      };

  void _applyConfig(Map<String, Object?> c) {
    sourceKey = '${c['source']}';
    if (sources.every((s) => s.key != sourceKey)) sourceKey = sources.first.key;
    _resetPick();
    final fs = (c['fields'] as List?) ?? const [];
    picked = fs.map((e) => '$e').where(pickedAllowed).toSet();
    if (picked.isEmpty) _resetPick();
    from = DateTime.tryParse('${c['from'] ?? ''}');
    to = DateTime.tryParse('${c['to'] ?? ''}');
    filterCol = '${c['filterCol'] ?? ''}';
    filterCtrl.text = '${c['filterText'] ?? ''}';
    sortCol = '${c['sortCol'] ?? ''}';
    sortAsc = c['sortAsc'] == true;
    groupColIdx = (c['groupIdx'] as num?)?.toInt() ?? -1;
    sumColIdx = (c['sumIdx'] as num?)?.toInt() ?? -1;
  }

  bool pickedAllowed(String col) => src.fields.any((f) => f.$1 == col);

  Future<void> _run() async {
    setState(() => running = true);
    try {
      final conds = <String>[];
      final args = <Object?>[];
      if (src.dateColumn != null) {
        if (from != null) {
          conds.add('${src.dateColumn} >= ?');
          args.add(from!.toIso8601String());
        }
        if (to != null) {
          conds.add('${src.dateColumn} < ?');
          args.add(to!.add(const Duration(days: 1)).toIso8601String());
        }
      }
      if (filterCol.isNotEmpty && filterCtrl.text.trim().isNotEmpty) {
        conds.add('CAST($filterCol AS TEXT) LIKE ?');
        args.add('%${filterCtrl.text.trim()}%');
      }
      // v3.7.1 — منبع همیشه زیرکوئری می‌شود؛ پیش‌تر فقط با فیلتر زیرکوئری
      // ساخته می‌شد و مرتب‌سازی کاربر روی گزارشِ بدون فیلتر به ORDER BY
      // منبع می‌چسبید → «near ORDER: syntax error» روی دکمه اجرا
      final cols = picked.toList();
      final sortOk = sortCol.isNotEmpty && cols.contains(sortCol);
      final (sql, boundArgs) = ReportSql.compose(
        sourceSql: src.sql,
        conds: conds,
        args: args,
        sortCol: sortOk ? sortCol : '',
        sortAsc: sortAsc,
      );
      final db = await Db.instance();
      final rows = await db.rawQuery(sql, boundArgs);
      if (!mounted) return;
      setState(() {
        result = rows;
        running = false;
      });
      await AuditRepo.log('report_run',
          'گزارش‌ساز — منبع ${src.title} — ${rows.length} ردیف');
    } catch (e) {
      if (!mounted) return;
      setState(() => running = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا در اجرای گزارش: $e')));
    }
  }

  List<String> get _headers {
    final all = src.fields;
    if (picked.isEmpty) return all.map((f) => f.$2).toList();
    return all.where((f) => picked.contains(f.$1)).map((f) => f.$2).toList();
  }

  List<String> get _cols {
    final all = src.fields;
    if (picked.isEmpty) return all.map((f) => f.$1).toList();
    return all.where((f) => picked.contains(f.$1)).map((f) => f.$1).toList();
  }

  List<List<String>> get _rows {
    final cols = _cols;
    return [
      for (final r in result)
        [for (final c in cols) _fmt(r[c])],
    ];
  }

  String _fmt(Object? v) {
    if (v == null) return '';
    if (v is num) {
      return v is int ? money(v) : v.toStringAsFixed(2);
    }
    final s = '$v';
    final dt = DateTime.tryParse(s);
    if (dt != null && s.length >= 10 && s.contains('T')) return shamsiDate(dt);
    return s;
  }

  bool _isNumericCol(String col) {
    final rows = result.take(30);
    return rows.isNotEmpty &&
        rows.every((r) => r[col] == null || r[col] is num);
  }

  Future<void> _exportPdf() async {
    if (result.isEmpty) return;
    try {
      final doc = pw.Document();
      final head = _headers;
      final body = _rows;
      doc.addPage(pw.MultiPage(
        pageFormat: pdf.PdfPageFormat.a4.landscape,
        textDirection: pw.TextDirection.rtl,
        build: (ctx) => [
          pw.Header(child: pw.Text('گزارش — ${src.title}',
              style: pw.TextStyle(fontSize: 14))),
          pw.Table.fromTextArray(
            headers: head,
            data: body,
            headerStyle: pw.TextStyle(fontSize: 9),
            cellStyle: const pw.TextStyle(fontSize: 8),
          ),
        ],
      ));
      final bytes = await doc.save();
      final path = await ExportSaver.saveBytes(
          context, bytes, 'report-${src.key}.pdf');
      if (path != null && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('PDF گزارش ذخیره شد')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  Future<void> _exportExcel() async {
    if (result.isEmpty) return;
    try {
      final bytes = await XlsxExportService.buildAsync('گزارش — ${src.title}', _headers, _rows);
      final path = await ExportSaver.saveBytes(context, bytes, 'report-${src.key}.xlsx');
      if (path != null && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('اکسل گزارش ذخیره شد')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  Future<void> _saveTemplate({int? editId, String? initName}) async {
    final nameCtrl = TextEditingController(text: initName ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          icon: const Icon(Icons.save_outlined),
          title: const Text('ذخیره قالب گزارش'),
          content: TextField(
            controller: nameCtrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'نام قالب *'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('ذخیره')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final name = nameCtrl.text.trim();
    if (name.isEmpty) return;
    final db = await Db.instance();
    if (editId != null) {
      await db.update(
          'report_templates',
          {'name': name, 'config': jsonEncode(_config())},
          where: 'id = ?',
          whereArgs: [editId]);
    } else {
      await db.insert('report_templates', {
        'name': name,
        'config': jsonEncode(_config()),
        'created_by': AppSession.I.currentUser?.id,
        'created_at': DateTime.now().toIso8601String(),
      });
    }
    await AuditRepo.log('report_template_save', 'قالب گزارش «$name» ذخیره شد');
    _loadTemplates();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('قالب «$name» ذخیره شد')));
  }

  Future<void> _importJson() async {
    try {
      final f = await openFile(acceptedTypeGroups: const [
        XTypeGroup(label: 'JSON', extensions: ['json'])
      ]);
      if (f == null) return;
      final raw = await File(f.path).readAsString();
      final c = jsonDecode(raw) as Map<String, Object?>;
      _applyConfig(c);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('قالب درون‌ریزی شد — اجرا کنید')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('درون‌ریزی ناموفق: $e')));
    }
  }

  Future<void> _exportJson(Map<String, Object?> t) async {
    try {
      final bytes = utf8.encode('${t['config']}');
      final path = await ExportSaver.saveBytes(
          context, bytes, 'report-${t['name']}.json');
      if (path != null && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('قالب JSON ذخیره شد')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('گزارش‌ساز',
                  style: Theme.of(context).textTheme.titleLarge),
              Text('— ساخت گزارش دلخواه با دسترسی کامل به دیتای برنامه',
                  style: TextStyle(fontSize: 11.5, color: cs.outline)),
              SizedBox(
                width: 240,
                child: DropdownButtonFormField<String>(
                  initialValue: sourceKey,
                  isExpanded: true,
                  decoration: const InputDecoration(
                      labelText: 'منبع داده', border: OutlineInputBorder()),
                  items: [
                    for (final s in sources)
                      DropdownMenuItem(value: s.key, child: Text(s.title)),
                  ],
                  onChanged: (v) {
                    setState(() {
                      sourceKey = v!;
                      result = [];
                      _resetPick();
                    });
                  },
                ),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.play_arrow),
                label: const Text('اجرا'),
                onPressed: running ? null : _run,
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.picture_as_pdf, size: 17),
                label: const Text('PDF'),
                onPressed: result.isEmpty ? null : _exportPdf,
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.table_view, size: 17),
                label: const Text('اکسل'),
                onPressed: result.isEmpty ? null : _exportExcel,
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.save, size: 17),
                label: const Text('ذخیره قالب'),
                onPressed: _saveTemplate,
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.upload_file, size: 17),
                label: const Text('درون‌ریزی JSON'),
                onPressed: _importJson,
              ),
            ]),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('فیلدها — انتخاب کنید (خالی = همه فیلدها)',
                      style: const TextStyle(fontSize: 11.5)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 4, children: [
                    for (final f in src.fields)
                      FilterChip(
                        label: Text(f.$2, style: const TextStyle(fontSize: 11.5)),
                        selected: picked.isEmpty || picked.contains(f.$1),
                        onSelected: (v) => setState(() {
                          if (picked.isEmpty) {
                            picked = src.fields.map((e) => e.$1).toSet();
                          }
                          v ? picked.add(f.$1) : picked.remove(f.$1);
                          if (picked.length == src.fields.length) picked.clear();
                        }),
                      ),
                  ]),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    SizedBox(
                      width: 150,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.date_range, size: 16),
                        label: Text(from == null
                            ? 'از تاریخ'
                            : shamsiDate(from!)),
                        onPressed: () async {
                          final d = await showShamsiDatePicker(context, initial: from ?? DateTime.now());
                          if (d != null) setState(() => from = d);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 150,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.date_range, size: 16),
                        label: Text(to == null ? 'تا تاریخ' : shamsiDate(to!)),
                        onPressed: () async {
                          final d = await showShamsiDatePicker(context, initial: to ?? DateTime.now());
                          if (d != null) setState(() => to = d);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 190,
                      child: DropdownButtonFormField<String>(
                        initialValue: filterCol.isEmpty ? null : filterCol,
                        decoration: const InputDecoration(
                            labelText: 'فیلتر روی فیلد',
                            border: OutlineInputBorder(),
                            isDense: true),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('—')),
                          for (final f in src.fields)
                            DropdownMenuItem(value: f.$1, child: Text(f.$2)),
                        ],
                        onChanged: (v) => setState(() => filterCol = v ?? ''),
                      ),
                    ),
                    SizedBox(
                      width: 170,
                      child: TextField(
                        controller: filterCtrl,
                        decoration: const InputDecoration(
                            labelText: 'مقدار فیلتر (شامل...)',
                            border: OutlineInputBorder(),
                            isDense: true),
                      ),
                    ),
                    SizedBox(
                      width: 190,
                      child: DropdownButtonFormField<String>(
                        initialValue: sortCol,
                        decoration: const InputDecoration(
                            labelText: 'مرتب‌سازی',
                            border: OutlineInputBorder(),
                            isDense: true),
                        items: [
                          for (final f in src.fields)
                            DropdownMenuItem(value: f.$1, child: Text(f.$2)),
                        ],
                        onChanged: (v) => setState(() => sortCol = v ?? ''),
                      ),
                    ),
                    SizedBox(
                      width: 130,
                      child: SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('نزولی')),
                          ButtonSegment(value: true, label: Text('صعودی')),
                        ],
                        selected: {sortAsc},
                        onSelectionChanged: (v) =>
                            setState(() => sortAsc = v.first),
                      ),
                    ),
                    SizedBox(
                      width: 190,
                      child: DropdownButtonFormField<int>(
                        initialValue: groupColIdx,
                        decoration: const InputDecoration(
                            labelText: 'گروه‌بندی (اختیاری)',
                            border: OutlineInputBorder(),
                            isDense: true),
                        items: [
                          const DropdownMenuItem(value: -1, child: Text('—')),
                          for (var i = 0; i < src.fields.length; i++)
                            DropdownMenuItem(
                                value: i, child: Text(src.fields[i].$2)),
                        ],
                        onChanged: (v) => setState(() => groupColIdx = v ?? -1),
                      ),
                    ),
                    SizedBox(
                      width: 190,
                      child: DropdownButtonFormField<int>(
                        initialValue: sumColIdx,
                        decoration: const InputDecoration(
                            labelText: 'جمع ستون عددی',
                            border: OutlineInputBorder(),
                            isDense: true),
                        items: [
                          const DropdownMenuItem(value: -1, child: Text('—')),
                          for (var i = 0; i < src.fields.length; i++)
                            if (_isNumericCol(src.fields[i].$1))
                              DropdownMenuItem(
                                  value: i, child: Text(src.fields[i].$2)),
                        ],
                        onChanged: (v) => setState(() => sumColIdx = v ?? -1),
                      ),
                    ),
                  ]),
                  if (templates.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text('قالب‌های ذخیره‌شده',
                        style: const TextStyle(fontSize: 11.5)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final t in templates)
                        InputChip(
                          label: Text('${t['name']}',
                              style: const TextStyle(fontSize: 11.5)),
                          avatar: const Icon(Icons.bookmark, size: 15),
                          onPressed: () {
                            _applyConfig(
                                jsonDecode('${t['config']}') as Map<String, Object?>);
                            setState(() {});
                            _run();
                          },
                          onDeleted: () async {
                            final db = await Db.instance();
                            await db.delete('report_templates',
                                where: 'id = ?', whereArgs: [t['id']]);
                            _loadTemplates();
                          },
                        ),
                    ]),
                  ],
                ]),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: running
                  ? const Center(child: CircularProgressIndicator())
                  : result.isEmpty
                      ? Center(
                          child: Text(
                          'منبع داده و فیلدها را انتخاب و «اجرا» بزنید',
                          style: TextStyle(color: cs.outline),
                        ))
                      : _preview(),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _preview() {
    final cols = _cols;
    final groupIdx = groupColIdx >= 0 && groupColIdx < cols.length
        ? groupColIdx
        : -1;
    final sumIdx = sumColIdx >= 0 && sumColIdx < cols.length ? sumColIdx : -1;
    final rows = _rows;
    if (groupIdx < 0 || sumIdx < 0) {
      return ListView(
        scrollDirection: Axis.vertical,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingTextStyle: const TextStyle(fontWeight: FontWeight.bold),
              columns: [for (final h in _headers) DataColumn(label: Text(h))],
              rows: [
                for (final r in rows.take(300))
                  DataRow(cells: [for (final v in r) DataCell(Text(v))]),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text('نمایش تا ۳۰۰ ردیف از ${toPersianDigits('${result.length}')} ردیف — خروجی PDF/اکسل کامل است',
                style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.outline)),
          ),
        ],
      );
    }
    // نمای گروه‌بندی + جمع
    final groups = <String, int>{};
    for (final r in rows) {
      final g = r[groupIdx];
      final v = int.tryParse(r[sumIdx].replaceAll(RegExp(r'[^0-9-]'), '')) ?? 0;
      groups[g] = (groups[g] ?? 0) + v;
    }
    return ListView(
      children: [
        DataTable(
          headingTextStyle: const TextStyle(fontWeight: FontWeight.bold),
          columns: [
            DataColumn(label: Text(_headers[groupIdx])),
            DataColumn(label: Text('جمع ${_headers[sumIdx]}')),
          ],
          rows: [
            for (final e in groups.entries)
              DataRow(cells: [
                DataCell(Text(e.key)),
                DataCell(Text(money(e.value))),
              ]),
          ],
        ),
      ],
    );
  }
}
