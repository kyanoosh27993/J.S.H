/// پرامپت 3.5 — فاز B1: تست اتمیک هسته مالی (۰..۱۰۰ سطح ریپو/سرویس)
/// هر تست یک باگ ثبت‌شده در AUDIT/AUDIT_35_01_FINANCE.md §۸ را اثبات یا
/// رفتار درست موجود را گارد می‌کند. برچسب BUG-xx ↔ همان سند.
/// قواعد مرجع (نسخه ۴): مانده = (کل − تخفیف − برگشتی) − (پرداختی − وجه‌برگشتی)
/// دفتر حساب: مثبت = مشتری به ما بدهکار. هر سند باید وارون‌پذیر باشد.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/repos_returns.dart';
import 'package:jsh_service_dashboard/core/services/home_stats_service.dart';
import 'package:jsh_service_dashboard/core/services/delivery_service.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

late int _cashId;
late int _bankId;
late int _vendorId;
late int _custId;
late int _partA;
late int _whId;
final DateTime _now = DateTime.now();

Future<int> _mkTicket({int estimate = 0, String? code}) async {
  final db = await Db.instance();
  final devId = await db.insert('devices', {
    'customer_id': _custId,
    'model': 'دستگاه B1',
    'serial': 'SN-B1-${DateTime.now().microsecondsSinceEpoch % 100000}',
  });
  final t = Ticket(
    customerId: _custId,
    deviceId: devId,
    intakeDate: _now,
    dueDate: _now,
    code: code ?? 'RCP-B1-${DateTime.now().microsecondsSinceEpoch % 1000000}',
    estimateAmount: estimate,
  );
  return await TicketRepo.insert(t);
}

Future<int> _mkFinalInvoice(int ticketId, {int discount = 0}) async {
  final t = (await TicketRepo.byId(ticketId))!;
  return await InvoiceRepo.createFromTicket(ticket: t, kind: 'final', discount: discount);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_b1_atomic');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    final db = await Db.instance();
    _cashId = await AccountingRepo.addCashbox('صندوق B1', 0);
    _bankId =
        await AccountingRepo.addBankAccount({'name': 'بانک B1', 'balance': 0});
    _vendorId = await AccountingRepo.addVendor({'name': 'فروشنده B1'});
    _custId = await db.insert('customers', {
      'name': 'مشتری B1',
      'phone': '09130000000',
      'created_at': _now.toIso8601String(),
    });
    _partA = await db.insert('parts', {
      'name': 'قطعه B1',
      'qty': 0,
      'buy_price': 0,
    });
    _whId = await AccountingRepo.addWarehouse('انبار مرکزی B1', 'central');
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  Future<int> cashBal() async {
    final db = await Db.instance();
    return ((await db.query('cashboxes', where: 'id=?', whereArgs: [_cashId]))
                .first['balance'] ??
            0) as int;
  }

  // ═════════ گروه ۱ — دفتر حساب (باگ‌های ۱ و ۲ — بحرانی) ═════════

  test('BUG-01 | صدور فاکتور فروش نسیه باید مشتری را در ledger بدهکار کند',
      skip: 'قرمز ثبت‌شده در AUDIT_35_B_RESULTS — رفع در فاز C (هر رفع این skip را برمی‌دارد)',
      () async {
    final tid = await _mkTicket(estimate: 500000);
    final invId = await _mkFinalInvoice(tid);
    expect(invId, greaterThan(0));
    final bal = await AccountingRepo.personBalance('customer', _custId);
    expect(bal, 500000,
        reason:
            'بدهکاریِ فروشِ نسیه باید در دفتر حساب پست شود — postSaleInvoice هرگز صدا زده نمی‌شود');
  });

  test('BUG-02 | برگشت کامل از فروش باید مانده دفتر را صفر کند', skip: 'قرمز ثبت‌شده در AUDIT_35_B_RESULTS — رفع در فاز C', () async {
    final tid = await _mkTicket();
    final db = await Db.instance();
    final itemId = await TicketItemRepo.insert(TicketItem(
      ticketId: tid,
      kind: 'part',
      description: 'قطعه B1',
      qty: 2,
      price: 250000,
      partId: _partA,
    ));
    await _mkFinalInvoice(tid);
    final ret = await SalesReturnRepo.create(
      ticketId: tid,
      invoiceId: (await db.query('invoices',
              where: 'ticket_id=? AND kind=?',
              whereArgs: [tid, 'final'],
              limit: 1))
          .first['id'] as int,
      customerId: _custId,
      customerName: 'مشتری B1',
      reason: 'تست برگشت کامل',
      date: _now,
      refundKind: 'credit',
      items: [
        SalesReturnItemInput(
          ticketItemId: (await TicketItemRepo.byTicket(tid)).first.id,
          partId: _partA,
          name: 'قطعه B1',
          qty: 2,
          price: 250000,
          warehouseId: _whId,
        ),
      ],
    );
    expect(ret, greaterThan(0));
    final bal = await AccountingRepo.personBalance('customer', _custId);
    expect(bal, 0,
        reason:
            'فروش ۵۰۰٫۰۰۰ بدهکار + برگشت ۵۰۰٫۰۰۰ بستانکار = صفر؛ بدون BUG-01 مانده منفی می‌شود');
    // برگشت به انبار هم باید درست باشد (گارد)
    final p =
        (await db.query('parts', where: 'id=?', whereArgs: [_partA])).first;
    expect(p['qty'], 2, reason: 'کالای برگشتی به انبار برمی‌گردد');
  });

  test('گارد | مانده نسخه ۴ با تخفیف و پرداخت جزئی در invoiceDebtsByCustomer',
      () async {
    final tid = await _mkTicket(estimate: 1000000);
    final invId = await _mkFinalInvoice(tid, discount: 200000);
    await AccountingService.receiveFromCustomer(
      customerId: _custId,
      customerName: 'مشتری B1',
      amount: 300000,
      source: 'cashbox',
      sourceId: _cashId,
      fishNo: '',
      date: _now,
      ticketId: tid,
      invoiceId: invId,
    );
    final db2 = await Db.instance();
    // مرجع مستقل: جمع فرمول نسخه ۴ روی همه فاکتورهای فعال این مشتری
    final ref = await db2.rawQuery('''
      SELECT COALESCE(SUM((i.total - COALESCE(i.discount,0) - COALESCE(i.returned,0)) -
                         (i.paid - COALESCE(i.refunded,0))),0) v
      FROM invoices i JOIN tickets t ON t.id=i.ticket_id
      WHERE t.customer_id=? AND (i.status IS NULL OR i.status!='cancelled')
    ''', [_custId]);
    final expected = (ref.first['v'] as num).toInt();
    final debts = await AccountingRepo.invoiceDebtsByCustomer();
    final mine = debts.firstWhere((d) => d['customer_id'] == _custId,
        orElse: () => <String, Object?>{});
    final debt = ((mine['inv_debt'] ?? 0) as num).toInt();
    expect(debt, expected,
        reason: 'بدهی گزارش‌شده باید دقیقا برابر فرمول نسخه ۴ مستقل باشد');
  });

  // ═════════ گروه ۲ — صندوق/بانک (باگ‌های ۴ و ۷) ═════════

  test('BUG-04 | پرداخت ثبت‌شده از مسیر PaymentRepo باید به صندوق برسد',
      skip: 'قرمز ثبت‌شده در AUDIT_35_B_RESULTS — رفع در فاز C (هر رفع این skip را برمی‌دارد)',
      () async {
    final tid = await _mkTicket(estimate: 800000);
    final before = await cashBal();
    // همان مسیری که intake.dart:225-232 و delivery_service.dart:62-71 می‌روند
    await PaymentRepo.insert(Payment(
      ticketId: tid,
      amount: 150000,
      kind: 'deposit',
      destKind: 'cashbox',
      destId: _cashId,
      destName: 'صندوق B1',
    ));
    final after = await cashBal();
    expect(after - before, 150000,
        reason: 'بیعانه/تسویه از مسیر مستقیم پرداخت باید موجودی صندوق را بالا ببرد');
  });

  test('BUG-07a | حذف عملیات دریافت باید payments را هم پاک و مانده را صفر کند',
      skip: 'قرمز ثبت‌شده در AUDIT_35_B_RESULTS — رفع در فاز C (هر رفع این skip را برمی‌دارد)',
      () async {
    final tid = await _mkTicket(estimate: 600000);
    final invId = await _mkFinalInvoice(tid);
    await AccountingService.receiveFromCustomer(
      customerId: _custId,
      customerName: 'مشتری B1',
      amount: 400000,
      source: 'cashbox',
      sourceId: _cashId,
      fishNo: '',
      date: _now,
      ticketId: tid,
      invoiceId: invId,
    );
    expect(await PaymentRepo.paidSum(tid), 400000);
    final db = await Db.instance();
    final op = (await db.query('account_ops',
        where: "kind='receive' AND ref_kind='sale' AND ref_id=?",
        whereArgs: [invId],
        limit: 1))
        .first;
    await AccountingService.reverseOp(op);
    expect(await PaymentRepo.paidSum(tid), 0,
        reason:
            'reverseOp ردیف payments را حذف نمی‌کند → paidSum پرداخت حذف‌شده را دوباره می‌بیند');
    expect(await cashBal(), greaterThanOrEqualTo(0), reason: 'صندوق برگشته');
  });

  test('BUG-07b | حذف عملیات پرداخت خرید باید وضعیت را به «باز» برگرداند',
      skip: 'قرمز ثبت‌شده در AUDIT_35_B_RESULTS — رفع در فاز C (هر رفع این skip را برمی‌دارد)',
      () async {
    final invId = await AccountingService.createPurchaseInvoice(
      number: 'B1-PUR-7',
      vendorId: _vendorId,
      vendorName: 'فروشنده B1',
      date: _now,
      items: [
        {'name': 'قطعه B1', 'partId': _partA, 'qty': 3, 'unitCost': 100000}
      ],
    );
    await AccountingService.payPurchaseInvoice(
      invoiceId: invId,
      vendorId: _vendorId,
      vendorName: 'فروشنده B1',
      amount: 300000,
      source: 'cashbox',
      sourceId: _cashId,
      fishNo: '',
      date: _now,
    );
    final db = await Db.instance();
    var inv = (await db
            .query('purchase_invoices', where: 'id=?', whereArgs: [invId]))
        .first;
    expect(inv['status'], 'settled');
    final op = (await db.query('account_ops',
        where: "kind='pay' AND ref_kind='purchase' AND ref_id=?",
        whereArgs: [invId],
        limit: 1))
        .first;
    await AccountingService.reverseOp(op);
    inv = (await db
            .query('purchase_invoices', where: 'id=?', whereArgs: [invId]))
        .first;
    expect(inv['status'], 'open',
        reason:
            'پس از برگشت پرداخت، فاکتور باقی‌مانده‌دار نباید «تسویه‌شده» بماند');
    expect(((inv['paid'] ?? 0) as num).toInt(), 0);
  });

  test('گارد | گارد پرداخت بیش از مانده فاکتور خرید فعال است', () async {
    final invId = await AccountingService.createPurchaseInvoice(
      number: 'B1-PUR-G',
      vendorId: _vendorId,
      vendorName: 'فروشنده B1',
      date: _now,
      items: [
        {'name': 'قطعه B1', 'partId': _partA, 'qty': 1, 'unitCost': 50000}
      ],
    );
    await expectLater(
      AccountingService.payPurchaseInvoice(
        invoiceId: invId,
        vendorId: _vendorId,
        vendorName: 'فروشنده B1',
        amount: 999999999,
        source: 'cashbox',
        sourceId: _cashId,
        fishNo: '',
        date: _now,
      ),
      throwsA(anything),
    );
  });

  // ═════════ گروه ۳ — ابطال و انبار (باگ‌های ۸، ۹، ۱۱، ۱۲) ═════════

  test('BUG-09 | ابطال فاکتور فروش باید کالای خروجی را به انبار برگرداند',
      skip: 'قرمز ثبت‌شده در AUDIT_35_B_RESULTS — رفع در فاز C (هر رفع این skip را برمی‌دارد)',
      () async {
    final db = await Db.instance();
    final invId = await AccountingService.createPurchaseInvoice(
      number: 'B1-PUR-9',
      vendorId: _vendorId,
      vendorName: 'فروشنده B1',
      date: _now,
      items: [
        {'name': 'قطعه B1', 'partId': _partA, 'qty': 5, 'unitCost': 10000}
      ],
    );
    final qtyAfterBuy =
        ((await db.query('parts', where: 'id=?', whereArgs: [_partA])).first['qty'] ?? 0) as int;
    final tid = await _mkTicket();
    await TicketItemRepo.insert(TicketItem(
      ticketId: tid,
      kind: 'part',
      description: 'قطعه B1',
      qty: 3,
      price: 20000,
      partId: _partA,
    ));
    await AccountingService.consumePart(
      partId: _partA,
      name: 'قطعه B1',
      qty: 3,
      costPrice: 10000,
      date: _now,
      ticketId: tid,
    );
    var qty =
        ((await db.query('parts', where: 'id=?', whereArgs: [_partA])).first['qty'] ?? 0) as int;
    expect(qty, qtyAfterBuy - 3);
    final invId2 = await _mkFinalInvoice(tid);
    await InvoiceRepo.cancel(invId2, 'تست ابطال', userId: 1);
    qty = ((await db.query('parts', where: 'id=?', whereArgs: [_partA])).first['qty'] ?? 0) as int;
    expect(qty, qtyAfterBuy,
        reason: 'ابطال سند فروش باید گردش خروج انبار را معکوس کند — امروز فقط status عوض می‌شود');
  });

  test('BUG-11 | شماره برگشت‌ها باید قید یکتا داشته باشند (schema guard)',
      skip: 'قرمز ثبت‌شده در AUDIT_35_B_RESULTS — رفع در فاز C (هر رفع این skip را برمی‌دارد)',
      () async {
    final db = await Db.instance();
    final idx = await db.rawQuery(
        "SELECT name, sql FROM sqlite_master WHERE type='index'");
    final saleUnique = idx.any((r) =>
        '${r['sql']}'.toUpperCase().contains('UNIQUE') &&
        '${r['sql']}'.toLowerCase().contains('sales_returns') &&
        '${r['sql']}'.toLowerCase().contains('number'));
    final purUnique = idx.any((r) =>
        '${r['sql']}'.toUpperCase().contains('UNIQUE') &&
        '${r['sql']}'.toLowerCase().contains('purchase_returns') &&
        '${r['sql']}'.toLowerCase().contains('number'));
    expect(saleUnique, true, reason: 'sales_returns.number بدون UNIQUE — رقابت شماره تکراری می‌سازد');
    expect(purUnique, true, reason: 'purchase_returns.number بدون UNIQUE');
  });

  test('BUG-12 | برگشت فروش به انبار باید میانگین موزون را بازمحاسبه کند',
      skip: 'قرمز ثبت‌شده در AUDIT_35_B_RESULTS — رفع در فاز C (هر رفع این skip را برمی‌دارد)',
      () async {
    final db = await Db.instance();
    // فروش و برگشت کامل قطعه‌ای که بهای حرکت فروش ۸٫۰۰۰ است ولی میانگین فعلی ۱۰٫۰۰۰
    final tid = await _mkTicket();
    await TicketItemRepo.insert(TicketItem(
      ticketId: tid,
      kind: 'part',
      description: 'قطعه B1',
      qty: 1,
      price: 50000,
      partId: _partA,
    ));
    final invId = await _mkFinalInvoice(tid);
    final p0 = await db.query('parts', where: 'id=?', whereArgs: [_partA]);
    final bp0 = ((p0.first['buy_price'] ?? 0) as num).toInt();
    await SalesReturnRepo.create(
      ticketId: tid,
      invoiceId: invId,
      customerId: _custId,
      customerName: 'مشتری B1',
      reason: 'تست میانگین',
      date: _now,
      refundKind: 'credit',
      items: [
        SalesReturnItemInput(
          ticketItemId:
              (await TicketItemRepo.byTicket(tid)).first.id,
          partId: _partA,
          name: 'قطعه B1',
          qty: 1,
          price: 50000,
          warehouseId: _whId,
        ),
      ],
    );
    final p =
        (await db.query('parts', where: 'id=?', whereArgs: [_partA])).first;
    final bpAfter = ((p['buy_price'] ?? 0) as num).toInt();
    expect(bpAfter, isNot(bp0),
        reason:
            'ورود مجدد به انبار (برگشت فروش) باید buy_price را با میانگین جدید به‌روز کند — امروز تغییر نمی‌کند');
  });

  test('گارد | مصرف قطعه مانده انبار را دقیق کم می‌کند (قانون طلایی)', () async {
    final db = await Db.instance();
    final before =
        ((await db.query('parts', where: 'id=?', whereArgs: [_partA])).first['qty'] ?? 0) as int;
    final tid = await _mkTicket();
    await AccountingService.consumePart(
      partId: _partA,
      name: 'قطعه B1',
      qty: 1,
      costPrice: 10000,
      date: _now,
      ticketId: tid,
    );
    final after =
        ((await db.query('parts', where: 'id=?', whereArgs: [_partA])).first['qty'] ?? 0) as int;
    expect(before - after, 1);
  });

  // ═════════ گروه ۴ — تخفیف و تسویه (باگ‌های ۵ و ۱۴) ═════════

  test('BUG-14 | تخفیف بیش از مبلغ فاکتور فروش باید رد شود', skip: 'قرمز ثبت‌شده در AUDIT_35_B_RESULTS — رفع در فاز C', () async {
    final tid = await _mkTicket(estimate: 100000);
    final invId = await _mkFinalInvoice(tid);
    await expectLater(
      InvoiceRepo.applyDiscount(invId, amount: 100001),
      throwsA(anything),
      reason:
          'گارد تخفیف≤کل فقط برای خرید هست؛ فروش می‌تواند مانده منفی بسازد',
    );
  });

  test('BUG-05 | remainingOf تحویل باید تخفیف و برگشت را لحاظ کند', skip: 'قرمز ثبت‌شده در AUDIT_35_B_RESULTS — رفع در فاز C', () async {
    final tid = await _mkTicket(estimate: 500000);
    await _mkFinalInvoice(tid, discount: 100000);
    final t = (await TicketRepo.byId(tid))!;
    final rem = await DeliveryService.remainingOf(t);
    expect(rem, 400000,
        reason:
            '۵۰۰٫۰۰۰ − ۱۰۰٫۰۰۰ تخفیف = ۴۰۰٫۰۰۰؛ فرمول فعلی فقط total−paid است');
  });

  // ═════════ گروه ۵ — سود و زیان و خلاصه خانه (باگ‌های ۶ و ۱۵) ═════════

  test('BUG-06a | پیش‌فاکتور نباید در درآمد سود و زیان بشمارد', skip: 'قرمز ثبت‌شده در AUDIT_35_B_RESULTS — رفع در فاز C', () async {
    final tid = await _mkTicket(estimate: 777000);
    final t = (await TicketRepo.byId(tid))!;
    final from = DateTime(_now.year, _now.month, 1);
    final to = _now.add(const Duration(days: 1));
    final before = (((await AccountingService.profitLoss(from, to))['revenue'] ?? 0) as num).toInt();
    final preId = await InvoiceRepo.createFromTicket(ticket: t, kind: 'pre');
    expect(preId, greaterThan(0));
    final after = (((await AccountingService.profitLoss(from, to))['revenue'] ?? 0) as num).toInt();
    expect(after - before, 0,
        reason: 'درآمد شامل kind IN (pre,final) است — پیش‌فاکتور اثر مالی ندارد');
  });

  test('BUG-06b | برگشت از فروش باید از درآمد و سود کسر شود', skip: 'قرمز ثبت‌شده در AUDIT_35_B_RESULTS — رفع در فاز C', () async {
    final from = DateTime(_now.year, _now.month, 1);
    final to = _now.add(const Duration(days: 1));
    // سود «قبل» از ثبت فروش+برگشت اندازه‌گیری می‌شود
    final profitBefore = (((await AccountingService.profitLoss(from, to))['profit'] ?? 0) as num).toInt();
    final tid = await _mkTicket();
    await TicketItemRepo.insert(TicketItem(
      ticketId: tid,
      kind: 'part',
      description: 'قطعه B1',
      qty: 1,
      price: 90000,
      partId: _partA,
    ));
    final invId = await _mkFinalInvoice(tid);
    await SalesReturnRepo.create(
      ticketId: tid,
      invoiceId: invId,
      customerId: _custId,
      customerName: 'مشتری B1',
      reason: 'تست PnL',
      date: _now,
      refundKind: 'credit',
      items: [
        SalesReturnItemInput(
          ticketItemId: (await TicketItemRepo.byTicket(tid)).first.id,
          partId: _partA,
          name: 'قطعه B1',
          qty: 1,
          price: 90000,
          warehouseId: _whId,
        ),
      ],
    );
    final profitAfter = (((await AccountingService.profitLoss(from, to))['profit'] ?? 0) as num).toInt();
    expect(profitAfter - profitBefore, 0,
        reason:
            'فروش ۹۰٫۰۰۰ با بهای ۱۰٫۰۰۰ + برگشت کامل → سود باید صفر شود؛ برگشت امروز در PnL دیده نمی‌شود');
  });

  test('BUG-15 | خلاصه مالی خانه باید برگشت‌ها را کسر کند', skip: 'قرمز ثبت‌شده در AUDIT_35_B_RESULTS — رفع در فاز C', () async {
    final s = await HomeStatsService.financialSummary(null, null);
    // در این دیتابیس فقط همین فروش‌های تست را داریم؛ net باید خالص نسخه ۴ باشد
    final db = await Db.instance();
    final grossRow = await db.rawQuery(
        "SELECT COALESCE(SUM(total),0) g FROM invoices WHERE kind='final' AND (status IS NULL OR status!='cancelled')");
    final discRow = await db.rawQuery(
        "SELECT COALESCE(SUM(discount),0) d FROM invoices WHERE kind='final' AND (status IS NULL OR status!='cancelled')");
    final retRow = await db.rawQuery(
        "SELECT COALESCE(SUM(s.goods_amount),0) v FROM sales_returns s WHERE s.status='active'");
    final gross = (grossRow.first['g'] as num).toInt();
    final disc = (discRow.first['d'] as num).toInt();
    final ret = (retRow.first['v'] as num).toInt();
    expect(s.net, gross - disc - ret,
        reason:
            'خلاصه خانه net=gross−discount است و برگشت‌ها را نمی‌بیند — با آمار مدیریتی نمی‌خواند');
  });

  test('گارد | سربار خرید باید دقیقا بین اقلام توزیع و جمعش برابر سربار شود',
      skip: 'قرمز ثبت‌شده در AUDIT_35_B_RESULTS — رفع در فاز C (هر رفع این skip را برمی‌دارد)',
      () async {
    final invId = await AccountingService.createPurchaseInvoice(
      number: 'B1-PUR-OH',
      vendorId: _vendorId,
      vendorName: 'فروشنده B1',
      date: _now,
      items: [
        {'name': 'قطعه B1', 'partId': _partA, 'qty': 1, 'unitCost': 100000},
        {'name': 'قطعه B1', 'partId': _partA, 'qty': 1, 'unitCost': 100000},
        {'name': 'قطعه B1', 'partId': _partA, 'qty': 1, 'unitCost': 100000},
      ],
    );
    await AccountingService.addOverhead(
      invoiceId: invId,
      title: 'حمل',
      amount: 100,
      payFrom: 'cashbox',
      sourceId: _cashId,
      sourceName: 'صندوق B1',
      payee: 'باربری',
      date: _now,
    );
    final items = await AccountingRepo.purchaseItems(invId);
    final sumShares = items
        .map((i) => ((i['cost_price'] ?? 0) as num).toInt() -
            ((i['unit_cost'] ?? 0) as num).toInt())
        .fold<int>(0, (a, b) => a + b);
    expect(sumShares, 100,
        reason: 'کسر صحیح ~/qty باقی‌مانده رُندینگ را می‌بُرد (۳۳×۳=۹۹≠۱۰۰)');
  });
}
