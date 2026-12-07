/// کالاها — تعریف و مدیریت کالا از داخل برنامه — v2.3 (گزارش کاربر، مورد ۱۵)
/// تا پیش از این هیچ صفحه‌ای برای تعریف کالا وجود نداشت و کالا فقط هنگام
/// فاکتور خرید ساخته می‌شد. این صفحه CRUD کامل است: نام، بارکد، قیمت خرید/
/// فروش، حداقل موجودی، نقطه سفارش + نمایش موجودی کل و موجودی به تفکیک انبار
/// + خروجی اکسل. سایر بخش‌ها (خرید/فروش/انبار/سود و زیان) از همین کالاها
/// تغذیه می‌شوند.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/db/db.dart';
import '../../core/models.dart';
import '../../core/repos_accounting.dart';
import '../../core/services/app_session.dart';
import '../../core/services/export_saver.dart';
import '../../core/services/list_print_service.dart';
import '../../core/services/supervisor_service.dart' show AuditRepo;
import '../../core/services/xlsx_export_service.dart';
import '../../core/utils.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/data_table_pro.dart';
import '../../shared/widgets/list_page_pro.dart' show excelTable;
import '../../shared/widgets/persian_number_field.dart';
import '../../shared/widgets/perm.dart';
import '../../shared/widgets/searchable_pick.dart';

class PartsPage extends StatefulWidget {
  const PartsPage({super.key});
  @override
  State<PartsPage> createState() => _PartsPageState();
}

class _PartsPageState extends State<PartsPage> {
  List<Map<String, Object?>> rows = [];
  List<Map<String, Object?>> warehouses = [];
  bool loading = true;
  final searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      final db = await Db.instance();
      final pt = await db.query('parts', orderBy: 'name');
      final w = await AccountingRepo.warehouses();
      if (!mounted) return;
      setState(() {
        rows = pt;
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

  /// موجودی هر قطعه در یک انبار (ورود − خروج)
  Future<int> _stockIn(int partId, int warehouseId) async {
    final db = await Db.instance();
    final r = await db.rawQuery('''
      SELECT COALESCE(SUM(CASE WHEN kind='in' THEN qty ELSE -qty END), 0) s
      FROM inventory_moves
      WHERE part_id = ? AND warehouse_id = ? AND COALESCE(is_deleted,0)=0
    ''', [partId, warehouseId]);
    return ((r.first['s'] ?? 0) as num).toInt();
  }

  Future<void> _openForm([Map<String, Object?>? edit]) async {
    final me = AppSession.I.currentUser;
    if (me == null || !(me.can('page.orders'))) return;
    final isEdit = edit != null;
    final name = TextEditingController(text: '${edit?['name'] ?? ''}');
    final barcode = TextEditingController(text: '${edit?['barcode'] ?? ''}');
    final buy = TextEditingController(text: '${edit?['buy_price'] ?? '0'}');
    final sell = TextEditingController(text: '${edit?['sell_price'] ?? '0'}');
    final minQty = TextEditingController(text: '${edit?['min_qty'] ?? '0'}');
    final reorder = TextEditingController(text: '${edit?['reorder_point'] ?? '0'}');
    final unitCtrl = TextEditingController(text: 'عدد');
    // v3.6.5 (آیتم ۲) — برچسب‌های کالا از مدیریت برچسب‌ها (ستون tags قبلاً خفته بود)
    List<String> pTags =
        '${edit?['tags'] ?? ''}'.split(RegExp(r'[,،]')).where((s) => s.trim().isNotEmpty).map((s) => s.trim()).toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            icon: const Icon(Icons.category_outlined),
            title: Text(isEdit ? 'ویرایش کالا' : 'تعریف کالای جدید'),
            content: SizedBox(
              width: 400,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                    controller: name,
                    autofocus: !isEdit,
                    decoration: const InputDecoration(
                        labelText: 'نام کالا *',
                        helperText: 'مثال: صفحه نمایش آیفون ۱۲'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: barcode,
                    decoration:
                        const InputDecoration(labelText: 'بارکد (اختیاری)'),
                  ),
                  const SizedBox(height: 8),
                  PersianNumberField(
                      label: 'قیمت خرید (تومان)', controller: buy),
                  const SizedBox(height: 8),
                  PersianNumberField(
                      label: 'قیمت فروش (تومان) *', controller: sell),
                  const SizedBox(height: 8),
                  PersianNumberField(
                      label: 'حداقل موجودی هشدار', controller: minQty),
                  const SizedBox(height: 8),
                  PersianNumberField(
                      label: 'نقطه سفارش', controller: reorder),
                  const SizedBox(height: 8),
                  if (!isEdit)
                    TextField(
                      controller: unitCtrl,
                      decoration: const InputDecoration(
                          labelText: 'واحد شمارش (مثل عدد/بسته)'),
                    ),
                  const SizedBox(height: 8),
                  LabelsPickField(
                    label: 'برچسب‌ها (از مدیریت برچسب‌ها)',
                    selected: pTags,
                    onPick: () async {
                      final opts = await AccountingRepo.labelTitles('part');
                      final sel = await showMultiPickDialog(
                        ctx,
                        title: 'انتخاب برچسب کالا',
                        options: opts,
                        initial: pTags,
                        onAddNew: (t) async =>
                            AccountingRepo.addLabel(t, 'part'),
                        manageScope: 'part', // v3.6.6 (آیتم ۷) — برچسب انبار جدا
                      );
                      if (sel != null) setD(() => pTags = sel);
                    },
                  ),
                ]),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('انصراف')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(isEdit ? 'ذخیره' : 'تعریف کالا')),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    final nm = name.text.trim();
    if (nm.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('نام کالا الزامی است'),
          backgroundColor: Colors.red));
      return;
    }
    final db = await Db.instance();
    final map = <String, Object?>{
      'name': nm,
      'barcode': barcode.text.trim(),
      'buy_price': int.tryParse(toEnglishDigits(buy.text)) ?? 0,
      'sell_price': int.tryParse(toEnglishDigits(sell.text)) ?? 0,
      'min_qty': int.tryParse(toEnglishDigits(minQty.text)) ?? 0,
      'reorder_point': int.tryParse(toEnglishDigits(reorder.text)) ?? 0,
      'tags': pTags.join('، '),
    };
    try {
      if (isEdit) {
        await db.update('parts', map, where: 'id = ?', whereArgs: [edit!['id']]);
        await AuditRepo.log('part_update', 'کالا «$nm» ویرایش شد');
      } else {
        await db.insert('parts', map);
        await AuditRepo.log('part_create', 'کالا «$nm» تعریف شد');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(isEdit ? 'کالا ویرایش شد' : 'کالا «$nm» تعریف شد')));
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  Future<void> _delete(Map<String, Object?> r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('حذف کالا «${r['name']}»'),
          content: const Text(
              'کالا از فهرست حذف می‌شود؛ گردش انبار قبلی باقی می‌ماند. ادامه؟'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حذف')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final db = await Db.instance();
    await db.delete('parts', where: 'id = ?', whereArgs: [r['id']]);
    await AuditRepo.log('part_delete', 'کالا «${r['name']}» حذف شد');
    _load();
  }

  /// چاپ PDF مشخصات کالا (آیتم ۳)
  Future<void> _printPart(Map<String, Object?> r) async {
    await ListPrintService.printList(
      context,
      title: 'مشخصات کالا — ${r['name']}',
      fileName: 'part_${r['id']}',
      columns: ['مورد', 'مقدار'],
      rows: [
        ['نام کالا', '${r['name']}'],
        ['بارکد', '${r['barcode'] ?? ''}'],
        ['برچسب‌ها', '${r['tags'] ?? ''}'],
        ['قیمت خرید', money((r['buy_price'] ?? 0) as int)],
        ['قیمت فروش', money((r['sell_price'] ?? 0) as int)],
        ['موجودی فعلی', toPersianDigits('${r['qty'] ?? 0}')],
        ['حداقل موجودی', toPersianDigits('${r['min_qty'] ?? 0}')],
        ['نقطه سفارش', toPersianDigits('${r['reorder_point'] ?? 0}')],
      ],
    );
  }

  Future<void> _exportExcel(List<Map<String, Object?>> list) async {
    try {
      // v3.6.6 (آیتم ۵) — خروجی کامل کالاها: برچسب‌ها/نقطه سفارش/حاشیه سود
      final bytes = await XlsxExportService.buildAsync(
        'فهرست کالاها',
        const [
          'ردیف', 'نام کالا', 'بارکد', 'قیمت خرید', 'قیمت فروش',
          'حاشیه سود واحد', 'موجودی کل', 'حداقل', 'نقطه سفارش',
          'یادداشت سفارش', 'برچسب‌ها',
        ],
        [
          for (var i = 0; i < list.length; i++)
            [
              '${i + 1}',
              '${list[i]['name']}',
              '${list[i]['barcode'] ?? ''}',
              '${list[i]['buy_price'] ?? 0}',
              '${list[i]['sell_price'] ?? 0}',
              '${((list[i]['sell_price'] ?? 0) as num).toInt() - ((list[i]['buy_price'] ?? 0) as num).toInt()}',
              '${list[i]['qty'] ?? 0}',
              '${list[i]['min_qty'] ?? 0}',
              '${list[i]['reorder_point'] ?? 0}',
              '${list[i]['reorder_note'] ?? ''}',
              '${list[i]['tags'] ?? ''}',
            ]
        ],
      );
      await ExportSaver.saveBytes(context, bytes, 'parts-list.xlsx');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  /// اقدامات کالا — با کلیک روی ردیف
  Future<void> _actionsDialog(Map<String, Object?> r) async {
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          icon: const Icon(Icons.category_outlined),
          title: Text('${r['name']}', style: const TextStyle(fontSize: 15)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: const Icon(Icons.warehouse_outlined),
              title: const Text('موجودی به تفکیک انبار',
                  style: TextStyle(fontSize: 13)),
              onTap: () => Navigator.pop(ctx, 'stock'),
            ),
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('ویرایش کالا', style: TextStyle(fontSize: 13)),
              onTap: () => Navigator.pop(ctx, 'edit'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: const Text('حذف کالا', style: TextStyle(fontSize: 13)),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ]),
        ),
      ),
    );
    if (action == 'stock') await _showStockByWarehouse(r);
    if (action == 'edit') await _openForm(r);
    if (action == 'delete') await _delete(r);
  }

  Future<void> _showStockByWarehouse(Map<String, Object?> r) async {
    final pid = r['id'] as int;
    final perWh = <Map<String, Object?>>[];
    int total = 0;
    for (final w in warehouses) {
      final s = await _stockIn(pid, w['id'] as int);
      total += s;
      perWh.add({'name': '${w['name']}', 'stock': s});
    }
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          icon: const Icon(Icons.warehouse_outlined),
          title: Text('موجودی «${r['name']}» به تفکیک انبار'),
          content: SizedBox(
            width: 320,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final row in perWh)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.inventory_2, size: 17),
                  title: Text('${row['name']}', style: const TextStyle(fontSize: 13)),
                  trailing: AppNumText('${row['stock']}',
                      style: const TextStyle(fontSize: 13)),
                ),
              const Divider(),
              ListTile(
                title: const Text('موجودی کل',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                trailing: AppNumText('$total',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 14)),
              ),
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
    final q = searchCtrl.text.trim().toLowerCase();
    final filtered = q.isEmpty
        ? rows
        : rows
            .where((r) =>
                '${r['name']}'.toLowerCase().contains(q) ||
                '${r['barcode'] ?? ''}'.toLowerCase().contains(q))
            .toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('کالاها', style: Theme.of(context).textTheme.titleLarge),
              TextButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('به‌روزرسانی'),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.table_view, size: 16),
                label: const Text('خروجی اکسل'),
                onPressed: () => _exportExcel(filtered),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.add, size: 18),
                label: const Text('تعریف کالای جدید'),
                onPressed: () => _openForm(),
              ),
              SizedBox(
                width: 220,
                child: TextField(
                  controller: searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'جستجو در کالاها...'),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                      ? Center(
                          child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('هنوز کالایی تعریف نشده است'),
                            const SizedBox(height: 8),
                            FilledButton.icon(
                              icon: const Icon(Icons.add),
                              label: const Text('اولین کالا را تعریف کنید'),
                              onPressed: () => _openForm(),
                            ),
                          ],
                        ))
                      : SingleChildScrollView(
                          child: DataTablePro<Map<String, Object?>>(
                            rows: filtered,
                            tableId: 'parts_catalog',
                            searchIndex: (r) =>
                                '${r['name']} ${r['barcode'] ?? ''} ${r['tags'] ?? ''}',
                            onRowTap: (r) => _actionsDialog(r),
                            // v3.6.5 (آیتم ۳) — سه دکمه استاندارد هر سطر کالا
                            // (ستون‌های اکشن جدا — بدون سرریز)
                            actionColumns: [
                              ProActionColumn<Map<String, Object?>>(
                                label: 'چاپ',
                                width: 50,
                                builder: (r) => IconButton(
                                  tooltip: 'چاپ PDF',
                                  icon: const Icon(Icons.picture_as_pdf,
                                      size: 19),
                                  onPressed: () => _printPart(r),
                                ),
                              ),
                              ProActionColumn<Map<String, Object?>>(
                                label: 'ویرایش',
                                width: 50,
                                builder: (r) => IconButton(
                                  tooltip: 'ویرایش',
                                  icon: const Icon(Icons.edit, size: 19),
                                  onPressed: () => _openForm(r),
                                ),
                              ),
                              ProActionColumn<Map<String, Object?>>(
                                label: 'حذف',
                                width: 50,
                                builder: (r) => IconButton(
                                  tooltip: 'حذف',
                                  icon: const Icon(Icons.delete_outline,
                                      size: 19),
                                  onPressed: () async {
                                    if (!PermGuard.delete(context,
                                        AppSession.I, 'page.orders',
                                        sectionLabel: 'حذف کالا')) {
                                      return;
                                    }
                                    await _delete(r);
                                  },
                                ),
                              ),
                            ],
                            columns: [
                              ProColumn<Map<String, Object?>>(
                                  label: 'کالا',
                                  display: (r) => '${r['name']}',
                                  width: 260),
                              ProColumn<Map<String, Object?>>(
                                  label: 'بارکد',
                                  display: (r) => '${r['barcode'] ?? ''}',
                                  width: 130),
                              ProColumn<Map<String, Object?>>(
                                  label: 'برچسب‌ها',
                                  display: (r) =>
                                      '${(r['tags'] ?? '') == '' ? '—' : r['tags']}',
                                  width: 130,
                                  filterable: true),
                              ProColumn<Map<String, Object?>>(
                                  label: 'قیمت خرید',
                                  display: (r) => money((r['buy_price'] ?? 0) as int),
                                  numeric: (r) => (r['buy_price'] ?? 0) as int,
                                  width: 120),
                              ProColumn<Map<String, Object?>>(
                                  label: 'قیمت فروش',
                                  display: (r) => money((r['sell_price'] ?? 0) as int),
                                  numeric: (r) => (r['sell_price'] ?? 0) as int,
                                  width: 120),
                              ProColumn<Map<String, Object?>>(
                                  label: 'موجودی',
                                  display: (r) => toPersianDigits('${r['qty'] ?? 0}'),
                                  numeric: (r) => (r['qty'] ?? 0) as int,
                                  width: 90),
                              ProColumn<Map<String, Object?>>(
                                  label: 'حداقل',
                                  display: (r) => toPersianDigits('${r['min_qty'] ?? 0}'),
                                  width: 80),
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
