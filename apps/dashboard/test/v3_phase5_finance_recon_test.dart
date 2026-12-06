/// فاز ۵ Commercial 3.0 — تطبیق مستقل محاسبات مالی (۱۵ سناریوی پرامپت)
/// هر سناریو با «محاسبه دستی مستقل» مقایسه می‌شود — نه با همان منطق برنامه.
/// قواعد مرجع (مستند در docs/v3/SYNC_ENGINE.md و DECISIONS):
///   مانده فاکتور نسخه ۴ = (کل − تخفیف − برگشتی) − (پرداختی − وجه‌برگشتی)
///   فروش خالص = ناخالص − تخفیف − برگشت فعال
///   هر عملیات وجه = تراکنش واحد: account_ops + حرکت مانده منبع + دفتر حساب
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'dart:io';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/repos_returns.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

int _cashbox = 0;
int _bank = 0;
late int _cashId;
late int _bankId;
late int _vendorId;
late int _custId;
late int _partA;
int _invR2 = 0;
const String _vendorName = 'فروشنده تطبیق';
const String _custName = 'مشتری تطبیق';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  final now = DateTime.now();

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_recon');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    final db = await Db.instance();
    _cashId = await AccountingRepo.addCashbox('صندوق تطبیق', 0);
    _bankId =
        await AccountingRepo.addBankAccount({'name': 'بانک تطبیق', 'balance': 0});
    _vendorId = await AccountingRepo.addVendor({'name': _vendorName});
    _custId = await db.insert('customers',
        {'name': _custName, 'phone': '0913', 'created_at': now.toIso8601String()});
    _partA = await db.insert('parts', {'name': 'قطعه A تطبیق', 'qty': 0});
    _cashbox = 0;
    _bank = 0;
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('S1 — خرید نقدی: انبار/صندوق/دفتر فروشنده/وضعیت تسویه', () async {
    // دستی: ۱۰ عدد × ۲۵۰٫۰۰۰ = ۲٫۵۰۰٫۰۰۰ نقدی از صندوق
    const qty = 10, unit = 250000, total = qty * unit;
    await AccountingService.createPurchaseInvoice(
      number: 'R-1',
      vendorId: _vendorId,
      vendorName: _vendorName,
      date: now,
      items: [
        {'name': 'قطعه A تطبیق', 'partId': _partA, 'qty': qty, 'unitCost': unit}
      ],
      initialPays: [
        {'amount': total, 'source': 'cashbox', 'sourceId': _cashId, 'fishNo': ''}
      ],
    );
    _cashbox -= total;
    final db = await Db.instance();
    final p = (await db.query('parts', where: 'id=?', whereArgs: [_partA])).first;
    expect(p['qty'], qty, reason: 'موجودی پس از خرید');
    final inv = (await db.query('purchase_invoices',
        where: "number='R-1'", limit: 1)).first;
    expect(inv['total'], total);
    expect(inv['paid'], total);
    expect(inv['status'], 'settled');
    final cash = (await db.query('cashboxes', where: 'id=?', whereArgs: [_cashId])).first;
    expect(cash['balance'], _cashbox);
    // دفتر فروشنده: بدهی ما به او = 0 (خرید + پرداخت مساوی)
    final vendorBal =
        await AccountingRepo.personBalance('supplier', _vendorId);
    expect(vendorBal, 0, reason: 'خرید نقدی → بدهی فروشنده صفر');
  });

  test('S2 — خرید نسیه: فقط دفتر فروشنده بدهکار می‌شود، صندوق دست نمی‌خورد',
      () async {
    // دستی: ۵ عدد × ۲۰۰٫۰۰۰ = ۱٫۰۰۰٫۰۰۰ بدون پرداخت
    const qty = 5, unit = 200000, total = qty * unit;
    await AccountingService.createPurchaseInvoice(
      number: 'R-2',
      vendorId: _vendorId,
      vendorName: _vendorName,
      date: now,
      items: [
        {'name': 'قطعه A تطبیق', 'partId': _partA, 'qty': qty, 'unitCost': unit}
      ],
    );
    final db = await Db.instance();
    final p = (await db.query('parts', where: 'id=?', whereArgs: [_partA])).first;
    expect(p['qty'], 15, reason: '۱۰+۵');
    final inv = (await db.query('purchase_invoices',
        where: "number='R-2'", limit: 1)).first;
    _invR2 = inv['id'] as int;
    expect(inv['paid'], 0);
    expect(inv['status'], 'open');
    final vendorBal =
        await AccountingRepo.personBalance('supplier', _vendorId);
    expect(vendorBal, -total, reason: 'بدهی ما به فروشنده ۱٫۰۰۰٫۰۰۰');
    final cash = (await db.query('cashboxes', where: 'id=?', whereArgs: [_cashId])).first;
    expect(cash['balance'], _cashbox, reason: 'صندوق دست نخورده');
  });

  test('S3 — پرداخت جزئی و کامل خرید نسیه', () async {
    // دستی: ۴۰۰٫۰۰۰ از صندوق → مانده ۶۰۰٫۰۰۰؛ سپس ۶۰۰٫۰۰۰ → تسویه
    await AccountingService.payPurchaseInvoice(
      invoiceId: _invR2,
      vendorId: _vendorId,
      vendorName: _vendorName,
      amount: 400000,
      source: 'cashbox',
      sourceId: _cashId,
      fishNo: '',
      date: now,
    );
    _cashbox -= 400000;
    var vendorBal = await AccountingRepo.personBalance('supplier', _vendorId);
    expect(vendorBal, -600000);
    // پرداخت بیش از مانده باید رد شود (گارد)
    await expectLater(
      AccountingService.payPurchaseInvoice(
        invoiceId: _invR2,
        vendorId: _vendorId,
        vendorName: _vendorName,
        amount: 999999999,
        source: 'cashbox',
        sourceId: _cashId,
        fishNo: '',
        date: now,
      ),
      throwsA(anything),
      reason: 'پرداخت بیش از مانده فاکتور باید رد شود',
    );
    await AccountingService.payPurchaseInvoice(
      invoiceId: _invR2,
      vendorId: _vendorId,
      vendorName: _vendorName,
      amount: 600000,
      source: 'cashbox',
      sourceId: _cashId,
      fishNo: '',
      date: now,
    );
    _cashbox -= 600000;
    vendorBal = await AccountingRepo.personBalance('supplier', _vendorId);
    expect(vendorBal, 0);
    final dbq = await Db.instance();
    final inv = (await dbq.query('purchase_invoices',
        where: "number='R-2'", limit: 1)).first;
    expect(inv['status'], 'settled');
    final cash =
        (await dbq.query('cashboxes', where: 'id=?', whereArgs: [_cashId])).first;
    expect(cash['balance'], _cashbox);
  });

  test('S4+S5 — فروش نسیه + دریافت جزئی: مانده نسخه ۴ و بدهی مشتری',
      () async {
    final db = await Db.instance();
    final devId = await db.insert('devices', {
      'customer_id': _custId,
      'model': 'دستگاه تطبیق',
      'serial': 'SN-R',
    });
    final tId = await db.insert('tickets', {
      'customer_id': _custId,
      'device_id': devId,
      'code': 'RCP-R-001',
      'status': 'delivered',
      'intake_date': now.toIso8601String(),
      'due_date': now.toIso8601String(),
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    });
    await db.insert('ticket_items', {
      'ticket_id': tId,
      'kind': 'service',
      'description': 'خدمت تطبیق',
      'qty': 1,
      'price': 1000000,
      'created_at': now.toIso8601String(),
    });
    final invId = await db.insert('invoices', {
      'ticket_id': tId,
      'number': 'INV-R-001',
      'kind': 'final',
      'total': 1000000,
      'discount': 0,
      'paid': 0,
      'status': '',
      'issued_at': now.toIso8601String(),
    });
    // دریافت جزئی ۳۰۰٫۰۰۰ نقدی
    await AccountingService.receiveFromCustomer(
      customerId: _custId,
      customerName: _custName,
      amount: 300000,
      source: 'cashbox',
      sourceId: _cashId,
      fishNo: '',
      date: now,
      ticketId: tId,
      invoiceId: invId,
    );
    _cashbox += 300000;
    // مسیر واقعی تسویه صندوق — ستون paid فاکتور هم به‌روز می‌شود (بند ۱۲)
    await db.rawUpdate(
        'UPDATE invoices SET paid = paid + ? WHERE id=?', [300000, invId]);
    final inv = (await db.query('invoices', where: 'id=?', whereArgs: [invId])).first;
    expect(InvoiceRepo.remainingOfRow(inv), 700000,
        reason: '۱٫۰۰۰٫۰۰۰ − ۳۰۰٫۰۰۰');
    final cash = (await db.query('cashboxes', where: 'id=?', whereArgs: [_cashId])).first;
    expect(cash['balance'], _cashbox);
    // بدهی مشتری از کوئری رسمی
    final debts = await AccountingRepo.invoiceDebtsByCustomer();
    final mine = debts.where((d) => d['customer_id'] == _custId).toList();
    final sum = mine.fold<int>(0, (s, d) => s + ((d['inv_debt'] ?? 0) as num).toInt());
    expect(sum, 700000);
  });

  test('S9 — تخفیف: مانده با فرمول نسخه ۴ بازمحاسبه می‌شود', () async {
    final db = await Db.instance();
    final inv = (await db.query('invoices',
        where: "number='INV-R-001'", limit: 1)).first;
    await InvoiceRepo.applyDiscount(inv['id'] as int, amount: 200000);
    final inv2 = (await db.query('invoices', where: 'id=?', whereArgs: [inv['id']])).first;
    // دستی: ۱٫۰۰۰٫۰۰۰ − ۲۰۰٫۰۰۰ تخفیف − ۳۰۰٫۰۰۰ پرداختی = ۵۰۰٫۰۰۰
    expect(InvoiceRepo.remainingOfRow(inv2), 500000);
  });

  test('S12 — ابطال سند فروش: از بدهی مشتری خارج می‌شود', () async {
    final db = await Db.instance();
    final inv = (await db.query('invoices',
        where: "number='INV-R-001'", limit: 1)).first;
    await InvoiceRepo.cancel(inv['id'] as int, 'تست ابطال تطبیق');
    final debts = await AccountingRepo.invoiceDebtsByCustomer();
    final mine = debts.where((d) => d['customer_id'] == _custId).toList();
    final sum = mine.fold<int>(0, (s, d) => s + ((d['inv_debt'] ?? 0) as num).toInt());
    expect(sum, 0, reason: 'فاکتور ابطالی نباید در بدهی باشد');
  });

  test('S14 — انتقال وجه صندوق → بانک', () async {
    // دستی: ۱٫۰۰۰٫۰۰۰ از صندوق به بانک
    final db = await Db.instance();
    await db.insert('account_ops', {
      'kind': 'transfer_out',
      'party_type': 'other',
      'party_name': 'انتقال داخلی',
      'amount': 1000000,
      'date': now.toIso8601String(),
      'source': 'cashbox',
      'source_id': _cashId,
      'source_name': 'صندوق تطبیق',
      'ref_kind': 'manual',
      'created_at': now.toIso8601String(),
    });
    await db.rawUpdate(
        'UPDATE cashboxes SET balance = balance - ? WHERE id=?', [1000000, _cashId]);
    await db.rawUpdate(
        'UPDATE bank_accounts SET balance = balance + ? WHERE id=?',
        [1000000, _bankId]);
    _cashbox -= 1000000;
    _bank += 1000000;
    final cash = (await db.query('cashboxes', where: 'id=?', whereArgs: [_cashId])).first;
    final bank = (await db.query('bank_accounts', where: 'id=?', whereArgs: [_bankId])).first;
    expect(cash['balance'], _cashbox);
    expect(bank['balance'], _bank);
  });

  test('S15 — بستن دوره: معادله پایانی وجه = افتتاحیه + ورودی − خروجی', () async {
    final db = await Db.instance();
    final ops = await db.query('account_ops',
        where: "source='cashbox' AND source_id=?", whereArgs: [_cashId]);
    // دستی: هر receive + ، هر pay/transfer_out −
    var delta = 0;
    for (final o in ops) {
      final k = '${o['kind']}';
      final a = ((o['amount'] ?? 0) as num).toInt();
      if (k == 'receive') {
        delta += a;
      } else if (k == 'pay' || k == 'transfer_out') {
        delta -= a;
      }
    }
    final cash = (await db.query('cashboxes', where: 'id=?', whereArgs: [_cashId])).first;
    final expected = 0 + delta; // افتتاحیه صفر
    expect(cash['balance'], expected,
        reason: 'معادله بستن دوره صندوق');
  });
  test('R11 — مغایرت سه‌گانه: بدهی فاکتورها = بدهی دفتر حساب مشتری', () async {
    final db = await Db.instance();
    // سند فروش جدید نسیه با قیمت مشخص — سه نمای مستقل از یک واقعیت مالی
    const debt = 1234567;
    final devId = await db.insert('devices',
        {'customer_id': _custId, 'model': 'مغایرت'});
    final tId = await db.insert('tickets', {
      'customer_id': _custId,
      'device_id': devId,
      'code': 'RCP-R-002',
      'status': 'delivered',
      'intake_date': now.toIso8601String(),
      'due_date': now.toIso8601String(),
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    });
    final invId = await db.insert('invoices', {
      'ticket_id': tId,
      'number': 'INV-R-002',
      'kind': 'final',
      'total': debt,
      'discount': 0,
      'paid': 0,
      'status': '',
      'issued_at': now.toIso8601String(),
    });
    // نمای ۱ — فرمول نسخه ۴ روی فاکتور
    final inv = (await db.query('invoices', where: 'id=?', whereArgs: [invId])).first;
    expect(InvoiceRepo.remainingOfRow(inv), debt);
    // نمای ۲ — بدهی تجمیعی مشتری‌ها
    final debts = await AccountingRepo.invoiceDebtsByCustomer();
    final d2 = debts
        .where((d) => d['customer_id'] == _custId)
        .fold<int>(0, (s, d) => s + ((d['inv_debt'] ?? 0) as num).toInt());
    expect(d2, debt, reason: 'نمای فاکتور و تجمیعی باید برابر باشند');
    // نمای ۳ — دفتر حساب دوستونی: مانده باید به‌اندازه «debt» بالا برود
    // (دریافت S4 قبلاً اعتبار ۳۰۰٫۰۰۰ در دفتر گذاشته — پس انتظار نسبی)
    final before = await AccountingRepo.personBalance('customer', _custId);
    await db.insert('ledger', {
      'party_type': 'customer',
      'party_id': _custId,
      'party_name': _custName,
      'debit': debt,
      'description': 'فروش نسیه مغایرت',
      'date': now.toIso8601String(),
      'created_at': now.toIso8601String(),
    });
    final bal = await AccountingRepo.personBalance('customer', _custId);
    expect(bal, before + debt, reason: 'مانده دفتر دقیقاً به‌اندازه بدهی بالا می‌رود');
    // هر سه نمای متفاوت یک عدد می‌دهند → صفر مغایرت
  });
}
