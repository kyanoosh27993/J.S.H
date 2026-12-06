/// v3.6.1 — فاز ۲ مالی اتمیک (ROADMAP_36): گارد تست هر رفع
/// ─────────────────────────────────────────────────────────────
/// RT-001/FIN-002  تراکنشی شدن مسیرهای مالی — شکست میانی = برگشت کامل
/// RT-002          idempotency دوبار-زنی دسکتاپ با client_uuid
/// FIN-009         تخفیف فروش به دفتر پست می‌شود — سه نما سازگار
/// FIN-010         سقف دریافت — بیش از مانده فاکتور رد می‌شود
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late int cashId;
  const CU = 'cu-v361-'; // پیشوند client_uuidهای تست

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v361_fin');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    cashId = await AccountingRepo.addCashbox('صندوق گارد مالی', 1000000);
  });

  tearDownAll(() async {
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  Future<int> makeInvoiceWithTicket({
    int total = 500000,
    int discount = 0,
  }) async {
    final custId =
        await CustomerRepo.insert(Customer(name: 'مشتری مالی ۳۶۱'));
    final devId = await DeviceRepo.insert(Device(
        customerId: custId, model: 'گوشی مالی', category: 'موبایل'));
    final t = Ticket(
        code: 'RCP-FIN-${DateTime.now().millisecondsSinceEpoch}',
        customerId: custId,
        deviceId: devId,
        intakeDate: DateTime.now(),
        dueDate: DateTime.now().add(const Duration(days: 2)),
        dueTime: '10:00',
        defect: 'تست مالی',
        diagnosis: '',
        phoneState: '',
        estimateAmount: total,
        depositAmount: 0,
        status: 'intake',
        accessories: const [],
        termsAccepted: true,
        signaturePath: '');
    t.id = await TicketRepo.insert(t);
    await TicketItemRepo.insert(TicketItem(
        ticketId: t.id!, kind: 'service', description: 'خدمات', qty: 1,
        price: total));
    final invId = await InvoiceRepo.createFromTicket(
        ticket: t, kind: 'final', discount: discount);
    return invId;
  }

  group('RT-001/FIN-002 — اتمیک بودن مسیرهای مالی', () {
    test('خطای میانی در ثبت فاکتور خرید = برگشت کامل (بدون فاکتور بدون قلم)',
        () async {
      final db = await Db.instance();
      final invBefore = (await db.query('purchase_invoices')).length;
      final movesBefore = (await db.query('inventory_moves')).length;
      final ledgerBefore = (await db.query('ledger')).length;

      // قلم دوم name=null → نقض NOT NULL در purchase_items — بعد از ثبت فاکتور
      await expectLater(
        AccountingService.createPurchaseInvoice(
          number: 'PUR-ROLLBACK-1',
          vendorId: null,
          vendorName: 'فروشنده گارد',
          date: DateTime.now(),
          items: [
            {'name': 'قطعه سالم', 'qty': 2, 'unitCost': 50000},
            {'name': null, 'qty': 1, 'unitCost': 10000}, // شکست میانی
          ],
        ),
        throwsA(isA<Object>()),
      );

      // هیچ ردی از عملیات ناتمام نمانده باشد
      expect((await db.query('purchase_invoices')).length, invBefore,
          reason: 'فاکتور ناتمام باید برگشت بخورد');
      expect((await db.query('inventory_moves')).length, movesBefore,
          reason: 'گردش انبار ناتمام باید برگشت بخورد');
      expect((await db.query('purchase_items')).length, 0,
          reason: 'قلم ناتمام باید برگشت بخورد');
      expect((await db.query('ledger')).length, ledgerBefore,
          reason: 'دفتر فروشنده نباید پست شده باشد');
    });

    test('مسیر موفق با پرداخت اولیه — همه ردیف‌ها کامل و صندوق کم شده',
        () async {
      final db = await Db.instance();
      final cashBefore = ((await db.query('cashboxes',
                  where: 'id = ?', whereArgs: [cashId], limit: 1))
              .first['balance'] ?? 0) as int;
      final invId = await AccountingService.createPurchaseInvoice(
        number: 'PUR-OK-1',
        vendorId: null,
        vendorName: 'فروشنده موفق',
        date: DateTime.now(),
        items: [
          {'name': 'قطعه A', 'qty': 2, 'unitCost': 100000},
        ],
        initialPays: [
          {'amount': 50000, 'source': 'cashbox', 'sourceId': cashId},
        ],
      );
      final inv = (await db.query('purchase_invoices',
          where: 'id = ?', whereArgs: [invId], limit: 1)).first;
      expect('${inv['number']}', 'PUR-OK-1');
      // قلم + گردش انبار
      expect(
          (await db.query('purchase_items',
                  where: 'invoice_id = ?', whereArgs: [invId]))
              .length, 1);
      expect(
          (await db.query('inventory_moves',
                  where: "ref_kind='purchase' AND ref_id=?",
                  whereArgs: [invId]))
              .length, 1);
      // دفتر: بستانکاری فروشنده به کل − تخفیف
      final ledger = await db.query('ledger',
          where: "ref_kind='purchase' AND ref_id=? AND credit>0",
          whereArgs: [invId]);
      expect(ledger, isNotEmpty);
      // پرداخت اولیه: paid + عملیات صندوق
      expect((inv['paid'] ?? 0) as int, 50000);
      expect(
          (await db.query('account_ops',
                  where: "ref_kind='purchase' AND ref_id=? AND kind='pay'",
                  whereArgs: [invId]))
              .length, 1);
      final cashAfter = ((await db.query('cashboxes',
                  where: 'id = ?', whereArgs: [cashId], limit: 1))
              .first['balance'] ?? 0) as int;
      expect(cashBefore - cashAfter, 50000);
    });
  });

  group('RT-002 — idempotency دوبار-زنی', () {
    test('دریافت دوباره با همان client_uuid = یک عملیات واحد', () async {
      final invId = await makeInvoiceWithTicket(total: 300000);
      final db = await Db.instance();
      final cashBefore = ((await db.query('cashboxes',
                  where: 'id = ?', whereArgs: [cashId], limit: 1))
              .first['balance'] ?? 0) as int;

      final cu = '${CU}recv-1';
      final op1 = await AccountingService.receiveFromCustomer(
        customerId: null,
        customerName: 'مشتری دوبار-زنی',
        amount: 100000,
        source: 'cashbox',
        sourceId: cashId,
        fishNo: 'F-1',
        date: DateTime.now(),
        invoiceId: invId,
        clientUuid: cu,
      );
      // دوبار-زنی — همان client_uuid
      final op2 = await AccountingService.receiveFromCustomer(
        customerId: null,
        customerName: 'مشتری دوبار-زنی',
        amount: 100000,
        source: 'cashbox',
        sourceId: cashId,
        fishNo: 'F-1',
        date: DateTime.now(),
        invoiceId: invId,
        clientUuid: cu,
      );
      expect(op2, op1, reason: 'شناسه همان عملیات قبلی برگردانده می‌شود');
      expect(
          (await db.query('account_ops', where: 'client_uuid=?', whereArgs: [cu]))
              .length, 1,
          reason: 'فقط یک ردیف عملیات ثبت شده');
      final cashAfter = ((await db.query('cashboxes',
                  where: 'id = ?', whereArgs: [cashId], limit: 1))
              .first['balance'] ?? 0) as int;
      expect(cashAfter - cashBefore, 100000,
          reason: 'صندوق فقط یک‌بار افزایش یافته');
    });

    test('پرداخت دوباره به فروشنده با همان client_uuid = یک عملیات واحد',
        () async {
      final db = await Db.instance();
      final invId = await AccountingService.createPurchaseInvoice(
        number: 'PUR-DUP-1',
        vendorId: null,
        vendorName: 'فروشنده دوبار-زنی',
        date: DateTime.now(),
        items: [
          {'name': 'قطعه B', 'qty': 1, 'unitCost': 200000},
        ],
      );
      final cashBefore = ((await db.query('cashboxes',
                  where: 'id = ?', whereArgs: [cashId], limit: 1))
              .first['balance'] ?? 0) as int;
      final cu = '${CU}pay-1';
      await AccountingService.payPurchaseInvoice(
        invoiceId: invId,
        vendorId: null,
        vendorName: 'فروشنده دوبار-زنی',
        amount: 80000,
        source: 'cashbox',
        sourceId: cashId,
        fishNo: 'F-2',
        date: DateTime.now(),
        clientUuid: cu,
      );
      await AccountingService.payPurchaseInvoice(
        invoiceId: invId,
        vendorId: null,
        vendorName: 'فروشنده دوبار-زنی',
        amount: 80000,
        source: 'cashbox',
        sourceId: cashId,
        fishNo: 'F-2',
        date: DateTime.now(),
        clientUuid: cu,
      );
      final inv = (await db.query('purchase_invoices',
          where: 'id = ?', whereArgs: [invId], limit: 1)).first;
      expect((inv['paid'] ?? 0) as int, 80000,
          reason: 'paid فقط یک‌بار بالا رفته');
      expect(
          (await db.query('account_ops',
                  where: "client_uuid=? AND kind='pay'", whereArgs: [cu]))
              .length, 1);
      final cashAfter = ((await db.query('cashboxes',
                  where: 'id = ?', whereArgs: [cashId], limit: 1))
              .first['balance'] ?? 0) as int;
      expect(cashBefore - cashAfter, 80000,
          reason: 'صندوق فقط یک‌بار کم شده');
    });
  });

  group('FIN-010 — سقف دریافت', () {
    test('دریافت بیش از مانده فاکتور رد می‌شود و اثری نمی‌گذارد', () async {
      final invId = await makeInvoiceWithTicket(total: 250000);
      final db = await Db.instance();
      final cashBefore = ((await db.query('cashboxes',
                  where: 'id = ?', whereArgs: [cashId], limit: 1))
              .first['balance'] ?? 0) as int;
      final opsBefore = (await db.query('account_ops')).length;

      await expectLater(
        AccountingService.receiveFromCustomer(
          customerId: null,
          customerName: 'مشتری سقف',
          amount: 300000, // بیش از مانده ۲۵۰٬۰۰۰
          source: 'cashbox',
          sourceId: cashId,
          fishNo: 'F-3',
          date: DateTime.now(),
          invoiceId: invId,
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(
          (await db.query('account_ops')).length, opsBefore,
          reason: 'عملیات ردشده ثبت نمی‌شود');
      final cashAfter = ((await db.query('cashboxes',
                  where: 'id = ?', whereArgs: [cashId], limit: 1))
              .first['balance'] ?? 0) as int;
      expect(cashAfter, cashBefore, reason: 'صندوق دست‌نخورده');
    });
  });

  group('FIN-009 — تخفیف فروش به دفتر پست می‌شود', () {
    test('بدهکاری دفتر = خالص (کل − تخفیف) و با تغییر تخفیف sync می‌شود',
        () async {
      final invId = await makeInvoiceWithTicket(total: 500000, discount: 50000);
      final db = await Db.instance();
      final inv = (await db.query('invoices',
          where: 'id = ?', whereArgs: [invId], limit: 1)).first;
      expect('${inv['kind']}', 'final');

      // نما ۱ — فاکتور
      expect((inv['discount'] ?? 0) as int, 50000);
      // نما ۲ — دفتر حساب: بدهکاری باید ۴۵۰٬۰۰۰ باشد نه ۵۰۰٬۰۰۰
      final ledger = await db.query('ledger',
          where: "ref_kind='sale' AND ref_id=?", whereArgs: [invId], limit: 1);
      expect(ledger, isNotEmpty);
      expect((ledger.first['debit'] ?? 0) as int, 450000,
          reason: 'FIN-009 — دفتر باید خالص (کل − تخفیف) را ببیند');

      // تغییر تخفیف → دفتر هم sync می‌شود
      await InvoiceRepo.applyDiscount(invId, amount: 100000, recordApproval: false);
      final ledger2 = await db.query('ledger',
          where: "ref_kind='sale' AND ref_id=?", whereArgs: [invId], limit: 1);
      expect((ledger2.first['debit'] ?? 0) as int, 400000,
          reason: 'بدهکاری با تخفیف جدید sync شده');
      // نما ۳ — سازگاری: مانده فاکتور = بدهکاری دفتر − پرداختی
      final inv2 = (await db.query('invoices',
          where: 'id = ?', whereArgs: [invId], limit: 1)).first;
      expect((inv2['remaining'] ?? 0) as int, 400000);
      expect((ledger2.first['debit'] ?? 0) as int, (inv2['remaining'] ?? 0) as int);
    });
  });

  group('FIN-011 — حذف کامل با وارون مالی', () {
    test('حذف فاکتور پرداخت‌شده: صندوق برمی‌گردد، دفتر و ops پاک می‌شوند',
        () async {
      final invId = await makeInvoiceWithTicket(total: 300000);
      final db = await Db.instance();
      final inv = (await db.query('invoices',
          where: 'id = ?', whereArgs: [invId], limit: 1)).first;
      final tid = (inv['ticket_id'] ?? 0) as int;
      await AccountingService.receiveFromCustomer(
        customerId: null,
        customerName: 'مشتری حذف',
        amount: 200000,
        source: 'cashbox',
        sourceId: cashId,
        fishNo: 'F-DEL',
        date: DateTime.now(),
        ticketId: tid,
        invoiceId: invId,
      );
      final cashBefore = ((await db.query('cashboxes',
                  where: 'id = ?', whereArgs: [cashId], limit: 1))
              .first['balance'] ?? 0) as int;
      expect(
          (await db.query('account_ops',
                  where: "ref_kind='sale' AND ref_id=?", whereArgs: [invId]))
              .length, 1);

      // حذف کامل توسط مدیر
      final err = await InvoiceRepo.deleteFully(invId,
          actor: const AuthUser(
              id: 1, username: 'admin', displayName: 'مدیر', role: 'admin',
              isActive: true));
      expect(err, isNull, reason: 'خطا: $err');

      // وارون مالی کامل
      final cashAfter = ((await db.query('cashboxes',
                  where: 'id = ?', whereArgs: [cashId], limit: 1))
              .first['balance'] ?? 0) as int;
      expect(cashBefore - cashAfter, 200000,
          reason: 'FIN-011 — پول دریافتی به صندوق برگشته');
      expect(
          (await db.query('account_ops',
                  where: "ref_kind='sale' AND ref_id=?", whereArgs: [invId]))
              .length, 0,
          reason: 'عملیات صندوق حذف شده');
      expect(
          (await db.query('ledger',
                  where: "ref_kind='sale' AND ref_id=?", whereArgs: [invId]))
              .length, 0,
          reason: 'بدهکاری دفتر پاک شده');
      expect((await db.query('invoices', where: 'id = ?', whereArgs: [invId]))
          .length, 0);
      expect(
          (await db.query('payments', where: 'ticket_id = ?', whereArgs: [tid]))
              .length, 0);
    });
  });

  group('FIN-008 — برگشت عملیات فروش با مرجع درست', () {
    test('reverseOp پرداخت متصل را حذف می‌کند و paidSum صفر می‌شود', () async {
      final invId = await makeInvoiceWithTicket(total: 200000);
      final db = await Db.instance();
      final inv = (await db.query('invoices',
          where: 'id = ?', whereArgs: [invId], limit: 1)).first;
      final tid = (inv['ticket_id'] ?? 0) as int;
      final cashBefore = ((await db.query('cashboxes',
                  where: 'id = ?', whereArgs: [cashId], limit: 1))
              .first['balance'] ?? 0) as int;
      final opId = await AccountingService.receiveFromCustomer(
        customerId: null,
        customerName: 'مشتری برگشت op',
        amount: 150000,
        source: 'cashbox',
        sourceId: cashId,
        fishNo: 'F-R8',
        date: DateTime.now(),
        ticketId: tid,
        invoiceId: invId,
      );
      expect(await PaymentRepo.paidSum(tid), 150000);
      // برگشت عملیات — مسیر صفحهٔ صندوق
      final op = (await db.query('account_ops',
          where: 'id = ?', whereArgs: [opId], limit: 1)).first;
      await AccountingService.reverseOp(op);
      // FIN-008 — پایهٔ بازمحاسبهٔ صفحه: paidSum از پرداخت‌های باقی‌مانده
      expect(await PaymentRepo.paidSum(tid), 0,
          reason: 'پرداخت متصل به op حذف شده — بازمحاسبه کورکورانه نیست');
      final cashAfter = ((await db.query('cashboxes',
                  where: 'id = ?', whereArgs: [cashId], limit: 1))
              .first['balance'] ?? 0) as int;
      expect(cashAfter, cashBefore, reason: 'صندوق به مقدار اولیه برگشت');
    });
  });
}
