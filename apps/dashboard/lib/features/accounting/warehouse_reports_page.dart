/// گزارشات انبار (فاز ۱۰-الف — K-3) — ۱۰ گزارش مطابق کاتالوگ عکس‌های انبار۱-۱۱
/// جایگزین PendingPage جای‌نگهدار در منوی «عملیات انبار».
/// همه اکسل‌ها با دیالوگ ذخیره (قانون ۶ — از ListPagePro)؛ نقطه سفارش قابل ویرایش؛
/// حواله پرسنل با ثبت و حذف نرم (قاعده ۱۱)؛ تاریخ‌ها شمسی (قاعده ۱)؛ اعداد فارسی UI.
library;

import 'package:flutter/material.dart';

import '../../core/db/db.dart';
import '../../core/repos_accounting.dart';
import '../../core/services/app_session.dart';
import '../../core/services/warehouse_report_service.dart';
import '../../core/utils.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/shamsi_date_field.dart';
import '../../shared/widgets/data_table_pro.dart';
import '../../shared/widgets/list_page_pro.dart';
import '../../shared/widgets/persian_number_field.dart';
import '../../shared/widgets/searchable_pick.dart'; // نسخه ۳ — بند ۲۲
import '../../shared/widgets/perm.dart';

class WarehouseReportsPage extends StatefulWidget {
  const WarehouseReportsPage({super.key});
  @override
  State<WarehouseReportsPage> createState() => _WarehouseReportsPageState();
}

class _WarehouseReportsPageState extends State<WarehouseReportsPage> {
  String report = 'موجودی تعدادی و ریالی انبار';
  DateTime? from;
  DateTime? to;
  int? warehouseId;
  int? vendorId;
  int? kardexPartId;
  String partQuery = '';
  bool nonZeroOnly = true;
  bool loading = true;

  List<Map<String, Object?>> rows = [];
  Map<String, Object?>? kardexData;
  List<Map<String, Object?>> warehouses = [];
  List<Map<String, Object?>> vendors = [];

  static const reports = <String>[
    'موجودی تعدادی و ریالی انبار',
    'کارتکس کالای انبار',
    'تفکیکی بر اساس برچسب‌های کالا',
    'میزان خرید هر کالا از انبار در بازه مشخص',
    'حواله‌های تحویل‌شده به پرسنل انبار',
    'کلی خرید از فروشندگان اجناس',
    'ریز خرید از فروشندگان اجناس',
    'موجودی کالاهای دارای گارانتی',
    'نقطه سفارش کالاها',
    'فاکتورهای خریداری‌شده از یک فروشنده در همه انبارها',
  ];

  bool get _needsDates => [
        'موجودی تعدادی و ریالی انبار',
        'کارتکس کالای انبار',
        'میزان خرید هر کالا از انبار در بازه مشخص',
        'حواله‌های تحویل‌شده به پرسنل انبار',
        'کلی خرید از فروشندگان اجناس',
        'ریز خرید از فروشندگان اجناس',
        'فاکتورهای خریداری‌شده از یک فروشنده در همه انبارها',
      ].contains(report);

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    from = DateTime(now.year, now.month, 1);
    to = now;
    _loadBase();
  }

  Future<void> _loadBase() async {
    final w = await WarehouseReportService.warehouses();
    final v = await WarehouseReportService.vendors();
    _partsCache =
        (await (await Db.instance()).query('parts', orderBy: 'name')).toList();
    if (!mounted) return;
    setState(() {
      warehouses = w;
      vendors = v;
    });
    _run();
  }

  Future<void> _run() async {
    setState(() => loading = true);
    try {
      kardexData = null;
      List<Map<String, Object?>> r = [];
      switch (report) {
        case 'موجودی تعدادی و ریالی انبار':
          r = await WarehouseReportService.stockReport(
            from: from,
            to: to,
            partQuery: partQuery,
            warehouseId: warehouseId,
            vendorId: vendorId,
            nonZeroOnly: nonZeroOnly,
          );
          break;
        case 'کارتکس کالای انبار':
          if (kardexPartId == null) {
            if (!mounted) return;
            setState(() {
              rows = [];
              loading = false;
            });
            return;
          }
          final k = await WarehouseReportService.kardex(
              partId: kardexPartId!, from: from, to: to, warehouseId: warehouseId);
          if (!mounted) return;
          setState(() {
            kardexData = k;
            rows = [
              for (final row in (k['rows'] as List<Map<String, Object?>>))
                <String, Object?>{
                  'date': row['date'],
                  'doc_kind': row['doc_kind'],
                  'doc_no': row['doc_no'],
                  'desc': row['desc'],
                  'in_qty': row['in_qty'],
                  'out_qty': row['out_qty'],
                  'balance': row['balance'],
                  'avg': row['avg'],
                  // فاز ۹ (بند ۲۳): کلیدهای ویرایش/حذف گردش و فرم مرجع
                  'move_id': row['move_id'],
                  'ref_kind': row['ref_kind'],
                  'ref_id': row['ref_id'],
                  'qty': row['qty'],
                  'cost_price': row['cost_price'],
                }
            ];
            loading = false;
          });
          return;
        case 'تفکیکی بر اساس برچسب‌های کالا':
          r = await WarehouseReportService.byLabels(
              tag: partQuery, warehouseId: warehouseId);
          break;
        case 'میزان خرید هر کالا از انبار در بازه مشخص':
          r = await WarehouseReportService.purchaseInRange(
              from: from!, to: to!, warehouseId: warehouseId);
          break;
        case 'حواله‌های تحویل‌شده به پرسنل انبار':
          r = await WarehouseReportService.personnelHandovers(
              from: from, to: to, warehouseId: warehouseId);
          break;
        case 'کلی خرید از فروشندگان اجناس':
          r = await WarehouseReportService.vendorPurchasesSummary(
              from: from!, to: to!);
          break;
        case 'ریز خرید از فروشندگان اجناس':
          r = await WarehouseReportService.vendorPurchasesDetail(
              from: from!, to: to!, vendorId: vendorId);
          break;
        case 'موجودی کالاهای دارای گارانتی':
          r = await WarehouseReportService.warrantyStock();
          break;
        case 'نقطه سفارش کالاها':
          r = await WarehouseReportService.reorderPoints(
              warehouseId: warehouseId, partQuery: partQuery);
          break;
        case 'فاکتورهای خریداری‌شده از یک فروشنده در همه انبارها':
          if (vendorId != null) {
            r = await WarehouseReportService.vendorInvoicesAllWarehouses(
                vendorId: vendorId!, from: from!, to: to!);
          }
          break;
      }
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

  String _d(String iso) =>
      shamsiDate(DateTime.tryParse(iso) ?? DateTime.now());

  String _whName(int? id) {
    for (final w in warehouses) {
      if (w['id'] == id) return '${w['name']}';
    }
    return 'انبار مرکزی';
  }

  String _vendorName(int? id) {
    for (final v in vendors) {
      if (v['id'] == id) return '${v['name']}';
    }
    return '';
  }

  // ═══ ستون‌ها به تفکیک گزارش ═══
  List<ProColumn<Map<String, Object?>>> _columns() {
    switch (report) {
      case 'موجودی تعدادی و ریالی انبار':
        return [
          ProColumn(label: 'کد کالا', display: (r) => toPersianDigits('${r['row_key']}'), width: 80),
          ProColumn(label: 'نام کالا', display: (r) => '${r['part_name']}', width: 170),
          ProColumn(label: 'انبار', display: (r) => '${r['warehouse_name'] ?? 'انبار مرکزی'}', width: 110),
          ProColumn(label: 'واحد', display: (r) => '${r['unit_name'] ?? 'عدد'}', width: 70),
          ProColumn(label: 'واردشده', display: (r) => toPersianDigits('${r['in_qty']}'), numeric: (r) => (r['in_qty'] as num?)?.toInt(), width: 85),
          ProColumn(label: 'خارج‌شده', display: (r) => toPersianDigits('${r['out_qty']}'), numeric: (r) => (r['out_qty'] as num?)?.toInt(), width: 85),
          ProColumn(label: 'باقیمانده', display: (r) => toPersianDigits('${r['net_qty']}'), numeric: (r) => (r['net_qty'] as num?)?.toInt(), width: 90),
          ProColumn(label: 'فی', display: (r) => moneyToman((r['unit_price'] ?? 0) as num), numeric: (r) => (r['unit_price'] as num?)?.toInt(), width: 110),
          ProColumn(label: 'موجودی ریال', display: (r) => moneyToman((r['value'] ?? 0) as num), numeric: (r) => (r['value'] as num?)?.toInt(), width: 130),
        ];
      case 'کارتکس کالای انبار':
        return [
          ProColumn(label: 'تاریخ', display: (r) => _d('${r['date']}'), width: 100),
          ProColumn(label: 'نوع سند', display: (r) => '${r['doc_kind']}', width: 95),
          ProColumn(label: 'شماره سند', display: (r) => '${r['doc_no']}', width: 95),
          ProColumn(label: 'شرح', display: (r) => '${r['desc']}', width: 180),
          ProColumn(label: 'وارد', display: (r) => toPersianDigits('${r['in_qty']}'), numeric: (r) => (r['in_qty'] as num?)?.toInt(), width: 70),
          ProColumn(label: 'خارج', display: (r) => toPersianDigits('${r['out_qty']}'), numeric: (r) => (r['out_qty'] as num?)?.toInt(), width: 70),
          ProColumn(label: 'موجودی', display: (r) => toPersianDigits('${r['balance']}'), numeric: (r) => (r['balance'] as num?)?.toInt(), width: 85),
          ProColumn(label: 'میانگین (ریال)', display: (r) => moneyToman((r['avg'] ?? 0) as num), numeric: (r) => (r['avg'] as num?)?.toInt(), width: 120),
        ];
      case 'تفکیکی بر اساس برچسب‌های کالا':
        return [
          ProColumn(label: 'ردیف', display: (r) => toPersianDigits('${rows.indexOf(r) + 1}'), width: 60),
          ProColumn(label: 'نام برچسب', display: (r) => '${r['tag']}', width: 160),
          ProColumn(label: 'تعداد کالا', display: (r) => toPersianDigits('${r['parts_count']}'), numeric: (r) => (r['parts_count'] as num?)?.toInt(), width: 90),
          ProColumn(label: 'موجودی تعدادی', display: (r) => toPersianDigits('${r['qty']}'), numeric: (r) => (r['qty'] as num?)?.toInt(), width: 110),
          ProColumn(label: 'فی', display: (r) => moneyToman((r['unit_price'] ?? 0) as num), numeric: (r) => (r['unit_price'] as num?)?.toInt(), width: 110),
          ProColumn(label: 'موجودی ریالی', display: (r) => moneyToman((r['value'] ?? 0) as num), numeric: (r) => (r['value'] as num?)?.toInt(), width: 130),
        ];
      case 'میزان خرید هر کالا از انبار در بازه مشخص':
        return [
          ProColumn(label: 'نام کالا', display: (r) => '${r['name']}', width: 180),
          ProColumn(label: 'تاریخ', display: (r) => _d('${r['invoice_date']}'), width: 100),
          ProColumn(label: 'انبار', display: (r) => '${r['warehouse_name']}', width: 110),
          ProColumn(label: 'سند', display: (r) => '${r['doc_number']}', width: 100),
          ProColumn(label: 'تعداد', display: (r) => toPersianDigits('${r['qty']}'), numeric: (r) => (r['qty'] as num?)?.toInt(), width: 75),
          ProColumn(label: 'واحد', display: (r) => '${r['unit_name']}', width: 70),
          ProColumn(label: 'فی', display: (r) => moneyToman((r['unit_cost'] ?? 0) as num), numeric: (r) => (r['unit_cost'] as num?)?.toInt(), width: 110),
          ProColumn(label: 'مبلغ کل', display: (r) => moneyToman((r['line_total'] ?? 0) as num), numeric: (r) => (r['line_total'] as num?)?.toInt(), width: 130),
        ];
      case 'حواله‌های تحویل‌شده به پرسنل انبار':
        return [
          ProColumn(label: 'ردیف', display: (r) => toPersianDigits('${rows.indexOf(r) + 1}'), width: 60),
          ProColumn(label: 'نوع سند', display: (r) => 'حواله پرسنل', width: 100),
          ProColumn(label: 'تاریخ سند', display: (r) => _d('${r['date']}'), width: 100),
          ProColumn(label: 'کالا', display: (r) => '${r['item_name']}', width: 160),
          ProColumn(label: 'انبار', display: (r) => '${r['warehouse_name'] ?? 'انبار مرکزی'}', width: 110),
          ProColumn(label: 'مبلغ خرید', display: (r) => moneyToman(((r['cost_price'] ?? 0) as num) * ((r['qty'] ?? 0) as num)), numeric: (r) => ((r['cost_price'] ?? 0) as num).toInt() * ((r['qty'] ?? 0) as num).toInt(), width: 120),
          ProColumn(label: 'تعداد تحویلی', display: (r) => toPersianDigits('${r['qty']}'), numeric: (r) => (r['qty'] as num?)?.toInt(), width: 95),
          ProColumn(label: 'تحویل‌گیرنده', display: (r) => _receiverOf('${r['note']}'), width: 130),
        ];
      case 'کلی خرید از فروشندگان اجناس':
        return [
          ProColumn(label: 'نام فروشنده', display: (r) => '${r['vendor_name']}', width: 170),
          ProColumn(label: 'تعداد فاکتور', display: (r) => toPersianDigits('${r['invoice_count']}'), numeric: (r) => (r['invoice_count'] as num?)?.toInt(), width: 100),
          ProColumn(label: 'مبلغ کل', display: (r) => moneyToman((r['total_all'] ?? 0) as num), numeric: (r) => (r['total_all'] as num?)?.toInt(), width: 130),
          ProColumn(label: 'تخفیف', display: (r) => moneyToman((r['discount_all'] ?? 0) as num), numeric: (r) => (r['discount_all'] as num?)?.toInt(), width: 110),
          ProColumn(label: 'پرداخت‌شده', display: (r) => moneyToman((r['paid_all'] ?? 0) as num), numeric: (r) => (r['paid_all'] as num?)?.toInt(), width: 130),
          ProColumn(label: 'بدهی', display: (r) => moneyToman((r['debt_all'] ?? 0) as num), numeric: (r) => (r['debt_all'] as num?)?.toInt(), width: 120),
        ];
      case 'ریز خرید از فروشندگان اجناس':
        return [
          ProColumn(label: 'شماره سند', display: (r) => '${r['doc_number']}', width: 105),
          ProColumn(label: 'نوع سند', display: (r) => 'فاکتور خرید', width: 95),
          ProColumn(label: 'تاریخ', display: (r) => _d('${r['invoice_date']}'), width: 95),
          ProColumn(label: 'فروشنده', display: (r) => '${r['vendor_name']}', width: 140),
          ProColumn(label: 'کالا', display: (r) => '${r['name']}', width: 160),
          ProColumn(label: 'تعداد', display: (r) => toPersianDigits('${r['qty']}'), numeric: (r) => (r['qty'] as num?)?.toInt(), width: 70),
          ProColumn(label: 'واحد', display: (r) => '${r['unit_name']}', width: 65),
          ProColumn(label: 'مبلغ واحد', display: (r) => moneyToman((r['unit_cost'] ?? 0) as num), numeric: (r) => (r['unit_cost'] as num?)?.toInt(), width: 110),
          ProColumn(label: 'مبلغ کل', display: (r) => moneyToman((r['line_total'] ?? 0) as num), numeric: (r) => (r['line_total'] as num?)?.toInt(), width: 120),
        ];
      case 'موجودی کالاهای دارای گارانتی':
        return [
          ProColumn(label: 'ردیف', display: (r) => toPersianDigits('${rows.indexOf(r) + 1}'), width: 60),
          ProColumn(label: 'ID', display: (r) => toPersianDigits('${r['id']}'), width: 65),
          ProColumn(label: 'کالا', display: (r) => '${r['name']}', width: 170),
          ProColumn(label: 'انبار', display: (r) => '${r['warehouse_name']}', width: 110),
          ProColumn(label: 'تاریخ ثبت', display: (r) => _d('${r['invoice_date']}'), width: 100),
          ProColumn(label: 'انقضا گارانتی', display: (r) => _d('${r['expiry_date']}'), width: 105),
          ProColumn(label: 'مدت', display: (r) => '${toPersianDigits('${r['warranty_months']}')} ماه', width: 80),
          ProColumn(label: 'تعداد موجود', display: (r) => toPersianDigits('${r['stock_qty']}'), numeric: (r) => (r['stock_qty'] as num?)?.toInt(), width: 100),
          ProColumn(label: 'فی', display: (r) => moneyToman((r['unit_cost'] ?? 0) as num), numeric: (r) => (r['unit_cost'] as num?)?.toInt(), width: 105),
          ProColumn(label: 'موجودی ریال', display: (r) => moneyToman((r['value'] ?? 0) as num), numeric: (r) => (r['value'] as num?)?.toInt(), width: 125),
        ];
      case 'نقطه سفارش کالاها':
        return [
          ProColumn(label: 'ID', display: (r) => toPersianDigits('${r['id']}'), width: 65),
          ProColumn(label: 'نام کالا', display: (r) => '${r['name']}', width: 180),
          ProColumn(label: 'موجودی انبار', display: (r) => toPersianDigits('${r['stock_qty']}'), numeric: (r) => (r['stock_qty'] as num?)?.toInt(), width: 105),
          ProColumn(label: 'نقطه سفارش', display: (r) => toPersianDigits('${r['reorder_point']}'), numeric: (r) => (r['reorder_point'] as num?)?.toInt(), width: 100),
          ProColumn(label: 'سفارش‌شده', display: (r) => toPersianDigits('${r['ordered_qty']}'), numeric: (r) => (r['ordered_qty'] as num?)?.toInt(), width: 95),
          ProColumn(label: 'حداقل', display: (r) => toPersianDigits('${r['min_qty']}'), numeric: (r) => (r['min_qty'] as num?)?.toInt(), width: 75),
          ProColumn(label: 'پیشنهاد خرید', display: (r) => toPersianDigits('${r['suggested_qty']}'), numeric: (r) => (r['suggested_qty'] as num?)?.toInt(), width: 100),
          ProColumn(label: 'توضیحات', display: (r) => '${r['reorder_note']}', width: 170),
        ];
      case 'فاکتورهای خریداری‌شده از یک فروشنده در همه انبارها':
        return [
          ProColumn(label: 'ردیف', display: (r) => toPersianDigits('${rows.indexOf(r) + 1}'), width: 60),
          ProColumn(label: 'ID', display: (r) => toPersianDigits('${r['id']}'), width: 65),
          ProColumn(label: 'شماره سند', display: (r) => '${r['number']}', width: 105),
          ProColumn(label: 'تاریخ سند', display: (r) => _d('${r['date']}'), width: 100),
          ProColumn(label: 'فروشنده', display: (r) => '${r['vendor_name']}', width: 140),
          ProColumn(label: 'تعداد اقلام', display: (r) => toPersianDigits('${r['items_qty']}'), numeric: (r) => (r['items_qty'] as num?)?.toInt(), width: 100),
          ProColumn(label: 'میانگین فی', display: (r) => moneyToman((r['avg_cost'] ?? 0) as num), numeric: (r) => (r['avg_cost'] as num?)?.toInt(), width: 110),
          ProColumn(label: 'مبلغ کل', display: (r) => moneyToman((r['total'] ?? 0) as num), numeric: (r) => (r['total'] as num?)?.toInt(), width: 120),
          ProColumn(label: 'بدهی', display: (r) => moneyToman((r['debt'] ?? 0) as num), numeric: (r) => (r['debt'] as num?)?.toInt(), width: 110),
          ProColumn(label: 'نوع خرید', display: (r) => '${r['buy_type']}', width: 85, filterable: true),
        ];
      default:
        return [];
    }
  }

  String _receiverOf(String note) {
    // note: «تحویل‌گیرنده: X — …»
    if (note.startsWith('تحویل‌گیرنده:')) {
      final rest = note.substring('تحویل‌گیرنده:'.length).trim();
      final dash = rest.indexOf(' — ');
      return dash > 0 ? rest.substring(0, dash) : rest;
    }
    return note;
  }

  // ═══ اکسل + جمع کل ═══
  List<List<String>> _excelRows() {
    switch (report) {
      case 'موجودی تعدادی و ریالی انبار':
        return [
          for (final r in rows)
            [
              '${r['row_key']}', '${r['part_name']}', '${r['unit_name'] ?? 'عدد'}',
              '${r['in_qty']}', '${r['out_qty']}', '${r['net_qty']}',
              '${r['unit_price']}', '${r['value']}',
            ]
        ];
      case 'کارتکس کالای انبار':
        return [
          for (final r in rows)
            [
              _d('${r['date']}'), '${r['doc_kind']}', '${r['doc_no']}', '${r['desc']}',
              '${r['in_qty']}', '${r['out_qty']}', '${r['balance']}', '${r['avg']}',
            ]
        ];
      case 'تفکیکی بر اساس برچسب‌های کالا':
        return [
          for (final r in rows)
            ['${rows.indexOf(r) + 1}', '${r['tag']}', '${r['parts_count']}', '${r['qty']}', '${r['unit_price']}', '${r['value']}']
        ];
      case 'میزان خرید هر کالا از انبار در بازه مشخص':
        return [
          for (final r in rows)
            ['${r['name']}', '${r['qty']}', '${r['unit_name']}', '${r['unit_cost']}', '${r['line_total']}']
        ];
      case 'حواله‌های تحویل‌شده به پرسنل انبار':
        return [
          for (final r in rows)
            [
              '${rows.indexOf(r) + 1}', 'حواله پرسنل', _d('${r['date']}'), '${r['item_name']}',
              '${((r['cost_price'] ?? 0) as num) * ((r['qty'] ?? 0) as num)}',
              '${r['qty']}', _d('${r['date']}'), _receiverOf('${r['note']}'),
            ]
        ];
      case 'کلی خرید از فروشندگان اجناس':
        return [
          for (final r in rows)
            ['${r['vendor_name']}', '${r['total_all']}', '${r['paid_all']}', '${r['debt_all']}']
        ];
      case 'ریز خرید از فروشندگان اجناس':
        return [
          for (final r in rows)
            [
              '${r['doc_number']}', 'فاکتور خرید', _d('${r['invoice_date']}'), '${r['vendor_name']}',
              '${r['name']}', '${r['qty']}', '${r['unit_name']}', '${r['unit_cost']}', '${r['line_total']}'
            ]
        ];
      case 'موجودی کالاهای دارای گارانتی':
        return [
          for (final r in rows)
            [
              '${rows.indexOf(r) + 1}', '${r['id']}', '${r['name']}', '${r['warehouse_name']}',
              _d('${r['invoice_date']}'), _d('${r['expiry_date']}'), '${r['stock_qty']}',
              '${r['unit_cost']}', '${r['value']}',
            ]
        ];
      case 'نقطه سفارش کالاها':
        return [
          for (final r in rows)
            [
              '${r['id']}', '${r['name']}', '${r['stock_qty']}', '${r['reorder_point']}',
              '${r['ordered_qty']}', '${r['min_qty']}', '${r['suggested_qty']}', '${r['reorder_note']}'
            ]
        ];
      case 'فاکتورهای خریداری‌شده از یک فروشنده در همه انبارها':
        return [
          for (final r in rows)
            [
              '${rows.indexOf(r) + 1}', '${r['id']}', '${r['number']}', _d('${r['date']}'),
              '${r['vendor_name']}', '${r['avg_cost']}', '${r['items_qty']}', '${r['total']}', '${r['buy_type']}',
            ]
        ];
      default:
        return [];
    }
  }

  List<String>? _sumRow() {
    int sumOf(String key) => rows.fold<int>(
        0, (s, r) => s + (((r[key] ?? 0) as num?)?.toInt() ?? 0));
    switch (report) {
      case 'موجودی تعدادی و ریالی انبار':
        return [
          'جمع', '', '', '', '${sumOf('in_qty')}', '${sumOf('out_qty')}',
          '${sumOf('net_qty')}', '', '${sumOf('value')}',
        ];
      case 'کارتکس کالای انبار':
        return [
          'جمع', '', '', '', '${kardexData?['total_in'] ?? 0}',
          '${kardexData?['total_out'] ?? 0}', '${kardexData?['ending'] ?? 0}',
          '${kardexData?['avg'] ?? 0}',
        ];
      case 'تفکیکی بر اساس برچسب‌های کالا':
        return ['جمع کل', '', '${sumOf('parts_count')}', '${sumOf('qty')}', '', '${sumOf('value')}'];
      case 'میزان خرید هر کالا از انبار در بازه مشخص':
        return ['جمع کل', '${sumOf('qty')}', '', '', '${sumOf('line_total')}'];
      case 'کلی خرید از فروشندگان اجناس':
        return ['جمع کل', '${sumOf('invoice_count')}', '${sumOf('total_all')}',
          '${sumOf('discount_all')}', '${sumOf('paid_all')}', '${sumOf('debt_all')}'];
      case 'ریز خرید از فروشندگان اجناس':
        return ['جمع کل', '', '', '', '', '${sumOf('qty')}', '', '', '${sumOf('line_total')}'];
      case 'موجودی کالاهای دارای گارانتی':
        return ['جمع کل', '', '', '', '', '', '${sumOf('stock_qty')}', '', '${sumOf('value')}'];
      case 'فاکتورهای خریداری‌شده از یک فروشنده در همه انبارها':
        return ['جمع کل', '', '', '', '', '${sumOf('items_qty')}', '', '${sumOf('total')}', '${sumOf('debt')}'];
      default:
        return null;
    }
  }

  String _searchIdx(Map<String, Object?> r) {
    final keys = ['part_name', 'name', 'item_name', 'vendor_name', 'tag', 'doc_number', 'number', 'desc'];
    return [for (final k in keys) if (r[k] != null) '${r[k]}'].join(' ');
  }

  // ═══ ثبت حواله پرسنل ═══
  /// نسخه ۳ — فاز ۶ (بند ۱۳): دیالوگ ثبت موجودی اولیه — انبار + کالا با
  /// جستجو (بند ۲۲) + تعداد + مبلغ بهای تمام‌شده + تاریخ شمسی (قانون تقویم)
  Future<void> _openingStockDialog() async {
    if (_partsCache.isEmpty) await _loadParts();
    final nameCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    final costCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    int? partId;
    int? whId = warehouseId ??
        (warehouses.isNotEmpty ? warehouses.first['id'] as int : null);
    DateTime date = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setD) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('ثبت موجودی اولیه (بند ۱۳)'),
            content: SizedBox(
              width: 420,
              child: ListView(shrinkWrap: true, children: [
                // انبار — با جستجو
                SearchablePickField(
                  label: 'انبار *',
                  display: whId == null
                      ? '—'
                      : '${warehouses.firstWhere((w) => w['id'] == whId, orElse: () => {'name': ''})['name']}',
                  onPick: () async {
                    final pick = await showSearchablePickDialog(
                      ctx2,
                      title: 'انتخاب انبار',
                      options: [
                        for (final w in warehouses)
                          PickOption(value: '${w['id']}', title: '${w['name']}'),
                      ],
                    );
                    if (pick != null) setD(() => whId = int.tryParse(pick.value));
                  },
                ),
                const SizedBox(height: 10),
                // کالا — با جستجو میان قطعات یا کالای جدید
                SearchablePickField(
                  label: 'کالا *',
                  display: partId == null
                      ? (nameCtrl.text.trim().isEmpty
                          ? '— انتخاب از کالاها یا تایپ نام جدید —'
                          : nameCtrl.text.trim())
                      : '${_partsCache.firstWhere((p) => p['id'] == partId, orElse: () => {'name': ''})['name']}',
                  onPick: () async {
                    final pick = await showSearchablePickDialog(
                      ctx2,
                      title: 'انتخاب کالا',
                      searchHint: 'جستجو با نام/بارکد/برچسب…',
                      options: [
                        for (final p in _partsCache)
                          PickOption(
                              value: '${p['id']}',
                              title: '${p['name']}',
                              search: '${p['barcode'] ?? ''} ${p['tags'] ?? ''}'),
                      ],
                    );
                    if (pick == null) return;
                    setD(() {
                      partId = int.tryParse(pick.value);
                      nameCtrl.text = pick.title;
                      final p = _partsCache.firstWhere((e) => e['id'] == partId);
                      if (costCtrl.text.trim().isEmpty) {
                        costCtrl.text = '${p['buy_price'] ?? 0}';
                      }
                    });
                  },
                ),
                if (partId == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                          labelText: 'نام کالای جدید',
                          border: OutlineInputBorder()),
                    ),
                  ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'تعداد موجودی اولیه *',
                          border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: costCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'بهای تمام‌شده هر واحد (تومان)',
                          border: OutlineInputBorder()),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                // قانون تقویم — فیلد تاریخ فقط شمسی (بند ۱۴)
                ShamsiDateField(
                  label: 'تاریخ موجودی اولیه (شمسی) — پیش‌فرض امروز',
                  initial: date,
                  onChanged: (d) {
                    if (d != null) setD(() => date = d);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                      labelText: 'توضیح (اختیاری)', border: OutlineInputBorder()),
                ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx2, false),
                  child: const Text('انصراف')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx2, true),
                  child: const Text('ثبت موجودی اولیه')),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    final q = int.tryParse(toEnglishDigits(qtyCtrl.text)) ?? 0;
    final c = int.tryParse(toEnglishDigits(costCtrl.text)) ?? 0;
    if (whId == null ||
        q <= 0 ||
        (partId == null && nameCtrl.text.trim().isEmpty)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('انبار، تعداد و کالا لازم است')));
      return;
    }
    try {
      await WarehouseReportService.recordOpeningStock(
        partId: partId,
        itemName: partId != null
            ? '${_partsCache.firstWhere((p) => p['id'] == partId!)['name']}'
            : nameCtrl.text.trim(),
        qty: q,
        unitCost: c,
        warehouseId: whId!,
        date: date,
        note: noteCtrl.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'موجودی اولیه ثبت شد — همه گزارش‌های انبار آن را لحاظ می‌کنند')));
      _loadParts();
      _run();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('خطا در ثبت موجودی اولیه: $e'),
          backgroundColor: Colors.red));
    }
  }

  /// نسخه ۳ — فاز ۹ (بند ۲۱/۲۴): ترمیم خودکار کالاهای گمشده انبار
  Future<void> _repairStock() async {
    try {
      final n = await WarehouseReportService.repairOrphanStockMoves();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(n == 0
              ? 'کالای گمشده‌ای یافت نشد — انبار همگام است'
              : '$n حرکت بی‌سر ترمیم شد و کالاها به انبار برگشتند')));
      if (n > 0) _run();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('خطا در ترمیم: $e'), backgroundColor: Colors.red));
    }
  }

  Future<void> _newHandover() async {
    if (!PermGuard.edit(context, AppSession.I, 'page.orders',
        sectionLabel: 'ثبت حواله پرسنل')) return;
    final nameCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    final costCtrl = TextEditingController();
    final receiverCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    Map<String, Object?>? part;
    int? whId = warehouseId ?? (warehouses.isNotEmpty ? warehouses.first['id'] as int : null);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setD) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('ثبت حواله پرسنل', style: TextStyle(fontSize: 15)),
            content: SizedBox(
              width: 380,
              child: ListView(shrinkWrap: true, children: [
                // نسخه ۳ — بند ۲۲: انتخاب کالا با جستجو
                InkWell(
                  onTap: () async {
                    final pick = await showSearchablePickDialog(
                      ctx2,
                      title: 'انتخاب کالا',
                      searchHint: 'جستجو با نام/بارکد…',
                      options: [
                        const PickOption(value: '', title: 'کالای جدید (بدون قطعه موجود)'),
                        for (final p in _partsCache)
                          PickOption(
                              value: '${p['id']}',
                              title: '${p['name']}',
                              subtitle: 'موجودی: ${toPersianDigits('${p['qty']}')}',
                              search: '${p['barcode'] ?? ''}'),
                      ],
                    );
                    if (pick == null) return;
                    setD(() {
                      part = pick.value.isEmpty
                          ? null
                          : _partsCache.firstWhere(
                              (p) => p['id'] == int.tryParse(pick.value),
                              orElse: () => part ?? <String, Object?>{});
                      if (part != null) nameCtrl.text = '${part!['name']}';
                      if (part != null && '${part!['buy_price']}' != '0') {
                        costCtrl.text = '${part!['buy_price']}';
                      }
                    });
                  },
                  child: InputDecorator(
                    decoration: const InputDecoration(
                        labelText: 'کالا *',
                        border: OutlineInputBorder(),
                        suffixIcon: Icon(Icons.search, size: 20)),
                    child: Text(part == null
                        ? 'کالای جدید (بدون قطعه موجود)'
                        : '${part!['name']}'),
                  ),
                ),
                TextField(controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'نام کالا / شرح')),
                Wrap(spacing: 8, children: [
                  SizedBox(width: 110,
                      child: TextField(controller: qtyCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'تعداد'))),
                  SizedBox(
                    width: 150,
                    child: SearchablePickField(
                      label: 'از انبار',
                      display: whId == null
                          ? '—'
                          : '${warehouses.firstWhere((w) => w['id'] == whId, orElse: () => {'name': ''})['name']}',
                      onPick: () async {
                        final pick = await showSearchablePickDialog(
                          ctx2,
                          title: 'انتخاب انبار مبدأ',
                          searchHint: 'جستجو با نام انبار…',
                          options: [
                            for (final w in warehouses)
                              PickOption(
                                  value: '${w['id']}', title: '${w['name']}'),
                          ],
                        );
                        if (pick == null) return;
                        setD(() => whId = int.tryParse(pick.value));
                      },
                    ),
                  ),
                ]),
                TextField(controller: costCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'فی (تومان)')),
                TextField(controller: receiverCtrl,
                    decoration: const InputDecoration(labelText: 'تحویل‌گیرنده (پرسنل) *')),
                TextField(controller: noteCtrl,
                    decoration: const InputDecoration(labelText: 'توضیح')),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx2, false),
                  child: const Text('انصراف')),
              FilledButton(onPressed: () => Navigator.pop(ctx2, true),
                  child: const Text('ثبت حواله')),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    final q = int.tryParse(toEnglishDigits(qtyCtrl.text)) ?? 0;
    final c = int.tryParse(toEnglishDigits(costCtrl.text)) ?? 0;
    if (nameCtrl.text.trim().isEmpty || q <= 0 || receiverCtrl.text.trim().isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('نام کالا، تعداد و تحویل‌گیرنده لازم است')));
      return;
    }
    try {
      await WarehouseReportService.recordPersonnelHandover(
        partId: part?['id'] as int?,
        itemName: nameCtrl.text.trim(),
        qty: q,
        unitCost: c,
        receiver: receiverCtrl.text.trim(),
        unitName: 'عدد',
        date: DateTime.now(),
        warehouseId: whId ?? (await AccountingRepo.defaultCentralWarehouse()),
        note: noteCtrl.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('حواله ثبت شد — خروج از انبار با نام تحویل‌گیرنده')));
      _run();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  // ═══ ویرایش نقطه سفارش ═══
  Future<void> _editReorder(Map<String, Object?> r) async {
    if (!PermGuard.edit(context, AppSession.I, 'page.orders',
        sectionLabel: 'ویرایش نقطه سفارش')) return;
    final pointCtrl = TextEditingController(text: '${r['reorder_point']}');
    final minCtrl = TextEditingController(text: '${r['min_qty']}');
    final noteCtrl = TextEditingController(text: '${r['reorder_note']}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('نقطه سفارش — ${r['name']}', style: const TextStyle(fontSize: 14.5)),
          content: SizedBox(
            width: 320,
            child: ListView(shrinkWrap: true, children: [
              TextField(controller: pointCtrl, keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'نقطه سفارش (موجودی هشدار)')),
              TextField(controller: minCtrl, keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'حداقل موجودی')),
              TextField(controller: noteCtrl,
                  decoration: const InputDecoration(labelText: 'توضیحات')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true),
                child: const Text('ذخیره برای پردازش')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await WarehouseReportService.saveReorderPoint(
        partId: r['id'] as int,
        reorderPoint: int.tryParse(toEnglishDigits(pointCtrl.text)) ?? 0,
        minQty: int.tryParse(toEnglishDigits(minCtrl.text)) ?? 0,
        note: noteCtrl.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('نقطه سفارش ذخیره شد')));
      _run();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  List<Map<String, Object?>> _partsCache = [];

  Future<void> _loadParts() async {
    _partsCache =
        (await (await Db.instance()).query('parts', orderBy: 'name')).toList();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (loading && rows.isEmpty && kardexData == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final kardexSummary = kardexData != null
        ? Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'ابتدای دوره: ${toPersianDigits('${kardexData!['opening']}')} | '
              'جمع انتها: ${toPersianDigits('${kardexData!['ending']}')} | '
              'میانگین موزون: ${moneyToman((kardexData!['avg'] ?? 0) as num)} تومان',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
            ),
          )
        : const SizedBox();
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.inventory_2_rounded, size: 20),
          const SizedBox(width: 8),
          AppText('عملیات انبار — گزارشات',
              style: Theme.of(context).textTheme.titleLarge),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          // نسخه ۳ — فاز ۳ (بند ۲۲): همه انتخابگرهای گزارش انبار با جستجو
          SizedBox(
            width: 280,
            child: SearchablePickField(
              label: 'انتخاب گزارش *',
              display: report,
              onPick: () async {
                final pick = await showSearchablePickDialog(
                  context,
                  title: 'انتخاب گزارش',
                  searchHint: 'جستجو با نام گزارش…',
                  options: [
                    for (final r in reports)
                      PickOption(value: r, title: r),
                  ],
                  initial: PickOption(value: report, title: report),
                );
                if (pick == null || pick.value == report) return;
                setState(() {
                  report = pick.value;
                  rows = [];
                  kardexData = null;
                });
                if (report == 'حواله‌های تحویل‌شده به پرسنل انبار' ||
                    report == 'کارتکس کالای انبار') {
                  _loadParts();
                }
                _run();
              },
            ),
          ),
          if (_needsDates)
            SizedBox(
              width: 260,
              child: DateRangeBar(from: from, to: to, onChanged: (f, t) {
                setState(() {
                  from = f;
                  to = t;
                });
                _run();
              }),
            ),
          SizedBox(
            width: 170,
            child: SearchablePickField(
              label: 'انبار',
              display: warehouseId == null
                  ? 'همه انبارها'
                  : '${warehouses.firstWhere((w) => w['id'] == warehouseId, orElse: () => {'name': ''})['name']}',
              onPick: () async {
                final pick = await showSearchablePickDialog(
                  context,
                  title: 'انتخاب انبار',
                  searchHint: 'جستجو با نام انبار…',
                  options: [
                    const PickOption(value: '', title: 'همه انبارها'),
                    for (final w in warehouses)
                      PickOption(
                          value: '${w['id']}',
                          title: '${w['name']}',
                          search: '${w['kind'] ?? ''}'),
                  ],
                );
                if (pick == null) return;
                setState(() =>
                    warehouseId = pick.value.isEmpty ? null : int.tryParse(pick.value));
                _run();
              },
            ),
          ),
          if (report == 'کلی خرید از فروشندگان اجناس' ||
              report == 'ریز خرید از فروشندگان اجناس' ||
              report == 'فاکتورهای خریداری‌شده از یک فروشنده در همه انبارها')
            SizedBox(
              width: 170,
              child: SearchablePickField(
                label: 'فروشنده',
                display: vendorId == null
                    ? 'همه فروشندگان'
                    : '${vendors.firstWhere((v) => v['id'] == vendorId, orElse: () => {'name': ''})['name']}',
                onPick: () async {
                  final pick = await showSearchablePickDialog(
                    context,
                    title: 'انتخاب فروشنده',
                    searchHint: 'جستجو با نام فروشنده…',
                    options: [
                      const PickOption(value: '', title: 'همه فروشندگان'),
                      for (final v in vendors)
                        PickOption(value: '${v['id']}', title: '${v['name']}'),
                    ],
                  );
                  if (pick == null) return;
                  setState(() =>
                      vendorId = pick.value.isEmpty ? null : int.tryParse(pick.value));
                  _run();
                },
              ),
            ),
          if (report == 'موجودی تعدادی و ریالی انبار' ||
              report == 'نقطه سفارش کالاها')
            SizedBox(
              width: 170,
              child: TextField(
                decoration: const InputDecoration(labelText: 'جستجوی کالا'),
                onChanged: (v) => partQuery = v,
                onSubmitted: (_) => _run(),
              ),
            ),
          if (report == 'کارتکس کالای انبار')
            SizedBox(
              width: 200,
              child: SearchablePickField(
                label: 'کالای کارتکس *',
                display: kardexPartId == null
                    ? '— انتخاب کالا —'
                    : '${_partsCache.firstWhere((p) => p['id'] == kardexPartId, orElse: () => {'name': ''})['name']}',
                onPick: () async {
                  if (_partsCache.isEmpty) await _loadParts();
                  final pick = await showSearchablePickDialog(
                    context,
                    title: 'انتخاب کالا برای کارتکس',
                    searchHint: 'جستجو با نام/بارکد/برچسب…',
                    options: [
                      for (final p in _partsCache)
                        PickOption(
                            value: '${p['id']}',
                            title: '${p['name']}',
                            search: '${p['barcode'] ?? ''} ${p['tags'] ?? ''}'),
                    ],
                  );
                  if (pick == null) return;
                  setState(() => kardexPartId = int.tryParse(pick.value));
                  _run();
                },
              ),
            ),
          if (report == 'موجودی تعدادی و ریالی انبار')
            FilterChip(
              selected: nonZeroOnly,
              label: const Text('موجودی فقط غیر صفر'),
              onSelected: (v) {
                setState(() => nonZeroOnly = v);
                _run();
              },
            ),
          FilledButton.tonalIcon(
            icon: const Icon(Icons.refresh, size: 17),
            label: const Text('به‌روزرسانی'),
            onPressed: _run,
          ),
          if (report == 'حواله‌های تحویل‌شده به پرسنل انبار')
            FilledButton.icon(
              icon: const Icon(Icons.assignment_ind, size: 17),
              label: const Text('ثبت حواله پرسنل'),
              onPressed: _newHandover,
            ),
          // نسخه ۳ — فاز ۶ (بند ۱۳): ثبت موجودی اولیه کالا در انبارها
          FilledButton.icon(
            icon: const Icon(Icons.inventory, size: 17),
            label: const Text('ثبت موجودی اولیه'),
            onPressed: _openingStockDialog,
          ),
          // نسخه ۳ — فاز ۹ (بند ۲۱/۲۴): ترمیم کالای گمشده انبار
          Tooltip(
            message: 'برگرداندن کالاهایی که با حذف/کسر قلم از سفارش گم شده‌اند',
            child: OutlinedButton.icon(
              icon: const Icon(Icons.build_circle_outlined, size: 17),
              label: const Text('ترمیم موجودی'),
              onPressed: _repairStock,
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    report == 'کارتکس کالای انبار' && kardexPartId == null
                        ? 'برای نمایش کارتکس، کالا را از فیلتر بالا انتخاب کنید'
                        : 'داده‌ای برای این گزارش یافت نشد',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ))
              : ListPagePro<Map<String, Object?>>(
                  key: ValueKey('wh_$report'),
                  rows: rows,
                  actions: const [],
                  tableId: 'wh_${report.hashCode}',
                  // فاز ۹ (بند ۲۳): کلیک ردیف کارتکس → فرم مرجع گردش
                  onRowTap: report == 'کارتکس کالای انبار'
                      ? (r) => _moveReferenceDialog(r)
                      : null,
                  searchIndex: _searchIdx,
                  from: from,
                  to: to,
                  onRangeChanged: (f, t) {
                    setState(() {
                      from = f;
                      to = t;
                    });
                    _run();
                  },
                  excelTitle: report,
                  excelBaseName: 'warehouse-report',
                  excelRows: (_) => excelTable(
                    [for (final c in _columns()) c.label],
                    _excelRows(),
                    _sumRow(),
                  ),
                  columns: _columns(),
                  rowAction: (r) => Row(mainAxisSize: MainAxisSize.min, children: [
                    if (report == 'کارتکس کالای انبار' &&
                        WarehouseReportService.moveEditable('${r['ref_kind']}')) ...[
                      IconButton(
                        tooltip: 'ویرایش گردش (تعداد/بهای واحد/انبار)',
                        icon: const Icon(Icons.edit_outlined, size: 19),
                        onPressed: () => _editKardexMove(r),
                      ),
                      IconButton(
                        tooltip: 'حذف گردش — موجودی خودکار همگام می‌شود',
                        icon: Icon(Icons.delete_outline,
                            size: 19, color: Colors.red.shade400),
                        onPressed: () => _deleteKardexMove(r),
                      ),
                    ],
                    if (report == 'نقطه سفارش کالاها')
                      IconButton(
                        tooltip: 'ویرایش نقطه سفارش',
                        icon: const Icon(Icons.edit_outlined, size: 19),
                        onPressed: () => _editReorder(r),
                      ),
                    if (report == 'حواله‌های تحویل‌شده به پرسنل انبار')
                      IconButton(
                        tooltip: 'حذف حواله (برگرداندن موجودی)',
                        icon: Icon(Icons.delete_outline,
                            size: 19, color: Colors.red.shade400),
                        onPressed: () async {
                          if (!PermGuard.delete(context, AppSession.I, 'page.orders',
                              sectionLabel: 'حذف حواله پرسنل')) return;
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => Directionality(
                              textDirection: TextDirection.rtl,
                              child: AlertDialog(
                                title: const Text('حذف حواله', style: TextStyle(fontSize: 15)),
                                content: const Text(
                                    'این حواله حذف نرم می‌شود و موجودی کالا به انبار برمی‌گردد.'),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.pop(ctx, false),
                                      child: const Text('انصراف')),
                                  FilledButton(
                                      style: FilledButton.styleFrom(
                                          backgroundColor: Colors.red),
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('حذف')),
                                ],
                              ),
                            ),
                          );
                          if (ok == true) {
                            await WarehouseReportService.softDeleteHandover(r['id'] as int);
                            _run();
                          }
                        },
                      ),
                  ]),
                ),
        ),
        kardexSummary,
      ]),
    );
  }

  // ═══ نسخه ۳ — فاز ۹ (بند ۲۳): کارتکس — فرم مرجع + ویرایش/حذف گردش ═══

  /// کلیک ردیف کارتکس → نمایش فرم مرجع گردش (سند پشتیان)
  Future<void> _moveReferenceDialog(Map<String, Object?> r) async {
    final id = (r['move_id'] ?? 0) as int;
    if (id <= 0) return;
    final ref = await WarehouseReportService.moveReference(id);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          icon: const Icon(Icons.link_outlined),
          title: Text(ref['ref_title']?.toString() ??
              'فرم مرجع گردش', style: const TextStyle(fontSize: 16)),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start, children: [
              _refRow('نوع سند', '${r['doc_kind']}'),
              _refRow('شماره سند', '${r['doc_no']}'),
              _refRow('تاریخ', _d('${r['date']}')),
              _refRow('ورود', r['in_qty'] != null && (r['in_qty'] as int) > 0
                  ? toPersianDigits('${r['in_qty']}') : '—'),
              _refRow('خروج', r['out_qty'] != null && (r['out_qty'] as int) > 0
                  ? toPersianDigits('${r['out_qty']}') : '—'),
              _refRow('بهای واحد', moneyToman((r['cost_price'] ?? 0) as num)),
              _refRow('توضیح', '${r['desc']}'.isEmpty ? '—' : '${r['desc']}'),
              if (ref['ref_detail'] != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('${ref['ref_detail']}',
                      style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.indigo)),
                ),
              if (!WarehouseReportService.moveEditable('${r['ref_kind']}'))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                      'این گردش به سند مالی متصل است؛ اصلاح فقط از فرم مرجع '
                      '(فاکتور خرید / سفارش) امکان‌پذیر است تا انبار و دفتر '
                      'همیشه همگام بمانند (قانون همگام‌سازی انبار).',
                      style: TextStyle(
                          fontSize: 11.5, color: Colors.orange.shade700)),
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

  Widget _refRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          SizedBox(
              width: 95,
              child: Text(label,
                  style: const TextStyle(
                      fontSize: 12, color: Colors.grey))),
          Expanded(
              child: Text(value, style: const TextStyle(fontSize: 12.5))),
        ]),
      );

  /// ویرایش گردش مستقل (موجودی اولیه/حواله/دستی) — همگام‌سازی خودکار موجودی
  Future<void> _editKardexMove(Map<String, Object?> r) async {
    final id = (r['move_id'] ?? 0) as int;
    final qtyCtrl =
        TextEditingController(text: toPersianDigits('${r['qty'] ?? 1}'));
    final costCtrl =
        TextEditingController(text: toPersianDigits('${r['cost_price'] ?? 0}'));
    int? whId = (r['warehouse_id'] ?? warehouseId) as int?;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (sctx, setD) => AlertDialog(
            icon: const Icon(Icons.edit_outlined),
            title: const Text('ویرایش گردش کارتکس', style: TextStyle(fontSize: 16)),
            content: SizedBox(
              width: 380,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                PersianNumberField(
                    label: 'تعداد', controller: qtyCtrl, hint: '1'),
                const SizedBox(height: 8),
                PersianNumberField(
                    label: 'بهای واحد (تومان)', controller: costCtrl, hint: '0'),
                const SizedBox(height: 8),
                SearchablePickField(
                  label: 'انبار',
                  display: whId == null
                      ? '— بدون تغییر —'
                      : '${warehouses.firstWhere((w) => w['id'] == whId,
                          orElse: () => {'name': ''})['name']}',
                  onPick: () async {
                    final pick = await showSearchablePickDialog(
                      sctx,
                      title: 'انتخاب انبار',
                      searchHint: 'جستجو…',
                      options: [
                        for (final w in warehouses)
                          PickOption(
                              value: '${w['id']}',
                              title: '${w['name']}',
                              search: '${w['kind'] ?? ''}'),
                      ],
                    );
                    if (pick == null) return;
                    setD(() =>
                        whId = int.tryParse(toEnglishDigits(pick.value)));
                  },
                ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(sctx, false),
                  child: const Text('انصراف')),
              FilledButton(
                  onPressed: () => Navigator.pop(sctx, true),
                  child: const Text('ذخیره')),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    final newQty =
        int.tryParse(toEnglishDigits(qtyCtrl.text).replaceAll(',', ''));
    final newCost =
        int.tryParse(toEnglishDigits(costCtrl.text).replaceAll(',', ''));
    try {
      await WarehouseReportService.updateKardexMove(id,
          qty: newQty,
          costPrice: newCost,
          warehouseId: whId != (r['warehouse_id'] ?? warehouseId) ? whId : null);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('گردش ویرایش شد و موجودی همگام شد')));
      _run();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('خطا: $e'), backgroundColor: Colors.red));
    }
  }

  /// حذف گردش مستقل — نرم + برگرداندن اثر از موجودی
  Future<void> _deleteKardexMove(Map<String, Object?> r) async {
    if (!PermGuard.delete(context, AppSession.I, 'page.orders',
        sectionLabel: 'حذف گردش کارتکس')) return;
    final id = (r['move_id'] ?? 0) as int;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف گردش', style: TextStyle(fontSize: 15)),
          content: const Text(
              'این گردش حذف نرم می‌شود و اثر آن از موجودی کالا برمی‌گردد '
              '(همگام‌سازی خودکار انبار — قانون طلایی). ادامه؟'),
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
      await WarehouseReportService.deleteKardexMove(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('گردش حذف شد و موجودی برگشت')));
      _run();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('خطا: $e'), backgroundColor: Colors.red));
    }
  }
}
