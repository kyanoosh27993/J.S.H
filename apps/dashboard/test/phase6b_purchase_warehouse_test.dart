/// تست فاز ۶-بقایا — K-1: انبار مقصد ردیفی اقلام فاکتور خرید + K-2: سرریز صندوق پیش‌فرض
/// قواعد: اقلام هر قلم در انبار انتخابی ذخیره و inventory_moves ردیفی ثبت شود؛
/// قلم بدون انبار → انبار مرکزی؛ دیالوگ فرم خرید با «صندوق پیش‌فرض» بلند سرریز نکند.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';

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

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_phase6b_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('K-1: انبار مقصد هر قلم در purchase_items و inventory_moves ردیفی ثبت می‌شود', () async {
    final ws = await AccountingRepo.warehouses();
    final central = ws.firstWhere((w) => w['kind'] == 'central');
    final sideId = await AccountingRepo.addWarehouse('انبار ردیفی', 'side');

    final invId = await AccountingService.createPurchaseInvoice(
      number: 'PI-PH6B-1',
      vendorId: null,
      vendorName: 'فروشنده فاز ۶',
      date: DateTime.now(),
      items: [
        {
          'name': 'قلم انبار مرکزی',
          'qty': 2,
          'unitName': 'عدد',
          'unitCost': 1000,
          'has_warranty': 0,
          'warranty_months': 0,
          'warehouseId': central['id'] as int,
        },
        {
          'name': 'قلم انبار ردیفی',
          'qty': 3,
          'unitName': 'دستگاه',
          'unitCost': 5000,
          'has_warranty': 1,
          'warranty_months': 12,
          'warehouseId': sideId,
        },
        {
          'name': 'قلم بدون انبار (fallback)',
          'qty': 1,
          'unitName': 'عدد',
          'unitCost': 700,
          'has_warranty': 0,
          'warranty_months': 0,
        },
      ],
    );

    final items = await AccountingRepo.purchaseItems(invId);
    expect(items.length, 3);
    final byName = {for (final it in items) '${it['name']}': it};

    // قلم اول → انبار مرکزی
    expect(byName['قلم انبار مرکزی']!['warehouse_id'], central['id']);
    // قلم دوم → انبار ردیفی + گارانتی ۱۲ ماه حفظ شده
    expect(byName['قلم انبار ردیفی']!['warehouse_id'], sideId);
    expect(byName['قلم انبار ردیفی']!['warranty_months'], 12);
    // قلم سوم بدون انبار → انبار مرکزی (fallback)
    expect(byName['قلم بدون انبار (fallback)']!['warehouse_id'], central['id']);
    // نام انبار در JOIN
    expect(byName['قلم انبار ردیفی']!['warehouse_name'], 'انبار ردیفی');
    expect(byName['قلم بدون انبار (fallback)']!['warehouse_name'], 'انبار مرکزی');

    // گردش انبار ردیفی: هر قلم در انبار خودش
    final db = await Db.instance();
    final moves = await db.query('inventory_moves',
        where: "ref_kind='purchase' AND ref_id=?", whereArgs: [invId]);
    expect(moves.length, 3);
    final movesByItem = {for (final m in moves) '${m['item_name']}': m};
    expect(movesByItem['قلم انبار مرکزی']!['warehouse_id'], central['id']);
    expect(movesByItem['قلم انبار ردیفی']!['warehouse_id'], sideId);
    expect(movesByItem['قلم بدون انبار (fallback)']!['warehouse_id'], central['id']);
    expect(movesByItem['قلم انبار ردیفی']!['kind'], 'in');
  });

  /// K-2 — الگوی رفع سرریز «صندوق پیش‌فرض»: دراپ‌داون ۲۰۰ پیکسلی با نام بلند
  /// «صندوق پیش‌فرض …» + موجودی باید با FittedBox داخل کادر بنشیند (قاعده ۴).
  /// همان الگویی که در دیالوگ‌های پرداخت/سربار/از-منبع فرم خرید استفاده شد.
  testWidgets('K-2: نام بلند صندوق پیش‌فرض در دراپ‌داون ۲۰۰px با FittedBox بدون سرریز',
      timeout: const Timeout(Duration(minutes: 2)), (tester) async {
    const longCashbox =
        'صندوق پیش‌فرض فروشگاه نمایندگی خدمات موبایل و لپ‌تاپ';
    Widget buildRow({required bool withFit}) => MaterialApp(
          builder: (ctx, child) => Directionality(
              textDirection: TextDirection.rtl, child: child ?? const SizedBox()),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 200,
                child: DropdownButtonFormField<String>(
                  initialValue: longCashbox,
                  isExpanded: true,
                  items: [
                    DropdownMenuItem(
                      value: longCashbox,
                      child: withFit
                          ? FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                  '$longCashbox (صندوق) — موجودی: ۱٬۲۰۰٬۰۰۰ تومان'))
                          : Text(
                                  '$longCashbox (صندوق) — موجودی: ۱٬۲۰۰٬۰۰۰ تومان'),
                    ),
                  ],
                  onChanged: (_) {},
                  decoration: const InputDecoration(labelText: 'از منبع'),
                ),
              ),
            ),
          ),
        );

    // الگوی اصلاح‌شده: FittedBox — بدون استثنای سرریز
    await tester.pumpWidget(buildRow(withFit: true));
    await tester.pump();
    // باز کردن منو و انتخاب آیتم بلند
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    // آیتم بلند در منوی باز + مقدار انتخابی — رندر بدون استثنای سرریز (FittedBox می‌نشاند)
    expect(find.text('$longCashbox (صندوق) — موجودی: ۱٬۲۰۰٬۰۰۰ تومان'),
        findsWidgets);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
  });
}
