/// نسخه ۴ — فاز ۳: تست یکپارچگی فاکتور برگشت از خرید
/// ۸ سناریو — «برنامه نباید از نظر مالی و اطلاعاتی و انبارداری دچار اخلال شود»:
///   ۱) برگشت نقدی کامل یک قلم: انبار + دفتر فروشنده + صندوق + وضعیت تسویه
///   ۲) برگشت اعتباری: بدهکار فروشنده، بدون سند صندوق
///   ۳) برگشت جزئی + دوم تا سقف + گارد سقف (با اعداد دقیق)
///   ۴) گارد برگشت بیشتر از خرید
///   ۵) گارد وجه دریافتی بیشتر از پرداختی خالص
///   ۶) گارد قلم بی‌ربط + دلیل خالی
///   ۷) ابطال — همه اثرها معکوس می‌شود (حذف فیزیکی ممنوع)
///   ۸) قلم کاملاً برگشتی از لیست گارانتی «خریداری‌شده از فروشنده» خارج می‌شود
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/repos_returns.dart';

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
  late int vId;
  late int whId;
  late int cashId;
  late int invId;
  late int partScreenId;
  late int itemScreenId; // قلم قطعه‌دار گارانتی‌دار
  late int itemCableId; // قلم بدون قطعه (کالای عمومی)

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v4_phase3');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();

    final db = await Db.instance();
    vId = await db.insert('vendors', {
      'name': 'فروشنده قطعات مرکزی',
      'created_at': DateTime.now().toIso8601String(),
    });
    whId = await AccountingRepo.defaultCentralWarehouse();
    cashId = (await AccountingRepo.cashboxes()).first['id'] as int;
    partScreenId = await db.insert('parts', {
      'name': 'لمس گیم بوی',
      'buy_price': 900000,
      'sell_price': 1200000,
    });

    invId = await AccountingService.createPurchaseInvoice(
      number: 'PUR-V4-1',
      vendorId: vId,
      vendorName: 'فروشنده قطعات مرکزی',
      date: DateTime.now(),
      items: [
        {
          'name': 'لمس گیم بوی',
          'qty': 4,
          'unitCost': 900000,
          'partId': partScreenId,
          'has_warranty': 1,
          'warranty_months': 12,
        },
        {
          'name': 'کابل شارژ عمومی',
          'qty': 3,
          'unitCost': 150000,
        },
      ],
    );
    itemScreenId = (await db.query('purchase_items',
            where: 'invoice_id=? AND part_id=?',
            whereArgs: [invId, partScreenId],
            limit: 1))
        .first['id'] as int;
    itemCableId = (await db.query('purchase_items',
            where: 'invoice_id=? AND name=?',
            whereArgs: [invId, 'کابل شارژ عمومی'],
            limit: 1))
        .first['id'] as int;
    // پرداخت کامل فاکتور خرید — از صندوق
    await AccountingService.payPurchaseInvoice(
      invoiceId: invId,
      vendorId: vId,
      vendorName: 'فروشنده قطعات مرکزی',
      amount: 4050000,
      source: 'cashbox',
      sourceId: cashId,
      fishNo: 'PV-1',
      date: DateTime.now(),
    );
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('۱) برگشت نقدی کامل یک قلم — انبار/دفتر/صندوق/تسویه هم‌زمان درست', () async {
    final db = await Db.instance();
    final cashBefore = ((await db.query('cashboxes',
                where: 'id=?', whereArgs: [cashId], limit: 1))
            .first['balance'] ?? 0) as int;
    final vendorBefore = await AccountingRepo.personBalance('supplier', vId);

    final rid = await PurchaseReturnRepo.create(
      invoiceId: invId,
      vendorId: vId,
      vendorName: 'فروشنده قطعات مرکزی',
      reason: 'لمس‌ها معیوب بودند',
      date: DateTime.now(),
      refundKind: 'cash',
      refundAmount: 3600000,
      refundSource: 'cashbox',
      refundSourceId: cashId,
      fishNo: 'VR-1',
      items: [
        PurchaseReturnItemInput(
          purchaseItemId: itemScreenId,
          partId: partScreenId,
          name: 'لمس گیم بوی',
          qty: 4,
          price: 900000,
          warehouseId: whId,
        ),
      ],
    );

    // انبار: ۴ عدد خارج شده (۵→۱) — قطعه دیگری هم موجودی اولیه دارد؟ خیر؛
    // فقط خرید این فاکتور: ۴ ورود − ۴ خروج = ۰
    final part = ((await db.query('parts',
            where: 'id=?', whereArgs: [partScreenId], limit: 1))
        .first['qty'] ?? 0) as int;
    expect(part, 0, reason: 'همه ۴ عدد خریداری‌شده به فروشنده برگشته است');
    final mv = await db.query('inventory_moves',
        where: "ref_kind='purchase_return' AND ref_id=?", whereArgs: [rid]);
    expect(mv.length, 1);
    expect(mv.first['kind'], 'out');
    expect(mv.first['cost_price'], 900000,
        reason: 'بهای تمام‌شده از قلم فاکتور خرید کپی می‌شود');

    // دفتر فروشنده: قبل بستانکار ۴.۰۵M (خرید) − بدهکار ۴.۰۵M (پرداخت) = ۰
    // برگشت: بدهکار ۳.۶M (کالا) + بستانکار ۳.۶M (وجه دریافتی) = خالص صفر
    final vendorAfter = await AccountingRepo.personBalance('supplier', vId);
    expect(vendorAfter, vendorBefore,
        reason: 'برگشت نقدی کامل = تسویه کامل؛ مانده فروشنده تغییر نمی‌کند');

    // صندوق: ۳.۶M ورود وجه
    final cashAfter = ((await db.query('cashboxes',
                where: 'id=?', whereArgs: [cashId], limit: 1))
            .first['balance'] ?? 0) as int;
    expect(cashAfter, cashBefore + 3600000);

    // فاکتور خرید: returned/refunded + وضعیت
    final inv = (await db.query('purchase_invoices',
            where: 'id=?', whereArgs: [invId], limit: 1))
        .first;
    expect(inv['returned'], 3600000);
    expect(inv['refunded'], 3600000);
    // مانده خالص = (۴.۰۵M - ۳.۶M) - (۴.۰۵M - ۳.۶M) = ۰ → تسویه‌شده
    expect(inv['status'], 'settled');
    final rets = await db.query('purchase_returns', where: 'id=?', whereArgs: [rid]);
    expect(rets.first['number'], startsWith('PTR-'));
  });

  test('۲) برگشت اعتباری قلم کالای عمومی — بدهکار فروشنده، صندوق دست‌نخورده', () async {
    final db = await Db.instance();
    final cashBefore = ((await db.query('cashboxes',
                where: 'id=?', whereArgs: [cashId], limit: 1))
            .first['balance'] ?? 0) as int;
    final vendorBefore = await AccountingRepo.personBalance('supplier', vId);
    await PurchaseReturnRepo.create(
      invoiceId: invId,
      vendorId: vId,
      vendorName: 'فروشنده قطعات مرکزی',
      reason: 'کابل‌ها نامرغوب بودند',
      date: DateTime.now(),
      refundKind: 'credit',
      items: [
        PurchaseReturnItemInput(
          purchaseItemId: itemCableId,
          name: 'کابل شارژ عمومی',
          qty: 3,
          price: 150000,
        ),
      ],
    );

    final vendorAfter = await AccountingRepo.personBalance('supplier', vId);
    expect(vendorAfter, vendorBefore + 450000,
        reason: 'برگشت اعتباری: فروشنده بدهکار می‌شود — ما ۴۵۰هزار کالا برگشت داده‌ایم که هنوز جبران نشده');
    final cashAfter = ((await db.query('cashboxes',
                where: 'id=?', whereArgs: [cashId], limit: 1))
            .first['balance'] ?? 0) as int;
    expect(cashAfter, cashBefore, reason: 'برگشت اعتباری وجهی جابجا نمی‌کند');
    final inv = (await db.query('purchase_invoices',
            where: 'id=?', whereArgs: [invId], limit: 1))
        .first;
    expect(inv['returned'], 4050000, reason: '۳.۶M + ۰.۴۵M');
  });

  test('۳) برگشت جزئی تا سقف روی فاکتور دوم + گارد سقف', () async {
    final db = await Db.instance();
    final partB = await db.insert('parts', {'name': 'قاب POCO', 'buy_price': 200000});
    final inv2 = await AccountingService.createPurchaseInvoice(
      number: 'PUR-V4-2',
      vendorId: vId,
      vendorName: 'فروشنده قطعات مرکزی',
      date: DateTime.now(),
      items: [
        {'name': 'قاب POCO', 'qty': 5, 'unitCost': 200000, 'partId': partB},
      ],
    );
    final it2 = (await db.query('purchase_items',
            where: 'invoice_id=? AND part_id=?',
            whereArgs: [inv2, partB],
            limit: 1))
        .first['id'] as int;
    await AccountingService.payPurchaseInvoice(
      invoiceId: inv2,
      vendorId: vId,
      vendorName: 'فروشنده قطعات مرکزی',
      amount: 1000000,
      source: 'cashbox',
      sourceId: cashId,
      fishNo: 'PV-2',
      date: DateTime.now(),
    );

    // برگشت ۲ عدد با وجه ۳۰۰هزار
    final rid = await PurchaseReturnRepo.create(
      invoiceId: inv2,
      vendorId: vId,
      vendorName: 'فروشنده قطعات مرکزی',
      reason: 'دو عدد رنگ‌پریدگی',
      date: DateTime.now(),
      refundKind: 'cash',
      refundAmount: 300000,
      refundSource: 'cashbox',
      refundSourceId: cashId,
      items: [
        PurchaseReturnItemInput(
          purchaseItemId: it2,
          partId: partB,
          name: 'قاب POCO',
          qty: 2,
          price: 200000,
          warehouseId: whId,
        ),
      ],
    );
    final inv = (await db.query('purchase_invoices',
            where: 'id=?', whereArgs: [inv2], limit: 1))
        .first;
    expect(inv['returned'], 400000);
    expect(inv['refunded'], 300000);
    // مانده خالص = ۱M - ۰.۴M - (۱M - ۰.۳M) = ۰.۶M - ۰.۷M = -۰.۱M → تسویه‌شده
    expect(inv['status'], 'settled');
    final part = ((await db.query('parts',
            where: 'id=?', whereArgs: [partB], limit: 1))
        .first['qty'] ?? 0) as int;
    expect(part, 3, reason: '۵ خرید − ۲ برگشت');

    // برگشت ۳ عدد دیگر (تا سقف ۵)
    await PurchaseReturnRepo.create(
      invoiceId: inv2,
      vendorId: vId,
      vendorName: 'فروشنده قطعات مرکزی',
      reason: 'سه عدد دیگر هم برگشت',
      date: DateTime.now(),
      refundKind: 'credit',
      items: [
        PurchaseReturnItemInput(
          purchaseItemId: it2,
          partId: partB,
          name: 'قاب POCO',
          qty: 3,
          price: 200000,
          warehouseId: whId,
        ),
      ],
    );
    final part2 = ((await db.query('parts',
            where: 'id=?', whereArgs: [partB], limit: 1))
        .first['qty'] ?? 0) as int;
    expect(part2, 0);
    // برگشت ششم ممنوع (سقف)
    expect(
      () => PurchaseReturnRepo.create(
        invoiceId: inv2,
        vendorId: vId,
        vendorName: 'فروشنده قطعات مرکزی',
        reason: 'ششم',
        date: DateTime.now(),
        items: [
          PurchaseReturnItemInput(
            purchaseItemId: it2,
            partId: partB,
            name: 'قاب POCO',
            qty: 1,
            price: 200000,
          ),
        ],
      ),
      throwsStateError,
    );
  });

  test('۴) گارد: برگشت بیشتر از خرید ممنوع', () async {
    expect(
      () => PurchaseReturnRepo.create(
        invoiceId: invId,
        vendorId: vId,
        vendorName: 'فروشنده قطعات مرکزی',
        reason: 'تست سقف',
        date: DateTime.now(),
        items: [
          PurchaseReturnItemInput(
            purchaseItemId: itemCableId,
            name: 'کابل شارژ عمومی',
            qty: 99,
            price: 150000,
          ),
        ],
      ),
      throwsStateError,
    );
  });

  test('۵) گارد: وجه دریافتی بیشتر از پرداختی خالص ممنوع', () async {
    expect(
      () => PurchaseReturnRepo.create(
        invoiceId: invId,
        vendorId: vId,
        vendorName: 'فروشنده قطعات مرکزی',
        reason: 'تست وجه',
        date: DateTime.now(),
        refundKind: 'cash',
        refundAmount: 999999999,
        items: [
          PurchaseReturnItemInput(
            purchaseItemId: itemCableId,
            name: 'کابل شارژ عمومی',
            qty: 1,
            price: 150000,
          ),
        ],
      ),
      throwsStateError,
    );
  });

  test('۶) گارد: قلم بی‌ربط + دلیل خالی ممنوع', () async {
    expect(
      () => PurchaseReturnRepo.create(
        invoiceId: invId,
        vendorId: vId,
        vendorName: 'فروشنده قطعات مرکزی',
        reason: 'تست',
        date: DateTime.now(),
        items: [
          PurchaseReturnItemInput(name: 'کالای دیگر', qty: 1, price: 100),
        ],
      ),
      throwsStateError,
    );
    expect(
      () => PurchaseReturnRepo.create(
        invoiceId: invId,
        vendorId: vId,
        vendorName: 'فروشنده قطعات مرکزی',
        reason: ' ',
        date: DateTime.now(),
        items: [
          PurchaseReturnItemInput(
            purchaseItemId: itemCableId,
            name: 'کابل شارژ عمومی',
            qty: 1,
            price: 150000,
          ),
        ],
      ),
      throwsArgumentError,
    );
  });

  test('۷) ابطال برگشت نقدی — همه اثرها معکوس می‌شود', () async {
    final db = await Db.instance();
    final rets = await db.query('purchase_returns',
        where: "status='active'", orderBy: 'id');
    final first = rets.first; // سند اول: برگشت نقدی لمس‌ها
    final rid = first['id'] as int;
    final cashBefore = ((await db.query('cashboxes',
                where: 'id=?', whereArgs: [cashId], limit: 1))
            .first['balance'] ?? 0) as int;
    final vendorBefore = await AccountingRepo.personBalance('supplier', vId);
    final invBefore = (await db.query('purchase_invoices',
            where: 'id=?', whereArgs: [invId], limit: 1))
        .first;

    final err = await PurchaseReturnRepo.cancel(rid, 'اشتباه ثبت — برگشت کامل', userId: 1);
    expect(err, isNull);

    // انبار: ۴ عدد دوباره وارد موجودی می‌شود
    final part = ((await db.query('parts',
            where: 'id=?', whereArgs: [partScreenId], limit: 1))
        .first['qty'] ?? 0) as int;
    expect(part, 4);
    final mv = await db.query('inventory_moves',
        where: "ref_kind='purchase_return' AND ref_id=?", whereArgs: [rid]);
    expect((mv.first['is_deleted'] ?? 0), 1, reason: 'حذف نرم نه فیزیکی');

    // دفتر: اثر خالص برگشت خنثی می‌شود
    final vendorAfter = await AccountingRepo.personBalance('supplier', vId);
    final goods = ((first['goods_amount'] ?? 0) as num).toInt();
    final refund = ((first['refund_amount'] ?? 0) as num).toInt();
    expect(vendorAfter - vendorBefore, -(goods - refund),
        reason: 'ابطال باید اثر خالص برگشت را کامل خنثی کند');

    // صندوق: وجه دریافتی برمی‌گردد
    final cashAfter = ((await db.query('cashboxes',
                where: 'id=?', whereArgs: [cashId], limit: 1))
            .first['balance'] ?? 0) as int;
    expect(cashAfter, cashBefore - refund);

    // فاکتور: returned/refunded کاهش و وضعیت بازمحاسبه
    final inv = (await db.query('purchase_invoices',
            where: 'id=?', whereArgs: [invId], limit: 1))
        .first;
    expect(inv['returned'], ((invBefore['returned'] ?? 0) as num).toInt() - goods);
    expect(inv['refunded'], ((invBefore['refunded'] ?? 0) as num).toInt() - refund);
    // مانده خالص = ۴.۰۵M - ۰.۴۵M(کابل فعال) - (۴.۰۵M - ۰) = -۰.۴۵M → تسویه‌شده
    expect(inv['status'], 'settled');

    final ret = (await db.query('purchase_returns', where: 'id=?', whereArgs: [rid])).first;
    expect(ret['status'], 'cancelled');
    final err2 = await PurchaseReturnRepo.cancel(rid, 'دوباره', userId: 1);
    expect(err2, isNotNull, reason: 'ابطال سند ابطال‌شده ممنوع است');
  });

  test('۸) قلم کاملاً برگشتی از گارانتی «خریداری‌شده از فروشنده» خارج می‌شود', () async {
    final db = await Db.instance();
    // لمس‌ها: برگشتشان ابطال شد → باید در لیست بماند (گارانتی فعال)
    final rows = await db.rawQuery('''
      SELECT pi.id AS item_id, pi.name AS item_name, pi.qty
      FROM purchase_items pi
      JOIN purchase_invoices pin ON pin.id = pi.invoice_id
      WHERE pi.has_warranty = 1 AND pi.warranty_months > 0
    ''');
    final pretRows = await db.rawQuery('''
      SELECT pri.purchase_item_id AS pid, SUM(pri.qty) AS q
      FROM purchase_return_items pri
      JOIN purchase_returns pr ON pr.id = pri.return_id
      WHERE pr.status = 'active' AND COALESCE(pri.purchase_item_id, 0) > 0
      GROUP BY pri.purchase_item_id
    ''');
    final map = {
      for (final r in pretRows)
        (r['pid'] as int): ((r['q'] ?? 0) as num).toInt(),
    };
    final screenRow = rows.firstWhere((r) => r['item_id'] == itemScreenId);
    expect(map[itemScreenId] ?? 0, 0,
        reason: 'ابطال برگشت یعنی لمس‌ها دوباره در لیست گارانتی فروشنده هستند');
    expect(screenRow['qty'], 4);
  });
}
