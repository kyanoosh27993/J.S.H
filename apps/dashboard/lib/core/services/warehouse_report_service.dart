/// سرویس گزارشات انبار (فاز ۱۰-الف — K-3) — ۱۰ گزارش مطابق کاتالوگ عکس‌ها
/// (REQUESTS_V2_DETAILS بخش «گزارشات انبار»):
///  ۱) موجودی تعدادی/ریالی  ۲) کارتکس کالا  ۳) تفکیکی برچسب‌ها  ۴) خرید بازه‌ای انبار
///  ۵) حواله پرسنل  ۶) کلی خرید از فروشنده  ۷) ریز خرید از فروشندگان
///  ۸) کالاهای موجود گارانتی‌دار  ۹) نقطه سفارش (قابل ویرایش)  ۱۰) فاکتورهای یک فروشنده
///
/// قواعد: SQL پارامتری؛ حذف فیزیکی ممنوع (moves با is_deleted نرم)؛
/// تاریخ ذخیره ISO و نمایش شمسی در لایه UI؛ اعداد ذخیره انگلیسی.
library;

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../db/db.dart';
import '../utils.dart' show toPersianDigits;
import 'supervisor_service.dart' show AuditRepo;

class WarehouseReportService {
  // ─────────────────────── گزارش ۱: موجودی تعدادی/ریالی ───────────────────────
  /// کالا×انبار: وارد/خارج/مانده بازه + فی (میانگین موزون خرید) + موجودی ریال
  static Future<List<Map<String, Object?>>> stockReport({
    DateTime? from,
    DateTime? to,
    String partQuery = '',
    int? warehouseId,
    int? vendorId,
    bool nonZeroOnly = true,
  }) async {
    final db = await Db.instance();
    final where = <String>['COALESCE(m.is_deleted,0)=0'];
    final args = <Object?>[];
    if (from != null) {
      where.add('m.date >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('m.date < ?');
      args.add(to.add(const Duration(days: 1)).toIso8601String());
    }
    if (warehouseId != null) {
      where.add('m.warehouse_id = ?');
      args.add(warehouseId);
    }
    if (partQuery.trim().isNotEmpty) {
      where.add('(m.item_name LIKE ? OR m.part_id IN (SELECT id FROM parts WHERE name LIKE ?))');
      args.addAll(['%${partQuery.trim()}%', '%${partQuery.trim()}%']);
    }
    if (vendorId != null) {
      where.add(
          '(m.part_id IN (SELECT pi.part_id FROM purchase_items pi JOIN purchase_invoices pv ON pv.id = pi.invoice_id WHERE pv.vendor_id = ? AND pi.part_id IS NOT NULL))');
      args.add(vendorId);
    }
    final rows = (await db.rawQuery('''
      SELECT COALESCE(m.part_id, -m.id) AS row_key,
             m.item_name AS name,
             COALESCE(p.name, m.item_name) AS part_name,
             m.warehouse_id,
             w.name AS warehouse_name,
             MAX(m.unit_name) AS unit_name,
             SUM(CASE WHEN m.kind='in' THEN m.qty ELSE 0 END) AS in_qty,
             SUM(CASE WHEN m.kind='out' THEN m.qty ELSE 0 END) AS out_qty,
             SUM(CASE WHEN m.kind='in' THEN m.qty ELSE -m.qty END) AS net_qty,
             COALESCE(p.buy_price, MAX(m.cost_price), 0) AS unit_price
      FROM inventory_moves m
      LEFT JOIN parts p ON p.id = m.part_id
      LEFT JOIN warehouses w ON w.id = m.warehouse_id
      WHERE ${where.join(' AND ')}
      GROUP BY m.part_id, m.warehouse_id, m.item_name
      ORDER BY part_name COLLATE NOCASE ASC
    ''', args)).toList();
    final out = <Map<String, Object?>>[];
    for (final r in rows) {
      final net = ((r['net_qty'] ?? 0) as num).toInt();
      if (nonZeroOnly && net == 0) continue;
      final price = ((r['unit_price'] ?? 0) as num).toInt();
      out.add({
        ...r,
        'in_qty': ((r['in_qty'] ?? 0) as num).toInt(),
        'out_qty': ((r['out_qty'] ?? 0) as num).toInt(),
        'net_qty': net,
        'value': net * price,
      });
    }
    return out;
  }

  // ─────────────────────── گزارش ۲: کارتکس کالا ───────────────────────
  /// سطر ابتدای دوره + گردش با موجودی لحظه‌ای و میانگین موزون ریال + جمع انتها
  static Future<Map<String, Object?>> kardex({
    required int partId,
    DateTime? from,
    DateTime? to,
    int? warehouseId,
  }) async {
    final db = await Db.instance();
    // نام کالا
    String name = '';
    String unit = 'عدد';
    final ps = await db.query('parts', where: 'id=?', whereArgs: [partId], limit: 1);
    if (ps.isNotEmpty) {
      name = '${ps.first['name']}';
      final lastUnit = await db.rawQuery(
          'SELECT unit_name FROM inventory_moves WHERE part_id=? AND COALESCE(is_deleted,0)=0 ORDER BY id DESC LIMIT 1',
          [partId]);
      if (lastUnit.isNotEmpty) unit = '${lastUnit.first['unit_name']}';
    }
    double avg = ps.isNotEmpty ? ((ps.first['buy_price'] ?? 0) as num).toDouble() : 0;
    // ابتدای دوره — همه گردش‌های پیش از from
    int opening = 0;
    if (from != null) {
      final o = await db.rawQuery('''
        SELECT COALESCE(SUM(CASE WHEN kind='in' THEN qty ELSE -qty END),0) AS bal
        FROM inventory_moves
        WHERE part_id=? AND COALESCE(is_deleted,0)=0 AND date < ?
          ${warehouseId != null ? 'AND warehouse_id=${warehouseId as int}' : ''}
      ''', [partId, from.toIso8601String()]);
      opening = ((o.first['bal'] ?? 0) as num).toInt();
    }
    // گردش بازه
    final where = <String>['m.part_id = ?', 'COALESCE(m.is_deleted,0)=0'];
    final args = <Object?>[partId];
    if (warehouseId != null) {
      where.add('m.warehouse_id = ?');
      args.add(warehouseId);
    }
    if (from != null) {
      where.add('m.date >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('m.date < ?');
      args.add(to.add(const Duration(days: 1)).toIso8601String());
    }
    final moves = (await db.rawQuery('''
      SELECT m.*, ${warehouseId != null ? '' : 'w.name AS warehouse_name,'}
             pv.number AS doc_number
      FROM inventory_moves m
      LEFT JOIN warehouses w ON w.id = m.warehouse_id
      LEFT JOIN purchase_invoices pv ON pv.id = m.ref_id AND m.ref_kind='purchase'
      WHERE ${where.join(' AND ')}
      ORDER BY m.date ASC, m.id ASC
    ''', args)).toList();
    final rows = <Map<String, Object?>>[];
    int balance = opening;
    for (final m in moves) {
      final kind = '${m['kind']}';
      final qty = ((m['qty'] ?? 0) as num).toInt();
      final cost = ((m['cost_price'] ?? 0) as num).toInt();
      final isIn = kind == 'in';
      if (isIn && qty > 0) {
        avg = ((avg * balance) + (cost * qty)) / (balance + qty);
      }
      balance += isIn ? qty : -qty;
      rows.add({
        'date': '${m['date']}',
        'doc_kind': _docKindFa('${m['ref_kind']}'),
        'doc_no': '${m['doc_number'] ?? m['ref_id'] ?? ''}',
        'desc': '${m['note']}',
        'in_qty': isIn ? qty : 0,
        'out_qty': isIn ? 0 : qty,
        'balance': balance,
        'avg': avg.round(),
        'warehouse_name': '${m['warehouse_name'] ?? ''}',
        // نسخه ۳ — فاز ۹ (بند ۲۳): کلیدها برای ویرایش/حذف گردش و فرم مرجع
        'move_id': m['id'],
        'ref_kind': '${m['ref_kind']}',
        'ref_id': m['ref_id'],
        'part_id': m['part_id'],
        'qty': qty,
        'cost_price': m['cost_price'] ?? 0,
        'warehouse_id': m['warehouse_id'],
      });
    }
    int totalIn = 0, totalOut = 0;
    for (final r in rows) {
      totalIn += (r['in_qty'] as int);
      totalOut += (r['out_qty'] as int);
    }
    return {
      'part_name': name,
      'unit': unit,
      'opening': opening,
      'rows': rows,
      'total_in': totalIn,
      'total_out': totalOut,
      'ending': opening + totalIn - totalOut,
      'avg': avg.round(),
    };
  }

  static String _docKindFa(String refKind) {
    switch (refKind) {
      case 'purchase':
        return 'خرید';
      case 'sale':
        return 'فروش';
      case 'manual':
        return 'دستی';
      case 'personnel':
        return 'حواله پرسنل';
      case 'opening':
        return 'موجودی اولیه';
      case 'transfer':
        return 'انتقال انبار';
      case 'adjust':
        return 'اصلاح موجودی';
      case 'return':
        return 'برگشتی';
      case 'opening':
        return 'موجودی اولیه';
      default:
        return refKind.isEmpty ? 'سند' : refKind;
    }
  }

  // ─────────────────────── گزارش ۳: تفکیکی برچسب‌ها ───────────────────────
  static Future<List<Map<String, Object?>>> byLabels({
    String tag = '',
    int? warehouseId,
  }) async {
    final db = await Db.instance();
    final parts = (await db.query('parts', orderBy: 'name')).toList();
    // موجودی هر کالا در انبار انتخابی (یا کل) از گردش انبار
    final balances = <int, int>{};
    final mv = (await db.rawQuery('''
      SELECT part_id, COALESCE(SUM(CASE WHEN kind='in' THEN qty ELSE -qty END),0) AS bal
      FROM inventory_moves
      WHERE COALESCE(is_deleted,0)=0 AND part_id IS NOT NULL
        ${warehouseId != null ? 'AND warehouse_id=${warehouseId as int}' : ''}
      GROUP BY part_id
    ''')).toList();
    for (final r in mv) {
      balances[(r['part_id'] as int)] = ((r['bal'] ?? 0) as num).toInt();
    }
    final agg = <String, Map<String, Object?>>{};
    for (final p in parts) {
      final tags = '${p['tags'] ?? ''}'
          .split(RegExp(r'[,،]'))
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList();
      if (tags.isEmpty) tags.add('بدون برچسب');
      final stock = balances[(p['id'] as int)] ?? ((p['qty'] ?? 0) as num).toInt();
      final price = ((p['buy_price'] ?? 0) as num).toInt();
      for (final t in tags) {
        if (tag.trim().isNotEmpty && t != tag.trim()) continue;
        final a = agg.putIfAbsent(t, () => {
              'tag': t,
              'parts_count': 0,
              'qty': 0,
              'value': 0,
            });
        a['parts_count'] = ((a['parts_count'] ?? 0) as num).toInt() + 1;
        a['qty'] = ((a['qty'] ?? 0) as num).toInt() + stock;
        a['value'] = ((a['value'] ?? 0) as num).toInt() + stock * price;
        a['unit_price'] = price;
      }
    }
    return agg.values.toList()..sort((a, b) => '${a['tag']}'.compareTo('${b['tag']}'));
  }

  /// همه برچسب‌های تعریف‌شده برای فیلتر
  static Future<List<String>> allTags() async {
    final db = await Db.instance();
    final rows = await db.query('parts');
    final set = <String>{};
    for (final r in rows) {
      for (final t in '${r['tags'] ?? ''}'.split(RegExp(r'[,،]'))) {
        final t2 = t.trim();
        if (t2.isNotEmpty) set.add(t2);
      }
    }
    return set.toList()..sort();
  }

  // ─────────────────────── گزارش ۴: خرید انبار در بازه ───────────────────────
  static Future<List<Map<String, Object?>>> purchaseInRange({
    required DateTime from,
    required DateTime to,
    int? warehouseId,
  }) async {
    final db = await Db.instance();
    return (await db.rawQuery('''
      SELECT pi.name, pi.qty, pi.unit_name, pi.unit_cost,
             (pi.qty * pi.unit_cost) AS line_total,
             pv.number AS doc_number, pv.date AS invoice_date,
             COALESCE(w.name, 'انبار مرکزی') AS warehouse_name
      FROM purchase_items pi
      JOIN purchase_invoices pv ON pv.id = pi.invoice_id
      LEFT JOIN warehouses w ON w.id = pi.warehouse_id
      WHERE pv.date >= ? AND pv.date < ?
        ${warehouseId != null ? 'AND pi.warehouse_id=${warehouseId as int}' : ''}
      ORDER BY pv.date ASC, pi.id ASC
    ''', [from.toIso8601String(), to.add(const Duration(days: 1)).toIso8601String()]))
        .toList();
  }

  // ─────────────────────── گزارش ۵: حواله پرسنل ───────────────────────
  /// ثبت حواله جدید (خروج از انبار به پرسنل) — با لاگ در خودِ سند
  static Future<int> recordPersonnelHandover({
    required int? partId,
    required String itemName,
    required int qty,
    required int unitCost,
    required String receiver,
    required String unitName,
    required DateTime date,
    required int warehouseId,
    int? userId,
    String note = '',
  }) async {
    final db = await Db.instance();
    final id = await db.insert('inventory_moves', {
      'warehouse_id': warehouseId,
      'kind': 'out',
      'part_id': partId,
      'item_name': itemName,
      'qty': qty,
      'unit_name': unitName,
      'cost_price': unitCost,
      'date': date.toIso8601String(),
      'ref_kind': 'personnel',
      'ref_id': null,
      'note': 'تحویل‌گیرنده: $receiver${note.isEmpty ? '' : ' — $note'}',
      'user_id': userId,
    });
    // موجودی بانک قطعات هم کم شود
    if (partId != null) {
      await db.execute(
          'UPDATE parts SET qty = COALESCE(qty,0) - ? WHERE id = ?', [qty, partId]);
    }
    return id;
  }

  /// نسخه ۳ — فاز ۶ (بند ۱۳): ثبت موجودی اولیه کالا در انبار با مبلغ و
  /// بهای تمام‌شده — یک حرکت «in» با ref_kind='opening' ثبت می‌شود تا
  /// همه گزارش‌های مبتنی بر inventory_moves (موجودی/کارتکس/نقطه سفارش و…)
  /// موجودی اولیه را به‌صورت خودکار لحاظ کنند؛ بهای تمام‌شده در کارتکس به
  /// میانگین موزون وارد می‌شود.
  static Future<int> recordOpeningStock({
    required int? partId,
    required String itemName,
    required int qty,
    required int unitCost,
    required int warehouseId,
    required DateTime date,
    int? userId,
    String unitName = 'عدد',
    String note = '',
  }) async {
    final db = await Db.instance();
    final id = await db.insert('inventory_moves', {
      'warehouse_id': warehouseId,
      'kind': 'in',
      'part_id': partId,
      'item_name': itemName,
      'qty': qty,
      'unit_name': unitName,
      'cost_price': unitCost,
      'date': date.toIso8601String(),
      'ref_kind': 'opening',
      'ref_id': null,
      'note': 'موجودی اولیه${note.isEmpty ? '' : ' — $note'}',
      'user_id': userId,
    });
    // بانک قطعات هم به‌روز می‌شود؛ فی خرید اگر صفر بود با بهای اولیه پر می‌شود
    if (partId != null) {
      await db.execute(
          'UPDATE parts SET qty = COALESCE(qty,0) + ? WHERE id = ?', [qty, partId]);
      if (unitCost > 0) {
        await db.execute(
            'UPDATE parts SET buy_price = ? WHERE id = ? AND '
            'COALESCE(buy_price,0) = 0', [unitCost, partId]);
      }
    }
    return id;
  }

  /// نسخه ۳ — فاز ۶ (بند ۱۳): ترمیم همگام‌سازی انبار —
  /// یافتن حرکت‌های «out فروش» بی‌سر و برگرداندن کالا به انبار (بند ۲۱/۲۴)
  /// وقتی قلم سفارش حذف شده ولی حرکت انبار باقی مانده، کالا «گم شده» است.
  /// خروجی: تعداد ترمیم‌ها؛ هر ترمیم با لاگ حسابرسی ثبت می‌شود.
  // ═══ نسخه ۳ — فاز ۹ (بند ۲۳): کارتکس — ویرایش/حذف گردش + فرم مرجع ═══
  // قانون همگام‌سازی انبار (قاعده ۱۵): هر تغییر گردش بلافاصله parts.qty را
  // همگام می‌کند و در لاگ حسابرسی ثبت می‌شود. گردش‌های متصل به سند مالی
  // (خرید/فروش) فقط از فرم مرجع خود قابل اصلاح‌اند تا دفتر و انبار همیشه
  // با هم سازگار بمانند.

  /// آیا این گردش مستقیماً قابل ویرایش/حذف است؟
  static bool moveEditable(String refKind) {
    const direct = {'opening', 'personnel', 'manual', 'adjust', ''};
    return direct.contains(refKind);
  }

  /// همگام‌سازی parts.qty از کل گردش‌های غیرحذف‌شده (قانون طلایی انبار)
  static Future<void> recalcPartQty(DatabaseExecutor db, int partId) async {
    final r = await db.rawQuery('''
      SELECT COALESCE(SUM(CASE WHEN kind='in' THEN qty ELSE -qty END), 0) AS s
      FROM inventory_moves
      WHERE part_id = ? AND COALESCE(is_deleted,0) = 0 AND COALESCE(part_id,0) > 0
    ''', [partId]);
    final qty = ((r.first['s'] ?? 0) as num).toInt();
    await db.rawUpdate('UPDATE parts SET qty = ? WHERE id = ?', [qty, partId]);
  }

  /// ویرایش گردش: تعداد/بهای واحد/انبار — با همگام‌سازی خودکار موجودی
  static Future<void> updateKardexMove(int moveId,
      {int? qty, int? costPrice, int? warehouseId, String? note}) async {
    final db = await Db.instance();
    final rows = await db.query('inventory_moves',
        where: 'id = ?', whereArgs: [moveId], limit: 1);
    if (rows.isEmpty) return;
    final m = rows.first;
    if (!moveEditable('${m['ref_kind']}')) {
      throw StateError('این گردش به سند مالی متصل است — از فرم مرجع اصلاح شود');
    }
    final partId = m['part_id'] as int?;
    final oldQty = (m['qty'] ?? 0) as int;
    final newQty = qty ?? oldQty;
    final isIn = '${m['kind']}' == 'in';
    await db.transaction((txn) async {
      await txn.update('inventory_moves', {
        if (qty != null) 'qty': newQty,
        if (costPrice != null) 'cost_price': costPrice,
        if (warehouseId != null) 'warehouse_id': warehouseId,
        if (note != null) 'note': note,
      }, where: 'id = ?', whereArgs: [moveId]);
      if (partId != null && newQty != oldQty) {
        // اثر قدیمی کنار گذاشته و اثر جدید نشسته می‌شود + بازمحاسبه از منبع
        final delta = (isIn ? newQty - oldQty : oldQty - newQty);
        await txn.rawUpdate(
            'UPDATE parts SET qty = COALESCE(qty,0) + ? WHERE id = ?',
            [delta, partId]);
        await recalcPartQty(txn, partId);
      }
    });
    await AuditRepo.log('stock_move_edit',
        'گردش کارتکس #$moveId ویرایش شد — تعداد $oldQty به $newQty '
        '(${m['item_name']}) — موجودی همگام شد');
  }

  /// حذف گردش (نرم — قاعده ۱۱) — اثر آن از موجودی برگردانده می‌شود
  static Future<void> deleteKardexMove(int moveId) async {
    final db = await Db.instance();
    final rows = await db.query('inventory_moves',
        where: 'id = ?', whereArgs: [moveId], limit: 1);
    if (rows.isEmpty) return;
    final m = rows.first;
    if (!moveEditable('${m['ref_kind']}')) {
      throw StateError('این گردش به سند مالی متصل است — از فرم مرجع اصلاح شود');
    }
    final partId = m['part_id'] as int?;
    final qty = (m['qty'] ?? 0) as int;
    final kindFa = '${m['kind']}' == 'in' ? '$qty عدد ورود' : '$qty عدد خروج';
    await db.transaction((txn) async {
      await txn.update('inventory_moves', {'is_deleted': 1},
          where: 'id = ?', whereArgs: [moveId]);
      if (partId != null) {
        await recalcPartQty(txn, partId);
      }
    });
    await AuditRepo.log('stock_move_delete',
        'گردش کارتکس #$moveId حذف شد — $kindFa (${m['item_name']}) از موجودی برگردانده شد');
  }

  /// فرم مرجع گردش: مشخصات سند پشتیان هر ردیف کارتکس (بند ۲۳ — کلیک ردیف)
  static Future<Map<String, Object?>> moveReference(int moveId) async {
    final db = await Db.instance();
    final rows = await db.rawQuery('''
      SELECT m.*, w.name AS warehouse_name
      FROM inventory_moves m
      LEFT JOIN warehouses w ON w.id = m.warehouse_id
      WHERE m.id = ?
    ''', [moveId]);
    if (rows.isEmpty) return {};
    final m = rows.first;
    final out = Map<String, Object?>.from(m);
    final refKind = '${m['ref_kind']}';
    final refId = m['ref_id'] as int?;
    if (refKind == 'purchase' && refId != null) {
      final pv = await db.query('purchase_invoices',
          where: 'id = ?', whereArgs: [refId], limit: 1);
      if (pv.isNotEmpty) {
        out['ref_title'] = 'فاکتور خرید ${pv.first['number'] ?? ''}';
        out['ref_detail'] =
            'فروشنده: ${pv.first['vendor_name'] ?? '—'} | جمع: ${toPersianDigits('${pv.first['total'] ?? 0}')} تومان';
      }
    } else if (refKind == 'sale' && refId != null) {
      final t = await db.rawQuery('''
        SELECT t.code, c.name AS customer FROM tickets t
        LEFT JOIN customers c ON c.id = t.customer_id WHERE t.id = ?
      ''', [refId]);
      if (t.isNotEmpty) {
        out['ref_title'] = 'سفارش ${t.first['code']}';
        out['ref_detail'] = 'مشتری: ${t.first['customer'] ?? '—'}';
      }
    } else if (refKind == 'opening') {
      out['ref_title'] = 'موجودی اولیه کالا';
      out['ref_detail'] = 'ثبت‌شده از صفحه عملیات انبار (بند ۱۳)';
    } else if (refKind == 'personnel') {
      out['ref_title'] = 'حواله پرسنل';
      out['ref_detail'] = 'تحویل به پرسنل انبار — از گزارش حواله‌ها';
    }
    return out;
  }

  static Future<int> repairOrphanStockMoves() async {
    final db = await Db.instance();
    // حرکت‌های out فروش که برای آن‌ها قلم قطعه‌ای با هم‌سالیت در سفارش نیست
    final orphans = await db.rawQuery('''
      SELECT m.id, m.part_id, m.qty, m.ref_id AS ticket_id, m.item_name
      FROM inventory_moves m
      WHERE m.kind = 'out' AND m.ref_kind = 'sale'
        AND COALESCE(m.is_deleted,0) = 0
        AND COALESCE(m.part_id,0) > 0
        AND m.ref_id IS NOT NULL
        AND NOT EXISTS (
          SELECT 1 FROM ticket_items ti
          WHERE ti.ticket_id = m.ref_id
            AND ti.kind = 'part'
            AND COALESCE(ti.part_id, 0) = COALESCE(m.part_id, 0)
        )
    ''');
    var repaired = 0;
    for (final o in orphans) {
      final mid = o['id'] as int;
      final partId = o['part_id'] as int;
      final qty = o['qty'] as int;
      await db.transaction((txn) async {
        // حذف نرم حرکت بی‌سر — کالا به انبار برمی‌گردد
        await txn.update('inventory_moves', {'is_deleted': 1},
            where: 'id = ?', whereArgs: [mid]);
        await txn.rawUpdate(
            'UPDATE parts SET qty = COALESCE(qty,0) + ? WHERE id = ?',
            [qty, partId]);
      });
      await AuditRepo.log('stock_repair',
          'حرکت #$mid (${o['item_name']}) بی‌سر بود — $qty عدد به انبار برگشت '
          '(ترمیم خودکار بند ۲۱/۲۴)');
      repaired++;
    }
    return repaired;
  }

  /// حذف نرم حواله (قاعده ۱۱ — حذف فیزیکی ممنوع)
  static Future<void> softDeleteHandover(int moveId) async {
    final db = await Db.instance();
    final rows = await db.query('inventory_moves',
        where: 'id=? AND ref_kind=?', whereArgs: [moveId, 'personnel'], limit: 1);
    if (rows.isEmpty) return;
    final m = rows.first;
    await db.update('inventory_moves', {'is_deleted': 1},
        where: 'id=?', whereArgs: [moveId]);
    // برگرداندن موجودی قطعه
    final pid = m['part_id'] as int?;
    if (pid != null) {
      await db.execute(
          'UPDATE parts SET qty = COALESCE(qty,0) + ? WHERE id = ?',
          [(m['qty'] ?? 0) as int, pid]);
    }
  }

  static Future<List<Map<String, Object?>>> personnelHandovers({
    DateTime? from,
    DateTime? to,
    int? warehouseId,
  }) async {
    final db = await Db.instance();
    final where = <String>[
      "ref_kind='personnel'",
      'COALESCE(is_deleted,0)=0'
    ];
    final args = <Object?>[];
    if (from != null) {
      where.add('date >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('date < ?');
      args.add(to.add(const Duration(days: 1)).toIso8601String());
    }
    if (warehouseId != null) {
      where.add('warehouse_id = ?');
      args.add(warehouseId);
    }
    return (await db.rawQuery('''
      SELECT m.*, w.name AS warehouse_name
      FROM inventory_moves m
      LEFT JOIN warehouses w ON w.id = m.warehouse_id
      WHERE ${where.join(' AND ')}
      ORDER BY m.date DESC, m.id DESC
    ''', args)).toList();
  }

  // ─────────────────────── گزارش ۶: کلی خرید از فروشندگان ───────────────────────
  static Future<List<Map<String, Object?>>> vendorPurchasesSummary({
    required DateTime from,
    required DateTime to,
  }) async {
    final db = await Db.instance();
    return (await db.rawQuery('''
      SELECT vendor_name,
             SUM(total) AS total_all,
             SUM(discount) AS discount_all,
             SUM(paid) AS paid_all,
             SUM(total - discount - paid) AS debt_all,
             COUNT(*) AS invoice_count
      FROM purchase_invoices
      WHERE date >= ? AND date < ?
      GROUP BY vendor_name
      ORDER BY total_all DESC
    ''', [from.toIso8601String(), to.add(const Duration(days: 1)).toIso8601String()]))
        .toList();
  }

  // ─────────────────────── گزارش ۷: ریز خرید از فروشندگان ───────────────────────
  static Future<List<Map<String, Object?>>> vendorPurchasesDetail({
    required DateTime from,
    required DateTime to,
    int? vendorId,
  }) async {
    final db = await Db.instance();
    return (await db.rawQuery('''
      SELECT pv.number AS doc_number, pv.date AS invoice_date,
             pv.vendor_name, pv.paid AS invoice_paid, pv.status AS invoice_status,
             pi.name, pi.qty, pi.unit_name, pi.unit_cost,
             (pi.qty * pi.unit_cost) AS line_total
      FROM purchase_items pi
      JOIN purchase_invoices pv ON pv.id = pi.invoice_id
      WHERE pv.date >= ? AND pv.date < ?
        ${vendorId != null ? 'AND pv.vendor_id=${vendorId as int}' : ''}
      ORDER BY pv.date ASC, pv.id ASC, pi.id ASC
    ''', [from.toIso8601String(), to.add(const Duration(days: 1)).toIso8601String()]))
        .toList();
  }

  // ─────────────────────── گزارش ۸: کالاهای موجود گارانتی‌دار ───────────────────────
  static Future<List<Map<String, Object?>>> warrantyStock() async {
    final db = await Db.instance();
    final rows = (await db.rawQuery('''
      SELECT pi.id, pi.name, pi.qty AS bought_qty, pi.unit_cost, pi.warranty_months,
             pi.warehouse_id, COALESCE(w.name,'انبار مرکزی') AS warehouse_name,
             pv.date AS invoice_date, pi.part_id
      FROM purchase_items pi
      JOIN purchase_invoices pv ON pv.id = pi.invoice_id
      LEFT JOIN warehouses w ON w.id = pi.warehouse_id
      WHERE (pi.has_warranty = 1 OR pi.has_warranty = 1)
      ORDER BY pv.date DESC
    ''')).toList();
    // موجودی فعلی هر قطعه در همان انبار (فقط «موجود»)
    final bal = <String, int>{};
    final mv = (await db.rawQuery('''
      SELECT part_id, warehouse_id,
             COALESCE(SUM(CASE WHEN kind='in' THEN qty ELSE -qty END),0) AS b
      FROM inventory_moves
      WHERE COALESCE(is_deleted,0)=0 AND part_id IS NOT NULL
      GROUP BY part_id, warehouse_id
    ''')).toList();
    for (final r in mv) {
      bal['${r['part_id']}_${r['warehouse_id']}'] = ((r['b'] ?? 0) as num).toInt();
    }
    final out = <Map<String, Object?>>[];
    for (final r in rows) {
      final pid = r['part_id'] as int?;
      final wid = r['warehouse_id'] as int?;
      final stock =
          pid != null ? (bal['${pid}_${wid ?? 0}'] ?? 0) : ((r['bought_qty'] ?? 0) as num).toInt();
      if (stock <= 0) continue;
      // انقضا: تاریخ فاکتور + مدت ماه (محاسبه میلادی؛ نمایش شمسی در UI)
      final invDate = DateTime.tryParse('${r['invoice_date']}') ?? DateTime.now();
      final expiry = DateTime(invDate.year, invDate.month + ((r['warranty_months'] ?? 0) as num).toInt(), invDate.day);
      out.add({
        ...r,
        'stock_qty': stock,
        'value': stock * ((r['unit_cost'] ?? 0) as num).toInt(),
        'expiry_date': expiry.toIso8601String(),
      });
    }
    return out;
  }

  // ─────────────────────── گزارش ۹: نقطه سفارش (قابل ویرایش) ───────────────────────
  static Future<List<Map<String, Object?>>> reorderPoints({
    int? warehouseId,
    String partQuery = '',
  }) async {
    final db = await Db.instance();
    final where = <String>['p.reorder_point > 0'];
    final args = <Object?>[];
    if (partQuery.trim().isNotEmpty) {
      where.add('p.name LIKE ?');
      args.add('%${partQuery.trim()}%');
    }
    final rows = (await db.rawQuery('''
      SELECT p.id, p.name, p.reorder_point, p.min_qty, p.reorder_note, p.qty AS global_qty
      FROM parts p
      WHERE ${where.join(' AND ')}
      ORDER BY p.name COLLATE NOCASE
    ''', args)).toList();
    // موجودی از دفتر گردش انبار (مرجع حسابداری) — بدون فیلتر: همه انبارها؛
    // کالای بدون گردش → موجودی بانک قطعات (parts.qty)
    final stockMap = <int, int>{};
    final orderedMap = <int, int>{};
    final mvArgs = <Object?>[];
    if (warehouseId != null) mvArgs.add(warehouseId);
    final mv = (await db.rawQuery('''
      SELECT part_id, COALESCE(SUM(CASE WHEN kind='in' THEN qty ELSE -qty END),0) AS b
      FROM inventory_moves
      WHERE COALESCE(is_deleted,0)=0 AND part_id IS NOT NULL
        ${warehouseId != null ? 'AND warehouse_id=?' : ''}
      GROUP BY part_id
    ''', mvArgs)).toList();
    for (final r in mv) {
      stockMap[r['part_id'] as int] = ((r['b'] ?? 0) as num).toInt();
    }
    final op = (await db.rawQuery('''
      SELECT pi.part_id, COALESCE(SUM(pi.qty),0) AS q
      FROM purchase_items pi
      JOIN purchase_invoices pv ON pv.id = pi.invoice_id
      WHERE pv.status='open' AND pi.part_id IS NOT NULL
      GROUP BY pi.part_id
    ''')).toList();
    for (final r in op) {
      orderedMap[r['part_id'] as int] = ((r['q'] ?? 0) as num).toInt();
    }
    final out = <Map<String, Object?>>[];
    for (final r in rows) {
      final id = r['id'] as int;
      final stock = stockMap[id] ?? ((r['global_qty'] ?? 0) as num).toInt();
      final point = ((r['reorder_point'] ?? 0) as num).toInt();
      out.add({
        ...r,
        'stock_qty': stock,
        'ordered_qty': orderedMap[id] ?? 0,
        'suggested_qty': point - stock > 0 ? point - stock : 0,
      });
    }
    return out;
  }

  /// ویرایش نقطه سفارش/حداقل/توضیح — با ثبت در لاگ حسابرسی
  static Future<void> saveReorderPoint({
    required int partId,
    required int reorderPoint,
    required int minQty,
    required String note,
    int? userId,
  }) async {
    final db = await Db.instance();
    await db.update('parts', {
      'reorder_point': reorderPoint,
      'min_qty': minQty,
      'reorder_note': note,
    }, where: 'id=?', whereArgs: [partId]);
    await db.insert('audit_log', {
      'action': 'reorder_point_update',
      'detail':
          'parts#$partId — نقطه سفارش: $reorderPoint | حداقل: $minQty | $note',
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  // ─────────────────────── گزارش ۱۰: فاکتورهای یک فروشنده در همه انبارها ───────────────────────
  static Future<List<Map<String, Object?>>> vendorInvoicesAllWarehouses({
    required int vendorId,
    required DateTime from,
    required DateTime to,
  }) async {
    final db = await Db.instance();
    final invs = (await db.rawQuery('''
      SELECT id, number, date, vendor_name, total, discount, paid, status
      FROM purchase_invoices
      WHERE vendor_id = ? AND date >= ? AND date < ?
      ORDER BY date DESC, id DESC
    ''', [vendorId, from.toIso8601String(), to.add(const Duration(days: 1)).toIso8601String()]))
        .toList();
    final out = <Map<String, Object?>>[];
    for (final inv in invs) {
      final agg = (await db.rawQuery(
          'SELECT COUNT(*) AS n, COALESCE(SUM(qty),0) AS q, COALESCE(AVG(unit_cost),0) AS avg_cost FROM purchase_items WHERE invoice_id=?',
          [inv['id']])).first;
      final total = ((inv['total'] ?? 0) as num).toInt();
      final paid = ((inv['paid'] ?? 0) as num).toInt();
      final discount = ((inv['discount'] ?? 0) as num).toInt();
      out.add({
        ...inv,
        'items_count': ((agg['n'] ?? 0) as num).toInt(),
        'items_qty': ((agg['q'] ?? 0) as num).toInt(),
        'avg_cost': ((agg['avg_cost'] ?? 0) as num).round(),
        'debt': total - discount - paid,
        'buy_type': paid >= (total - discount) ? 'نقدی' : 'اعتباری',
      });
    }
    return out;
  }

  // ─────────────────────── کمکی: انبارها/فروشندگان برای فیلترها ───────────────────────
  static Future<List<Map<String, Object?>>> warehouses() async =>
      (await (await Db.instance()).query('warehouses', orderBy: 'id')).toList();

  static Future<List<Map<String, Object?>>> vendors() async =>
      (await (await Db.instance()).query('vendors', orderBy: 'name')).toList();
}
