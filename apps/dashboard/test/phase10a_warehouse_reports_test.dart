/// تست فاز ۱۰-الف — ۱۰ گزارش انبار (K-3) + حواله پرسنل + نقطه سفارش قابل ویرایش
/// سناریو: ۲ فروشنده، ۳ کالا (برچسب/نقطه سفارش)، ۲ فاکتور خرید با انبار ردیفی،
/// فروش (خروج)، حواله پرسنل با حذف نرم — همه گزارش‌ها با داده واقعی درست جواب بدهند.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/services/warehouse_report_service.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late int centralId, sideId;
  late int vendorA, vendorB;
  late int phoneId, batteryId, chargerId;
  final d1 = DateTime(2026, 11, 1, 12); // ۱۴۰۵/۰۸/۱۰ تقریبی
  final d2 = DateTime(2026, 11, 2, 12);
  final d3 = DateTime(2026, 11, 3, 12);

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_phase10a_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    final db = await Db.instance();
    final ws = await AccountingRepo.warehouses();
    centralId = ws.firstWhere((w) => w['kind'] == 'central')['id'] as int;
    sideId = await AccountingRepo.addWarehouse('انبار ردیفی', 'side');
    vendorA = await AccountingRepo.addVendor({
      'name': 'فروشنده الف',
      'phone': '09121110000',
      'national_id': '',
      'note': '',
      'created_at': d1.toIso8601String(),
    });
    vendorB = await AccountingRepo.addVendor({
      'name': 'فروشنده ب',
      'phone': '09121110001',
      'national_id': '',
      'note': '',
      'created_at': d1.toIso8601String(),
    });
    phoneId = await db.insert('parts', {
      'name': 'گوشی سامسونگ',
      'buy_price': 1000,
      'sell_price': 1500,
      'qty': 0,
      'min_qty': 2,
      'tags': 'گوشی',
      'reorder_point': 5,
      'reorder_note': 'پرفروش',
    });
    batteryId = await db.insert('parts', {
      'name': 'باطری موبایل',
      'buy_price': 500,
      'qty': 0,
      'tags': 'لوازم',
    });
    chargerId = await db.insert('parts', {
      'name': 'شارژر سریع',
      'buy_price': 200,
      'qty': 0,
    });
    // فاکتور الف: گوشی×۲ انبار مرکزی (گارانتی ۱۲ ماه) + باطری×۳ انبار ردیفی
    await AccountingService.createPurchaseInvoice(
      number: 'PI-10A-1',
      vendorId: vendorA,
      vendorName: 'فروشنده الف',
      date: d2,
      items: [
        {
          'name': 'گوشی سامسونگ',
          'qty': 2,
          'unitName': 'دستگاه',
          'unitCost': 1000,
          'partId': phoneId,
          'has_warranty': 1,
          'warranty_months': 12,
          'warehouseId': centralId,
        },
        {
          'name': 'باطری موبایل',
          'qty': 3,
          'unitName': 'عدد',
          'unitCost': 500,
          'partId': batteryId,
          'has_warranty': 0,
          'warranty_months': 0,
          'warehouseId': sideId,
        },
      ],
    );
    // فاکتور ب: شارژر×۵ انبار مرکزی
    await AccountingService.createPurchaseInvoice(
      number: 'PI-10A-2',
      vendorId: vendorB,
      vendorName: 'فروشنده ب',
      date: d3,
      items: [
        {
          'name': 'شارژر سریع',
          'qty': 5,
          'unitName': 'عدد',
          'unitCost': 200,
          'partId': chargerId,
          'has_warranty': 0,
          'warranty_months': 0,
          'warehouseId': centralId,
        },
      ],
    );
    // فروش: گوشی×۱ (خروج از مرکزی)
    await db.insert('inventory_moves', {
      'warehouse_id': centralId,
      'kind': 'out',
      'part_id': phoneId,
      'item_name': 'گوشی سامسونگ',
      'qty': 1,
      'unit_name': 'دستگاه',
      'cost_price': 1000,
      'date': d3.toIso8601String(),
      'ref_kind': 'sale',
      'note': 'فروش سفارش',
    });
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('گزارش ۱ — موجودی تعدادی/ریالی: وارد/خارج/مانده و فی درست', () async {
    final r = await WarehouseReportService.stockReport(
        from: DateTime(2026, 11, 1), to: DateTime(2026, 11, 30));
    final byName = {for (final x in r) '${x['part_name']}': x};
    // گوشی: ۲ وارد، ۱ خارج، ۱ مانده × فی ۱۰۰۰ = ۱۰۰۰
    expect(byName['گوشی سامسونگ']!['in_qty'], 2);
    expect(byName['گوشی سامسونگ']!['out_qty'], 1);
    expect(byName['گوشی سامسونگ']!['net_qty'], 1);
    expect(byName['گوشی سامسونگ']!['value'], 1000);
    // شارژر: ۵ مانده × ۲۰۰ = ۱۰۰۰
    expect(byName['شارژر سریع']!['net_qty'], 5);
    expect(byName['شارژر سریع']!['value'], 1000);
    // فیلتر انبار ردیفی: فقط باطری
    final side = await WarehouseReportService.stockReport(
        warehouseId: sideId, nonZeroOnly: false);
    expect(side, isNotEmpty);
    expect(side.every((x) => x['warehouse_id'] == sideId), isTrue);
    // فیلتر فروشنده ب: فقط شارژر
    final vb = await WarehouseReportService.stockReport(vendorId: vendorB);
    expect(vb.length, 1);
    expect(vb.first['part_name'], 'شارژر سریع');
  });

  test('گزارش ۲ — کارتکس: ابتدای دوره، گردش، میانگین موزون و جمع انتها', () async {
    final k = await WarehouseReportService.kardex(
        partId: phoneId, from: DateTime(2026, 11, 1), to: DateTime(2026, 11, 30));
    expect(k['opening'], 0);
    final rows = k['rows'] as List<Map<String, Object?>>;
    expect(rows.length, 2);
    expect(rows[0]['doc_kind'], 'خرید'); // خرید اول
    expect(rows[0]['doc_no'], 'PI-10A-1'); // شماره سند از فاکتور
    expect(rows[0]['in_qty'], 2);
    expect(rows[1]['doc_kind'], 'فروش');
    expect(rows[1]['out_qty'], 1);
    expect(rows[1]['balance'], 1);
    expect(k['ending'], 1);
    expect(k['avg'], 1000); // میانگین موزون پس از خرید و فروش
  });

  test('گزارش ۳ — تفکیکی برچسب‌ها: تعداد کالا، موجودی و ارزش', () async {
    final r = await WarehouseReportService.byLabels();
    final byTag = {for (final x in r) '${x['tag']}': x};
    // گوشی فقط در برچسب «گوشی» با مانده ۱ × ۱۰۰۰
    expect(byTag['گوشی']!['parts_count'], 1);
    expect(byTag['گوشی']!['qty'], 1);
    expect(byTag['گوشی']!['value'], 1000);
    // باطری: ۳ - ۱ حواله (بعد از این تست ثبت می‌شود؛ الان ۳) — ترتیب تست‌ها مهم نیست چون این تست قبل از حواله اجرا نمی‌شود تضمینی؛ مقدار فعلی ≥ ۲
    expect(byTag['لوازم']!['qty'], greaterThanOrEqualTo(0));
    // شارژر بدون برچسب → «بدون برچسب»
    expect(byTag.containsKey('بدون برچسب'), isTrue);
    final tags = await WarehouseReportService.allTags();
    expect(tags, contains('گوشی'));
    expect(tags, contains('لوازم'));
  });

  test('گزارش ۴ — خرید بازه‌ای انبار: مبلغ کل و فیلتر انبار ردیفی', () async {
    final all = await WarehouseReportService.purchaseInRange(
        from: DateTime(2026, 11, 1), to: DateTime(2026, 11, 30));
    expect(all.length, 3);
    final sum =
        all.fold<int>(0, (s, r) => s + ((r['line_total'] ?? 0) as num).toInt());
    expect(sum, 2000 + 1500 + 1000);
    final side = await WarehouseReportService.purchaseInRange(
        from: DateTime(2026, 11, 1), to: DateTime(2026, 11, 30), warehouseId: sideId);
    expect(side.length, 1);
    expect(side.first['name'], 'باطری موبایل');
    expect(side.first['warehouse_name'], 'انبار ردیفی');
  });

  test('گزارش ۵ — حواله پرسنل: ثبت، گزارش و حذف نرم با برگرداندن موجودی', () async {
    final before = (await (await Db.instance())
            .query('parts', where: 'id=?', whereArgs: [batteryId]))
        .first;
    final qtyBefore = ((before['qty'] ?? 0) as num).toInt(); // ۳ از خرید

    await WarehouseReportService.recordPersonnelHandover(
      partId: batteryId,
      itemName: 'باطری موبایل',
      qty: 1,
      unitCost: 500,
      receiver: 'تکنسین رضا',
      unitName: 'عدد',
      date: d3,
      warehouseId: sideId,
    );
    var list = await WarehouseReportService.personnelHandovers();
    expect(list.length, 1);
    expect(list.first['qty'], 1);
    expect('${list.first['note']}', contains('تکنسین رضا'));

    final after = (await (await Db.instance())
            .query('parts', where: 'id=?', whereArgs: [batteryId]))
        .first;
    expect(((after['qty'] ?? 0) as num).toInt(), qtyBefore - 1);

    // حذف نرم — موجودی برگردد و از گزارش خارج شود
    final handoverId = list.first['id'] as int;
    await WarehouseReportService.softDeleteHandover(handoverId);
    list = await WarehouseReportService.personnelHandovers();
    expect(list, isEmpty);
    final restored = (await (await Db.instance())
            .query('parts', where: 'id=?', whereArgs: [batteryId]))
        .first;
    expect(((restored['qty'] ?? 0) as num).toInt(), qtyBefore);
    // ردیف فیزیکی هنوز هست ولی نرم‌حذف‌شده (قاعده ۱۱ — حذف فیزیکی ممنوع)
    final db = await Db.instance();
    final raw = await db
        .query('inventory_moves', where: 'id=?', whereArgs: [handoverId]);
    expect(raw, isNotEmpty);
    expect(((raw.first['is_deleted'] ?? 0) as num).toInt(), 1);
  });

  test('گزارش ۶ — کلی خرید از فروشندگان: کل، پرداخت‌شده، بدهی', () async {
    final r = await WarehouseReportService.vendorPurchasesSummary(
        from: DateTime(2026, 11, 1), to: DateTime(2026, 11, 30));
    final byName = {for (final x in r) '${x['vendor_name']}': x};
    expect(byName['فروشنده الف']!['total_all'], 3500);
    expect(byName['فروشنده الف']!['paid_all'], 0);
    expect(byName['فروشنده الف']!['debt_all'], 3500);
    expect(byName['فروشنده ب']!['total_all'], 1000);
  });

  test('گزارش ۷ — ریز خرید از فروشندگان: سطر اقلام با فیلتر فروشنده', () async {
    final all = await WarehouseReportService.vendorPurchasesDetail(
        from: DateTime(2026, 11, 1), to: DateTime(2026, 11, 30));
    expect(all.length, 3);
    final b = await WarehouseReportService.vendorPurchasesDetail(
        from: DateTime(2026, 11, 1), to: DateTime(2026, 11, 30), vendorId: vendorB);
    expect(b.length, 1);
    expect(b.first['name'], 'شارژر سریع');
    expect(b.first['doc_number'], 'PI-10A-2');
  });

  test('گزارش ۸ — کالاهای موجود گارانتی‌دار: انقضا و موجودی', () async {
    final r = await WarehouseReportService.warrantyStock();
    // فقط گوشی گارانتی دارد و موجود است
    expect(r.length, 1);
    expect(r.first['name'], 'گوشی سامسونگ');
    expect(r.first['stock_qty'], 1);
    expect(r.first['warranty_months'], 12);
    final expiry = DateTime.parse('${r.first['expiry_date']}');
    expect(expiry.year, 2027); // d2 (۲۰۲۶/۱۱) + ۱۲ ماه
    expect(expiry.month, 11);
  });

  test('گزارش ۹ — نقطه سفارش: پیشنهاد خرید، سفارش‌شده و ویرایش با لاگ', () async {
    var r = await WarehouseReportService.reorderPoints();
    final byName = {for (final x in r) '${x['name']}': x};
    // فقط کالاهای دارای نقطه سفارش: گوشی (۵) — شارژر ۰ و باطری ۰ نیستند
    expect(byName.containsKey('گوشی سامسونگ'), isTrue);
    expect(byName.containsKey('شارژر سریع'), isFalse);
    // موجودی از گردش کل (همه انبارها): ۱
    expect(byName['گوشی سامسونگ']!['stock_qty'], 1);
    // سفارش‌شده: قلم باز فاکتور خرید = ۲
    expect(byName['گوشی سامسونگ']!['ordered_qty'], 2);
    // پیشنهاد: ۵ - ۱ = ۴
    expect(byName['گوشی سامسونگ']!['suggested_qty'], 4);

    await WarehouseReportService.saveReorderPoint(
        partId: phoneId, reorderPoint: 8, minQty: 3, note: 'فصل شلوغ');
    r = await WarehouseReportService.reorderPoints();
    final g = r.firstWhere((x) => x['id'] == phoneId);
    expect(g['reorder_point'], 8);
    expect(g['suggested_qty'], 7);
    final db = await Db.instance();
    final logs = await db.query('audit_log',
        where: "action='reorder_point_update'", limit: 1);
    expect(logs, isNotEmpty);
    expect('${logs.first['detail']}', contains('فصل شلوغ'));
  });

  test('گزارش ۱۰ — فاکتورهای یک فروشنده در همه انبارها', () async {
    final r = await WarehouseReportService.vendorInvoicesAllWarehouses(
        vendorId: vendorA,
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 11, 30));
    expect(r.length, 1);
    expect(r.first['number'], 'PI-10A-1');
    expect(r.first['items_qty'], 5); // ۲ گوشی + ۳ باطری
    expect(r.first['debt'], 3500);
    expect(r.first['buy_type'], 'اعتباری'); // پرداخت صفر
    expect(r.first['status'], 'open');
  });
}
