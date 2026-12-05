/// نسخه ۴ — فاز ۲: فاکتور برگشت از فروش (Sales Return)
/// یکپارچگی کامل در یک تراکنش — ثبت برگشت این اثرها را هم‌زمان می‌گذارد:
///   ۱) انبار: حرکت «in» با ref_kind='sales_return' + همگام‌سازی parts.qty
///      (قانون طلایی انبار — بازمحاسبه از کل گردش‌های غیرحذف‌شده)
///   ۲) دفتر حساب مشتری: بستانکار به ارزش اقلام برگشتی (کاهش بدهی)
///   ۳) صندوق/بانک: در بازگشت نقدی، خروج وجه از مقصد انتخابی + سطر دفتر
///      بدهکار همان مبلغ (تسهیم حساب مشتری) — مطابق استاندارد حسابداری
///   ۴) فاکتور: ستون‌های returned/refunded + مانده با فرمول نسخه ۴
///   ۵) لاگ حسابرسی کامل
/// ابطال (حذف نرم): همه اثرها با ردیف‌های معکوس برگردانده می‌شود — هیچ ردیف
/// دفتر/عملیات فیزیکی حذف نمی‌شود (قانون ۵ و ۸: ابطال به‌جای حذف).
library;

import 'package:shamsi_date/shamsi_date.dart' as j;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db/db.dart';
import 'repos.dart';
import 'repos_accounting.dart';
import 'services/warehouse_report_service.dart';

/// قلم برگشتی از فاکتور فروش
class SalesReturnItemInput {
  const SalesReturnItemInput({
    this.ticketItemId,
    this.partId,
    required this.name,
    required this.qty,
    required this.price,
    this.warehouseId,
    this.unitName = 'عدد',
  });
  final int? ticketItemId;
  final int? partId;
  final String name;
  final int qty;
  final int price;
  final int? warehouseId;
  final String unitName;
}

class SalesReturnRepo {
  static const String kRefKind = 'sales_return';
  static const String kCancelRefKind = 'sales_return_cancel';

  /// شماره سند برگشت — RTR-بر اساس تاریخ شمسی سال/ماه
  static Future<String> nextNumber(DateTime date) async {
    final db = await Db.instance();
    // شماره سند با سال شمسی — برنامه کاملاً شمسی‌محور است
    final y = j.Jalali.fromDateTime(date).year.toString();
    final rows = await db.rawQuery(
        'SELECT COUNT(*) c FROM sales_returns WHERE number LIKE ?', ['RTR-$y-%']);
    final n = ((rows.first['c'] ?? 0) as num).toInt() + 1;
    return 'RTR-$y-${n.toString().padLeft(4, '0')}';
  }

  /// ثبت برگشت از فروش — خروجی: شناسه سند برگشت
  /// [refundKind]: 'credit' (اعتباری به حساب مشتری) یا 'cash' (بازگشت نقدی)
  /// [refundSource]: 'cashbox' | 'pos' | 'bank' — فقط در حالت نقدی
  static Future<int> create({
    required int ticketId,
    required int invoiceId,
    required int? customerId,
    required String customerName,
    required String reason,
    required DateTime date,
    String refundKind = 'credit',
    int refundAmount = 0,
    String refundSource = 'cashbox',
    int? refundSourceId,
    String fishNo = '',
    required List<SalesReturnItemInput> items,
    int? userId,
  }) async {
    if (items.isEmpty) {
      throw ArgumentError('هیچ قلمی برای برگشت انتخاب نشده است');
    }
    if (reason.trim().isEmpty) {
      throw ArgumentError('دلیل برگشت الزامی است');
    }
    final db = await Db.instance();

    // ── گاردها پیش از تراکنش ──
    // سقف هر قلم: برگشتِ ثبت‌شده قبلی نباید از فروش بیشتر شود
    final soldItems = await TicketItemRepo.byTicket(ticketId);
    final activeReturned = await activeReturnedQtyByTicket(ticketId);
    int soldQtyOf(int? ticketItemId, int? partId, String name) {
      if (ticketItemId != null) {
        for (final it in soldItems) {
          if (it.id == ticketItemId) return it.qty;
        }
      }
      for (final it in soldItems) {
        if (it.partId != null && it.partId == partId) return it.qty;
        if (it.partId == null && it.description == name) return it.qty;
      }
      return 0;
    }

    int returnedQtyOf(int? ticketItemId, int? partId, String name) {
      if (ticketItemId != null) return activeReturned[ticketItemId] ?? 0;
      // قلم بدون ticketItemId — تطبیق با نام/قطعه
      for (final it in soldItems) {
        if ((it.partId != null && it.partId == partId) ||
            (it.partId == null && it.description == name)) {
          return activeReturned[it.id] ?? 0;
        }
      }
      return 0;
    }

    final invRows = await db.query('invoices',
        where: 'id = ?', whereArgs: [invoiceId], limit: 1);
    if (invRows.isEmpty) throw ArgumentError('فاکتور مرجع یافت نشد');
    final inv = invRows.first;
    if ('${inv['status']}' == 'cancelled') {
      throw StateError('فاکتور مرجع ابطال‌شده است — برگشت ثبت نمی‌شود');
    }
    for (final it in items) {
      if (it.qty <= 0) throw ArgumentError('تعداد برگشت باید بیشتر از صفر باشد');
      final sold = soldQtyOf(it.ticketItemId, it.partId, it.name);
      if (sold <= 0) {
        throw StateError('قلم «${it.name}» در اقلام فروخته‌شده این سفارش نیست');
      }
      final already = returnedQtyOf(it.ticketItemId, it.partId, it.name);
      if (already + it.qty > sold) {
        throw StateError(
            'سقف برگشت قلم «${it.name}»: فروخته‌شده $sold، قبلاً برگشتی $already');
      }
    }
    final goods = items.fold<int>(0, (s, i) => s + i.price * i.qty);
    final cashRefund = refundKind == 'cash' ? refundAmount : 0;
    if (cashRefund < 0) throw ArgumentError('مبلغ بازگشت وجه منفی است');
    if (cashRefund > goods) {
      throw StateError('مبلغ بازگشت وجه از ارزش اقلام برگشتی بیشتر است');
    }
    final paid = ((inv['paid'] ?? 0) as num).toInt();
    final refunded = ((inv['refunded'] ?? 0) as num).toInt();
    if (cashRefund > paid - refunded) {
      throw StateError(
          'بازگشت وجه از مجموع دریافتی فاکتور بیشتر است (دریافتی خالص: ${paid - refunded})');
    }

    final number = await nextNumber(date);
    final dateStr = date.toIso8601String();
    int? returnId;
    await db.transaction((txn) async {
      returnId = await txn.insert('sales_returns', {
        'ticket_id': ticketId,
        'invoice_id': invoiceId,
        'customer_id': customerId,
        'customer_name': customerName,
        'number': number,
        'goods_amount': goods,
        'refund_kind': refundKind,
        'refund_amount': cashRefund,
        'refund_source': refundSource,
        'refund_source_id': refundSourceId,
        'fish_no': fishNo,
        'reason': reason.trim(),
        'date': dateStr,
        'status': 'active',
        'created_by': userId,
        'created_at': dateStr,
      });
      for (final it in items) {
        // بهای تمام‌شده برگشتی = بهای حرکت فروش همان قطعه (در صورت وجود)
        int cost = 0;
        if (it.partId != null) {
          final m = await txn.rawQuery(
              "SELECT cost_price FROM inventory_moves WHERE ref_kind='sale' "
              "AND ref_id=? AND part_id=? AND COALESCE(is_deleted,0)=0 "
              'ORDER BY id DESC LIMIT 1',
              [ticketId, it.partId]);
          if (m.isNotEmpty) {
            cost = ((m.first['cost_price'] ?? 0) as num).toInt();
          }
        }
        await txn.insert('sales_return_items', {
          'return_id': returnId,
          'ticket_item_id': it.ticketItemId,
          'part_id': it.partId,
          'name': it.name,
          'qty': it.qty,
          'price': it.price,
          'warehouse_id': it.warehouseId,
          'unit_name': it.unitName,
          'cost_price': cost,
        });
        // ورود کالا به انبار — آینه حرکت فروش (قانون همگام‌سازی انبار)
        if (it.partId != null) {
          await txn.insert('inventory_moves', {
            'warehouse_id': it.warehouseId,
            'kind': 'in',
            'part_id': it.partId,
            'item_name': it.name,
            'qty': it.qty,
            'unit_name': it.unitName,
            'cost_price': cost,
            'date': dateStr,
            'ref_kind': kRefKind,
            'ref_id': returnId,
            'note': 'برگشت از فروش — سند $number',
            'user_id': userId,
          });
          await WarehouseReportService.recalcPartQty(txn, it.partId!);
          // v3.5 (BUG-12) — بازمحاسبه میانگین موزون با ورود برگشتی به انبار
          final pRow = await txn
              .query('parts', where: 'id=?', whereArgs: [it.partId!], limit: 1);
          if (pRow.isNotEmpty) {
            final newQty = ((pRow.first['qty'] ?? 0) as num).toInt();
            final oldBuy = ((pRow.first['buy_price'] ?? 0) as num).toInt();
            final prevQty = newQty - it.qty;
            final avg = prevQty > 0
                ? ((prevQty * oldBuy) + (it.qty * cost)) ~/ newQty
                : cost;
            await txn.update('parts', {'buy_price': avg},
                where: 'id=?', whereArgs: [it.partId!]);
          }
        }
      }
      // دفتر حساب مشتری — بستانکار به ارزش اقلام برگشتی
      await txn.insert('ledger', {
        'party_type': 'customer',
        'party_id': customerId ?? 0,
        'party_name': customerName,
        'date': dateStr,
        'credit': goods,
        'description': 'برگشت از فروش — ${reason.trim()} (سند $number)',
        'ref_kind': kRefKind,
        'ref_id': returnId,
        'user_id': userId,
        'created_at': dateStr,
      });
      // بازگشت نقدی — خروج وجه از مقصد + تسهیم بدهکار روی حساب مشتری
      if (cashRefund > 0) {
        final srcName =
            await _applySourceTxn(txn, refundSource, refundSourceId, -cashRefund);
        final opId = await txn.insert('account_ops', {
          'kind': 'pay',
          'party_type': 'customer',
          'party_id': customerId,
          'party_name': customerName,
          'amount': cashRefund,
          'date': dateStr,
          'fish_no': fishNo,
          'source': refundSource,
          'source_id': refundSourceId,
          'source_name': srcName,
          'ref_kind': kRefKind,
          'ref_id': returnId,
          'note': 'بازگشت وجه به مشتری — برگشت از فروش (سند $number)',
          'user_id': userId,
          'created_at': dateStr,
        });
        await txn.insert('ledger', {
          'party_type': 'customer',
          'party_id': customerId ?? 0,
          'party_name': customerName,
          'date': dateStr,
          'debit': cashRefund,
          'description':
              'بازگشت وجه نقدی برگشت از فروش — $srcName${fishNo.isEmpty ? '' : ' — فیش $fishNo'}',
          'ref_kind': kRefKind,
          'ref_id': returnId,
          'op_id': opId,
          'user_id': userId,
          'created_at': dateStr,
        });
      }
      // فاکتور — returned/refunded + مانده نسخه ۴
      final newReturned = ((inv['returned'] ?? 0) as num).toInt() + goods;
      final newRefunded = refunded + cashRefund;
      await txn.update('invoices', {
        'returned': newReturned,
        'refunded': newRefunded,
        'remaining': InvoiceRepo.remainingOf(
          total: (inv['total'] ?? 0) as int,
          discount: (inv['discount'] ?? 0) as int,
          paid: paid,
          returned: newReturned,
          refunded: newRefunded,
        ),
        'updated_at': DateTime.now().toIso8601String(),
      }, where: 'id = ?', whereArgs: [invoiceId]);
      await txn.insert('audit_log', {
        'action': 'sales_return_create',
        'detail':
            'برگشت از فروش سند $number — سفارش #$ticketId فاکتور #$invoiceId — '
            'ارزش اقلام $goods، بازگشت وجه $cashRefund، دلیل: ${reason.trim()}',
        'user_id': userId,
        'created_at': dateStr,
      });
    });
    return returnId!;
  }

  /// ابطال برگشت — همه اثرها با ردیف‌های معکوس برمی‌گردد (حذف فیزیکی ممنوع)
  /// خروجی: null یعنی موفق، رشته = پیام خطا
  static Future<String?> cancel(int id, String reason, {int? userId}) async {
    final db = await Db.instance();
    final rows = await db.query('sales_returns',
        where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return 'سند برگشت یافت نشد';
    final r = rows.first;
    if ('${r['status']}' != 'active') return 'این سند قبلاً ابطال شده است';
    if (reason.trim().isEmpty) return 'دلیل ابطال الزامی است';
    final invoiceId = r['invoice_id'] as int?;
    final goods = (r['goods_amount'] ?? 0) as int;
    final refunded = (r['refund_amount'] ?? 0) as int;
    final date = DateTime.now();
    final dateStr = date.toIso8601String();
    await db.transaction((txn) async {
      await txn.update('sales_returns', {
        'status': 'cancelled',
        'cancelled_at': dateStr,
        'cancel_reason': reason.trim(),
      }, where: 'id = ?', whereArgs: [id]);
      // گردش‌های انبار نرم‌حذف + بازمحاسبه موجودی از منبع
      final moves = await txn.query('inventory_moves',
          columns: ['part_id'],
          where: 'ref_kind = ? AND ref_id = ? AND COALESCE(is_deleted,0)=0',
          whereArgs: [kRefKind, id]);
      await txn.update('inventory_moves', {'is_deleted': 1},
          where: 'ref_kind = ? AND ref_id = ?',
          whereArgs: [kRefKind, id]);
      final partIds = moves
          .map((m) => m['part_id'] as int?)
          .where((p) => p != null)
          .cast<int>()
          .toSet();
      for (final pid in partIds) {
        await WarehouseReportService.recalcPartQty(txn, pid);
      }
      // ردیف‌های معکوس دفتر (بدهکار ارزش اقلام — بستانکار وجه بازگشتی)
      await txn.insert('ledger', {
        'party_type': 'customer',
        'party_id': r['customer_id'],
        'party_name': r['customer_name'],
        'date': dateStr,
        'debit': goods,
        'description':
            'ابطال برگشت از فروش سند ${r['number']} — دلیل: ${reason.trim()}',
        'ref_kind': kCancelRefKind,
        'ref_id': id,
        'user_id': userId,
        'created_at': dateStr,
      });
      if (refunded > 0) {
        final srcName = await _applySourceTxn(
            txn, '${r['refund_source']}', r['refund_source_id'] as int?, refunded);
        await txn.insert('account_ops', {
          'kind': 'receive',
          'party_type': 'customer',
          'party_id': r['customer_id'],
          'party_name': r['customer_name'],
          'amount': refunded,
          'date': dateStr,
          'fish_no': '${r['fish_no']}',
          'source': '${r['refund_source']}',
          'source_id': r['refund_source_id'],
          'source_name': srcName,
          'ref_kind': kCancelRefKind,
          'ref_id': id,
          'note': 'ابطال برگشت — وجه بازگشتی به صندوق برگشت (سند ${r['number']})',
          'user_id': userId,
          'created_at': dateStr,
        });
        await txn.insert('ledger', {
          'party_type': 'customer',
          'party_id': r['customer_id'],
          'party_name': r['customer_name'],
          'date': dateStr,
          'credit': refunded,
          'description': 'ابطال برگشت از فروش — تسویه بازگشت وجه $srcName',
          'ref_kind': kCancelRefKind,
          'ref_id': id,
          'user_id': userId,
          'created_at': dateStr,
        });
      }
      // فاکتور — برگرداندن returned/refunded و بازمحاسبه مانده
      if (invoiceId != null) {
        final inv = await txn.query('invoices',
            where: 'id = ?', whereArgs: [invoiceId], limit: 1);
        if (inv.isNotEmpty) {
          final newReturned =
              (((inv.first['returned'] ?? 0) as num).toInt() - goods)
                  .clamp(0, 1 << 62);
          final newRefunded =
              (((inv.first['refunded'] ?? 0) as num).toInt() - refunded)
                  .clamp(0, 1 << 62);
          await txn.update('invoices', {
            'returned': newReturned,
            'refunded': newRefunded,
            'remaining': InvoiceRepo.remainingOf(
              total: (inv.first['total'] ?? 0) as int,
              discount: (inv.first['discount'] ?? 0) as int,
              paid: (inv.first['paid'] ?? 0) as int,
              returned: newReturned,
              refunded: newRefunded,
            ),
            'updated_at': dateStr,
          }, where: 'id = ?', whereArgs: [invoiceId]);
        }
      }
      await txn.insert('audit_log', {
        'action': 'sales_return_cancel',
        'detail':
            'ابطال برگشت از فروش سند ${r['number']} — ارزش اقلام $goods، بازگشت وجه $refunded — دلیل: ${reason.trim()}',
        'user_id': userId,
        'created_at': dateStr,
      });
    });
    return null;
  }

  /// تعداد برگشتیِ فعال به تفکیک ticket_item_id برای یک سفارش
  static Future<Map<int, int>> activeReturnedQtyByTicket(int ticketId) async {
    final db = await Db.instance();
    final rows = await db.rawQuery('''
      SELECT sri.ticket_item_id AS tid, SUM(sri.qty) AS q
      FROM sales_return_items sri
      JOIN sales_returns sr ON sr.id = sri.return_id
      WHERE sr.ticket_id = ? AND sr.status = 'active'
        AND COALESCE(sri.ticket_item_id, 0) > 0
      GROUP BY sri.ticket_item_id
    ''', [ticketId]);
    return {
      for (final r in rows) (r['tid'] as int): ((r['q'] ?? 0) as num).toInt()
    };
  }

  /// برگشت‌های فعال یک سفارش (جدیدترین اول)
  static Future<List<Map<String, Object?>>> byTicket(int ticketId) async {
    final db = await Db.instance();
    return db.query('sales_returns',
        where: 'ticket_id = ?',
        whereArgs: [ticketId],
        orderBy: 'id DESC');
  }

  /// همه برگشت‌های فعال (برای لیست‌ها و گزارش‌ها)
  static Future<List<Map<String, Object?>>> allActive() async {
    final db = await Db.instance();
    return db.query('sales_returns',
        where: "status = 'active'", orderBy: 'id DESC');
  }

  /// اقلام یک سند برگشت
  static Future<List<Map<String, Object?>>> itemsOf(int returnId) async {
    final db = await Db.instance();
    return db.query('sales_return_items',
        where: 'return_id = ?', whereArgs: [returnId], orderBy: 'id');
  }

  /// تنظیم موجودی مقصد درون تراکنش — آینه AccountingRepo._applySource
  static Future<String> _applySourceTxn(DatabaseExecutor db, String source,
      int? sourceId, int delta) async {
    String name = source == 'bank' ? 'حساب بانکی' : 'صندوق';
    if (sourceId != null) {
      final table = source == 'bank' ? 'bank_accounts' : 'cashboxes';
      final rows = await db.query(table,
          where: 'id=?', whereArgs: [sourceId], limit: 1);
      if (rows.isNotEmpty) {
        name = (rows.first['name'] ?? name) as String;
        final newBal = ((rows.first['balance'] ?? 0) as num).toInt() + delta;
        await db
            .update(table, {'balance': newBal}, where: 'id=?', whereArgs: [sourceId]);
      }
    }
    return name;
  }
}

/// قلم برگشتی به فروشنده
class PurchaseReturnItemInput {
  const PurchaseReturnItemInput({
    this.purchaseItemId,
    this.partId,
    required this.name,
    required this.qty,
    required this.price,
    this.warehouseId,
    this.unitName = 'عدد',
  });
  final int? purchaseItemId;
  final int? partId;
  final String name;
  final int qty;
  final int price;
  final int? warehouseId;
  final String unitName;
}

/// نسخه ۴ — فاز ۳: فاکتور برگشت از خرید (Purchase Return)
/// آینه برگشت از فروش با طرف حساب فروشنده:
///   ۱) انبار: حرکت «out» با ref_kind='purchase_return' + همگام‌سازی parts.qty
///   ۲) دفتر فروشنده: بدهکار به ارزش اقلام برگشتی (کاهش بدهی ما)
///   ۳) صندوق/بانک: در بازگشت نقدی فروشنده، ورود وجه + سطر دفتر بستانکار
///   ۴) فاکتور خرید: returned/refunded + وضعیت تسویه با مانده خالص نسخه ۴
/// ابطال: همه اثرها با ردیف‌های معکوس برمی‌گردد (حذف فیزیکی ممنوع).
class PurchaseReturnRepo {
  static const String kRefKind = 'purchase_return';
  static const String kCancelRefKind = 'purchase_return_cancel';

  static Future<String> nextNumber(DateTime date) async {
    final db = await Db.instance();
    // شماره سند با سال شمسی — برنامه کاملاً شمسی‌محور است
    final y = j.Jalali.fromDateTime(date).year.toString();
    final rows = await db.rawQuery(
        'SELECT COUNT(*) c FROM purchase_returns WHERE number LIKE ?',
        ['PTR-$y-%']);
    final n = ((rows.first['c'] ?? 0) as num).toInt() + 1;
    return 'PTR-$y-${n.toString().padLeft(4, '0')}';
  }

  /// ثبت برگشت به فروشنده — خروجی: شناسه سند برگشت
  static Future<int> create({
    required int invoiceId,
    required int? vendorId,
    required String vendorName,
    required String reason,
    required DateTime date,
    String refundKind = 'credit',
    int refundAmount = 0,
    String refundSource = 'cashbox',
    int? refundSourceId,
    String fishNo = '',
    required List<PurchaseReturnItemInput> items,
    int? userId,
  }) async {
    if (items.isEmpty) {
      throw ArgumentError('هیچ قلمی برای برگشت انتخاب نشده است');
    }
    if (reason.trim().isEmpty) {
      throw ArgumentError('دلیل برگشت الزامی است');
    }
    final db = await Db.instance();

    final invRows = await db.query('purchase_invoices',
        where: 'id = ?', whereArgs: [invoiceId], limit: 1);
    if (invRows.isEmpty) throw ArgumentError('فاکتور خرید مرجع یافت نشد');
    final inv = invRows.first;
    final purItems = await db.query('purchase_items',
        where: 'invoice_id = ?', whereArgs: [invoiceId]);
    final activeReturned = await activeReturnedQtyByInvoice(invoiceId);

    int purchasedQtyOf(int? purchaseItemId, int? partId, String name) {
      if (purchaseItemId != null) {
        for (final it in purItems) {
          if (it['id'] == purchaseItemId) {
            return ((it['qty'] ?? 0) as num).toInt();
          }
        }
      }
      for (final it in purItems) {
        if ((it['part_id'] != null && it['part_id'] == partId) ||
            (it['part_id'] == null && '${it['name']}' == name)) {
          return ((it['qty'] ?? 0) as num).toInt();
        }
      }
      return 0;
    }

    int returnedQtyOf(int? purchaseItemId, int? partId, String name) {
      if (purchaseItemId != null) return activeReturned[purchaseItemId] ?? 0;
      for (final it in purItems) {
        if ((it['part_id'] != null && it['part_id'] == partId) ||
            (it['part_id'] == null && '${it['name']}' == name)) {
          return activeReturned[(it['id'] as int)] ?? 0;
        }
      }
      return 0;
    }

    for (final it in items) {
      if (it.qty <= 0) throw ArgumentError('تعداد برگشت باید بیشتر از صفر باشد');
      final purchased = purchasedQtyOf(it.purchaseItemId, it.partId, it.name);
      if (purchased <= 0) {
        throw StateError('قلم «${it.name}» در اقلام این فاکتور خرید نیست');
      }
      final already = returnedQtyOf(it.purchaseItemId, it.partId, it.name);
      if (already + it.qty > purchased) {
        throw StateError(
            'سقف برگشت قلم «${it.name}»: خریداری‌شده $purchased، قبلاً برگشتی $already');
      }
    }
    final goods = items.fold<int>(0, (s, i) => s + i.price * i.qty);
    final cashRefund = refundKind == 'cash' ? refundAmount : 0;
    if (cashRefund < 0) throw ArgumentError('مبلغ بازگشت وجه منفی است');
    if (cashRefund > goods) {
      throw StateError('مبلغ بازگشت وجه از ارزش اقلام برگشتی بیشتر است');
    }
    final paid = ((inv['paid'] ?? 0) as num).toInt();
    final refunded = ((inv['refunded'] ?? 0) as num).toInt();
    if (cashRefund > paid - refunded) {
      throw StateError(
          'بازگشت وجه از مجموع پرداختی فاکتور بیشتر است (پرداختی خالص: ${paid - refunded})');
    }

    final number = await nextNumber(date);
    final dateStr = date.toIso8601String();
    int? returnId;
    await db.transaction((txn) async {
      returnId = await txn.insert('purchase_returns', {
        'invoice_id': invoiceId,
        'vendor_id': vendorId,
        'vendor_name': vendorName,
        'number': number,
        'goods_amount': goods,
        'refund_kind': refundKind,
        'refund_amount': cashRefund,
        'refund_source': refundSource,
        'refund_source_id': refundSourceId,
        'fish_no': fishNo,
        'reason': reason.trim(),
        'date': dateStr,
        'status': 'active',
        'created_by': userId,
        'created_at': dateStr,
      });
      for (final it in items) {
        // بهای تمام‌شده برگشتی = بهای خرید همان قلم فاکتور مرجع
        int cost = 0;
        if (it.purchaseItemId != null) {
          final m = await txn.query('purchase_items',
              columns: ['cost_price', 'warehouse_id'],
              where: 'id = ?',
              whereArgs: [it.purchaseItemId],
              limit: 1);
          if (m.isNotEmpty) {
            cost = ((m.first['cost_price'] ?? 0) as num).toInt();
          }
        }
        await txn.insert('purchase_return_items', {
          'return_id': returnId,
          'purchase_item_id': it.purchaseItemId,
          'part_id': it.partId,
          'name': it.name,
          'qty': it.qty,
          'price': it.price,
          'warehouse_id': it.warehouseId,
          'unit_name': it.unitName,
          'cost_price': cost,
        });
        // خروج کالا به فروشنده — آینه حرکت خرید (قانون همگام‌سازی انبار)
        if (it.partId != null) {
          await txn.insert('inventory_moves', {
            'warehouse_id': it.warehouseId,
            'kind': 'out',
            'part_id': it.partId,
            'item_name': it.name,
            'qty': it.qty,
            'unit_name': it.unitName,
            'cost_price': cost,
            'date': dateStr,
            'ref_kind': kRefKind,
            'ref_id': returnId,
            'note': 'برگشت به فروشنده — سند $number',
            'user_id': userId,
          });
          await WarehouseReportService.recalcPartQty(txn, it.partId!);
        }
      }
      // دفتر فروشنده — بدهکار به ارزش اقلام برگشتی (کاهش بدهی ما)
      await txn.insert('ledger', {
        'party_type': 'supplier',
        'party_id': vendorId ?? 0,
        'party_name': vendorName,
        'date': dateStr,
        'debit': goods,
        'description': 'برگشت به فروشنده — ${reason.trim()} (سند $number)',
        'ref_kind': kRefKind,
        'ref_id': returnId,
        'user_id': userId,
        'created_at': dateStr,
      });
      // بازگشت نقدی از فروشنده — ورود وجه به مقصد + بستانکار فروشنده
      if (cashRefund > 0) {
        final srcName =
            await SalesReturnRepo._applySourceTxn(txn, refundSource, refundSourceId, cashRefund);
        final opId = await txn.insert('account_ops', {
          'kind': 'receive',
          'party_type': 'supplier',
          'party_id': vendorId,
          'party_name': vendorName,
          'amount': cashRefund,
          'date': dateStr,
          'fish_no': fishNo,
          'source': refundSource,
          'source_id': refundSourceId,
          'source_name': srcName,
          'ref_kind': kRefKind,
          'ref_id': returnId,
          'note': 'دریافت وجه برگشتی از فروشنده — سند $number',
          'user_id': userId,
          'created_at': dateStr,
        });
        await txn.insert('ledger', {
          'party_type': 'supplier',
          'party_id': vendorId ?? 0,
          'party_name': vendorName,
          'date': dateStr,
          'credit': cashRefund,
          'description':
              'دریافت وجه برگشتی از فروشنده — $srcName${fishNo.isEmpty ? '' : ' — فیش $fishNo'}',
          'ref_kind': kRefKind,
          'ref_id': returnId,
          'op_id': opId,
          'user_id': userId,
          'created_at': dateStr,
        });
      }
      // فاکتور خرید — returned/refunded + مانده/وضعیت نسخه ۴
      final newReturned = ((inv['returned'] ?? 0) as num).toInt() + goods;
      final newRefunded = refunded + cashRefund;
      final remaining = ((inv['total'] ?? 0) as num).toInt() -
          ((inv['discount'] ?? 0) as num).toInt() -
          newReturned -
          (paid - newRefunded);
      await txn.update('purchase_invoices', {
        'returned': newReturned,
        'refunded': newRefunded,
        'status': remaining <= 0 ? 'settled' : 'open',
      }, where: 'id = ?', whereArgs: [invoiceId]);
      await txn.insert('audit_log', {
        'action': 'purchase_return_create',
        'detail':
            'برگشت به فروشنده سند $number — فاکتور #$invoiceId — ارزش اقلام $goods، وجه دریافتی $cashRefund، دلیل: ${reason.trim()}',
        'user_id': userId,
        'created_at': dateStr,
      });
    });
    return returnId!;
  }

  /// ابطال برگشت خرید — همه اثرها با ردیف‌های معکوس برمی‌گردد
  static Future<String?> cancel(int id, String reason, {int? userId}) async {
    final db = await Db.instance();
    final rows = await db.query('purchase_returns',
        where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return 'سند برگشت یافت نشد';
    final r = rows.first;
    if ('${r['status']}' != 'active') return 'این سند قبلاً ابطال شده است';
    if (reason.trim().isEmpty) return 'دلیل ابطال الزامی است';
    final invoiceId = r['invoice_id'] as int;
    final goods = (r['goods_amount'] ?? 0) as int;
    final refunded = (r['refund_amount'] ?? 0) as int;
    final date = DateTime.now();
    final dateStr = date.toIso8601String();
    await db.transaction((txn) async {
      await txn.update('purchase_returns', {
        'status': 'cancelled',
        'cancelled_at': dateStr,
        'cancel_reason': reason.trim(),
      }, where: 'id = ?', whereArgs: [id]);
      final moves = await txn.query('inventory_moves',
          columns: ['part_id'],
          where: 'ref_kind = ? AND ref_id = ? AND COALESCE(is_deleted,0)=0',
          whereArgs: [kRefKind, id]);
      await txn.update('inventory_moves', {'is_deleted': 1},
          where: 'ref_kind = ? AND ref_id = ?',
          whereArgs: [kRefKind, id]);
      final partIds = moves
          .map((m) => m['part_id'] as int?)
          .where((p) => p != null)
          .cast<int>()
          .toSet();
      for (final pid in partIds) {
        await WarehouseReportService.recalcPartQty(txn, pid);
      }
      // ردیف‌های معکوس دفتر فروشنده
      await txn.insert('ledger', {
        'party_type': 'supplier',
        'party_id': r['vendor_id'],
        'party_name': r['vendor_name'],
        'date': dateStr,
        'credit': goods,
        'description':
            'ابطال برگشت از فروشنده سند ${r['number']} — دلیل: ${reason.trim()}',
        'ref_kind': kCancelRefKind,
        'ref_id': id,
        'user_id': userId,
        'created_at': dateStr,
      });
      if (refunded > 0) {
        final srcName = await SalesReturnRepo._applySourceTxn(txn,
            '${r['refund_source']}', r['refund_source_id'] as int?, -refunded);
        await txn.insert('account_ops', {
          'kind': 'pay',
          'party_type': 'supplier',
          'party_id': r['vendor_id'],
          'party_name': r['vendor_name'],
          'amount': refunded,
          'date': dateStr,
          'fish_no': '${r['fish_no']}',
          'source': '${r['refund_source']}',
          'source_id': r['refund_source_id'],
          'source_name': srcName,
          'ref_kind': kCancelRefKind,
          'ref_id': id,
          'note': 'ابطال برگشت — وجه دریافتی به فروشنده برگشت (سند ${r['number']})',
          'user_id': userId,
          'created_at': dateStr,
        });
        await txn.insert('ledger', {
          'party_type': 'supplier',
          'party_id': r['vendor_id'],
          'party_name': r['vendor_name'],
          'date': dateStr,
          'debit': refunded,
          'description': 'ابطال برگشت خرید — تسویه وجه دریافتی $srcName',
          'ref_kind': kCancelRefKind,
          'ref_id': id,
          'user_id': userId,
          'created_at': dateStr,
        });
      }
      // فاکتور خرید — برگرداندن returned/refunded + وضعیت تسویه
      final inv = await txn.query('purchase_invoices',
          where: 'id = ?', whereArgs: [invoiceId], limit: 1);
      if (inv.isNotEmpty) {
        final newReturned =
            (((inv.first['returned'] ?? 0) as num).toInt() - goods)
                .clamp(0, 1 << 62);
        final newRefunded =
            (((inv.first['refunded'] ?? 0) as num).toInt() - refunded)
                .clamp(0, 1 << 62);
        final remaining = ((inv.first['total'] ?? 0) as num).toInt() -
            ((inv.first['discount'] ?? 0) as num).toInt() -
            newReturned -
            (((inv.first['paid'] ?? 0) as num).toInt() - newRefunded);
        await txn.update('purchase_invoices', {
          'returned': newReturned,
          'refunded': newRefunded,
          'status': remaining <= 0 ? 'settled' : 'open',
        }, where: 'id = ?', whereArgs: [invoiceId]);
      }
      await txn.insert('audit_log', {
        'action': 'purchase_return_cancel',
        'detail':
            'ابطال برگشت به فروشنده سند ${r['number']} — ارزش اقلام $goods، وجه دریافتی $refunded — دلیل: ${reason.trim()}',
        'user_id': userId,
        'created_at': dateStr,
      });
    });
    return null;
  }

  /// برگشتی‌های فعال یک فاکتور خرید به تفکیک purchase_item_id
  static Future<Map<int, int>> activeReturnedQtyByInvoice(int invoiceId) async {
    final db = await Db.instance();
    final rows = await db.rawQuery('''
      SELECT pri.purchase_item_id AS pid, SUM(pri.qty) AS q
      FROM purchase_return_items pri
      JOIN purchase_returns pr ON pr.id = pri.return_id
      WHERE pr.invoice_id = ? AND pr.status = 'active'
        AND COALESCE(pri.purchase_item_id, 0) > 0
      GROUP BY pri.purchase_item_id
    ''', [invoiceId]);
    return {
      for (final r in rows) (r['pid'] as int): ((r['q'] ?? 0) as num).toInt()
    };
  }

  /// همه برگشت‌های فعال به فروشنده (لیست‌ها/گزارش‌ها)
  static Future<List<Map<String, Object?>>> allActive() async {
    final db = await Db.instance();
    return db.query('purchase_returns',
        where: "status = 'active'", orderBy: 'id DESC');
  }

  /// اقلام یک سند برگشت خرید
  static Future<List<Map<String, Object?>>> itemsOf(int returnId) async {
    final db = await Db.instance();
    return db.query('purchase_return_items',
        where: 'return_id = ?', whereArgs: [returnId], orderBy: 'id');
  }
}
