/// حسابداری سبک و انبارداری (نسخه ۰.۱۵) — مخزن‌ها + موتور پست‌کردن خودکار
///
/// قرارداد مانده اشخاص: `balance = Σdebit − Σcredit`
/// - مثبت = شخص به ما بدهکار (مشتری)
/// - منفی = شخص از ما طلبکار است (فروشنده)
/// قواعد پست‌کردن در docs/v0.15_PHASES.md (فاز ۰) ثبت شده است.
library;

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db/db.dart';

class AccountingRepo {
  // ── واحدها ──
  static Future<List<Map<String, Object?>>> units() async =>
      (await (await Db.instance()).query('units', orderBy: 'id')).toList();
  static Future<int> addUnit(String name) async =>
      (await Db.instance()).insert('units', {'name': name.trim()});
  static Future<void> deleteUnit(int id) async =>
      (await Db.instance()).delete('units', where: 'id=?', whereArgs: [id]);

  // ── فروشندگان ──
  // v3.6.5 — جستجو بر اساس نام/تلفن/کد ملی/برچسب‌ها/یادداشت (درخواست آیتم ۱ و ۲)
  static Future<List<Map<String, Object?>>> vendors({String q = ''}) async {
    final db = await Db.instance();
    if (q.isEmpty) {
      return (await db.query('vendors', orderBy: 'name')).toList();
    }
    return (await db.query('vendors',
            where: 'name LIKE ? OR phone LIKE ? OR national_id LIKE ? '
                'OR tags LIKE ? OR note LIKE ?',
            whereArgs: ['%$q%', '%$q%', '%$q%', '%$q%', '%$q%'],
            orderBy: 'name'))
        .toList();
  }

  static Future<int> addVendor(Map<String, Object?> v) async {
    final db = await Db.instance();
    final m = {...v}..['created_at'] = DateTime.now().toIso8601String();
    return db.insert('vendors', m);
  }

  static Future<int> updateVendor(int id, Map<String, Object?> v) async =>
      (await Db.instance())
          .update('vendors', v, where: 'id=?', whereArgs: [id]);

  static Future<void> deleteVendor(int id) async =>
      (await Db.instance()).delete('vendors', where: 'id=?', whereArgs: [id]);

  /// v3.6.5 — حذف امن فروشنده: فروشنده دارای فاکتور خرید حذف نمی‌شود
  static Future<bool> deleteVendorIfNoDocs(int id) async {
    final db = await Db.instance();
    final rows = await db.query('purchase_invoices',
        columns: ['COUNT(*) AS n'], where: 'vendor_id = ?', whereArgs: [id]);
    final n = (rows.first['n'] ?? 0) as int;
    if (n > 0) return false;
    await deleteVendor(id);
    return true;
  }

  // ── برچسب‌ها (v3.6.5 — آیتم ۲) — جدول متمرکز labels با scope ──
  // scope: customer | vendor | user | part
  static Future<List<Map<String, Object?>>> labels({String scope = ''}) async {
    final db = await Db.instance();
    if (scope.isEmpty) {
      return (await db.query('labels', orderBy: 'scope, title')).toList();
    }
    return (await db.query('labels',
            where: 'scope = ?', whereArgs: [scope], orderBy: 'title'))
        .toList();
  }

  /// همه برچسب‌های ثبت‌شده به‌صورت متن جدا با «،» برای scope مشخص
  static Future<List<String>> labelTitles(String scope) async =>
      (await labels(scope: scope)).map((r) => r['title'] as String).toList();

  static Future<int> addLabel(String title, String scope,
      {String note = ''}) async {
    final db = await Db.instance();
    return db.insert(
        'labels',
        {
          'title': title.trim(),
          'scope': scope,
          'note': note,
          'created_at': DateTime.now().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Future<void> updateLabel(int id, String title,
          {String note = ''}) async =>
      (await Db.instance()).update(
          'labels', {'title': title.trim(), 'note': note},
          where: 'id=?', whereArgs: [id]);

  static Future<void> deleteLabel(int id) async =>
      (await Db.instance()).delete('labels', where: 'id=?', whereArgs: [id]);

  // ── انبارها ──
  static Future<List<Map<String, Object?>>> warehouses() async =>
      (await (await Db.instance()).query('warehouses', orderBy: 'id')).toList();
  static Future<int> addWarehouse(String name, String kind) async =>
      (await Db.instance()).insert('warehouses', {'name': name, 'kind': kind});
  static Future<void> deleteWarehouse(int id) async => (await Db.instance())
      .delete('warehouses', where: 'id=?', whereArgs: [id]);
  static Future<int> defaultCentralWarehouse() async {
    final ws = await warehouses();
    for (final w in ws) {
      if (w['kind'] == 'central') return w['id'] as int;
    }
    return ws.first['id'] as int;
  }

  // ── صندوق‌ها و حساب‌های بانکی ──
  static Future<List<Map<String, Object?>>> cashboxes() async =>
      (await (await Db.instance()).query('cashboxes', orderBy: 'id')).toList();
  static Future<List<Map<String, Object?>>> bankAccounts() async =>
      (await (await Db.instance()).query('bank_accounts', orderBy: 'id'))
          .toList();
  static Future<int> addCashbox(String name, int opening,
      {String note = ''}) async {
    final db = await Db.instance();
    return db.insert('cashboxes', {
      'name': name,
      'opening_balance': opening,
      'balance': opening,
      'note': note,
    });
  }

  static Future<int> addBankAccount(Map<String, Object?> b) async {
    final db = await Db.instance();
    final m = {...b};
    m['balance'] = m['opening_balance'] ?? 0;
    return db.insert('bank_accounts', m);
  }

  static Future<void> updateCashbox(int id, Map<String, Object?> m) async =>
      (await Db.instance())
          .update('cashboxes', m, where: 'id=?', whereArgs: [id]);
  static Future<void> updateBank(int id, Map<String, Object?> m) async =>
      (await Db.instance())
          .update('bank_accounts', m, where: 'id=?', whereArgs: [id]);
  static Future<void> deleteCashbox(int id) async =>
      (await Db.instance()).delete('cashboxes', where: 'id=?', whereArgs: [id]);
  static Future<void> deleteBank(int id) async => (await Db.instance())
      .delete('bank_accounts', where: 'id=?', whereArgs: [id]);

  static Future<Map<String, Object?>?> sourceById(
      String source, int? id) async {
    if (id == null) return null;
    final rows = source == 'bank' ? await bankAccounts() : await cashboxes();
    for (final r in rows) {
      if (r['id'] == id) return r;
    }
    return null;
  }

  // ── فاکتور خرید ──
  static Future<List<Map<String, Object?>>> purchaseInvoices(
      {DateTime? from, DateTime? to}) async {
    final db = await Db.instance();
    final where = <String>[];
    final args = <Object?>[];
    if (from != null) {
      where.add('date >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('date < ?');
      args.add(to.add(const Duration(days: 1)).toIso8601String());
    }
    return (await db.query('purchase_invoices',
            where: where.isEmpty ? null : where.join(' AND '),
            whereArgs: args.isEmpty ? null : args,
            orderBy: 'date DESC, id DESC'))
        .toList();
  }

  /// فاز ۶-بقایا (K-1): اقلام با نام انبار مقصد هر قلم (LEFT JOIN warehouses)
  static Future<List<Map<String, Object?>>> purchaseItems(int invoiceId) async {
    final db = await Db.instance();
    return (await db.rawQuery('''
      SELECT pi.*, COALESCE(w.name, 'انبار مرکزی') AS warehouse_name
      FROM purchase_items pi
      LEFT JOIN warehouses w ON w.id = pi.warehouse_id
      WHERE pi.invoice_id = ?
      ORDER BY pi.id ASC
    ''', [invoiceId])).toList();
  }

  static Future<List<Map<String, Object?>>> overheads(int invoiceId) async =>
      (await (await Db.instance()).query('overhead_costs',
              where: 'invoice_id=?', whereArgs: [invoiceId]))
          .toList();

  /// حذف فاکتور خرید فقط وقتی پرداخت یا سربار نداشته باشد — وگرنه استثنا
  /// (تا دفتر حساب و موجودی صندوق/بانک خراب نشود)؛ در حذف، گردش انبار و
  /// دفتر حساب فروشنده هم برمی‌گردد.
  static Future<void> deletePurchaseInvoice(int id) async {
    final db = await Db.instance();
    final ops = await db.query('account_ops',
        where: "ref_kind='purchase' AND ref_id=?", whereArgs: [id]);
    if (ops.isNotEmpty) {
      throw Exception(
          'این فاکتور پرداخت/سربار ثبت‌شده دارد؛ ابتدا از بخش عملیات صندوق پرداخت‌ها را بررسی کنید');
    }
    final heads = await db
        .query('overhead_costs', where: 'invoice_id=?', whereArgs: [id]);
    if (heads.isNotEmpty) {
      throw Exception(
          'این فاکتور هزینه سربار دارد؛ حذف برای حفظ صحت بهای تمام‌شده مجاز نیست');
    }
    // برگشت گردش انبار — ورودهای این فاکتور حذف و موجودی قطعات اصلاح می‌شود
    final moves = await db.query('inventory_moves',
        where: "ref_kind='purchase' AND ref_id=?", whereArgs: [id]);
    for (final mv in moves) {
      final partId = mv['part_id'] as int?;
      final qty = ((mv['qty'] ?? 0) as num).toInt();
      if (partId != null) {
        await db.rawUpdate(
            'UPDATE parts SET qty = MAX(0, qty - ?) WHERE id = ?',
            [qty, partId]);
      }
    }
    await db.delete('inventory_moves',
        where: "ref_kind='purchase' AND ref_id=?", whereArgs: [id]);
    // برگشت دفتر حساب فروشنده
    await db.delete('ledger',
        where: "ref_kind='purchase' AND ref_id=?", whereArgs: [id]);
    await db.delete('purchase_items', where: 'invoice_id=?', whereArgs: [id]);
    await db.delete('overhead_costs', where: 'invoice_id=?', whereArgs: [id]);
    await db.delete('purchase_invoices', where: 'id=?', whereArgs: [id]);
  }

  /// فاز ۷ (K-4): اصلاح سربرگ فاکتور خرید (شماره/تاریخ/تخفیف/یادداشت).
  /// تغییر تخفیف، بستانکاری فروشنده در دفتر حساب را هم هم‌زمان اصلاح می‌کند
  /// (بستانکار = کل − تخفیف) و در audit_log ثبت می‌شود.
  static Future<void> updatePurchaseInvoiceMeta({
    required int id,
    String? number,
    DateTime? date,
    int? discount,
    String? note,
    int? userId,
  }) async {
    final db = await Db.instance();
    final rows = await db.query('purchase_invoices',
        where: 'id=?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) throw Exception('فاکتور خرید یافت نشد');
    final inv = rows.first;
    final upd = <String, Object?>{};
    final changes = <String>[];
    if (number != null &&
        number.trim().isNotEmpty &&
        number.trim() != '${inv['number']}') {
      upd['number'] = number.trim();
      changes.add('شماره: ${inv['number']} ← ${number.trim()}');
    }
    if (date != null) {
      final d = date.toIso8601String();
      if (d != '${inv['date']}') {
        upd['date'] = d;
        changes.add('تاریخ ← $d');
      }
    }
    if (note != null && note != '${inv['note']}') {
      upd['note'] = note;
      changes.add('یادداشت ویرایش شد');
    }
    if (discount != null) {
      if (discount < 0) throw Exception('تخفیف منفی مجاز نیست');
      final oldD = ((inv['discount'] ?? 0) as num).toInt();
      if (discount != oldD) {
        if (discount > ((inv['total'] ?? 0) as num).toInt()) {
          throw Exception('تخفیف نمی‌تواند از مبلغ کل بیشتر باشد');
        }
        upd['discount'] = discount;
        // اصلاح بستانکاری فروشنده در دفتر حساب (بستانکار = کل − تخفیف)
        final total = ((inv['total'] ?? 0) as num).toInt();
        await db.update('ledger', {'credit': total - discount},
            where: "ref_kind='purchase' AND ref_id=? AND credit>0",
            whereArgs: [id]);
        changes.add('تخفیف: $oldD ← $discount');
      }
    }
    if (upd.isEmpty) return;
    await db.update('purchase_invoices', upd, where: 'id=?', whereArgs: [id]);
    await db.insert('audit_log', {
      'action': 'purchase_meta_edit',
      'detail': 'اصلاح فاکتور خرید #${inv['number']} — ${changes.join('، ')}'
          '${userId != null ? ' — کاربر #$userId' : ''}',
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// فاز ۷ (K-4): تغییر گارانتی / انبار ذخیره یک قلم فاکتور خرید.
  /// تغییر انبار، گردش انبار همان قلم از این فاکتور را همگام می‌کند و
  /// هر دو تغییر در audit_log ثبت می‌شوند.
  static Future<void> updatePurchaseItemFlags({
    required int itemId,
    required int invoiceId,
    int? warrantyMonths,
    bool? hasWarranty,
    int? warehouseId,
    int? userId,
  }) async {
    final db = await Db.instance();
    final rows = await db.query('purchase_items',
        where: 'id=?', whereArgs: [itemId], limit: 1);
    if (rows.isEmpty) throw Exception('قلم یافت نشد');
    final it = rows.first;
    final changes = <String>[];
    if (hasWarranty != null || warrantyMonths != null) {
      final oldM = ((it['warranty_months'] ?? 0) as num).toInt();
      final hw =
          (hasWarranty ?? (((it['has_warranty'] ?? 0) as num).toInt() == 1))
              ? 1
              : 0;
      final wm = warrantyMonths ?? oldM;
      if (wm < 0) throw Exception('مدت گارانتی منفی مجاز نیست');
      await db.update(
          'purchase_items', {'has_warranty': hw, 'warranty_months': wm},
          where: 'id=?', whereArgs: [itemId]);
      if (oldM != wm || hw != ((it['has_warranty'] ?? 0) as num).toInt()) {
        changes.add('گارانتی: ${hw == 1 ? '$wm ماه' : 'بدون گارانتی'}');
      }
    }
    if (warehouseId != null &&
        warehouseId != ((it['warehouse_id'] ?? 0) as num).toInt()) {
      await db.update('purchase_items', {'warehouse_id': warehouseId},
          where: 'id=?', whereArgs: [itemId]);
      // همگام‌سازی گردش انبار همان قلم از این فاکتور
      await db.rawUpdate(
          "UPDATE inventory_moves SET warehouse_id=? "
          "WHERE ref_kind='purchase' AND ref_id=? AND item_name=? "
          "AND COALESCE(part_id,-1)=?",
          [warehouseId, invoiceId, it['name'], (it['part_id'] as int?) ?? -1]);
      changes.add('انبار ذخیره ← انبار #$warehouseId');
    }
    if (changes.isEmpty) return;
    await db.insert('audit_log', {
      'action': 'purchase_item_edit',
      'detail': 'قلم «${it['name']}» فاکتور خرید #$invoiceId — '
          '${changes.join('، ')}'
          '${userId != null ? ' — کاربر #$userId' : ''}',
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  // ── دفتر حساب ──
  static Future<List<Map<String, Object?>>> ledgerOf(
          String partyType, int partyId) async =>
      (await (await Db.instance()).query('ledger',
              where: 'party_type=? AND party_id=?',
              whereArgs: [partyType, partyId],
              orderBy: 'date, id'))
          .toList();

  static Future<int> personBalance(String partyType, int partyId) async {
    final db = await Db.instance();
    final r = await db.rawQuery(
        'SELECT COALESCE(SUM(debit),0)-COALESCE(SUM(credit),0) b FROM ledger '
        'WHERE party_type=? AND party_id=?',
        [partyType, partyId]);
    return ((r.first['b'] ?? 0) as num).toInt();
  }

  /// v2.5.2 — حسابرسی عمیق: بدهی فاکتورهای باز هر مشتری با **فرمول مانده
  /// نسخه ۴** `(total-discount-returned)-(paid-refunded)` — قبلاً فرمول قدیمی
  /// v2 (بدون برگشت‌ها) در صفحه بدهکاران بود و مشتریِ برگشت‌دار بدهی بزرگ‌تر
  /// از واقعیت می‌دید (قانون فاز ۲ نسخه ۴: همه نمایش‌های مانده با همین فرمول).
  /// پیش‌فاکتورها هم مثل سابق در بدهی می‌مانند (مورد ۸ نسخه ۲.۳).
  static Future<List<Map<String, Object?>>> invoiceDebtsByCustomer() async {
    final db = await Db.instance();
    final rows = await db.rawQuery('''
      SELECT c.id AS customer_id, c.name AS party_name,
             COALESCE(SUM((i.total - COALESCE(i.discount,0) - COALESCE(i.returned,0)) -
                          (i.paid - COALESCE(i.refunded,0))), 0) AS inv_debt
      FROM invoices i
      JOIN tickets t ON t.id = i.ticket_id
      JOIN customers c ON c.id = t.customer_id
      WHERE (i.status IS NULL OR i.status != 'cancelled')
      GROUP BY c.id HAVING inv_debt > 0
    ''');
    return rows;
  }

  /// همه اشخاص با مانده — برای گزارش بدهکاران/بستانکاران
  static Future<List<Map<String, Object?>>> allParties() async {
    final db = await Db.instance();
    final rows = await db.rawQuery('''
SELECT party_type, party_id, MAX(party_name) party_name,
       COALESCE(SUM(debit),0) d, COALESCE(SUM(credit),0) c,
       COALESCE(SUM(debit),0)-COALESCE(SUM(credit),0) balance
FROM ledger GROUP BY party_type, party_id ORDER BY balance DESC''');
    return rows;
  }

  /// v2.5.2 — حسابرسی عمیق: فاکتورهای باز خرید برای صفحه صندوق — کوئری
  /// پارامتری (قانون ۱۲) و تاریخ‌پایه؛ از ایندکس تست‌پذیر است.
  static Future<List<Map<String, Object?>>> openPurchaseInvoices(
      {DateTime? from, DateTime? to}) async {
    final db = await Db.instance();
    final rangeFrom = from?.toIso8601String();
    final rangeTo = to?.add(const Duration(days: 1)).toIso8601String();
    return db.rawQuery(
        "SELECT * FROM purchase_invoices WHERE status = 'open'"
        '${rangeFrom != null ? ' AND date >= ?' : ''}'
        '${rangeTo != null ? ' AND date < ?' : ''} ORDER BY date DESC',
        [
          if (rangeFrom != null) rangeFrom,
          if (rangeTo != null) rangeTo,
        ]);
  }

  /// v2.5.2 — حسابرسی عمیق: فاکتورهای باز فروش برای صفحه صندوق — کوئری
  /// پارامتری (قانون ۱۲) و مانده باز با **فرمول مانده نسخه ۴**؛ ستون
  /// ذخیره‌شده remaining بعد از ثبت برگشت قدیمی است و استفاده از آن
  /// فاکتورِ تسویه‌شده با برگشت را همچنان «باز» نشان می‌داد.
  static Future<List<Map<String, Object?>>> openSalesInvoices(
      {DateTime? from, DateTime? to}) async {
    final db = await Db.instance();
    final rangeFrom = from?.toIso8601String();
    final rangeTo = to?.add(const Duration(days: 1)).toIso8601String();
    return db.rawQuery(
        'SELECT i.*, t.code ticket_code, c.name customer_name, '
        'c.id customer_id, t.id tid '
        'FROM invoices i '
        'JOIN tickets t ON t.id = i.ticket_id '
        'JOIN customers c ON c.id = t.customer_id '
        "WHERE i.kind = 'final' AND (i.status IS NULL OR i.status != 'cancelled') "
        'AND ((i.total - COALESCE(i.discount,0) - COALESCE(i.returned,0)) '
        '- (i.paid - COALESCE(i.refunded,0))) > 0'
        '${rangeFrom != null ? ' AND i.issued_at >= ?' : ''}'
        '${rangeTo != null ? ' AND i.issued_at < ?' : ''} '
        'ORDER BY i.issued_at DESC',
        [
          if (rangeFrom != null) rangeFrom,
          if (rangeTo != null) rangeTo,
        ]);
  }

  static Future<List<Map<String, Object?>>> accountOps(
      {DateTime? from, DateTime? to}) async {
    final db = await Db.instance();
    final where = <String>[];
    final args = <Object?>[];
    if (from != null) {
      where.add('date >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('date < ?');
      args.add(to.add(const Duration(days: 1)).toIso8601String());
    }
    return (await db.query('account_ops',
            where: where.isEmpty ? null : where.join(' AND '),
            whereArgs: args.isEmpty ? null : args,
            orderBy: 'date DESC, id DESC'))
        .toList();
  }

  // ── گردش انبار ──
  static Future<List<Map<String, Object?>>> inventoryMoves(
      {int? warehouseId}) async {
    final db = await Db.instance();
    return (await db.query('inventory_moves',
            where: warehouseId == null ? null : 'warehouse_id=?',
            whereArgs: [warehouseId],
            orderBy: 'date DESC, id DESC'))
        .toList();
  }
}

// ═══ موتور حسابداری — پست‌کردن خودکار ═══
class AccountingService {
  /// ثبت فاکتور خرید: بستانکار شدن فروشنده + ورود کالا به انبار
  /// [items]: {name, qty, unitId, unitName, unitCost, partId?,
  /// has_warranty/hasWarranty, warranty_months/warrantyMonths, note}
  /// (فاز ۹: هر دو قرارداد کلید پذیرفته می‌شود — فرم خرید snake_case است)
  /// [initialPays]: {amount, source('cashbox'|'bank'), sourceId, fishNo, date}
  static Future<int> createPurchaseInvoice({
    required String number,
    required int? vendorId,
    required String vendorName,
    required DateTime date,
    int discount = 0,
    String note = '',
    required List<Map<String, Object?>> items,
    List<Map<String, Object?>> initialPays = const [],
    int? warehouseId,
    int? userId,
  }) async {
    final db = await Db.instance();
    // RT-001/FIN-002 (v3.6.1) — ثبت فاکتور خرید اتمیک شد: فاکتور + اقلام +
    // گردش انبار + بهای قطعات + دفتر فروشنده + پرداخت‌های اولیه همه داخل یک
    // تراکنش — هر خطای میانی همه را برمی‌گرداند (نه فاکتور بدون قلم)
    return db.transaction((txn) async {
      final total = items.fold<int>(
          0,
          (s, it) =>
              s +
              ((it['qty'] as num?)?.toInt() ?? 1) *
                  ((it['unitCost'] as num?)?.toInt() ?? 0));
      final wh = warehouseId ?? await _defaultCentralWarehouseTxn(txn);
      final invId = await txn.insert('purchase_invoices', {
        'number': number,
        'vendor_id': vendorId,
        'vendor_name': vendorName,
        'date': date.toIso8601String(),
        'total': total,
        'discount': discount,
        'paid': 0,
        'overhead_total': 0,
        'status': 'open',
        'note': note,
        'created_by': userId,
        'created_at': date.toIso8601String(),
      });
      // اقلام + گردش انبار — فاز ۶-بقایا (K-1): انبار مقصد هر قلم مستقل است؛
      // قلم بدون انبار → انبار سطح فاکتور → انبار مرکزی
      for (final it in items) {
        final qty = ((it['qty'] as num?)?.toInt() ?? 1);
        final unitCost = ((it['unitCost'] as num?)?.toInt() ?? 0);
        final partId = it['partId'] as int?;
        final itemWh = (it['warehouseId'] as int?) ?? warehouseId ?? wh;
        await txn.insert('purchase_items', {
          'invoice_id': invId,
          'part_id': partId,
          'name': it['name'],
          'qty': qty,
          'unit_id': it['unitId'],
          'unit_name': it['unitName'] ?? 'عدد',
          'unit_cost': unitCost,
          // فاز ۹: هر دو کلید has_warranty/hasWarranty پذیرفته می‌شود
          'has_warranty': (it['has_warranty'] == true ||
                  it['has_warranty'] == 1 ||
                  it['hasWarranty'] == true ||
                  it['hasWarranty'] == 1)
              ? 1
              : 0,
          'warranty_months':
              (((it['warranty_months'] ?? it['warrantyMonths']) as num?)
                      ?.toInt() ??
                  0),
          'cost_price': unitCost,
          'warehouse_id': itemWh,
          'note': it['note'] ?? '',
        });
        // انبار مقصد همان قلم: ورود کالا
        await txn.insert('inventory_moves', {
          'warehouse_id': itemWh,
          'kind': 'in',
          'part_id': partId,
          'item_name': it['name'],
          'qty': qty,
          'unit_name': it['unitName'] ?? 'عدد',
          'cost_price': unitCost,
          'date': date.toIso8601String(),
          'ref_kind': 'purchase',
          'ref_id': invId,
          'note': 'خرید — فاکتور $number',
          'user_id': userId,
        });
        // قطعه موجود: افزایش موجودی + میانگین موزون بهای خرید
        if (partId != null) {
          await _partReceive(txn, partId, qty, unitCost);
        }
      }
      // بستانکار شدن فروشنده — مانده منفی یعنی از ما طلبکار است
      await _post(
        db: txn,
        partyType: 'supplier',
        partyId: vendorId ?? 0,
        partyName: vendorName,
        credit: total - discount,
        description: 'فاکتور خرید $number',
        date: date,
        refKind: 'purchase',
        refId: invId,
        userId: userId,
      );
      // پرداخت‌های اولیه در لحظه ثبت — داخل همان تراکنش (RT-001)
      for (final pay in initialPays) {
        final amount = ((pay['amount'] as num?)?.toInt() ?? 0);
        if (amount <= 0) continue;
        await _payPurchaseInvoiceTxn(
          txn,
          invoiceId: invId,
          vendorId: vendorId,
          vendorName: vendorName,
          amount: amount,
          source: (pay['source'] ?? 'cashbox') as String,
          sourceId: pay['sourceId'] as int?,
          fishNo: (pay['fishNo'] ?? '') as String,
          date: pay['date'] is DateTime
              ? pay['date'] as DateTime
              : DateTime.tryParse('${pay['date']}') ?? date,
          note: 'پرداخت در ثبت فاکتور',
          userId: userId,
        );
      }
      return invId;
    });
  }

  /// RT-001 — انبار مرکزی پیش‌فرض با executor تراکنش (بدون اتصال موازی)
  static Future<int> _defaultCentralWarehouseTxn(DatabaseExecutor db) async {
    final ws = await db.query('warehouses');
    for (final w in ws) {
      if (w['kind'] == 'central') return w['id'] as int;
    }
    return ws.isEmpty ? 0 : (ws.first['id'] as int);
  }

  /// ورود قطعه به بانک قطعات با میانگین موزون — منبع: anbaronline.ir/p/1764
  /// RT-001 — با executor تراکنش کار می‌کند (نه اتصال مستقل)
  static Future<void> _partReceive(
      DatabaseExecutor db, int partId, int qty, int unitCost) async {
    final rows =
        await db.query('parts', where: 'id=?', whereArgs: [partId], limit: 1);
    if (rows.isEmpty) return;
    final part = rows.first;
    final oldQty = ((part['qty'] ?? 0) as num).toInt();
    final oldCost = ((part['buy_price'] ?? 0) as num).toInt();
    final newQty = oldQty + qty;
    // میانگین موزون: (بای موجودی قدیم + بای خرید جدید) ÷ تعداد کل
    final avg = newQty > 0
        ? (((oldQty * oldCost) + (qty * unitCost)) / newQty).round()
        : unitCost;
    await db.update('parts', {'qty': newQty, 'buy_price': avg},
        where: 'id=?', whereArgs: [partId]);
  }

  /// خروج قطعه از انبار هنگام فاکتور فروش/سفارش
  /// RT-001 (v3.6.1) — اتمیک: گردش انبار + کاهش موجودی قطعه در یک تراکنش
  static Future<void> consumePart({
    required int? partId,
    required String name,
    required int qty,
    required int costPrice,
    required DateTime date,
    required int ticketId,
    int? userId,
    // v2.2 — انبار مقصد خروج قطعه (انتخاب کاربر در پیکر انبار)
    int? warehouseId,
  }) async {
    final db = await Db.instance();
    return db.transaction((txn) => _consumePartTxn(txn,
        partId: partId,
        name: name,
        qty: qty,
        costPrice: costPrice,
        date: date,
        ticketId: ticketId,
        userId: userId,
        warehouseId: warehouseId));
  }

  static Future<void> _consumePartTxn(
    DatabaseExecutor db, {
    required int? partId,
    required String name,
    required int qty,
    required int costPrice,
    required DateTime date,
    required int ticketId,
    int? userId,
    int? warehouseId,
  }) async {
    final wh = warehouseId ?? await _defaultCentralWarehouseTxn(db);
    // PROD-001 (v3.6.1) — فروش بیش از موجودی انبار مقصد ممنوع:
    // قبلاً حرکت خروج کامل ثبت و parts.qty با MAX(0,…) بی‌صدا به صفر
    // clamp می‌شد — انبار و کالا از واقعیت جدا می‌شدند. اکنون ثبت رد می‌شود.
    if (partId != null && partId > 0) {
      final availRows = await db.rawQuery('''
        SELECT COALESCE(SUM(CASE WHEN kind = 'in' THEN qty ELSE -qty END), 0) AS s
        FROM inventory_moves
        WHERE warehouse_id = ? AND part_id = ? AND COALESCE(is_deleted, 0) = 0
      ''', [wh, partId]);
      final avail = ((availRows.first['s'] ?? 0) as num).toInt();
      if (qty > avail) {
        throw StateError(
            'موجودی «$name» در انبار تنها $avail عدد است — ثبت $qty عدد ممکن نیست');
      }
    }
    await db.insert('inventory_moves', {
      'warehouse_id': wh,
      'kind': 'out',
      'part_id': partId,
      'item_name': name,
      'qty': qty,
      'unit_name': 'عدد',
      'cost_price': costPrice,
      'date': date.toIso8601String(),
      'ref_kind': 'sale',
      'ref_id': ticketId,
      'note': 'فروش — مصرف در سفارش',
      'user_id': userId,
    });
    if (partId != null) {
      await db.rawUpdate(
          'UPDATE parts SET qty = MAX(0, qty - ?) WHERE id = ?', [qty, partId]);
    }
  }

  /// هزینه سربار فاکتور خرید — پرداخت از صندوق/بانک + تخصیص به بهای تمام‌شده
  /// تخصیص به نسبت مبلغ هر قلم (روش استاندارد هزینه‌یابی)؛ بازمحاسبه کل اقلام.
  static Future<void> addOverhead({
    required int invoiceId,
    required String title,
    required int amount,
    required String payFrom,
    required int? sourceId,
    required String sourceName,
    required String payee,
    required DateTime date,
    String fishNo = '',
    String note = '',
    int? userId,
  }) async {
    final db = await Db.instance();
    // RT-001/FIN-002 (v3.6.1) — اتمیک: سربار + فاکتور + منبع + صندوق + تخصیص
    return db.transaction((txn) => _addOverheadTxn(
          txn,
          invoiceId: invoiceId,
          title: title,
          amount: amount,
          payFrom: payFrom,
          sourceId: sourceId,
          sourceName: sourceName,
          payee: payee,
          date: date,
          fishNo: fishNo,
          note: note,
          userId: userId,
        ));
  }

  static Future<void> _addOverheadTxn(
    DatabaseExecutor db, {
    required int invoiceId,
    required String title,
    required int amount,
    required String payFrom,
    required int? sourceId,
    required String sourceName,
    required String payee,
    required DateTime date,
    String fishNo = '',
    String note = '',
    int? userId,
  }) async {
    await db.insert('overhead_costs', {
      'invoice_id': invoiceId,
      'title': title,
      'amount': amount,
      'pay_from': payFrom,
      'source_id': sourceId,
      'source_name': sourceName,
      'payee': payee,
      'date': date.toIso8601String(),
      'fish_no': fishNo,
      'note': note,
      'user_id': userId,
    });
    await db.rawUpdate(
        'UPDATE purchase_invoices SET overhead_total = overhead_total + ? '
        'WHERE id = ?',
        [amount, invoiceId]);
    // کاهش موجودی منبع پرداخت
    await _applySource(db, payFrom, sourceId, -amount);
    // عملیات صندوق قابل رهگیری
    await db.insert('account_ops', {
      'kind': 'pay',
      'party_type': 'other',
      'party_id': null,
      'party_name': payee,
      'amount': amount,
      'date': date.toIso8601String(),
      'fish_no': fishNo,
      'source': payFrom,
      'source_id': sourceId,
      'source_name': sourceName,
      'ref_kind': 'overhead',
      'ref_id': invoiceId,
      'note': 'سربار فاکتور خرید — $title',
      'user_id': userId,
      'created_at': date.toIso8601String(),
    });
    // تخصیص سربار به بهای تمام‌شده اقلام — داخل همان تراکنش
    await _reallocateOverhead(db, invoiceId);
  }

  /// بازمحاسبه cost_price همه اقلام فاکتور: سهم سربار به نسبت مبلغ قلم
  /// RT-001 — با executor تراکنش کار می‌کند
  static Future<void> _reallocateOverhead(
      DatabaseExecutor db, int invoiceId) async {
    final items = await db
        .query('purchase_items', where: 'invoice_id=?', whereArgs: [invoiceId]);
    final inv = await db.query('purchase_invoices',
        where: 'id=?', whereArgs: [invoiceId], limit: 1);
    if (items.isEmpty || inv.isEmpty) return;
    final overhead = ((inv.first['overhead_total'] ?? 0) as num).toInt();
    final total = items.fold<int>(
        0,
        (s, it) =>
            s +
            ((it['qty'] as num?)?.toInt() ?? 1) *
                ((it['unit_cost'] as num?)?.toInt() ?? 0));
    var allocated = 0;
    final list = items.toList();
    for (var i = 0; i < list.length; i++) {
      final it = list[i];
      final qty = ((it['qty'] as num?)?.toInt() ?? 1);
      final unitCost = ((it['unit_cost'] as num?)?.toInt() ?? 0);
      final itemTotal = qty * unitCost;
      // v3.5 — باقی‌مانده رُندینگ روی آخرین قلم می‌افتد تا Σسهم دقیقا برابر سربار شود
      final share = (i == list.length - 1 && total > 0)
          ? overhead - allocated
          : (total > 0 ? (overhead * itemTotal / total).round() : 0);
      if (i < list.length - 1) allocated += share;
      final costPrice = unitCost + (qty > 0 ? share ~/ qty : 0);
      await db.update('purchase_items', {'cost_price': costPrice},
          where: 'id=?', whereArgs: [it['id']]);
    }
    // FIN-003 (v3.6.1) — باقیماندهٔ تقسیم صحیح سهم سربار (share ~/ qty)
    // روی آخرین قلم گرد می‌شود تا Σ(qty × cost_price) تا حد واحد آخر دقیقاً
    // برابر بهای کل + سربار شود
    final after = await db
        .query('purchase_items', where: 'invoice_id=?', whereArgs: [invoiceId]);
    if (after.isNotEmpty) {
      var spent = 0;
      var target = overhead;
      for (final it in after) {
        final q = ((it['qty'] ?? 1) as num).toInt();
        final uc = ((it['unit_cost'] ?? 0) as num).toInt();
        final cp = ((it['cost_price'] ?? 0) as num).toInt();
        spent += q * cp;
        target += q * uc;
      }
      if (spent != target) {
        final last = after.last;
        final q = ((last['qty'] ?? 1) as num).toInt();
        final cp = ((last['cost_price'] ?? 0) as num).toInt();
        final fix = ((target - spent) / q).round();
        await db.update('purchase_items', {'cost_price': cp + fix},
            where: 'id=?', whereArgs: [last['id']]);
      }
    }
  }

  /// پرداخت به فروشنده (تسویه فاکتور خرید) از صندوق/بانک
  /// RT-001/FIN-002 (v3.6.1) — اتمیک: منبع + paid + account_ops + ledger + وضعیت
  /// RT-002 (v3.6.1) — idempotency با client_uuid (دوبار-زنی بی‌اثر)
  static Future<void> payPurchaseInvoice({
    required int invoiceId,
    required int? vendorId,
    required String vendorName,
    required int amount,
    required String source,
    required int? sourceId,
    required String fishNo,
    required DateTime date,
    String note = '',
    int? userId,
    String clientUuid = '',
  }) async {
    final db = await Db.instance();
    return db.transaction((txn) => _payPurchaseInvoiceTxn(
          txn,
          invoiceId: invoiceId,
          vendorId: vendorId,
          vendorName: vendorName,
          amount: amount,
          source: source,
          sourceId: sourceId,
          fishNo: fishNo,
          date: date,
          note: note,
          userId: userId,
          clientUuid: clientUuid,
        ));
  }

  static Future<void> _payPurchaseInvoiceTxn(
    DatabaseExecutor db, {
    required int invoiceId,
    required int? vendorId,
    required String vendorName,
    required int amount,
    required String source,
    required int? sourceId,
    required String fishNo,
    required DateTime date,
    String note = '',
    int? userId,
    String clientUuid = '',
  }) async {
    // RT-002 (v3.6.1) — همان client_uuid قبلاً ثبت شده = درخواست تکراری؛ بی‌اثر
    if (clientUuid.isNotEmpty) {
      final dup = await db.query('account_ops',
          where: "client_uuid=? AND ref_kind='purchase' AND kind='pay'",
          whereArgs: [clientUuid],
          limit: 1);
      if (dup.isNotEmpty) return;
    }
    // فاز ۵ Commercial 3.0 — گارد پرداخت: مبلغ مثبت و ≤ مانده خالص نسخه ۴
    // (کل − تخفیف − برگشتی) − (پرداختی − وجه‌برگشتی) — پرداخت تکراری/بیش از
    // مانده هرگز ثبت نمی‌شود (کشف‌شده با تطبیق مستقل فاز ۵)
    final rows0 = await db.query('purchase_invoices',
        where: 'id=?', whereArgs: [invoiceId], limit: 1);
    if (rows0.isEmpty) {
      throw ArgumentError('فاکتور خرید یافت نشد');
    }
    final inv0 = rows0.first;
    final remaining0 = ((inv0['total'] ?? 0) as num).toInt() -
        ((inv0['discount'] ?? 0) as num).toInt() -
        ((inv0['returned'] ?? 0) as num).toInt() -
        (((inv0['paid'] ?? 0) as num).toInt() -
            ((inv0['refunded'] ?? 0) as num).toInt());
    if (amount <= 0) {
      throw ArgumentError('مبلغ پرداخت باید مثبت باشد');
    }
    if (amount > remaining0) {
      throw ArgumentError(
          'پرداخت بیش از مانده فاکتور — مانده: $remaining0، درخواست: $amount');
    }
    final srcName = await _applySource(db, source, sourceId, -amount);
    await db.rawUpdate(
        'UPDATE purchase_invoices SET paid = paid + ? WHERE id = ?',
        [amount, invoiceId]);
    await db.insert('account_ops', {
      'kind': 'pay',
      'party_type': 'supplier',
      'party_id': vendorId,
      'party_name': vendorName,
      'amount': amount,
      'date': date.toIso8601String(),
      'fish_no': fishNo,
      'source': source,
      'source_id': sourceId,
      'source_name': srcName,
      'ref_kind': 'purchase',
      'ref_id': invoiceId,
      'note': note,
      'user_id': userId,
      'created_at': date.toIso8601String(),
      if (clientUuid.isNotEmpty) 'client_uuid': clientUuid, // RT-002
    });
    await _post(
      db: db,
      partyType: 'supplier',
      partyId: vendorId ?? 0,
      partyName: vendorName,
      debit: amount,
      description: 'پرداخت بابت فاکتور خرید$note',
      date: date,
      refKind: 'purchase',
      refId: invoiceId,
      opSource: source,
      opSourceId: sourceId,
      fishNo: fishNo,
      userId: userId,
    );
    // وضعیت تسویه — نسخه ۴: مانده خالص با لحاظ برگشت از خرید
    final rows = await db.query('purchase_invoices',
        where: 'id=?', whereArgs: [invoiceId], limit: 1);
    if (rows.isNotEmpty) {
      final inv = rows.first;
      final remaining = ((inv['total'] ?? 0) as num).toInt() -
          ((inv['discount'] ?? 0) as num).toInt() -
          ((inv['returned'] ?? 0) as num).toInt() -
          (((inv['paid'] ?? 0) as num).toInt() -
              ((inv['refunded'] ?? 0) as num).toInt());
      await db.update(
          'purchase_invoices', {'status': remaining <= 0 ? 'settled' : 'open'},
          where: 'id=?', whereArgs: [invoiceId]);
    }
  }

  /// دریافت از مشتری (فاکتور فروش/سفارش) — هماهنگ با جدول payments موجود
  /// [ticketId] اختیاری؛ اگر داده شود ردیف payments هم ثبت می‌شود تا صفحات
  /// فعلی صندوق/سود بدون اختلال کار کنند.
  /// RT-001/FIN-002 (v3.6.1) — اتمیک: منبع + account_ops + payments + ledger
  /// RT-002 (v3.6.1) — idempotency با client_uuid (دوبار-زنی بی‌اثر)
  /// FIN-010 (v3.6.1) — سقف دریافت: بیش از مانده فاکتور رد می‌شود
  static Future<int> receiveFromCustomer({
    required int? customerId,
    required String customerName,
    required int amount,
    required String source,
    required int? sourceId,
    required String fishNo,
    required DateTime date,
    int? ticketId,
    int? invoiceId,
    String note = '',
    int? userId,
    // v2.2 — نوع پرداخت ثبت‌شده در جدول payments (بیعانه/نهایی)
    String paymentKind = 'settle',
    String clientUuid = '',
  }) async {
    final db = await Db.instance();
    return db.transaction((txn) => _receiveFromCustomerTxn(
          txn,
          customerId: customerId,
          customerName: customerName,
          amount: amount,
          source: source,
          sourceId: sourceId,
          fishNo: fishNo,
          date: date,
          ticketId: ticketId,
          invoiceId: invoiceId,
          note: note,
          userId: userId,
          paymentKind: paymentKind,
          clientUuid: clientUuid,
        ));
  }

  static Future<int> _receiveFromCustomerTxn(
    DatabaseExecutor db, {
    required int? customerId,
    required String customerName,
    required int amount,
    required String source,
    required int? sourceId,
    required String fishNo,
    required DateTime date,
    int? ticketId,
    int? invoiceId,
    String note = '',
    int? userId,
    String paymentKind = 'settle',
    String clientUuid = '',
  }) async {
    // RT-002 (v3.6.1) — همان client_uuid قبلاً ثبت شده = درخواست تکراری؛
    // شناسه عملیات موجود برگردانده می‌شود (بدون ثبت دوباره)
    if (clientUuid.isNotEmpty) {
      final dup = await db.query('account_ops',
          where: "client_uuid=? AND kind='receive'",
          whereArgs: [clientUuid],
          limit: 1);
      if (dup.isNotEmpty) return dup.first['id'] as int;
    }
    // FIN-010 (v3.6.1) — سقف دریافت: مبلغ نمی‌تواند مانده فاکتور را ببلعد
    // (فرمول نسخه ۴: کل − تخفیف − برگشتی − پرداختی خالص)
    if (invoiceId != null && amount > 0) {
      final inv = await db.query('invoices',
          where: 'id=?', whereArgs: [invoiceId], limit: 1);
      if (inv.isNotEmpty) {
        final r = inv.first;
        final remaining = (((r['total'] ?? 0) as num).toInt() -
                ((r['discount'] ?? 0) as num).toInt() -
                ((r['returned'] ?? 0) as num).toInt()) -
            (((r['paid'] ?? 0) as num).toInt() -
                ((r['refunded'] ?? 0) as num).toInt());
        if (amount > remaining) {
          throw ArgumentError(
              'دریافت بیش از مانده فاکتور — مانده: $remaining، درخواست: $amount');
        }
      }
    }
    final srcName = await _applySource(db, source, sourceId, amount);
    final opId = await db.insert('account_ops', {
      'kind': 'receive',
      'party_type': 'customer',
      'party_id': customerId,
      'party_name': customerName,
      'amount': amount,
      'date': date.toIso8601String(),
      'fish_no': fishNo,
      'source': source,
      'source_id': sourceId,
      'source_name': srcName,
      'ref_kind': ticketId != null ? 'sale' : 'manual',
      'ref_id': invoiceId ?? ticketId,
      'note': note,
      'user_id': userId,
      'created_at': date.toIso8601String(),
      if (clientUuid.isNotEmpty) 'client_uuid': clientUuid, // RT-002
    });
    if (ticketId != null) {
      // v2.2 — ردیف payments با مقصد دقیق واریز + شماره فیش + نوع پرداخت
      final destName = srcName;
      await db.insert('payments', {
        'ticket_id': ticketId,
        'amount': amount,
        'method': source,
        'kind': paymentKind,
        'user_id': userId,
        'dest_kind': source,
        'dest_id': sourceId,
        'dest_name': destName,
        'fish_no': fishNo,
        'op_id': opId,
        'created_at': date.toIso8601String(),
      });
    }
    await _post(
      db: db,
      partyType: 'customer',
      partyId: customerId ?? 0,
      partyName: customerName,
      credit: amount,
      description: 'دریافت از مشتری$note',
      date: date,
      refKind: ticketId != null ? 'sale' : 'manual',
      refId: invoiceId ?? ticketId,
      opId: opId,
      opSource: source,
      opSourceId: sourceId,
      fishNo: fishNo,
      userId: userId,
    );
    return opId;
  }

  /// بدهکار شدن مشتری هنگام صدور فاکتور فروش
  static Future<void> postSaleInvoice({
    required int? customerId,
    required String customerName,
    required int netAmount,
    required DateTime date,
    required int ticketId,
    required int invoiceId,
    String note = '',
    int? userId,
  }) async {
    final db = await Db.instance();
    return postSaleInvoiceInside(db,
        customerId: customerId,
        customerName: customerName,
        netAmount: netAmount,
        date: date,
        ticketId: ticketId,
        invoiceId: invoiceId,
        note: note,
        userId: userId);
  }

  /// PKG-P1 (3.8.1) — نسخه درون‌تراکنشی postSaleInvoice: همان ایده‌مپوتنت‌بودن،
  /// اما روی Executor داده‌شده تا صدور فاکتور اتمیک بماند (بدون اتصال مستقل)
  static Future<void> postSaleInvoiceInside(
    DatabaseExecutor db, {
    required int? customerId,
    required String customerName,
    required int netAmount,
    required DateTime date,
    required int ticketId,
    required int invoiceId,
    String note = '',
    int? userId,
  }) async {
    // v3.5 — ایده‌مپوتنت: ردیف بدهکاری همین فاکتور موجود است؟ فقط مبلغ sync می‌شود
    // (مسیرهای قدیمی که خودشان پست می‌کردند دوباره بی‌اثر می‌شوند — پست دوبله ممنوع)
    final existing = await db.query('ledger',
        where: "ref_kind='sale' AND ref_id=? AND debit>0",
        whereArgs: [invoiceId],
        limit: 1);
    if (existing.isNotEmpty) {
      if (((existing.first['debit'] ?? 0) as num).toInt() != netAmount) {
        await db.update('ledger', {'debit': netAmount},
            where: 'id=?', whereArgs: [existing.first['id'] as int]);
      }
      return;
    }
    await _post(
      db: db,
      partyType: 'customer',
      partyId: customerId ?? 0,
      partyName: customerName,
      debit: netAmount,
      description: 'فاکتور فروش$note',
      date: date,
      refKind: 'sale',
      refId: invoiceId,
      userId: userId,
    );
  }

  /// R1-FIN-003 (4.0.1) — پست لجرِ «دریافت از مشتری» فقط به‌صورت ردیف دفتر،
  /// درون‌تراکنشی — برای پرداخت‌هایی که از موبایل با pushRows می‌آیند
  /// (ردیف payments خودش از گوشی می‌رسد و نباید دوباره ساخته شود).
  /// namespace تمیز: ref_kind='payment' با ref_id = شناسه ردیف payment —
  /// هم برخورد ref_id با ticket/فاکتور (JSH-FIN-001) را دور می‌زند هم
  /// dedup قطعی می‌دهد (یک ردیف دفتر به‌ازای هر payment).
  static Future<void> postPaymentLedgerInside(
    DatabaseExecutor db, {
    required int? customerId,
    required String customerName,
    required int credit,
    required DateTime date,
    required String refKind,
    required int refId,
    String note = '',
    String fishNo = '',
    int? userId,
  }) async {
    if (credit <= 0) return;
    final existing = await db.query('ledger',
        where: 'ref_kind=? AND ref_id=? AND credit>0',
        whereArgs: [refKind, refId],
        limit: 1);
    if (existing.isNotEmpty) {
      // sync مبلغ — ویرایش مبلغ پرداخت روی گوشی به دفتر هم می‌رسد
      if (((existing.first['credit'] ?? 0) as num).toInt() != credit) {
        await db.update('ledger', {'credit': credit},
            where: 'id=?', whereArgs: [existing.first['id'] as int]);
      }
      return;
    }
    await _post(
      db: db,
      partyType: 'customer',
      partyId: customerId ?? 0,
      partyName: customerName,
      credit: credit,
      description: 'دریافت از مشتری (سینک موبایل)$note',
      date: date,
      refKind: refKind,
      refId: refId,
      fishNo: fishNo,
      userId: userId,
    );
  }

  /// R9-FIN-003 (4.1.0) — حرکت صندوق/بانک پرداخت موبایل، درون‌تراکنشی.
  ///
  /// تصمیم محصول (ثبت‌شده در رجیستری ممیزی): پرداخت‌هایی که از گوشی با
  /// pushRows می‌رسند، همانند پرداخت ثبت‌شده در PC باید موجودی منبع وجه
  /// (صندوق/بانک) را تغییر دهند. مقصد وجه به این ترتیب تفکیک می‌شود:
  ///   ۱) dest_kind + dest_id معتبر از خود ردیف گوشی؛
  ///   ۲) وگرنه بر اساس method: bank → نخستین حساب بانکی، بقیه → نخستین صندوق؛
  ///   ۳) نبود هیچ حسابی → بدون دلتای موجودی (همان رفتار PC با destId تهی).
  /// ردیف payments خودش از گوشی درج/به‌روزرسانی شده — اینجا فقط دلتای
  /// موجودی + account_ops (ایده‌مپوتنت با client_uuid) پست و op_id به
  /// payments وصل می‌شود. ویرایش مبلغ روی گوشی → دلتای تفاوت اعمال
  /// می‌شود، نه پست دوبله.
  static Future<int?> postMobileReceiveInside(
    DatabaseExecutor db, {
    required String clientUuid,
    required int? customerId,
    required String customerName,
    required int amount,
    required String source,
    required int? sourceId,
    required String fishNo,
    required DateTime date,
    int? ticketId,
    int? paymentId,
    int? userId,
  }) async {
    if (amount <= 0) return null;
    // ایده‌مپوتنت + هم‌گامی مبلغ ویرایش‌شدهٔ گوشی
    if (clientUuid.isNotEmpty) {
      final dup = await db.query('account_ops',
          where: "client_uuid=? AND kind='receive'",
          whereArgs: [clientUuid],
          limit: 1);
      if (dup.isNotEmpty) {
        final opId = dup.first['id'] as int;
        final old = ((dup.first['amount'] ?? 0) as num).toInt();
        if (old != amount) {
          await _applySource(db, '${dup.first['source'] ?? source}',
              dup.first['source_id'] as int?, amount - old);
          await db.update('account_ops', {'amount': amount},
              where: 'id=?', whereArgs: [opId]);
        }
        if (paymentId != null) {
          await db.update('payments', {'op_id': opId},
              where: 'id=?', whereArgs: [paymentId]);
        }
        return opId;
      }
    }
    final srcName = await _applySource(db, source, sourceId, amount);
    final opId = await db.insert('account_ops', {
      'kind': 'receive',
      'party_type': 'customer',
      'party_id': customerId,
      'party_name': customerName,
      'amount': amount,
      'date': date.toIso8601String(),
      'fish_no': fishNo,
      'source': source,
      'source_id': sourceId,
      'source_name': srcName,
      'ref_kind': ticketId != null ? 'sale' : 'manual',
      'ref_id': ticketId,
      'note': 'دریافت از مشتری (سینک موبایل)',
      'user_id': userId,
      'created_at': date.toIso8601String(),
      if (clientUuid.isNotEmpty) 'client_uuid': clientUuid,
    });
    if (paymentId != null) {
      await db.update('payments', {'op_id': opId},
          where: 'id=?', whereArgs: [paymentId]);
    }
    return opId;
  }

  /// حذف اثر یک عملیات حسابداری (ویرایش/حذف عملیات صندوق) — فقط برای ops دستی
  /// RT-001/FIN-002 (v3.6.1) — اتمیک: منبع + دفتر + فاکتور + payments + ops
  static Future<void> reverseOp(Map<String, Object?> op) async {
    final db = await Db.instance();
    return db.transaction((txn) => _reverseOpTxn(txn, op));
  }

  /// FIN-011 (v3.6.1) — وارون عملیات مالی داخل تراکنش جاری (مثلاً حذف کامل
  /// فاکتور) — بدون بازکردن تراکنش تازه (قاتل قفل)
  static Future<void> reverseOpInside(
          DatabaseExecutor db, Map<String, Object?> op) =>
      _reverseOpTxn(db, op);

  static Future<void> _reverseOpTxn(
      DatabaseExecutor db, Map<String, Object?> op) async {
    final amount = ((op['amount'] ?? 0) as num).toInt();
    final source = (op['source'] ?? 'cashbox') as String;
    final sourceId = op['source_id'] as int?;
    // برگشت موجودی منبع
    await _applySource(
        db, source, sourceId, (op['kind'] == 'pay') ? amount : -amount);
    // برگشت قلم دفتر — با حذف ردیف‌های مرتبط با این op
    await db.delete('ledger', where: 'op_id=?', whereArgs: [op['id']]);
    // برگشت پرداخت فاکتور خرید + بازگردانی وضعیت تسویه (BUG-07b)
    if (op['ref_kind'] == 'purchase' && op['kind'] == 'pay') {
      await db.rawUpdate(
          'UPDATE purchase_invoices SET paid = MAX(0, paid - ?) WHERE id = ?',
          [amount, op['ref_id']]);
      final inv = await db.query('purchase_invoices',
          where: 'id=?', whereArgs: [op['ref_id']], limit: 1);
      if (inv.isNotEmpty) {
        final r = inv.first;
        final remaining = ((r['total'] ?? 0) as num).toInt() -
            ((r['discount'] ?? 0) as num).toInt() -
            ((r['returned'] ?? 0) as num).toInt() -
            (((r['paid'] ?? 0) as num).toInt() -
                ((r['refunded'] ?? 0) as num).toInt());
        await db.update(
            'purchase_invoices', {'status': remaining > 0 ? 'open' : 'settled'},
            where: 'id=?', whereArgs: [op['ref_id']]);
      }
    }
    // v3.5 (BUG-07a) — ردیف payments متصل به این عملیات هم حذف می‌شود
    // تا paidSum پرداختِ حذف‌شده را دوباره نبیند
    await db.delete('payments', where: 'op_id = ?', whereArgs: [op['id']]);
    await db.delete('account_ops', where: 'id=?', whereArgs: [op['id']]);
  }

  // ── ابزارهای داخلی ──
  static Future<String> _applySource(
      DatabaseExecutor db, String source, int? sourceId, int delta) async {
    String name = source == 'bank' ? 'حساب بانکی' : 'صندوق';
    if (sourceId != null) {
      final table = source == 'bank' ? 'bank_accounts' : 'cashboxes';
      final rows =
          await db.query(table, where: 'id=?', whereArgs: [sourceId], limit: 1);
      if (rows.isNotEmpty) {
        name = (rows.first['name'] ?? name) as String;
        final newBal = ((rows.first['balance'] ?? 0) as num).toInt() + delta;
        await db.update(table, {'balance': newBal},
            where: 'id=?', whereArgs: [sourceId]);
      }
    }
    return name;
  }

  /// نسخه ۴ — تنظیم موجودی مقصد (صندوق/پوز/بانک) برای سندهای برگشتی:
  /// مثبت = ورود وجه، منفی = خروج وجه — نام مقصد برای لاگ برمی‌گردد.
  static Future<String> applySourceDelta(
          String source, int? sourceId, int delta) async =>
      _applySource(await Db.instance(), source, sourceId, delta);

  /// ثبت یک قلم دفتر حساب — بدهکار یا بستانکار
  static Future<int> _post({
    required DatabaseExecutor db,
    required String partyType,
    required int partyId,
    required String partyName,
    int debit = 0,
    int credit = 0,
    required String description,
    required DateTime date,
    required String refKind,
    int? refId,
    int? opId,
    String? opSource,
    int? opSourceId,
    String fishNo = '',
    int? userId,
  }) {
    return db.insert('ledger', {
      'party_type': partyType,
      'party_id': partyId,
      'party_name': partyName,
      'date': date.toIso8601String(),
      'debit': debit,
      'credit': credit,
      'description': fishNo.isEmpty
          ? description
          : '$description — فیش $fishNo (${opSource == 'bank' ? 'بانک' : 'صندوق'})',
      'ref_kind': refKind,
      'ref_id': refId,
      'op_id': opId,
      'user_id': userId,
      'created_at': date.toIso8601String(),
    });
  }

  // ── گزارش سود و زیان ──
  /// خروجی: درآمد، تخفیف، خسارت، بهای تمام‌شده، سود/زیان + سهم هر کاربر
  static Future<Map<String, Object?>> profitLoss(
      DateTime from, DateTime to) async {
    final db = await Db.instance();
    final toExcl = to.add(const Duration(days: 1));
    // v2.3 (مورد ۹) — پیش‌فاکتورها (پذیرش‌های ثبت‌شده) هم در درآمد حساب
    // می‌شوند؛ قبلا فقط kind='final' بود و پذیرش‌های باز صفر نشان می‌داد
    final invs = await db.rawQuery('''
SELECT i.*, t.created_by, u.username
FROM invoices i
LEFT JOIN tickets t ON t.id = i.ticket_id
LEFT JOIN users u ON u.id = t.created_by
WHERE i.kind = 'final' AND i.status!='cancelled'
  AND i.issued_at >= ? AND i.issued_at < ?''', [
      from.toIso8601String(),
      toExcl.toIso8601String(),
    ]);
    int revenue = 0, discounts = 0, damages = 0, cogs = 0;
    final byUser = <String, Map<String, int>>{};
    for (final inv in invs) {
      final total = ((inv['total'] ?? 0) as num).toInt();
      final disc = ((inv['discount'] ?? 0) as num).toInt();
      final dmg = ((inv['damage'] ?? 0) as num).toInt();
      final cost = ((inv['cost'] ?? 0) as num).toInt();
      revenue += total;
      discounts += disc;
      damages += dmg;
      cogs += cost;
      final user = ((inv['username'] ?? '—') as String);
      final m = byUser.putIfAbsent(
          user, () => {'revenue': 0, 'cogs': 0, 'discount': 0, 'damage': 0});
      m['revenue'] = m['revenue']! + total;
      m['cogs'] = m['cogs']! + cost;
      m['discount'] = m['discount']! + disc;
      m['damage'] = m['damage']! + dmg;
    }
    // v3.5 (BUG-06b) — برگشت فعال فروش از درآمد و بهای تمام‌شده کسر می‌شود
    final retRows = await db.rawQuery('''
SELECT COALESCE(SUM(goods_amount),0) g FROM sales_returns
WHERE status='active' AND date >= ? AND date < ?''', [
      from.toIso8601String(),
      toExcl.toIso8601String(),
    ]);
    final returnsGoods = ((retRows.first['g'] ?? 0) as num).toInt();
    final retCostRows = await db.rawQuery('''
SELECT COALESCE(SUM(cost_price * qty),0) c FROM inventory_moves
WHERE kind='in' AND ref_kind='sales_return' AND date >= ? AND date < ?''', [
      from.toIso8601String(),
      toExcl.toIso8601String(),
    ]);
    final returnsCost = ((retCostRows.first['c'] ?? 0) as num).toInt();
    revenue -= returnsGoods;
    // بهای مؤثر: بهای دستی/جایگزین منهای بهای برگشتی به انبار
    cogs = (cogs > 0 ? cogs : 0) - returnsCost;
    if (cogs < 0) cogs = 0;
    final profit = revenue - discounts - damages - cogs;
    // v2.3 — بهای تمام‌شده واقعی: جمع بها خروج قطعات از انبار در بازه
    final moveRows = await db.rawQuery('''
SELECT COALESCE(SUM(cost_price * qty), 0) c
FROM inventory_moves
WHERE kind = 'out' AND date >= ? AND date < ?''', [
      from.toIso8601String(),
      toExcl.toIso8601String(),
    ]);
    final realCogs = ((moveRows.first['c'] ?? 0) as num).toInt();
    // بهای تمام‌شده صفر = میانگین خرید ثبت‌شده قطعات به‌عنوان جایگزین
    int fallbackCogs = 0;
    if (cogs == 0) {
      final rows = await db.rawQuery('''
SELECT COALESCE(SUM(ti.qty * p.buy_price),0) c
FROM ticket_items ti
JOIN tickets t ON t.id = ti.ticket_id
JOIN invoices i ON i.ticket_id = t.id
LEFT JOIN parts p ON p.id = ti.part_id
WHERE i.kind='final' AND i.status!='cancelled'
  AND i.issued_at >= ? AND i.issued_at < ? AND ti.item_type='piece' ''', [
        from.toIso8601String(),
        toExcl.toIso8601String(),
      ]);
      fallbackCogs = ((rows.first['c'] ?? 0) as num).toInt();
    }
    // v2.3 — بزرگ‌ترین بهای واقعی میان سند، خروج انبار و میانگین خرید
    final bestCogs =
        [cogs, realCogs, fallbackCogs].reduce((a, b) => a > b ? a : b);
    return {
      'from': from,
      'to': to,
      'revenue': revenue,
      'discounts': discounts,
      'damages': damages,
      'cogs': bestCogs,
      'profit': profit - (cogs == 0 ? fallbackCogs : 0),
      'byUser': byUser,
      'invoiceCount': invs.length,
    };
  }
}
