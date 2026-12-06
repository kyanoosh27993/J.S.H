/// نسخه ۴ — فاز ۲: تست یکپارچگی فاکتور برگشت از فروش
/// ۸ سناریو — «برنامه نباید از نظر مالی و اطلاعاتی و انبارداری دچار اخلال شود»:
///   ۱) برگشت نقدی کامل یک قلم: انبار + دفتر + صندوق + فاکتور هم‌زمان درست
///   ۲) برگشت اعتباری: حساب مشتری بستانکار، بدون سند صندوق
///   ۳) برگشت چندقلمی با ترکیب نقدی/اعتباری و مانده نسخه ۴
///   ۴) گارد سقف برگشت (بیشتر از فروش ممنوع)
///   ۵) گارد بازگشت وجه بیشتر از دریافتی ممنوع
///   ۶) گارد اقلام بی‌ربط ممنوع
///   ۷) ابطال برگشت — همه اثرها با ردیف معکوس برمی‌گردد (حذف فیزیکی ممنوع)
///   ۸) برگشت جزئی دوبار تا سقف + قلم کاملاً برگشتی از لیست گارانتی خارج می‌شود
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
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
  late int cId;
  late int dId;
  late int whId;
  late int cashId;
  late int ticketId;
  late int invoiceId;
  late int partDisplayId;
  late int itemDisplayId; // قلم قطعه‌دار — گارانتی‌دار
  late int itemServiceId; // قلم خدماتی بدون قطعه

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v4_phase2');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    final admin = await UserRepo.byUsernameRow('admin');
    final adminId = admin!['id'] as int;

    cId = await CustomerRepo.insert(Customer(name: 'مشتری برگشت V4'));
    dId = await DeviceRepo.insert(Device(customerId: cId, model: 'iPhone 15'));
    whId = await AccountingRepo.defaultCentralWarehouse();
    cashId = (await AccountingRepo.cashboxes()).first['id'] as int;

    final db = await Db.instance();
    partDisplayId = await db.insert('parts', {
      'name': 'دیسپلی iPhone 15',
      'buy_price': 4000000,
      'sell_price': 5000000,
    });
    // موجودی اولیه قطعه — ۵ عدد در انبار مرکزی (حرکت opening)
    await db.insert('inventory_moves', {
      'warehouse_id': whId,
      'kind': 'in',
      'part_id': partDisplayId,
      'item_name': 'دیسپلی iPhone 15',
      'qty': 5,
      'cost_price': 4000000,
      'date': DateTime.now().toIso8601String(),
      'ref_kind': 'opening',
    });
    await db
        .update('parts', {'qty': 5}, where: 'id = ?', whereArgs: [partDisplayId]);

    final t = Ticket(
      code: 'T-V4R-1',
      customerId: cId,
      deviceId: dId,
      intakeDate: DateTime.now(),
      dueDate: DateTime.now().add(const Duration(days: 3)),
      estimateAmount: 6500000,
      createdBy: adminId,
    );
    t.id = await TicketRepo.insert(t);
    ticketId = t.id!;
    itemDisplayId = await TicketItemRepo.insert(TicketItem(
      ticketId: ticketId,
      kind: 'part',
      partId: partDisplayId,
      description: 'دیسپلی iPhone 15',
      qty: 2,
      price: 5000000,
      warrantyMonths: 6,
    ));
    itemServiceId = await TicketItemRepo.insert(TicketItem(
      ticketId: ticketId,
      kind: 'service',
      description: 'دستمزد تعمیر',
      qty: 1,
      price: 1500000,
    ));

    final invId = await InvoiceRepo.createFromTicket(
        ticket: t, kind: InvoiceRepo.kindFinal);
    invoiceId = invId;
    // خروج قطعه از انبار در فروش (همان مسیر برنامه)
    await db.insert('inventory_moves', {
      'warehouse_id': whId,
      'kind': 'out',
      'part_id': partDisplayId,
      'item_name': 'دیسپلی iPhone 15',
      'qty': 2,
      'cost_price': 4000000,
      'date': DateTime.now().toIso8601String(),
      'ref_kind': 'sale',
      'ref_id': ticketId,
      'note': 'فروش — مصرف در سفارش',
    });
    await db.rawUpdate(
        'UPDATE parts SET qty = qty - 2 WHERE id = ?', [partDisplayId]);
    // دریافت کامل وجه از مشتری — نقدی به صندوق
    await AccountingService.receiveFromCustomer(
      customerId: cId,
      customerName: 'مشتری برگشت V4',
      amount: 11500000,
      source: 'cashbox',
      sourceId: cashId,
      fishNo: 'F-1',
      date: DateTime.now(),
      ticketId: ticketId,
      invoiceId: invoiceId,
    );
    await db.update('invoices', {'paid': 11500000},
        where: 'id = ?', whereArgs: [invoiceId]);
    // بدهکار شدن مشتری به ارزش فاکتور — همان مسیر برنامه در صدور فاکتور فروش
    await AccountingService.postSaleInvoice(
      customerId: cId,
      customerName: 'مشتری برگشت V4',
      netAmount: 11500000,
      date: DateTime.now(),
      ticketId: ticketId,
      invoiceId: invoiceId,
    );
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('۱) برگشت نقدی کامل یک قلم — انبار/دفتر/صندوق/فاکتور هم‌زمان درست', () async {
    final db = await Db.instance();
    final cashBefore = ((await db.query('cashboxes',
                where: 'id=?', whereArgs: [cashId], limit: 1))
            .first['balance'] ?? 0) as int;

    final rid = await SalesReturnRepo.create(
      ticketId: ticketId,
      invoiceId: invoiceId,
      customerId: cId,
      customerName: 'مشتری برگشت V4',
      reason: 'خرابی دیسپلی پس از تحویل',
      date: DateTime.now(),
      refundKind: 'cash',
      refundAmount: 5000000,
      refundSource: 'cashbox',
      refundSourceId: cashId,
      fishNo: 'F-2',
      items: [
        SalesReturnItemInput(
          ticketItemId: itemDisplayId,
          partId: partDisplayId,
          name: 'دیسپلی iPhone 15',
          qty: 2,
          price: 5000000,
          warehouseId: whId,
        ),
      ],
    );

    // انبار: قطعه برگشته — موجودی مثل قبل از فروش (۵ عدد)
    final part = (await db.query('parts',
            where: 'id=?', whereArgs: [partDisplayId], limit: 1))
        .first;
    expect(part['qty'], 5, reason: 'برگشت ۲ عدد فروخته‌شده باید موجودی را کامل کند');
    final mv = await db.query('inventory_moves',
        where: "ref_kind='sales_return' AND ref_id=?", whereArgs: [rid]);
    expect(mv.length, 1);
    expect(mv.first['kind'], 'in');
    expect(mv.first['cost_price'], 4000000,
        reason: 'بهای تمام‌شده از حرکت فروش همان قطعه کپی می‌شود');

    // دفتر مشتری: بستانکار ۱۰M (برگشت کالا) + بدهکار ۵M (بازگشت وجه نقدی)
    // مانده قبل: صفر (فاکتور ۱۱.۵M بدهکار، دریافت ۱۱.۵M بستانکار)
    // مانده بعد: ۱۱.۵ + ۵ - ۱۱.۵ - ۱۰ = ۵M- بستانکاری — فروشگاه ۵M به مشتری بدهکار است
    // (کالا ۱۰M برگشته + وجه ۵M برگشته در برابر پرداخت ۱۱.۵M و خدمات ۱.۵M باقی)
    final bal = await AccountingRepo.personBalance('customer', cId);
    expect(bal, -5000000,
        reason: 'بستانکاری مشتری = کالای برگشتی ۱۰M + وجه بازگشتی ۵M - دریافتی ۱۱.۵M + فاکتور ۱۱.۵M = ۵M');

    // صندوق: دقیقاً ۵M خارج شده
    final cashAfter = ((await db.query('cashboxes',
                where: 'id=?', whereArgs: [cashId], limit: 1))
            .first['balance'] ?? 0) as int;
    expect(cashAfter, cashBefore - 5000000);

    // فاکتور: returned/refunded + مانده نسخه ۴
    final inv = (await db.query('invoices',
            where: 'id=?', whereArgs: [invoiceId], limit: 1))
        .first;
    expect(inv['returned'], 10000000);
    expect(inv['refunded'], 5000000);
    // مانده = (۱۱۵۰۰۰۰۰ - ۰ - ۱۰۰۰۰۰۰۰) - (۱۱۵۰۰۰۰۰ - ۵۰۰۰۰۰۰) = ۱۵۰۰۰۰۰ - ۶۵۰۰۰۰۰
    // قلم خدماتی هنوز فروخته شده: مانده باید ۱.۵M (دستمزد) باشد؟ نه —
    // فرمول نسخه ۴: (total - returned) - (paid - refunded) = (11500000-10000000) - (11500000-5000000) = 1500000 - 6500000 = -5000000
    // مشتری ۵M طلبکار است (۲M خدمات هنوز انجام‌نشده... اما برگشت اعتباری نیست)
    // واقعیت دفتری: بستانکاری مشتری = ۵M — با مانده منفی هم‌خوان است.
    expect(inv['remaining'], -5000000);
    // سند برگشت ثبت شده
    final rets = await SalesReturnRepo.byTicket(ticketId);
    expect(rets.length, 1);
    expect(rets.first['number'], startsWith('RTR-'));
    expect(rets.first['status'], 'active');
  });

  test('۲) برگشت اعتباری قلم خدماتی — حساب مشتری بستانکار، صندوق دست‌نخورده', () async {
    final db = await Db.instance();
    final cashBefore = ((await db.query('cashboxes',
                where: 'id=?', whereArgs: [cashId], limit: 1))
            .first['balance'] ?? 0) as int;

    final rid = await SalesReturnRepo.create(
      ticketId: ticketId,
      invoiceId: invoiceId,
      customerId: cId,
      customerName: 'مشتری برگشت V4',
      reason: 'انصراف از خدمات',
      date: DateTime.now(),
      refundKind: 'credit',
      items: [
        SalesReturnItemInput(
          ticketItemId: itemServiceId,
          name: 'دستمزد تعمیر',
          qty: 1,
          price: 1500000,
        ),
      ],
    );

    final bal = await AccountingRepo.personBalance('customer', cId);
    expect(bal, -6500000,
        reason: '۵M برگشت نقدی قبلی + ۱.۵M اعتباری = مشتری ۶.۵M طلبکار');
    final ops = await db.query('account_ops',
        where: "ref_kind='sales_return' AND ref_id=? AND kind='pay'",
        whereArgs: [rid]);
    expect(ops, isEmpty, reason: 'بازگشت اعتباری هیچ وجهی از صندوق خارج نمی‌کند');
    final cashAfter = ((await db.query('cashboxes',
                where: 'id=?', whereArgs: [cashId], limit: 1))
            .first['balance'] ?? 0) as int;
    expect(cashAfter, cashBefore);
  });

  test('۳) برگشت جزئی (۱ عدد از ۲) تا سقف — مانده بازمحاسبه درست', () async {
    // قلم دیسپلی: فروخته ۲، قبلا ۲ برگشته — سقف پر است؛ پس سناریوی جزئی روی
    // قلم جدید می‌سازیم: فروش دوم با قطعه دیگر
    final db = await Db.instance();
    final partBId = await db.insert('parts', {
      'name': 'باتری POCO',
      'buy_price': 800000,
      'sell_price': 1200000,
    });
    await db.insert('inventory_moves', {
      'warehouse_id': whId,
      'kind': 'in',
      'part_id': partBId,
      'item_name': 'باتری POCO',
      'qty': 3,
      'cost_price': 800000,
      'date': DateTime.now().toIso8601String(),
      'ref_kind': 'opening',
    });
    await db.update('parts', {'qty': 3}, where: 'id = ?', whereArgs: [partBId]);
    final t2 = Ticket(
      code: 'T-V4R-2',
      customerId: cId,
      deviceId: dId,
      intakeDate: DateTime.now(),
      dueDate: DateTime.now().add(const Duration(days: 2)),
      estimateAmount: 2400000,
    );
    t2.id = await TicketRepo.insert(t2);
    final it2 = await TicketItemRepo.insert(TicketItem(
      ticketId: t2.id!,
      kind: 'part',
      partId: partBId,
      description: 'باتری POCO',
      qty: 2,
      price: 1200000,
    ));
    final invId2 = await InvoiceRepo.createFromTicket(
        ticket: t2, kind: InvoiceRepo.kindFinal);
    await db.insert('inventory_moves', {
      'warehouse_id': whId,
      'kind': 'out',
      'part_id': partBId,
      'item_name': 'باتری POCO',
      'qty': 2,
      'cost_price': 800000,
      'date': DateTime.now().toIso8601String(),
      'ref_kind': 'sale',
      'ref_id': t2.id!,
    });
    await db.rawUpdate(
        'UPDATE parts SET qty = qty - 2 WHERE id = ?', [partBId]);
    await db.update('invoices', {'paid': 2400000},
        where: 'id = ?', whereArgs: [invId2]);

    // برگشت ۱ عدد با بازگشت وجه نقدی ۸۰۰هزار (نصف)
    final rid = await SalesReturnRepo.create(
      ticketId: t2.id!,
      invoiceId: invId2,
      customerId: cId,
      customerName: 'مشتری برگشت V4',
      reason: 'یک عدد معیوب از دو عدد',
      date: DateTime.now(),
      refundKind: 'cash',
      refundAmount: 800000,
      refundSource: 'cashbox',
      refundSourceId: cashId,
      items: [
        SalesReturnItemInput(
          ticketItemId: it2,
          partId: partBId,
          name: 'باتری POCO',
          qty: 1,
          price: 1200000,
          warehouseId: whId,
        ),
      ],
    );
    final inv = (await db.query('invoices',
            where: 'id=?', whereArgs: [invId2], limit: 1))
        .first;
    expect(inv['returned'], 1200000);
    expect(inv['refunded'], 800000);
    // مانده = (۲.۴M - ۱.۲M) - (۲.۴M - ۰.۸M) = ۱.۲M - ۱.۶M = -۰.۴M
    expect(inv['remaining'], -400000);
    final part = (await db.query('parts',
            where: 'id=?', whereArgs: [partBId], limit: 1))
        .first;
    expect(part['qty'], 2, reason: '۳ اولیه - ۲ فروش + ۱ برگشت');
    // سقف: برگشت عدد دوم هم مجاز است
    final rid2 = await SalesReturnRepo.create(
      ticketId: t2.id!,
      invoiceId: invId2,
      customerId: cId,
      customerName: 'مشتری برگشت V4',
      reason: 'عدد دوم هم برگشت',
      date: DateTime.now(),
      refundKind: 'credit',
      items: [
        SalesReturnItemInput(
          ticketItemId: it2,
          partId: partBId,
          name: 'باتری POCO',
          qty: 1,
          price: 1200000,
          warehouseId: whId,
        ),
      ],
    );
    expect(rid2, greaterThan(rid));
    final inv2 = (await db.query('invoices',
            where: 'id=?', whereArgs: [invId2], limit: 1))
        .first;
    expect(inv2['returned'], 2400000);
    expect(inv2['remaining'], -1600000,
        reason: '(۲.۴M-۲.۴M) - (۲.۴M-۰.۸M) = -۱.۶M');
    // و برگشت سوم ممنوع (سقف)
    expect(
      () => SalesReturnRepo.create(
        ticketId: t2.id!,
        invoiceId: invId2,
        customerId: cId,
        customerName: 'مشتری برگشت V4',
        reason: 'سوم',
        date: DateTime.now(),
        items: [
          SalesReturnItemInput(
            ticketItemId: it2,
            partId: partBId,
            name: 'باتری POCO',
            qty: 1,
            price: 1200000,
          ),
        ],
      ),
      throwsStateError,
    );
  });

  test('۴) گارد: برگشت بیشتر از فروش ممنوع', () async {
    expect(
      () => SalesReturnRepo.create(
        ticketId: ticketId,
        invoiceId: invoiceId,
        customerId: cId,
        customerName: 'مشتری برگشت V4',
        reason: 'تست سقف',
        date: DateTime.now(),
        items: [
          SalesReturnItemInput(
            ticketItemId: itemServiceId,
            name: 'دستمزد تعمیر',
            qty: 2, // فروخته‌شده ۱ است
            price: 1500000,
          ),
        ],
      ),
      throwsStateError,
    );
  });

  test('۵) گارد: بازگشت وجه بیشتر از دریافتی خالص ممنوع', () async {
    expect(
      () => SalesReturnRepo.create(
        ticketId: ticketId,
        invoiceId: invoiceId,
        customerId: cId,
        customerName: 'مشتری برگشت V4',
        reason: 'تست وجه',
        date: DateTime.now(),
        refundKind: 'cash',
        refundAmount: 999999999,
        items: [
          SalesReturnItemInput(
            ticketItemId: itemServiceId,
            name: 'دستمزد تعمیر',
            qty: 1,
            price: 1500000,
          ),
        ],
      ),
      throwsStateError,
    );
  });

  test('۶) گارد: قلم بی‌ربط به سفارش ممنوع + دلیل خالی ممنوع', () async {
    expect(
      () => SalesReturnRepo.create(
        ticketId: ticketId,
        invoiceId: invoiceId,
        customerId: cId,
        customerName: 'مشتری برگشت V4',
        reason: 'تست',
        date: DateTime.now(),
        items: [
          SalesReturnItemInput(
            name: 'کالای فروشگاه دیگر',
            qty: 1,
            price: 100,
          ),
        ],
      ),
      throwsStateError,
    );
    expect(
      () => SalesReturnRepo.create(
        ticketId: ticketId,
        invoiceId: invoiceId,
        customerId: cId,
        customerName: 'مشتری برگشت V4',
        reason: '   ',
        date: DateTime.now(),
        items: [
          SalesReturnItemInput(
            ticketItemId: itemServiceId,
            name: 'دستمزد تعمیر',
            qty: 1,
            price: 1500000,
          ),
        ],
      ),
      throwsArgumentError,
    );
  });

  test('۷) ابطال برگشت نقدی — همه اثرها با ردیف معکوس برمی‌گردد', () async {
    final db = await Db.instance();
    final rets = await SalesReturnRepo.byTicket(ticketId);
    final first = rets.last; // سند اول (برگشت نقدی دیسپلی)
    final rid = first['id'] as int;
    final cashBefore = ((await db.query('cashboxes',
                where: 'id=?', whereArgs: [cashId], limit: 1))
            .first['balance'] ?? 0) as int;
    final balBefore = await AccountingRepo.personBalance('customer', cId);
    final partBefore = ((await db.query('parts',
                where: 'id=?', whereArgs: [partDisplayId], limit: 1))
            .first['qty'] ?? 0) as int;
    final invBefore = (await db.query('invoices',
            where: 'id=?', whereArgs: [invoiceId], limit: 1))
        .first;

    final err = await SalesReturnRepo.cancel(rid, 'اشتباه ثبت — برگشت کامل',
        userId: 1);
    expect(err, isNull);

    // انبار: گردش نرم‌حذف و موجودی برمی‌گردد به قبل برگشت (۳ = ۵-۲)
    final part = ((await db.query('parts',
            where: 'id=?', whereArgs: [partDisplayId], limit: 1))
        .first['qty'] ?? 0) as int;
    expect(part, partBefore - 2, reason: '۵ برگشت → ابطال → باید ۳ باشد');
    final mv = await db.query('inventory_moves',
        where: "ref_kind='sales_return' AND ref_id=?", whereArgs: [rid]);
    expect((mv.first['is_deleted'] ?? 0), 1, reason: 'حذف نرم نه فیزیکی');

    // دفتر: ردیف‌های معکوس — مانده مشتری دقیقاً به مقدار اثر برگشت برمی‌گردد
    // اثر برگشت: بستانکار کالا (goods) − بدهکار وجه (refund) → ابطال برعکسش
    final bal = await AccountingRepo.personBalance('customer', cId);
    expect(bal - balBefore, ((first['goods_amount'] ?? 0) as num).toInt() - ((first['refund_amount'] ?? 0) as num).toInt(),
        reason: 'ابطال باید اثر خالص برگشت را کامل خنثی کند');

    // صندوق: وجه بازگشتی دوباره وارد صندوق شده
    final cashAfter = ((await db.query('cashboxes',
                where: 'id=?', whereArgs: [cashId], limit: 1))
            .first['balance'] ?? 0) as int;
    expect(cashAfter, cashBefore + 5000000);

    // فاکتور: returned/refunded به قبل برگشت
    final inv = (await db.query('invoices',
            where: 'id=?', whereArgs: [invoiceId], limit: 1))
        .first;
    expect(inv['returned'], ((invBefore['returned'] ?? 0) as num).toInt() - 10000000);
    expect(inv['refunded'], ((invBefore['refunded'] ?? 0) as num).toInt() - 5000000);
    // برگشت برگشت‌های فاکتور را برمی‌گرداند به returned=1.5M (خدمات)، refunded=0
    // مانده نسخه ۴ = (۱۱.۵M - ۱.۵M) - (۱۱.۵M - ۰) = -۱M؟ نه: (total-returned)-(paid-refunded)
    // = (۱۱۵۰۰۰۰۰ - ۱۵۰۰۰۰۰) - (۱۱۵۰۰۰۰۰ - ۰) = ۱۰۰۰۰۰۰۰ - ۱۱۵۰۰۰۰۰ = -۱۵۰۰۰۰۰
    // دقت: تست ۲ برگشت اعتباری خدمات (۱.۵M) فعال مانده است
    expect(inv['remaining'],
        ((invBefore['remaining'] ?? 0) as num).toInt() + 10000000 - 5000000);
    // وضعیت سند: ابطال‌شده + ابطال دوباره ممنوع
    final ret = (await db.query('sales_returns', where: 'id=?', whereArgs: [rid])).first;
    expect(ret['status'], 'cancelled');
    final err2 = await SalesReturnRepo.cancel(rid, 'دوباره', userId: 1);
    expect(err2, isNotNull, reason: 'ابطال سند ابطال‌شده ممنوع است');
  });

  test('۸) قلم کاملاً برگشتی از لیست گارانتی «فروخته‌شده ما» خارج می‌شود', () async {
    // query همان که در warranty_page استفاده می‌شود
    final db = await Db.instance();
    final rows = await db.rawQuery('''
      SELECT sri.ticket_item_id AS tid, SUM(sri.qty) AS q
      FROM sales_return_items sri
      JOIN sales_returns sr ON sr.id = sri.return_id
      WHERE sr.status = 'active' AND COALESCE(sri.ticket_item_id, 0) > 0
      GROUP BY sri.ticket_item_id
    ''');
    final map = {
      for (final r in rows) (r['tid'] as int): ((r['q'] ?? 0) as num).toInt(),
    };
    // دیسپلی: سند برگشتش ابطال شد → دیگر در فهرست برگشتی‌های فعال نیست
    expect(map[itemDisplayId] ?? 0, 0,
        reason: 'ابطال برگشت یعنی قلم دوباره «فروخته‌شده» است');
    // باتری: هر ۲ عدد برگشت فعال دارند → از گارانتی خارج می‌شود
    final rows2 = await db.query('ticket_items',
        where: 'ticket_id IN (SELECT id FROM tickets WHERE code=?)',
        whereArgs: ['T-V4R-2']);
    expect(rows2, isNotEmpty);
    final batteryItem = rows2.first;
    expect(map[batteryItem['id']], 2,
        reason: 'برگشت فعال ۲ عددی باتری باید در فهرست برگشتی‌های فعال باشد');
  });
}
