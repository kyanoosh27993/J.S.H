/// v3.6.1 — فاز ۹: محصول (گارد فاز)
/// PROD-001: فروش بیش از موجودی انبار رد می‌شود (نه clamp بی‌صدا)
/// PROD-002: حذف قلم قطعه‌دار موجودی انبار را برمی‌گرداند + audit
/// PROD-004: شروع گارانتی قلم = گذار واقعی تحویل (نه updatedAt)
/// PROD-005: ابطال سفارش به‌عنوان گذار رسمی RBAC-دار
/// PROD-006: تلفن اختیاری؛ در صورت ورود معتبر
/// PROD-009: امضای خریدار واقعاً ذخیره می‌شود
/// PROD-010: برچسب وضعیت اکسل از منبع مشترک (تست خام ممنوع)
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/warehouse_report_service.dart';
import 'package:jsh_service_dashboard/core/warranty.dart';
import 'package:jsh_service_dashboard/core/utils.dart';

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
  sqfliteFfiInit();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_phase9_prod');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });


  /// ساخت سفارش واقعی (FKها) — مشتری/دستگاه/سفارش
  Future<int> mkRealTicket({String status = 'intake'}) async {
    final db = await Db.instance();
    final cid = await db.insert('customers', {
      'name': 'مشتری فاز۹ ${DateTime.now().millisecondsSinceEpoch}',
      'phone': '',
      'national_id': '',
      'father_name': '',
      'address': '',
      'tag': '',
      'created_at': DateTime.now().toIso8601String(),
    });
    final did = await db.insert('devices', {
      'customer_id': cid,
      'model': 'دستگاه فاز۹',
      'serial': '',
      'category': '',
    });
    return db.insert('tickets', {
      'code': 'RCP-P9-${DateTime.now().millisecondsSinceEpoch}-$status',
      'customer_id': cid,
      'device_id': did,
      'intake_date': DateTime.now().toIso8601String(),
      'due_date': DateTime.now().toIso8601String(),
      'due_time': '10:00',
      'defect': 'تست فاز ۹',
      'estimate_amount': 0,
      'deposit_amount': 0,
      'status': status,
      'accessories': '[]',
      'terms_accepted': 0,
      'signature_path': '',
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  group('PROD-001 — گارد فروش بیش از موجودی', () {
    late int partId, whId;
    setUp(() async {
      final db = await Db.instance();
      whId = await db.insert('warehouses', {
        'name': 'انبار فاز۹ ${DateTime.now().millisecondsSinceEpoch}',
        'kind': 'side',
        'note': '',
      });
      partId = await db.insert('parts', {
        'name': 'باتری فاز۹',
        'qty': 0,
        'sell_price': 120000,
        'buy_price': 70000,
      });
      // موجودی انبار: ۲ عدد ورود
      await db.insert('inventory_moves', {
        'warehouse_id': whId,
        'kind': 'in',
        'part_id': partId,
        'item_name': 'باتری فاز۹',
        'qty': 2,
        'unit_name': 'عدد',
        'cost_price': 70000,
        'date': DateTime.now().toIso8601String(),
        'ref_kind': 'purchase',
        'ref_id': null,
        'note': 'ورود اولیه',
        'user_id': null,
        'is_deleted': 0,
      });
    });

    test('فروش ۳ عدد با موجودی ۲ عدد رد می‌شود (نه clamp صفر)', () async {
      expect(
        () => AccountingService.consumePart(
            partId: partId,
            name: 'باتری فاز۹',
            qty: 3,
            costPrice: 70000,
            date: DateTime.now(),
            ticketId: 1,
            warehouseId: whId),
        throwsA(isA<StateError>()),
        reason: 'درخواست بیش از موجودی باید با خطا رد شود');
      final db = await Db.instance();
      // هیچ حرکت خروجی ثبت نشده
      final outs = await db.query('inventory_moves',
          where:
              "part_id = ? AND warehouse_id = ? AND kind = 'out' AND ref_kind = 'sale'",
          whereArgs: [partId, whId]);
      expect(outs, isEmpty, reason: 'رفض باید قبل از ثبت حرکت باشد');
    });

    test('فروش ۲ عدد با موجودی ۲ عدد مجاز است', () async {
      await AccountingService.consumePart(
          partId: partId,
          name: 'باتری فاز۹',
          qty: 2,
          costPrice: 70000,
          date: DateTime.now(),
          ticketId: 1,
          warehouseId: whId);
      final db = await Db.instance();
      final rows = await db.query('inventory_moves',
          where:
              "part_id = ? AND warehouse_id = ? AND kind = 'out' AND ref_kind = 'sale'",
          whereArgs: [partId, whId]);
      expect(rows, hasLength(1));
      expect((rows.first['qty'] as num).toInt(), 2);
    });
  });

  group('PROD-002 — برگشت موجودی با حذف قلم قطعه‌دار', () {
    test('حذف قلم = حرکت برگشت + افزایش parts.qty + ردیف audit', () async {
      final db = await Db.instance();
      final whId = await db.insert('warehouses', {
        'name': 'انبار حذف ${DateTime.now().millisecondsSinceEpoch}',
        'kind': 'side',
        'note': '',
      });
      final partId = await db.insert('parts', {
        'name': 'آداپتور فاز۹',
        'qty': 5,
        'sell_price': 80000,
        'buy_price': 40000,
      });
      await db.insert('inventory_moves', {
        'warehouse_id': whId,
        'kind': 'in',
        'part_id': partId,
        'item_name': 'آداپتور فاز۹',
        'qty': 5,
        'date': DateTime.now().toIso8601String(),
        'ref_kind': 'purchase',
        'note': 'ورود',
        'is_deleted': 0,
      });
      // خروج فروش ۲ عدد (مثل مسیر واقعی consumePart)
      final saleTicket = await mkRealTicket();
      await AccountingService.consumePart(
          partId: partId,
          name: 'آداپتور فاز۹',
          qty: 2,
          costPrice: 40000,
          date: DateTime.now(),
          ticketId: saleTicket,
          warehouseId: whId);
      final afterSale = ((await db.query('parts',
                  where: 'id = ?', whereArgs: [partId], limit: 1))
              .first['qty'] as num)
          .toInt();
      expect(afterSale, 3, reason: '۵ ورود − ۲ خروج');

      // سفارش واقعی + قلم قطعه‌دار ثبت و حذف می‌شود
      final ticketId = await mkRealTicket();
      // حرکت خروج باید به همان سفارش ارجاع داشته باشد
      final itemId = await TicketItemRepo.insert(TicketItem(
          ticketId: ticketId,
          kind: 'part',
          type: 'piece',
          partId: partId,
          description: 'آداپتور فاز۹',
          qty: 2,
          price: 80000));
      await db.update('inventory_moves',
          {'ref_id': ticketId},
          where: "part_id = ? AND kind = 'out' AND ref_kind = 'sale'",
          whereArgs: [partId]);
      await TicketItemRepo.delete(itemId);

      // قرارداد برگشت = حذف نرم حرکت خروج مرجع (هم‌خوان با ترمیم بند ۲۱)
      final outMoves = await db.query('inventory_moves',
          where:
              "part_id = ? AND ref_kind = 'sale' AND ref_id = ? AND kind = 'out'",
          whereArgs: [partId, ticketId]);
      expect(outMoves, isNotEmpty);
      expect(outMoves.every((m) => m['is_deleted'] == 1), isTrue,
          reason: 'حرکت خروج مرجع حذف نرم شده (برگشت به انبار)');
      expect((outMoves.first['qty'] as num).toInt(), 2);
      expect((outMoves.first['warehouse_id'] as num).toInt(), whId,
          reason: 'انبار حرکت برگشتی = انبار خروج اصلی');

      // parts.qty بازگشته
      final afterDelete = ((await db.query('parts',
                  where: 'id = ?', whereArgs: [partId], limit: 1))
              .first['qty'] as num)
          .toInt();
      expect(afterDelete, 5, reason: 'برگشت ۲ عدد به کالا');

      // ترمیم خودکار دوباره برنمی‌گرداند (بدون دوباره‌شماری)
      // — یتیم‌های احتمالی تست‌های قبلی همین فایل با یک اجرای پایه پاک می‌شوند
      await WarehouseReportService.repairOrphanStockMoves();
      final repaired =
          await WarehouseReportService.repairOrphanStockMoves();
      final afterRepair = ((await db.query('parts',
                  where: 'id = ?', whereArgs: [partId], limit: 1))
              .first['qty'] as num)
          .toInt();
      expect(afterRepair, 5,
          reason: 'حرکت خروج حذف‌نرم‌شده دیگر یتیم نیست — ترمیم نباید برگشت دوم بزند');
      expect(repaired, 0);

      // audit ثبت شده
      final audits = await db.query('audit_log',
          where: "action = 'item_delete_stock'", limit: 1);
      expect(audits, isNotEmpty, reason: 'سکوت حذف باید با audit شکسته شود');
    });
  });

  group('PROD-004 — شروع گارانتی از گذار واقعی تحویل', () {
    test('deliveryStartOf تاریخ created_at گذار delivered را می‌دهد', () async {
      final db = await Db.instance();
      final tid = await mkRealTicket(status: 'delivered');
      await db.update('tickets', {
        'updated_at': DateTime.now().add(const Duration(days: 30))
            .toIso8601String(), // ویرایش خیلی بعد از تحویل
      }, where: 'id = ?', whereArgs: [tid]);
      // گذار تحویل ۱۰ روز پیش
      final deliveryAt =
          DateTime.now().subtract(const Duration(days: 10)).toIso8601String();
      await db.insert('ticket_status_log', {
        'ticket_id': tid,
        'status': 'delivered',
        'from_status': 'ready',
        'to_status': 'delivered',
        'reason': 'تحویل',
        'note': '',
        'user_id': 1,
        'assigned_to': null,
        'created_at': deliveryAt,
      });
      final start =
          await WarrantyRepo.deliveryStartOf(tid, fallbackUpdatedAt: '');
      final parsed = DateTime.tryParse(deliveryAt)!;
      expect(start.year, parsed.year);
      expect(start.month, parsed.month);
      expect(start.day, parsed.day,
          reason: 'شروع گارانتی باید روز واقعی تحویل باشد نه ویرایش‌های بعدی');
    });

    test('بدون گذار تحویل — فالبک به updatedAt', () async {
      final start = await WarrantyRepo.deliveryStartOf(9999999,
          fallbackUpdatedAt: '2026-01-15T08:00:00.000');
      expect(start.day, 15);
    });
  });

  group('PROD-005 — گذار رسمی ابطال سفارش', () {
    test('شش گذار X__cancelled در رجیستری گذارها هست', () {
      final keys = PermTransitions.all.map((e) => e['key']).toSet();
      for (final from in [
        'intake', 'diagnosis', 'waiting_part', 'repairing', 'testing', 'ready',
      ]) {
        expect(keys.contains('status.${from}__cancelled'), isTrue,
            reason: 'گذار $from ← ابطال باید رسمی باشد');
      }
      // تحویل‌شده از این مسیر ابطال نمی‌شود
      expect(keys.contains('status.delivered__cancelled'), isFalse,
          reason: 'مسیر قانونی تحویل‌شده = برگشت تحویل');
    });

    test('برچسب statusLabel ابطال فارسی است', () {
      expect(statusLabel('cancelled'), 'ابطال شده');
    });
  });

  group('PROD-006 — تلفن اختیاری اما معتبر', () {
    test('خالی = پذیرفته (اختیاری)', () {
      expect(isValidPhone(''), isTrue);
      expect(isValidPhone('   '), isTrue);
    });
    test('موبایل/ثابت درست پذیرفته می‌شود', () {
      expect(isValidPhone('09123456789'), isTrue);
      expect(isValidPhone('031-32223344'), isTrue);
      expect(isValidPhone('+989123456789'), isTrue);
      expect(isValidPhone('۰۹۱۲۳۴۵۶۷۸۹'), isTrue,
          reason: 'ارقام فارسی هم پذیرفته می‌شوند');
    });
    test('ورودی خراب رد می‌شود', () {
      expect(isValidPhone('abc'), isFalse);
      expect(isValidPhone('12345'), isFalse, reason: 'کمتر از ۷ رقم');
      expect(isValidPhone('0912@345678'), isFalse);
      expect(isValidPhone('123456789012345678'), isFalse, reason: 'بیش از ۱۵ رقم');
    });
  });

  group('PROD-009 — ذخیره واقعی امضای خریدار', () {
    test('گارد ایستا: onboarding امضا را PNG ذخیره و در تنظیمات ثبت می‌کند',
        () async {
      final src =
          await File('lib/features/onboarding/onboarding.dart').readAsString();
      expect(src.contains('toPngBytes'), isTrue,
          reason: 'امضای کپچرشده باید خروجی PNG بگیرد');
      expect(src.contains("'activation_signature_path'"), isTrue,
          reason: 'مسیر امضا در تنظیمات ثبت می‌شود');
      expect(src.contains("'activation_signature'"), isTrue,
          reason: 'ذخیره امضا در audit هم ثبت می‌شود');
    });
  });

  group('PROD-010 — برچسب وضعیت اکسل از منبع مشترک', () {
    test('statusLabel همه وضعیت‌ها شامل testing را دارد', () {
      for (final s in [
        'intake', 'diagnosis', 'waiting_part', 'repairing', 'testing',
        'ready', 'delivered', 'cancelled',
      ]) {
        expect(statusLabel(s), isNot(s),
            reason: 'وضعیت $s نباید خام برمی‌گردد');
      }
      expect(statusLabel('testing'), 'تست');
    });

    test('گارد ایستا: خروجی اکسل سفارش‌ها statusLabel مشترک دارد', () async {
      final src =
          await File('lib/features/orders/orders_page.dart').readAsString();
      expect(src.contains('statusFaOf(t.status)'), isTrue);
      final rawMap = src.contains("const statusFa = {");
      expect(rawMap, isFalse, reason: 'نقشه محلی ناقص حذف شده است');
    });
  });
}
