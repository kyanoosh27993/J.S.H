/// فاز ۱ پرامپت ممیزی 3.8.1 (PKG-P1) — گارد اتمیک‌سازی صدور فاکتور
/// مرجع: docs/v3/PROMPT_381_MASTER_FA.md «فاز یک» — ۱۷ تست اجباری
/// قواعد: تست صوری ممنوع — همه تست‌ها روی SQLite واقعی با Repository واقعی
/// اجرا می‌شوند. تزریق خطا با مکانیزم واقعی دیتابیس (Trigger + RAISE(ABORT))
/// انجام می‌شود، نه Mock.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

final DateTime _now = DateTime.now();
late int _custId;
int _seq = 0;

Future<int> _mkTicket({int estimate = 0}) async {
  final db = await Db.instance();
  _seq++;
  final devId = await db.insert('devices', {
    'customer_id': _custId,
    'model': 'دستگاه P1-$_seq',
    'serial': 'SN-P1-$_seq-${_now.microsecondsSinceEpoch % 100000}',
  });
  final t = Ticket(
    customerId: _custId,
    deviceId: devId,
    intakeDate: _now,
    dueDate: _now,
    code: 'RCP-P1-$_seq-${_now.microsecondsSinceEpoch % 1000000}',
    estimateAmount: estimate,
  );
  return await TicketRepo.insert(t);
}

Future<int> _mkServiceItem(int ticketId, int qty, int price,
    {String type = ''}) async {
  return await TicketItemRepo.insert(TicketItem(
    ticketId: ticketId,
    kind: 'service',
    description: 'اقلام P1-$ticketId',
    qty: qty,
    price: price,
    type: type,
  ));
}

Future<int> _mkPayment(int ticketId, int amount) async {
  return await PaymentRepo.insert(Payment(
    ticketId: ticketId,
    amount: amount,
    method: 'cashbox',
    kind: 'deposit',
  ));
}

Future<int> _ledgerDebitRows(int invoiceId) async {
  final db = await Db.instance();
  final rows = await db.query('ledger',
      where: "ref_kind='sale' AND ref_id=? AND debit>0",
      whereArgs: [invoiceId]);
  return rows.length;
}

Future<List<Map<String, Object?>>> _invoicesOf(
    int ticketId, String kind) async {
  final db = await Db.instance();
  return await db.query('invoices',
      where: 'ticket_id = ? AND kind = ?', whereArgs: [ticketId, kind]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_p1_atomic');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    final db = await Db.instance();
    _custId = await db.insert('customers', {
      'name': 'مشتری فاز ۱',
      'phone': '09120000001',
      'created_at': _now.toIso8601String(),
    });
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('PKG-P1 — صدور فاکتور اتمیک', () {
    test('۱) ایجاد پیش‌فاکتور', () async {
      final tid = await _mkTicket(estimate: 100000);
      await _mkServiceItem(tid, 1, 250000);
      final t = (await TicketRepo.byId(tid))!;
      final id = await InvoiceRepo.createFromTicket(ticket: t, kind: 'pre');
      expect(id, greaterThan(0));
      final invs = await _invoicesOf(tid, 'pre');
      expect(invs.length, 1);
      expect(invs.first['total'], 250000);
      expect(invs.first['status'], 'active');
      expect('${invs.first['number']}'.contains('-'), isTrue);
    });

    test('۲) ایجاد فاکتور قطعی + ردیف بدهکاری دفتر فروش', () async {
      final tid = await _mkTicket(estimate: 0);
      await _mkServiceItem(tid, 2, 80000);
      final t = (await TicketRepo.byId(tid))!;
      final id = await InvoiceRepo.createFromTicket(ticket: t, kind: 'final');
      final invs = await _invoicesOf(tid, 'final');
      expect(invs.length, 1);
      expect(invs.first['total'], 160000);
      expect(await _ledgerDebitRows(id), 1);
      final db = await Db.instance();
      final led = await db.query('ledger',
          where: "ref_kind='sale' AND ref_id=?", whereArgs: [id]);
      expect((led.first['debit'] ?? 0), 160000);
    });

    test('۳) به‌روزرسانی فاکتور موجود (نه ایجاد تکراری)', () async {
      final tid = await _mkTicket(estimate: 0);
      await _mkServiceItem(tid, 1, 50000);
      final t = (await TicketRepo.byId(tid))!;
      final id1 = await InvoiceRepo.createFromTicket(ticket: t, kind: 'pre');
      await _mkServiceItem(tid, 1, 70000); // جمع جدید: ۱۲۰٬۰۰۰
      final id2 = await InvoiceRepo.createFromTicket(ticket: t, kind: 'pre');
      expect(id2, id1); // همان سند به‌روز شد
      final invs = await _invoicesOf(tid, 'pre');
      expect(invs.length, 1);
      expect(invs.first['total'], 120000);
    });

    test('۴) دو درخواست هم‌زمان برای یک سفارش → فقط یک فاکتور', () async {
      final tid = await _mkTicket(estimate: 0);
      await _mkServiceItem(tid, 1, 90000);
      final t = (await TicketRepo.byId(tid))!;
      final results = await Future.wait([
        InvoiceRepo.createFromTicket(ticket: t, kind: 'final'),
        InvoiceRepo.createFromTicket(ticket: t, kind: 'final'),
      ]);
      expect(results.first, results.last); // هر دو به یک سند ختم شدند
      final invs = await _invoicesOf(tid, 'final');
      expect(invs.length, 1);
      expect(await _ledgerDebitRows(results.first), 1); // دفتر هم دوبله نیست
    });

    test('۵) دو درخواست هم‌زمان برای دو سفارش مختلف → دو سند مستقل', () async {
      final tidA = await _mkTicket(estimate: 0);
      await _mkServiceItem(tidA, 1, 30000);
      final tidB = await _mkTicket(estimate: 0);
      await _mkServiceItem(tidB, 1, 40000);
      final tA = (await TicketRepo.byId(tidA))!;
      final tB = (await TicketRepo.byId(tidB))!;
      final ids = await Future.wait([
        InvoiceRepo.createFromTicket(ticket: tA, kind: 'final'),
        InvoiceRepo.createFromTicket(ticket: tB, kind: 'final'),
      ]);
      expect(ids.first, isNot(equals(ids.last)));
      expect(await _invoicesOf(tidA, 'final').then((v) => v.length), 1);
      expect(await _invoicesOf(tidB, 'final').then((v) => v.length), 1);
      // شماره‌های یکتا
      final db = await Db.instance();
      final na = await db.query('invoices',
          columns: ['number'], where: 'id=?', whereArgs: [ids.first]);
      final nb = await db.query('invoices',
          columns: ['number'], where: 'id=?', whereArgs: [ids.last]);
      expect(na.first['number'], isNot(equals(nb.first['number'])));
    });

    test('۶) خطا هنگام درج دفتر حساب → Rollback کامل', () async {
      final tid = await _mkTicket(estimate: 0);
      await _mkServiceItem(tid, 1, 60000);
      final t = (await TicketRepo.byId(tid))!;
      final db = await Db.instance();
      // مکانیزم واقعی شکست: تریگر دیتابیسی
      await db.execute(
          "CREATE TRIGGER trg_p1_fail_ledger BEFORE INSERT ON ledger "
          "WHEN NEW.ref_kind='sale' BEGIN SELECT RAISE(ABORT, 'تست فاز ۱ — شکست درج دفتر'); END");
      try {
        await InvoiceRepo.createFromTicket(ticket: t, kind: 'final');
        fail('باید شکست می‌خورد');
      } catch (e) {
        expect('$e', contains('شکست درج دفتر'));
      }
      // اثبات Rollback: نه فاکتور نه ردیفی از این سفارش باقی نمانده باشد
      final invs = await _invoicesOf(tid, 'final');
      expect(invs, isEmpty);
      final saleRows = await db.query('ledger',
          where:
              "ref_kind='sale' AND ref_id IN (SELECT id FROM invoices WHERE ticket_id=?)",
          whereArgs: [tid]);
      expect(saleRows, isEmpty);
      await db.execute('DROP TRIGGER trg_p1_fail_ledger');
    });

    test('۷) خطا هنگام به‌روزرسانی فاکتور → سند اصلی دست‌نخورده', () async {
      final tid = await _mkTicket(estimate: 0);
      await _mkServiceItem(tid, 1, 45000);
      final t = (await TicketRepo.byId(tid))!;
      final id = await InvoiceRepo.createFromTicket(ticket: t, kind: 'pre');
      final db = await Db.instance();
      final before = await db.query('invoices', where: 'id=?', whereArgs: [id]);
      await db
          .execute("CREATE TRIGGER trg_p1_fail_upd BEFORE UPDATE ON invoices "
              "BEGIN SELECT RAISE(ABORT, 'تست فاز ۱ — شکست به‌روزرسانی'); END");
      try {
        await _mkServiceItem(tid, 1, 20000);
        await InvoiceRepo.createFromTicket(ticket: t, kind: 'pre');
        fail('باید شکست می‌خورد');
      } catch (e) {
        expect('$e', contains('شکست به‌روزرسانی'));
      }
      await db.execute('DROP TRIGGER trg_p1_fail_upd');
      final after = await db.query('invoices', where: 'id=?', whereArgs: [id]);
      expect(after.first['total'], before.first['total']); // ۴۵٬۰۰۰ حفظ شد
      expect(after.first['total'], 45000);
    });

    test('۸) خطا هنگام خواندن پرداخت → Rollback', () async {
      final tid = await _mkTicket(estimate: 0);
      await _mkServiceItem(tid, 1, 70000);
      final t = (await TicketRepo.byId(tid))!;
      final db = await Db.instance();
      await db.execute('ALTER TABLE payments RENAME TO payments_p1_test');
      try {
        await InvoiceRepo.createFromTicket(ticket: t, kind: 'pre');
        fail('باید شکست می‌خورد');
      } catch (_) {
        // خواندن پرداخت شکست خورد — قابل قبول (no such table)
      }
      await db.execute('ALTER TABLE payments_p1_test RENAME TO payments');
      expect(await _invoicesOf(tid, 'pre'), isEmpty); // نیمه‌کاره نماند
    });

    test('۹) مبلغ پرداختی صفر', () async {
      final tid = await _mkTicket(estimate: 0);
      await _mkServiceItem(tid, 1, 120000);
      final t = (await TicketRepo.byId(tid))!;
      final id = await InvoiceRepo.createFromTicket(ticket: t, kind: 'pre');
      final invs = await _invoicesOf(tid, 'pre');
      expect(invs.first['paid'], 0);
      expect(invs.first['remaining'], 120000);
      expect(InvoiceRepo.remainingOfRow(invs.first), 120000);
      expect(id, greaterThan(0));
    });

    test('۱۰) پرداخت کامل → مانده صفر', () async {
      final tid = await _mkTicket(estimate: 0);
      await _mkServiceItem(tid, 1, 150000);
      await _mkPayment(tid, 150000);
      final t = (await TicketRepo.byId(tid))!;
      await InvoiceRepo.createFromTicket(ticket: t, kind: 'pre');
      final invs = await _invoicesOf(tid, 'pre');
      expect(invs.first['paid'], 150000);
      expect(invs.first['remaining'], 0);
    });

    test('۱۱) تخفیف صفر', () async {
      final tid = await _mkTicket(estimate: 0);
      await _mkServiceItem(tid, 1, 100000);
      final t = (await TicketRepo.byId(tid))!;
      await InvoiceRepo.createFromTicket(ticket: t, kind: 'pre', discount: 0);
      final invs = await _invoicesOf(tid, 'pre');
      expect(invs.first['discount'], 0);
      expect(invs.first['remaining'], 100000);
    });

    test('۱۲) تخفیف کامل → مانده صفر', () async {
      final tid = await _mkTicket(estimate: 0);
      await _mkServiceItem(tid, 1, 100000);
      await _mkPayment(tid, 0);
      final t = (await TicketRepo.byId(tid))!;
      await InvoiceRepo.createFromTicket(
          ticket: t, kind: 'pre', discount: 100000);
      final invs = await _invoicesOf(tid, 'pre');
      expect(invs.first['discount'], 100000);
      expect(invs.first['remaining'], 0);
    });

    test('۱۳) پرداخت بیشتر از مبلغ قابل پرداخت → مانده منفی ثبت و گزارش می‌شود',
        () async {
      final tid = await _mkTicket(estimate: 0);
      await _mkServiceItem(tid, 1, 100000);
      await _mkPayment(tid, 130000); // ۳۰٬۰۰۰ بیش از جمع
      final t = (await TicketRepo.byId(tid))!;
      await InvoiceRepo.createFromTicket(ticket: t, kind: 'pre');
      final invs = await _invoicesOf(tid, 'pre');
      // رفتار مستند: مانده منفی = اعتبار مشتری (حذف یا صفرکردن خودکار ممنوع)
      expect(invs.first['remaining'], -30000);
      expect(InvoiceRepo.remainingOfRow(invs.first), -30000);
    });

    test('۱۴) سفارش دارای قلم خسارت → خسارت از جمع فروش کنار می‌ماند',
        () async {
      final tid = await _mkTicket(estimate: 0);
      await _mkServiceItem(tid, 1, 90000);
      await _mkServiceItem(tid, 1, 50000, type: 'damage'); // اطلاعاتی
      final t = (await TicketRepo.byId(tid))!;
      await InvoiceRepo.createFromTicket(ticket: t, kind: 'pre');
      final invs = await _invoicesOf(tid, 'pre');
      expect(invs.first['total'], 90000); // ۵۰٬۰۰۰ خسارت حساب نشد
    });

    test('۱۵) سفارش دارای برگشت از فروش → مانده با فرمول فاز ۲', () async {
      final tid = await _mkTicket(estimate: 0);
      await _mkServiceItem(tid, 1, 200000);
      await _mkPayment(tid, 200000);
      final t = (await TicketRepo.byId(tid))!;
      final id = await InvoiceRepo.createFromTicket(ticket: t, kind: 'final');
      // شبیه‌سازی برگشت ثبت‌شده (ستون‌های returned/refunded)
      final db = await Db.instance();
      await db.update('invoices', {'returned': 50000, 'refunded': 50000},
          where: 'id=?', whereArgs: [id]);
      await _mkServiceItem(tid, 1, 30000);
      await InvoiceRepo.createFromTicket(ticket: t, kind: 'final');
      final invs = await _invoicesOf(tid, 'final');
      // (۲۳۰٬۰۰۰ − ۰ − ۵۰٬۰۰۰) − (۲۰۰٬۰۰۰ − ۵۰٬۰۰۰) = ۳۰٬۰۰۰
      expect(invs.first['remaining'], 30000);
    });

    test('۱۶) عدم ایجاد ردیف ledger تکراری در صدور دوباره', () async {
      final tid = await _mkTicket(estimate: 0);
      await _mkServiceItem(tid, 1, 100000);
      final t = (await TicketRepo.byId(tid))!;
      final id = await InvoiceRepo.createFromTicket(ticket: t, kind: 'final');
      expect(await _ledgerDebitRows(id), 1);
      await _mkServiceItem(tid, 1, 20000);
      await InvoiceRepo.createFromTicket(ticket: t, kind: 'final');
      expect(await _ledgerDebitRows(id), 1); // همچنان تک‌ردیف
      final db = await Db.instance();
      final led = await db.query('ledger',
          where: "ref_kind='sale' AND ref_id=? AND debit>0", whereArgs: [id]);
      expect(led.first['debit'], 120000); // مبلغ sync شد (۱۲۰٬۰۰۰)
    });

    test(
        '۱۷) Rollback کامل پس از خطای میانی — فاکتور/دفتر/وابستگان نیمه‌کاره نه',
        () async {
      final tid = await _mkTicket(estimate: 0);
      await _mkServiceItem(tid, 1, 80000);
      final t = (await TicketRepo.byId(tid))!;
      final db = await Db.instance();
      final invCountBefore =
          (await db.query('invoices', columns: ['id'])).length;
      final ledCountBefore = (await db.query('ledger', columns: ['id'])).length;
      await db.execute("CREATE TRIGGER trg_p1_fail_mid BEFORE INSERT ON ledger "
          "WHEN NEW.ref_kind='sale' BEGIN SELECT RAISE(ABORT, 'شکست میانی ۱۷'); END");
      try {
        await InvoiceRepo.createFromTicket(ticket: t, kind: 'final');
        fail('باید شکست می‌خورد');
      } catch (e) {
        expect('$e', contains('شکست میانی ۱۷'));
      }
      await db.execute('DROP TRIGGER trg_p1_fail_mid');
      final invCountAfter =
          (await db.query('invoices', columns: ['id'])).length;
      final ledCountAfter = (await db.query('ledger', columns: ['id'])).length;
      expect(invCountAfter, invCountBefore); // هیچ فاکتور جدیدی ثبت نشد
      expect(ledCountAfter, ledCountBefore); // هیچ ردیف دفتری ثبت نشد
    });

    test('قید مالی: kind نامعتبر و تخفیف منفی رد می‌شوند', () async {
      final tid = await _mkTicket(estimate: 0);
      final t = (await TicketRepo.byId(tid))!;
      expect(() => InvoiceRepo.createFromTicket(ticket: t, kind: 'invalid'),
          throwsArgumentError);
      expect(
          () => InvoiceRepo.createFromTicket(
              ticket: t, kind: 'pre', discount: -5),
          throwsArgumentError);
    });

    test('مهاجرت PKG-P1: تکراری فعال قدیمی → superseded + ایندکس یکتا',
        () async {
      final db = await Db.instance();
      // شبیه‌سازی داده قدیم: ایندکس را می‌سپاریم، دو سند فعال تکراری می‌سازیم
      // و همان تابع مهاجرت واقعی Db را روی همین بانک اجرا می‌کنیم
      await db.execute('DROP INDEX IF EXISTS idx_invoices_ticket_kind');
      final tid = await _mkTicket(estimate: 0);
      await db.insert('invoices', {
        'ticket_id': tid,
        'number': '99990101-9001',
        'total': 1000,
        'discount': 0,
        'paid': 0,
        'remaining': 1000,
        'issued_at': _now.toIso8601String(),
        'pdf_path': '',
        'kind': 'pre',
        'status': 'active',
        'cancelled_at': '',
        'cancel_reason': '',
        'note': '',
        'cost': 0,
        'damage': 0,
        'profit_note': '',
        'updated_at': _now.toIso8601String(),
      });
      await db.insert('invoices', {
        'ticket_id': tid,
        'number': '99990101-9002',
        'total': 2000,
        'discount': 0,
        'paid': 0,
        'remaining': 2000,
        'issued_at': _now.toIso8601String(),
        'pdf_path': '',
        'kind': 'pre',
        'status': 'active',
        'cancelled_at': '',
        'cancel_reason': '',
        'note': '',
        'cost': 0,
        'damage': 0,
        'profit_note': '',
        'updated_at': _now.toIso8601String(),
      });
      // اجرای تابع مهاجرت واقعی (همان که در هر اجرای برنامه صدا زده می‌شود)
      await Db.migrateInvoiceUniqueness(db);
      final all =
          await db.query('invoices', where: 'ticket_id=?', whereArgs: [tid]);
      // هیچ سندی حذف نشده — هر دو ردیف حفظ شده‌اند (قانون ۲)
      expect(all.length, 2);
      final actives =
          all.where((r) => (r['status'] ?? '') == 'active').toList();
      final superseded =
          all.where((r) => (r['status'] ?? '') == 'superseded').toList();
      expect(actives.length, 1); // فقط مرجع (جدیدترین) فعال ماند
      expect(
          superseded.length, 1); // تکراری قدیمی‌تر با ابطال مهاجرتی غیرفعال شد
      expect('${superseded.first['cancel_reason']}', contains('PKG-P1'));
      // ایندکس یکتای پارشیال بازساخته شد و واقعاً جلوی تکراری فعال را می‌گیرد
      final idxRows = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='index' AND name='idx_invoices_ticket_kind'");
      expect(idxRows, isNotEmpty);
      try {
        await db.insert('invoices', {
          'ticket_id': tid,
          'number': '99990101-9003',
          'total': 3000,
          'discount': 0,
          'paid': 0,
          'remaining': 3000,
          'issued_at': _now.toIso8601String(),
          'pdf_path': '',
          'kind': 'pre',
          'status': 'active',
          'cancelled_at': '',
          'cancel_reason': '',
          'note': '',
          'cost': 0,
          'damage': 0,
          'profit_note': '',
          'updated_at': _now.toIso8601String(),
        });
        fail('ایندکس یکتا باید درج سند فعال تکراری را رد می‌کرد');
      } catch (e) {
        expect('$e', contains('UNIQUE'));
      }
      // اما سند ابطالی برای همان (سفارش، نوع) مجاز است — تاریخ از بین نمی‌رود
      await db.insert('invoices', {
        'ticket_id': tid,
        'number': '99990101-9004',
        'total': 4000,
        'discount': 0,
        'paid': 0,
        'remaining': 4000,
        'issued_at': _now.toIso8601String(),
        'pdf_path': '',
        'kind': 'pre',
        'status': 'cancelled',
        'cancelled_at': _now.toIso8601String(),
        'cancel_reason': 'تست پارشیال بودن ایندکس',
        'note': '',
        'cost': 0,
        'damage': 0,
        'profit_note': '',
        'updated_at': _now.toIso8601String(),
      });
    });
  });
}
