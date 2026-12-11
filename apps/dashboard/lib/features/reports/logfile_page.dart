/// گزارش LOGFILE — v2.3 (گزارش کاربر، مورد ۵)
/// گزارش دقیق فعالیت کاربران با گیت مجوز page.logfile (پیش‌فرض فقط مدیر):
///   • انتخاب کاربر + بازه تاریخ شمسی
///   • ریز رویدادها: چه عملی، روی چه چیزی، چه زمانی با کدام کاربر
///   • خروجی PDF و اکسل
library;

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart' as pdf;
import 'package:pdf/widgets.dart' as pw;

import '../../core/db/db.dart';
import '../../core/models.dart';
import '../../core/services/app_session.dart';
import '../../core/services/export_saver.dart';
import '../../core/services/xlsx_export_service.dart';
import '../../core/utils.dart';
import '../../shared/widgets/data_table_pro.dart';
import '../../shared/widgets/shamsi_date_field.dart';

class LogfilePage extends StatefulWidget {
  const LogfilePage({super.key});
  @override
  State<LogfilePage> createState() => _LogfilePageState();
}

class _LogfilePageState extends State<LogfilePage> {
  List<Map<String, Object?>> rows = [];
  List<Map<String, Object?>> users = [];
  int? userId;
  DateTime? from;
  DateTime? to;
  final actionCtrl = TextEditingController();
  bool loading = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    from = DateTime(now.year, now.month, now.day)
        .subtract(const Duration(days: 30));
    to = now;
    _loadUsers();
    _load();
  }

  @override
  void dispose() {
    actionCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    try {
      final db = await Db.instance();
      final u = await db.query('users', orderBy: 'id');
      if (!mounted) return;
      setState(() => users = u);
    } catch (_) {}
  }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      final db = await Db.instance();
      final conds = <String>[];
      final args = <Object?>[];
      if (userId != null) {
        conds.add('a.user_id = ?');
        args.add(userId);
      }
      if (from != null) {
        conds.add("a.created_at >= ?");
        args.add(from!.toIso8601String());
      }
      if (to != null) {
        conds.add("a.created_at < ?");
        args.add(to!.add(const Duration(days: 1)).toIso8601String());
      }
      if (actionCtrl.text.trim().isNotEmpty) {
        conds.add('(a.action LIKE ? OR a.detail LIKE ?)');
        final p = '%${actionCtrl.text.trim()}%';
        args.add(p);
        args.add(p);
      }
      final where =
          conds.isEmpty ? '' : 'WHERE ${conds.join(' AND ')}';
      final r = await db.rawQuery('''
        SELECT a.*, u.username
        FROM audit_log a LEFT JOIN users u ON u.id = a.user_id
        $where ORDER BY a.id DESC LIMIT 3000
      ''', args);
      if (!mounted) return;
      setState(() {
        rows = r;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => loading = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  String _fmtDate(Object? v) {
    final dt = DateTime.tryParse('${v ?? ''}');
    if (dt == null) return '${v ?? ''}';
    return shamsiDateTime(dt);
  }

  Future<void> _exportPdf() async {
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      pageFormat: pdf.PdfPageFormat.a4,
      textDirection: pw.TextDirection.rtl,
      build: (ctx) => [
        pw.Header(
            child: pw.Text('گزارش LOGFILE — فعالیت کاربران',
                style: pw.TextStyle(fontSize: 14))),
        pw.Text(
            'بازه: ${from != null ? shamsiDate(from!) : '—'} تا ${to != null ? shamsiDate(to!) : '—'}',
            style: const pw.TextStyle(fontSize: 9)),
        pw.SizedBox(height: 6),
        pw.Table.fromTextArray(
          headers: const ['تاریخ و ساعت', 'کاربر', 'عملیات', 'جزئیات'],
          data: [
            for (final r in rows.take(800))
              [
                _fmtDate(r['created_at']),
                '${r['username'] ?? '—'}',
                '${r['action'] ?? ''}',
                '${r['detail'] ?? ''}',
              ],
          ],
          headerStyle: pw.TextStyle(fontSize: 9),
          cellStyle: const pw.TextStyle(fontSize: 7.5),
        ),
      ],
    ));
    final bytes = await doc.save();
    final path = await ExportSaver.saveBytes(context, bytes, 'logfile.pdf');
    if (path != null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('گزارش لاگ با فرمت PDF ذخیره شد')));
    }
  }

  Future<void> _exportExcel() async {
    final bytes = await XlsxExportService.buildAsync('گزارش LOGFILE',
        ['تاریخ و ساعت', 'کاربر', 'عملیات', 'جزئیات'], [
      for (final r in rows)
        [
          _fmtDate(r['created_at']),
          '${r['username'] ?? '—'}',
          '${r['action'] ?? ''}',
          '${r['detail'] ?? ''}',
        ],
    ]);
    final path = await ExportSaver.saveBytes(context, bytes, 'logfile.xlsx');
    if (path != null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('اکسل LOGFILE ذخیره شد')));
    }
  }

  @override
  Widget build(BuildContext context) {
    // گیت مجوز — فقط مدیر یا کاربر با page.logfile
    final me = AppSession.I.currentUser;
    if (me != null && !me.can('page.logfile')) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: const [
              Icon(Icons.lock_outline, size: 42, color: Colors.red),
              SizedBox(height: 12),
              Text('گزارش LOGFILE فقط برای افراد مجاز قابل مشاهده است',
                  style: TextStyle(fontSize: 13)),
            ]),
          ),
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('LOGFILE — گزارش دقیق فعالیت کاربران',
                  style: Theme.of(context).textTheme.titleLarge),
              SizedBox(
                width: 190,
                child: DropdownButtonFormField<int?>(
                  initialValue: userId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                      labelText: 'کاربر',
                      border: OutlineInputBorder(),
                      isDense: true),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('همه کاربران')),
                    for (final u in users)
                      DropdownMenuItem(
                          value: u['id'] as int, child: Text('${u['username']}')),
                  ],
                  onChanged: (v) => setState(() => userId = v),
                ),
              ),
              SizedBox(
                width: 170,
                child: ShamsiDateField(
                  label: 'از تاریخ (شمسی)',
                  initial: from,
                  onChanged: (d) => setState(() => from = d),
                ),
              ),
              SizedBox(
                width: 170,
                child: ShamsiDateField(
                  label: 'تا تاریخ (شمسی)',
                  initial: to,
                  onChanged: (d) => setState(() => to = d),
                ),
              ),
              SizedBox(
                width: 190,
                child: TextField(
                  controller: actionCtrl,
                  decoration: const InputDecoration(
                      labelText: 'جستجو در عملیات/جزئیات',
                      border: OutlineInputBorder(),
                      isDense: true),
                ),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.search, size: 17),
                label: const Text('نمایش'),
                onPressed: _load,
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.picture_as_pdf, size: 16),
                label: const Text('PDF'),
                onPressed: rows.isEmpty ? null : _exportPdf,
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.table_view, size: 16),
                label: const Text('اکسل'),
                onPressed: rows.isEmpty ? null : _exportExcel,
              ),
            ]),
            const SizedBox(height: 8),
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : rows.isEmpty
                      ? const Center(child: Text('رویدادی در این بازه ثبت نشده است'))
                      : SingleChildScrollView(
                          child: DataTablePro<Map<String, Object?>>(
                            rows: rows,
                            tableId: 'logfile',
                            searchIndex: (r) =>
                                '${r['action']} ${r['detail']} ${r['username'] ?? ''}',
                            columns: [
                              ProColumn<Map<String, Object?>>(
                                  label: 'تاریخ و ساعت',
                                  display: (r) => _fmtDate(r['created_at']),
                                  width: 150),
                              ProColumn<Map<String, Object?>>(
                                  label: 'کاربر',
                                  display: (r) => '${r['username'] ?? '—'}',
                                  filterable: true,
                                  width: 110),
                              ProColumn<Map<String, Object?>>(
                                  label: 'عملیات',
                                  display: (r) => '${r['action'] ?? ''}',
                                  filterable: true,
                                  width: 130),
                              ProColumn<Map<String, Object?>>(
                                  label: 'جزئیات کامل',
                                  display: (r) => '${r['detail'] ?? ''}',
                                  width: 480),
                            ],
                          ),
                        ),
            ),
          ]),
        ),
      ),
    );
  }
}
