/// تست حسابداری سبک (نسخه ۰.۱۵) — قاعده همیشگی یکپارچگی:
/// خرید → سربار → پرداخت | دریافت از مشتری | سود و زیان | برگشت‌ها
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/services/backup_service.dart';
import 'package:jsh_service_dashboard/core/services/service_guard.dart';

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
    tempDir = await Directory.systemTemp.createTemp('jsh_accounting_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    // RT-003: بای‌پس بدون نشست حالا صریح است — این فایل تست نشست نمی‌سازد
    ServiceGuard.testUnauthenticatedBypass = true;
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('سپیدارها: انبار/صندوق/واحدهای پیش‌فرض seed شده‌اند', () async {
    final wh = await AccountingRepo.warehouses();
    expect(wh.where((w) => w['kind'] == 'central'), isNotEmpty);
    final cb = await AccountingRepo.cashboxes();
    expect(cb, isNotEmpty);
    final un = await AccountingRepo.units();
    expect(un, isNotEmpty);
  });

  test('چرخه کامل خرید: بستانکار فروشنده + انبار + سربار (بمای تمام‌شده) + پرداخت', () async {
    final db = await Db.instance();
    final vendorId = await AccountingRepo.addVendor({
      'name': 'فروشنده تست',
      'phone': '09120000000',
      'national_id': '0012345678',
      'note': '',
      'created_at': DateTime.now().toIso8601String(),
    });
    // قطعه موجود برای آزمون میانگین موزون
    final partId = await db.insert('parts', {
      'name': 'تاچ آیفون',
      'barcode': '',
      'buy_price': 1000000,
      'sell_price': 1500000,
      'qty': 2,
      'min_qty': 0,
    });
    final invId = await AccountingService.createPurchaseInvoice(
      number: 'PI-TEST-1',
      vendorId: vendorId,
      vendorName: 'فروشنده تست',
      date: DateTime.now(),
      items: [
        {
          'name': 'تاچ آیفون',
          'qty': 3,
          'unitName': 'عدد',
          'unitCost': 2000000,
          'partId': partId,
          'has_warranty': 1,
          'warranty_months': 6,
        },
        {
          'name': 'گلس',
          'qty': 5,
          'unitName': 'عدد',
          'unitCost': 100000,
        },
      ],
    );
    // بستانکار شدن فروشنده: 3×2,000,000 + 5×100,000 = 6,500,000
    final vendorBalance =
        await AccountingRepo.personBalance('supplier', vendorId);
    expect(vendorBalance, -6500000,
        reason: 'فروشنده باید به اندازه مبلغ فاکتور از ما طلبکار باشد');
    // انبار: ورود قطعه + میانگین موزون (2×1M + 6M)/5 = 1,600,000
    final part = (await db.query('parts', where: 'id=?', whereArgs: [partId])).first;
    expect(part['qty'], 5);
    expect(part['buy_price'], 1600000);
    // سربار 200,000 → تخصیص به نسبت مبلغ: تاچ (6M/6.5M) ≈ 184,615 → هر عدد ≈ 61,538
    await AccountingService.addOverhead(
      invoiceId: invId,
      title: 'حمل و بارگیری',
      amount: 200000,
      payFrom: 'cashbox',
      sourceId: (await AccountingRepo.cashboxes()).first['id'] as int,
      sourceName: 'صندوق پیش‌فرض',
      payee: 'باربری مرکزی',
      date: DateTime.now(),
      fishNo: 'F-1',
    );
    final items = await AccountingRepo.purchaseItems(invId);
    final touch = items.firstWhere((i) => i['name'] == 'تاچ آیفون');
    final glass = items.firstWhere((i) => i['name'] == 'گلس');
    // سهم تاچ = 200k × 6/6.5 = 184,615 → هر عدد ≈ 61,538
    expect(touch['cost_price'], 2000000 + 184615 ~/ 3);
    // سهم گلس = 200k × 0.5/6.5 = 15,385 (گرد) → هر عدد ≈ 3,077
    expect(glass['cost_price'], 100000 + 15385 ~/ 5);
    // موجودی صندوق باید 200,000 کم شده باشد
    final cb = (await AccountingRepo.cashboxes()).first;
    expect((cb['balance'] ?? 0) as int, ((cb['opening_balance'] ?? 0) as int) - 200000);
    // پرداخت 4,000,000 از بانک (حساب بانکی بسازیم)
    final bankId = await AccountingRepo.addBankAccount({
      'name': 'بانک تست',
      'owner': 'من',
      'account_no': '123',
      'sheba': '',
      'card_no': '',
      'opening_balance': 10000000,
    });
    await AccountingService.payPurchaseInvoice(
      invoiceId: invId,
      vendorId: vendorId,
      vendorName: 'فروشنده تست',
      amount: 4000000,
      source: 'bank',
      sourceId: bankId,
      fishNo: 'FI-9',
      date: DateTime.now(),
    );
    // مانده فروشنده: -6,500,000 + 4,000,000 = -2,500,000
    expect(await AccountingRepo.personBalance('supplier', vendorId), -2500000);
    final bank = (await AccountingRepo.bankAccounts()).first;
    expect(bank['balance'], 6000000);
    // فاکتور هنوز باز است (مانده 2.5M)
    final inv =
        (await db.query('purchase_invoices', where: 'id=?', whereArgs: [invId])).first;
    expect(inv['status'], 'open');
    expect(inv['paid'], 4000000);
  });

  test('دریافت از مشتری: همگامی payments + دفتر حساب', () async {
    final db = await Db.instance();
    final cid = await CustomerRepo.insert(Customer(name: 'مشتری حساب', phone: '0935'));
    await AccountingService.receiveFromCustomer(
      customerId: cid,
      customerName: 'مشتری حساب',
      amount: 800000,
      source: 'cashbox',
      sourceId: (await AccountingRepo.cashboxes()).first['id'] as int,
      fishNo: 'R-5',
      date: DateTime.now(),
    );
    expect(await AccountingRepo.personBalance('customer', cid), -800000,
        reason: 'دریافت خالص یعنی مشتری از ما طلبکار شده (مانده منفی)');
    // دریافت بدون سفارش ردیف payments نمی‌سازد (فقط account_ops + دفتر)
    final pays = await db.query('payments', limit: 5);
    expect(pays, isEmpty);
  });

  test('سود و زیان: درآمد − تخفیف − خسارت − بهای تمام‌شده + سهم کاربر', () async {
    final db = await Db.instance();
    final now = DateTime.now();
    final cid = await CustomerRepo.insert(Customer(name: 'خریدار PnL'));
    final did = await DeviceRepo.insert(Device(customerId: cid, model: 'X'));
    final tid = await TicketRepo.insert(Ticket(
      customerId: cid,
      deviceId: did,
      intakeDate: now,
      dueDate: now.add(const Duration(days: 2)),
      code: 'PnL-1',
    ));
    await db.insert('invoices', {
      'ticket_id': tid,
      'number': 'INV-PNL-1',
      'total': 3000000,
      'discount': 200000,
      'paid': 0,
      'remaining': 2800000,
      'issued_at': now.toIso8601String(),
      'cost': 1200000,
      'damage': 0,
      'kind': 'final',
      'status': 'active',
    });
    // بدهکار شدن مشتری
    await AccountingService.postSaleInvoice(
      customerId: cid,
      customerName: 'خریدار PnL',
      netAmount: 2800000,
      date: now,
      ticketId: tid,
      invoiceId: (await db.query('invoices', where: 'number=?',
              whereArgs: ['INV-PNL-1'], limit: 1))
          .first['id'] as int,
    );
    // این مشتری فقط همین فاکتور دارد (دریافت 800 هزار مشتری دیگری بود)
    expect(await AccountingRepo.personBalance('customer', cid), 2800000);
    final pnl = await AccountingService.profitLoss(now, now);
    expect(pnl['revenue'], greaterThanOrEqualTo(3000000));
    expect(pnl['discounts'], greaterThanOrEqualTo(200000));
    expect(pnl['cogs'], greaterThanOrEqualTo(1200000));
    final profit = (pnl['profit'] ?? 0) as int;
    expect(profit,
        (pnl['revenue'] as int) - (pnl['discounts'] as int) -
            (pnl['damages'] as int) - (pnl['cogs'] as int));
    // بدهکاران/بستانکاران
    final parties = await AccountingRepo.allParties();
    expect(parties.where((p) => ((p['balance'] ?? 0) as num).toInt() > 0), isNotEmpty);
    expect(parties.where((p) => ((p['balance'] ?? 0) as num).toInt() < 0), isNotEmpty);
  });

  test('برگشت عملیات: حذف دریافت → موجودی و دفتر برگردد', () async {
    final ops = await AccountingRepo.accountOps();
    final recv = ops.firstWhere((o) => o['kind'] == 'receive');
    final cbBefore = (await AccountingRepo.cashboxes()).first['balance'] as int;
    await AccountingService.reverseOp(recv);
    final cbAfter = (await AccountingRepo.cashboxes()).first['balance'] as int;
    expect(cbAfter, cbBefore - ((recv['amount'] ?? 0) as num).toInt(),
        reason: 'حذف دریافت باید موجودی صندوق را کم کند (برگشت)');
  });

  test('بک‌آپ شامل جداول حسابداری است (قاعده همیشگی)', () async {
    final path = await BackupService.manualBackup();
    final report = await BackupService.verifyBackup(path);
    expect(report.integrityOk, isTrue,
        reason: 'هشدارها: ${report.warnings.join(' | ')}');
    // جداول جدید باید در فایل بک‌آپ باشند و بازیابی کامل شود
    final restore = await BackupService.restoreBackup(path);
    expect(restore.tableCounts.containsKey('ledger'), isTrue,
        reason: 'جدول‌ها: ${restore.tableCounts} | هشدارها: ${restore.warnings.join(' | ')}');
    expect(restore.tableCounts.containsKey('purchase_invoices'), isTrue,
        reason: 'جدول‌ها: ${restore.tableCounts}');
    expect(restore.tableCounts.containsKey('account_ops'), isTrue,
        reason: 'جدول‌ها: ${restore.tableCounts}');
    expect(restore.tableCounts['purchase_invoices'], greaterThanOrEqualTo(1),
        reason: 'جدول‌ها: ${restore.tableCounts}');
  });
}
