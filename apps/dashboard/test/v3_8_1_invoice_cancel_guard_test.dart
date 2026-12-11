/// فاز ۲ پرامپت ممیزی 3.8.1 (PKG-P2) — گارد ابطال اتمیک/ایدمپوتنت فاکتور
/// مرجع: docs/v3/PROMPT_381_MASTER_FA.md «فاز دو» — ۱۵ تست اجباری
/// قواعد: همه تست‌ها روی SQLite واقعی با Repository واقعی؛ تزریق خطا با
/// مکانیزم واقعی دیتابیس (Trigger + RAISE(ABORT))، نه Mock.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/warehouse_report_service.dart';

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
late int _whId;

Future<int> _mkTicket({int estimate = 0}) async {
  final db = await Db.instance();
  _seq++;
  final devId = await db.insert('devices', {
    'customer_id': _custId,
    'model': 'دستگاه P2-$_seq',
    'serial': 'SN-P2-$_seq-${_now.microsecondsSinceEpoch % 100000}',
  });
  final t = Ticket(
    customerId: _custId,
    deviceId: devId,
    intakeDate: _now,
    dueDate: _now,
    code: 'RCP-P2-$_seq-${_now.microsecondsSinceEpoch % 1000000}',
    estimateAmount: estimate,
  );
  return await TicketRepo.insert(t);
}

Future<int> _mkPart(String name, int qty) async {
  final db = await Db.instance();
  return await db.insert('parts', {
    'name': name,
    'qty': qty,
    'sell_price': 10000,
    'buy_price': 5000,
  });
}

/// گردش ورود اولیه به انبار + خروج فروش سفارش — قرارداد بند ۲۱
Future<int> _mkSaleOutMove(int ticketId, int partId, int qty,
    {int isDeleted = 0}) async {
  final db = await Db.instance();
  final inId = await db.insert('inventory_moves', {
    'warehouse_id': _whId,
    'kind': 'in',
    'part_id': partId,
    'item_name': 'ورود اولیه',
    'qty': qty * 2,
    'date': _now.toIso8601String(),
    'ref_kind': 'init',
    'note': '',
    'is_deleted': 0,
  });
  await WarehouseReportService.recalcPartQty(db, partId);
  final outId = await db.insert('inventory_moves', {
    'warehouse_id': _whId,
    'kind': 'out',
    'part_id': partId,
    'item_name': 'خروج فروش',
    'qty': qty,
    'date': _now.toIso8601String(),
    'ref_kind': 'sale',
    'ref_id': ticketId,
    'note': '',
    'user_id': 0,
    'is_deleted': isDeleted,
  });
  await WarehouseReportService.recalcPartQty(db, partId);
  return outId;
}

Future<int> _mkFinalInvoice(int ticketId, int qty, int price,
    {int discount = 0}) async {
  final db = await Db.instance();
  await TicketItemRepo.insert(TicketItem(
    ticketId: ticketId,
    kind: 'part',
    description: 'قطعه فاز ۲',
    qty: qty,
    price: price,
  ));
  final t = (await TicketRepo.byId(ticketId))!;
  return await InvoiceRepo.createFromTicket(
      ticket: t, kind: 'final', discount: discount);
}

Future<int> _partQty(int partId) async {
  final db = await Db.instance();
  final r = await db.query('parts',
      columns: ['qty'], where: 'id=?', whereArgs: [partId], limit: 1);
  return ((r.first['qty'] ?? 0) as num).toInt();
}

Future<int> _cancelLedgerRows(int invoiceId) async {
  final db = await Db.instance();
  final rows = await db.query('ledger',
      where: "ref_kind='sale_cancel' AND ref_id=?", whereArgs: [invoiceId]);
  return rows.length;
}

Future<int> _saleLedgerRows(int invoiceId) async {
  final db = await Db.instance();
  final rows = await db.query('ledger',
      where: "ref_kind='sale' AND ref_id=? AND debit>0",
      whereArgs: [invoiceId]);
  return rows.length;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_p2_cancel');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    final db = await Db.instance();
    _custId = await db.insert('customers', {
      'name': 'مشتری فاز ۲',
      'phone': '09120000002',
      'created_at': _now.toIso8601String(),
    });
    _whId =
        await db.insert('warehouses', {'name': 'انبار P2', 'kind': 'central'});
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('PKG-P2 — ابطال اتمیک/ایدمپوتنت', () {
    test('۱) ابطال فاکتور دارای خروج انبار — موجودی برمی‌گردد', () async {
      final tid = await _mkTicket();
      final part = await _mkPart('قطعه ۱', 0);
      await _mkSaleOutMove(tid, part, 3);
      final invId = await _mkFinalInvoice(tid, 3, 20000);
      expect(await _partQty(part), 3); // ورود ۶ − خروج ۳
      final db = await Db.instance();
      await db.update('invoices', {'status': 'active'},
          where: 'id=?', whereArgs: [invId]);
      expect(await InvoiceRepo.cancel(invId, 'خطای ثبت'), isTrue);
      expect(await _partQty(part), 6); // برگشت کامل به انبار
      final inv = await db.query('invoices', where: 'id=?', whereArgs: [invId]);
      expect(inv.first['status'], 'cancelled');
      expect(await _cancelLedgerRows(invId), 1); // وارون دفتر
    });

    test('۲) ابطال فاکتور بدون خروج انبار — فقط وارون دفتر', () async {
      final tid = await _mkTicket();
      final invId = await _mkFinalInvoice(tid, 2, 50000);
      expect(await InvoiceRepo.cancel(invId, 'انصراف مشتری'), isTrue);
      expect(await _cancelLedgerRows(invId), 1);
      final db = await Db.instance();
      // هیچ گردش معکوس انباری برای سفارش این تست ساخته نشده (سینگلتون DB —
      // کوئری باید به سفارش این تست محدود شود، نه کل بانک)
      final revs = await db.query('inventory_moves',
          where: "kind='in' AND reverse_of != '' AND ref_id = ?",
          whereArgs: [tid]);
      expect(revs, isEmpty);
    });

    test('۳) ابطال فاکتور چند قلمی — همه اقلام به انبار برمی‌گردند', () async {
      final tid = await _mkTicket();
      final p1 = await _mkPart('قطعه ۳-الف', 0);
      final p2 = await _mkPart('قطعه ۳-ب', 0);
      await _mkSaleOutMove(tid, p1, 2);
      await _mkSaleOutMove(tid, p2, 1);
      final db = await Db.instance();
      await TicketItemRepo.insert(TicketItem(
          ticketId: tid,
          kind: 'part',
          description: 'الف',
          qty: 2,
          price: 10000));
      await TicketItemRepo.insert(TicketItem(
          ticketId: tid, kind: 'part', description: 'ب', qty: 1, price: 30000));
      final t = (await TicketRepo.byId(tid))!;
      final invId =
          await InvoiceRepo.createFromTicket(ticket: t, kind: 'final');
      expect(await InvoiceRepo.cancel(invId, 'دو قلمی'), isTrue);
      expect(await _partQty(p1), 4);
      expect(await _partQty(p2), 2);
    });

    test('۴) ابطال فاکتور با چند ردیف دفتر — همه معکوس می‌شوند', () async {
      final tid = await _mkTicket();
      final invId = await _mkFinalInvoice(tid, 1, 40000);
      final db = await Db.instance();
      // ردیف دفتر دوم مرتبط با همان فاکتور (نمونه داده قدیمی)
      await db.insert('ledger', {
        'party_type': 'customer',
        'party_id': _custId,
        'party_name': 'مشتری فاز ۲',
        'date': _now.toIso8601String(),
        'debit': 5000,
        'credit': 0,
        'description': 'هزینه ارسال — فاکتور فروش',
        'ref_kind': 'sale',
        'ref_id': invId,
        'created_at': _now.toIso8601String(),
      });
      expect(await _saleLedgerRows(invId), 2);
      expect(await InvoiceRepo.cancel(invId, 'دو ردیفی'), isTrue);
      expect(await _cancelLedgerRows(invId), 2); // هر دو معکوس
    });

    test('۵) فراخوانی دوباره cancel — بدون سند معکوس جدید', () async {
      final tid = await _mkTicket();
      final part = await _mkPart('قطعه ۵', 0);
      await _mkSaleOutMove(tid, part, 1);
      final invId = await _mkFinalInvoice(tid, 1, 10000);
      expect(await InvoiceRepo.cancel(invId, 'اول'), isTrue);
      final qtyAfterFirst = await _partQty(part);
      expect(await InvoiceRepo.cancel(invId, 'دوم'), isFalse); // قبلاً ابطالی
      expect(await _partQty(part), qtyAfterFirst); // موجودی دست نخورد
      expect(await _cancelLedgerRows(invId), 1); // فقط یک وارون
    });

    test('۶) دو درخواست هم‌زمان cancel — دقیقا یک برگشت', () async {
      final tid = await _mkTicket();
      final part = await _mkPart('قطعه ۶', 0);
      await _mkSaleOutMove(tid, part, 2);
      final invId = await _mkFinalInvoice(tid, 2, 12000);
      final results = await Future.wait([
        InvoiceRepo.cancel(invId, 'هم‌زمان A'),
        InvoiceRepo.cancel(invId, 'هم‌زمان B'),
      ]);
      // دقیقا یکی true و دیگری false — بدون سند معکوس تکراری
      expect(results.where((v) => v).length, 1);
      expect(await _partQty(part), 4); // ورود ۴ − خروج ۲ + برگشت ۲ فقط یک‌بار
      expect(await _cancelLedgerRows(invId), 1);
    });

    test('۷) خطا هنگام درج گردش معکوس → Rollback کامل (وضعیت هم)', () async {
      final tid = await _mkTicket();
      final part = await _mkPart('قطعه ۷', 0);
      await _mkSaleOutMove(tid, part, 1);
      final invId = await _mkFinalInvoice(tid, 1, 9000);
      final db = await Db.instance();
      await db.execute(
          "CREATE TRIGGER trg_p2_fail_move BEFORE INSERT ON inventory_moves "
          "WHEN NEW.kind='in' AND NEW.reverse_of != '' BEGIN SELECT RAISE(ABORT, 'تست فاز ۲ — شکست گردش معکوس'); END");
      try {
        await InvoiceRepo.cancel(invId, 'با خطا');
        fail('باید شکست می‌خورد');
      } catch (e) {
        expect('$e', contains('شکست گردش معکوس'));
      }
      await db.execute('DROP TRIGGER trg_p2_fail_move');
      // اثبات Rollback: وضعیت فاکتور و موجودی هر دو برگشته به حالت قبل
      final inv = await db.query('invoices', where: 'id=?', whereArgs: [invId]);
      expect(inv.first['status'], isNot('cancelled'));
      expect(await _partQty(part), 1); // ورود ۲ − خروج ۱ (برگشتی رول‌بک شد)
      expect(await _cancelLedgerRows(invId), 0);
    });

    test('۸) خطا هنگام درج ردیف معکوس دفتر → Rollback کامل', () async {
      final tid = await _mkTicket();
      final part = await _mkPart('قطعه ۸', 0);
      await _mkSaleOutMove(tid, part, 1);
      final invId = await _mkFinalInvoice(tid, 1, 8000);
      final db = await Db.instance();
      await db.execute(
          "CREATE TRIGGER trg_p2_fail_ledger BEFORE INSERT ON ledger "
          "WHEN NEW.ref_kind='sale_cancel' BEGIN SELECT RAISE(ABORT, 'تست فاز ۲ — شکست دفتر معکوس'); END");
      try {
        await InvoiceRepo.cancel(invId, 'با خطا دفتر');
        fail('باید شکست می‌خورد');
      } catch (e) {
        expect('$e', contains('شکست دفتر معکوس'));
      }
      await db.execute('DROP TRIGGER trg_p2_fail_ledger');
      final inv = await db.query('invoices', where: 'id=?', whereArgs: [invId]);
      expect(inv.first['status'], isNot('cancelled'));
      expect(await _partQty(part), 1);
      // گردش معکوس انبار هم رول‌بک شده (نیمه‌کاره ممنوع) — محدود به این سفارش
      final revMoves = await db.query('inventory_moves',
          where: "reverse_of != '' AND ref_id = ?", whereArgs: [tid]);
      expect(revMoves, isEmpty);
    });

    test('۹) خطا هنگام به‌روزرسانی موجودی → Rollback', () async {
      final tid = await _mkTicket();
      final part = await _mkPart('قطعه ۹', 0);
      await _mkSaleOutMove(tid, part, 1);
      final invId = await _mkFinalInvoice(tid, 1, 7000);
      final db = await Db.instance();
      await db.execute("CREATE TRIGGER trg_p2_fail_qty BEFORE UPDATE ON parts "
          "BEGIN SELECT RAISE(ABORT, 'تست فاز ۲ — شکست موجودی'); END");
      try {
        await InvoiceRepo.cancel(invId, 'با خطا موجودی');
        fail('باید شکست می‌خورد');
      } catch (e) {
        expect('$e', contains('شکست موجودی'));
      }
      await db.execute('DROP TRIGGER trg_p2_fail_qty');
      final inv = await db.query('invoices', where: 'id=?', whereArgs: [invId]);
      expect(inv.first['status'], isNot('cancelled'));
    });

    test('۱۰) ابطال سند غایب → نتیجه مشخص false', () async {
      expect(await InvoiceRepo.cancel(99999999, 'غایب'), isFalse);
    });

    test('۱۱) پس از ابطال دوم هیچ گردش جدیدی ساخته نمی‌شود', () async {
      final tid = await _mkTicket();
      final part = await _mkPart('قطعه ۱۱', 0);
      await _mkSaleOutMove(tid, part, 2);
      final invId = await _mkFinalInvoice(tid, 2, 6000);
      final db = await Db.instance();
      expect(await InvoiceRepo.cancel(invId, 'اول'), isTrue);
      final movesBefore =
          (await db.query('inventory_moves', columns: ['id'])).length;
      final ledBefore = (await db.query('ledger', columns: ['id'])).length;
      await InvoiceRepo.cancel(invId, 'دوم');
      await InvoiceRepo.cancel(invId, 'سوم');
      expect((await db.query('inventory_moves', columns: ['id'])).length,
          movesBefore);
      expect((await db.query('ledger', columns: ['id'])).length, ledBefore);
    });

    test('۱۲) مانده حساب مشتری پس از ابطال — دفتر متوازن', () async {
      final tid = await _mkTicket();
      final invId = await _mkFinalInvoice(tid, 1, 50000);
      final db = await Db.instance();
      final debits = await db.rawQuery(
          "SELECT COALESCE(SUM(debit),0) d, COALESCE(SUM(credit),0) c FROM ledger WHERE party_type='customer' AND party_id=?",
          [_custId]);
      expect(await InvoiceRepo.cancel(invId, 'تسویه نشد'), isTrue);
      final after = await db.rawQuery(
          "SELECT COALESCE(SUM(debit),0) d, COALESCE(SUM(credit),0) c FROM ledger WHERE party_type='customer' AND party_id=?",
          [_custId]);
      final d0 = ((debits.first['d'] ?? 0) as num).toInt();
      final c0 = ((debits.first['c'] ?? 0) as num).toInt();
      final d1 = ((after.first['d'] ?? 0) as num).toInt();
      final c1 = ((after.first['c'] ?? 0) as num).toInt();
      // جمع بدهکاری ثابت می‌ماند (سند اصلی حفظ)؛ ستون credit با وارون رشد می‌کند
      expect(d1, d0);
      expect(c1, c0 + 50000);
      // مانده خالص مشتری دقیقا به اندازه فاکتور ابطالی کم شد (دفتر متوازن)
      expect((d1 - c1), (d0 - c0) - 50000);
    });

    test('۱۳) موجودی کالا پس از ابطال با گردش حذف‌شده — دوباره‌شماری نمی‌شود',
        () async {
      final tid = await _mkTicket();
      final part = await _mkPart('قطعه ۱۳', 0);
      // خروج با is_deleted=1 (حذف نرم قلم — PROD-002): نباید برگشت بخورد
      await _mkSaleOutMove(tid, part, 2, isDeleted: 1);
      final invId = await _mkFinalInvoice(tid, 2, 11000);
      expect(await InvoiceRepo.cancel(invId, 'قلم حذف‌شده'), isTrue);
      expect(
          await _partQty(part), 4); // فقط ورود ۴ — خروج حذف‌شده وارون نمی‌شود
    });

    test(
        '۱۴) بازگردانی از ابطال — وارونِ وارون‌ها (FIN-004/R10): اثر مالی/انباری برمی‌گردد، دوبله ممنوع',
        () async {
      final tid = await _mkTicket();
      final part = await _mkPart('قطعه ۱۴', 0);
      await _mkSaleOutMove(tid, part, 1);
      final invId = await _mkFinalInvoice(tid, 1, 13000);
      final db = await Db.instance();
      expect(await InvoiceRepo.cancel(invId, 'اول'), isTrue);
      expect(await _partQty(part), 2); // ورود ۲ − خروج ۱ + برگشت ۱
      // مانده مشتری پس از ابطال: اثر فاکتور صفر شده است
      Future<int> net() async {
        final r = await db.rawQuery(
            "SELECT COALESCE(SUM(debit),0) d, COALESCE(SUM(credit),0) c FROM ledger WHERE party_type='customer' AND party_id=?",
            [_custId]);
        return ((r.first['d'] ?? 0) as num).toInt() -
            ((r.first['c'] ?? 0) as num).toInt();
      }
      final netAfterCancel = await net();

      // بازگردانی — R10/FIN-004: وارونِ وارون ساخته می‌شود، نه دست‌زدن به قبلی‌ها
      await InvoiceRepo.restore(invId);
      expect(await _partQty(part), 1); // اثر خروج فروش دوباره فعال شد
      final netAfterRestore = await net();
      expect(netAfterRestore - netAfterCancel, 13000,
          reason: 'بدهکاری فاکتور باید دوباره اثر بگذارد (سند فعالِ بی‌اثر ممنوع)');

      // چرخهٔ مکرر: ابطال دوباره — وارون قبلی معتبر است، وارون جدید دوبله نمی‌شود
      expect(await InvoiceRepo.cancel(invId, 'دوباره'), isTrue);
      expect(await _partQty(part), 2);
      // بازگردانی دوباره — وارونِ وارون قبلی معتبر است، ردیف جدید دوبله نمی‌شود
      await InvoiceRepo.restore(invId);
      expect(await _partQty(part), 1);

      final revMoves = await db.query('inventory_moves',
          where: "reverse_of != '' AND ref_id = ?", whereArgs: [tid]);
      expect(revMoves.length, 4,
          reason: 'دو جفت وارون/وارونِ‌وارون (یکی per چرخه) — رشد خطی، نه انفجاری');
      final cancelPairs = await db.rawQuery(
          "SELECT COUNT(*) n FROM inventory_moves WHERE reverse_of LIKE 'invoice_cancel:$invId:m%'",
          []);
      final uncancelPairs = await db.rawQuery(
          "SELECT COUNT(*) n FROM inventory_moves WHERE reverse_of LIKE 'invoice_uncancel:$invId:m%'",
          []);
      expect((cancelPairs.first['n'] as int), 2);
      expect((uncancelPairs.first['n'] as int), 2);
      expect(await _cancelLedgerRows(invId), 1); // فقط یک وارون ابطال
      final uncancelRows = await db.query('ledger',
          where: "ref_kind='sale_uncancel' AND ref_id=?", whereArgs: [invId]);
      expect(uncancelRows.length, 1,
          reason: 'فقط یک وارونِ وارون — چرخهٔ مکرر دوبله نمی‌سازد');
      // وضعیت نهایی سند فعال است
      final st = (await db
              .query('invoices', where: 'id=?', whereArgs: [invId]))
          .first['status'];
      expect('$st', 'active');
    });

    test('۱۵) لاگ حسابرسی ابطال ثبت می‌شود', () async {
      final tid = await _mkTicket();
      final invId = await _mkFinalInvoice(tid, 1, 15000);
      final db = await Db.instance();
      final before = await db
          .query('audit_log', where: "action='invoice_cancel'", whereArgs: []);
      final n0 = before.length;
      expect(await InvoiceRepo.cancel(invId, 'دلیل تست ۱۵'), isTrue);
      final after = await db
          .query('audit_log', where: "action='invoice_cancel'", whereArgs: []);
      expect(after.length, n0 + 1);
      expect('${after.last['detail']}', contains('$invId'));
    });
  });
}
