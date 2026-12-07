/// v3.6.5 — صفحه مستقل «موجودی انبار» (آیتم ۷ گزارش صاحب برنامه)
/// «قسمت انبار و گزارشات مربوط به انبار و فرم تعریف کالا به صورت مجزا در
/// برنامه طراحی نشده است تا با کلیک بر روی آن‌ها به‌راحتی به لیست کالاها یا
/// موجودی انبارها دسترسی داشته باشیم» — این صفحه دسترسی یک‌کلیکی موجودی است.
library;

import 'package:flutter/material.dart';

import '../../core/repos_accounting.dart';
import '../../core/services/app_session.dart';
import '../../core/services/list_print_service.dart';
import '../../core/services/warehouse_report_service.dart';
import '../../core/utils.dart';
import '../../shared/widgets/perm.dart';
import '../../shared/widgets/list_page_pro.dart';
import '../../shared/widgets/data_table_pro.dart';

class _StockRow {
  final Map<String, Object?> m;
  _StockRow(this.m);
}

class StockPage extends StatefulWidget {
  const StockPage({super.key});
  @override
  State<StockPage> createState() => _StockPageState();
}

class _StockPageState extends State<StockPage> {
  List<_StockRow> rows = [];
  List<Map<String, Object?>> warehouses = [];
  int? whFilter;
  String q = '';
  bool loading = true;
  bool nonZeroOnly = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      final w = await AccountingRepo.warehouses();
      final r = await WarehouseReportService.stockReport(
        partQuery: q,
        warehouseId: whFilter,
        nonZeroOnly: nonZeroOnly,
      );
      if (!mounted) return;
      setState(() {
        warehouses = w;
        rows = r.map(_StockRow.new).toList();
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => loading = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  String _num(Object? v) => toPersianDigits('${v ?? 0}');

  @override
  Widget build(BuildContext context) {
    // قانون ۱۴ — سازنده/مدیر همیشه؛ بقیه با view انبار
    final me = AppSession.I.currentUser;
    final denied = me != null &&
        !(me.isAdmin || me.canView('whreports') || me.can('page.orders'));
    if (denied) return const DeniedAccessPage(label: 'موجودی انبار');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.warehouse_rounded, size: 20),
              const SizedBox(width: 8),
              Text('موجودی انبار',
                  style: Theme.of(context).textTheme.titleLarge),
            ]),
            const SizedBox(height: 10),
            if (loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else
              Expanded(
                child: ListPagePro<_StockRow>(
                  rows: rows,
                  tableId: 'stock',
                  searchLabel: 'جستجوی کالا…',
                  searchIndex: (r) =>
                      '${r.m['part_name'] ?? ''} ${r.m['warehouse_name'] ?? ''} ${r.m['unit_name'] ?? ''}',
                  actions: [
                    SizedBox(
                      width: 200,
                      child: TextField(
                        decoration: const InputDecoration(
                          labelText: 'جستجوی کالا',
                          isDense: true,
                          prefixIcon: Icon(Icons.search, size: 18),
                        ),
                        onSubmitted: (v) {
                          q = v;
                          _load();
                        },
                      ),
                    ),
                    SizedBox(
                      width: 170,
                      child: DropdownButtonFormField<int?>(
                        value: whFilter,
                        isDense: true,
                        decoration: const InputDecoration(
                            labelText: 'انبار', isDense: true),
                        items: [
                          const DropdownMenuItem<int?>(
                              value: null, child: Text('همه انبارها')),
                          for (final w in warehouses)
                            DropdownMenuItem<int?>(
                                value: w['id'] as int,
                                child: Text('${w['name']}')),
                        ],
                        onChanged: (v) {
                          whFilter = v;
                          _load();
                        },
                      ),
                    ),
                    FilterChip(
                      label: const Text('فقط موجودها'),
                      selected: nonZeroOnly,
                      onSelected: (v) {
                        nonZeroOnly = v;
                        _load();
                      },
                    ),
                  ],
                  columns: [
                    ProColumn<_StockRow>(
                        label: 'کالا',
                        display: (r) => '${r.m['part_name'] ?? ''}',
                        width: 200),
                    ProColumn<_StockRow>(
                        label: 'انبار',
                        display: (r) => '${r.m['warehouse_name'] ?? ''}',
                        width: 130),
                    ProColumn<_StockRow>(
                        label: 'وارد',
                        display: (r) => _num(r.m['in_qty']),
                        width: 80,
                        numeric: (r) => (r.m['in_qty'] ?? 0) as num),
                    ProColumn<_StockRow>(
                        label: 'خارج',
                        display: (r) => _num(r.m['out_qty']),
                        width: 80,
                        numeric: (r) => (r.m['out_qty'] ?? 0) as num),
                    ProColumn<_StockRow>(
                        label: 'مانده بازه',
                        display: (r) => _num(r.m['net_qty']),
                        width: 90,
                        numeric: (r) => (r.m['net_qty'] ?? 0) as num),
                    ProColumn<_StockRow>(
                        label: 'موجودی فعلی',
                        display: (r) => _num(r.m['qty_now']),
                        width: 100,
                        numeric: (r) => (r.m['qty_now'] ?? 0) as num),
                    ProColumn<_StockRow>(
                        label: 'واحد',
                        display: (r) => '${r.m['unit_name'] ?? ''}',
                        width: 70),
                    ProColumn<_StockRow>(
                        label: 'موجودی ریالی',
                        display: (r) =>
                            moneyToman(((r.m['qty_now'] ?? 0) as num) *
                                ((r.m['avg_cost'] ?? 0) as num)),
                        width: 130,
                        numeric: (r) => ((r.m['qty_now'] ?? 0) as num) *
                            ((r.m['avg_cost'] ?? 0) as num)),
                  ],
                  excelRows: (current) => excelTable(
                    ['کالا', 'انبار', 'وارد', 'خارج', 'مانده بازه', 'موجودی فعلی', 'واحد', 'موجودی ریالی'],
                    [
                      for (final r in current)
                        [
                          '${r.m['part_name'] ?? ''}',
                          '${r.m['warehouse_name'] ?? ''}',
                          '${r.m['in_qty'] ?? 0}',
                          '${r.m['out_qty'] ?? 0}',
                          '${r.m['net_qty'] ?? 0}',
                          '${r.m['qty_now'] ?? 0}',
                          '${r.m['unit_name'] ?? ''}',
                          '${(((r.m['qty_now'] ?? 0) as num) * ((r.m['avg_cost'] ?? 0) as num)).toInt()}',
                        ],
                    ],
                  ),
                  excelBaseName: 'stock',
                  excelTitle: 'موجودی انبار',
                  onPrint: (current) async {
                    await _print(current);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _print(List<_StockRow> current) async {
    // چاپ از سرویس عمومی لیست‌ها — یکدست با سایر لیست‌ها (آیتم ۳)
    await ListPrintService.printList(
      context,
      title: 'گزارش موجودی انبار',
      fileName: 'stock',
      columns: ['کالا', 'انبار', 'وارد', 'خارج', 'مانده', 'موجودی فعلی', 'واحد'],
      rows: [
        for (final r in current)
          [
            '${r.m['part_name'] ?? ''}',
            '${r.m['warehouse_name'] ?? ''}',
            toPersianDigits('${r.m['in_qty'] ?? 0}'),
            toPersianDigits('${r.m['out_qty'] ?? 0}'),
            toPersianDigits('${r.m['net_qty'] ?? 0}'),
            toPersianDigits('${r.m['qty_now'] ?? 0}'),
            '${r.m['unit_name'] ?? ''}',
          ],
      ],
    );
  }
}
