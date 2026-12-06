/// نسخه ۴ — فاز ۶: آمار مدیریتی خرید/فروش/برگشت با مقایسه بازه‌ای —
/// همه اعداد مستقیماً از جدول‌های واقعی (invoices / purchase_invoices /
/// sales_returns / purchase_returns) با تراکنش‌های فعال محاسبه می‌شود تا
/// «اطلاعات غلط به مدیر نمایش داده نشود»؛ فیلتر سازنده (قانون ۴) هم رعایت
/// می‌شود: فروش از سفارش‌های ساخته کاربر، خرید و برگشت‌ها از created_by.
///
/// تعریف‌ها (یکسان در جدول و نمودار و تست):
///   فروش ناخالص   = Σ total فاکتورهای قطعی غیرابطالی صادره در بازه
///   تخفیف فروش    = Σ discount همان ردیف‌ها
///   برگشت از فروش = Σ goods_amount سندهای برگشت فعال در بازه
///   فروش خالص     = ناخالص − تخفیف − برگشت
///   خرید ناخالص   = Σ total فاکتورهای خرید غیرابطالی در بازه (سربار جزو نیست)
///   تخفیف خرید    = Σ discount همان ردیف‌ها
///   برگشت از خرید = Σ goods_amount برگشت‌های خرید فعال در بازه
///   خرید خالص     = ناخالص − تخفیف − برگشت
library;

import '../db/db.dart';
import '../utils.dart';
import 'auth_service.dart' show kRoleCreator;

/// آمار یک بازه تاریخی
class PeriodStats {
  const PeriodStats({
    required this.grossSales,
    required this.salesDiscounts,
    required this.salesReturns,
    required this.netSales,
    required this.purchases,
    required this.purchaseDiscounts,
    required this.purchaseReturns,
    required this.netPurchases,
    required this.salesDocs,
    required this.salesReturnDocs,
    required this.purchaseDocs,
    required this.purchaseReturnDocs,
  });

  final int grossSales;
  final int salesDiscounts;
  final int salesReturns;
  final int netSales;
  final int purchases;
  final int purchaseDiscounts;
  final int purchaseReturns;
  final int netPurchases;
  final int salesDocs;
  final int salesReturnDocs;
  final int purchaseDocs;
  final int purchaseReturnDocs;

  static const zero = PeriodStats(
    grossSales: 0, salesDiscounts: 0, salesReturns: 0, netSales: 0,
    purchases: 0, purchaseDiscounts: 0, purchaseReturns: 0, netPurchases: 0,
    salesDocs: 0, salesReturnDocs: 0, purchaseDocs: 0, purchaseReturnDocs: 0,
  );
}

/// یک نقطه روند — برچسب شمسی + مقدار
class TrendPoint {
  const TrendPoint(this.label, this.value);
  final String label;
  final int value;
}

/// درصد تغییر — بازه پایه صفر و بعدی صفر → ۰؛ پایه صفر و بعدی غیرصفر → ۱۰۰+
double changePct(num base, num next) {
  if (base == 0) return next == 0 ? 0 : 100;
  return (next - base) * 100 / base;
}

class ManagerStatsService {
  ManagerStatsService._();

  static DateTime _dayStart(DateTime d) => DateTime(d.year, d.month, d.day);
  static DateTime _nextDay(DateTime d) =>
      _dayStart(d).add(const Duration(days: 1));

  /// فیلتر سازنده (قانون ۴) — اکانت سازنده از لایه کوئری کنار گذاشته می‌شود
  /// تا فعالیت آزمایشی/فنی سازنده هرگز در آمار مدیریتی فروشگاه دیده نشود.
  /// v2.5.2 — حسابرسی عمیق: فرم NULL-امن — اسناد قدیمی بدون created_by
  /// (قبل از فاز ۲) نباید از آمار مدیر بی‌صدا بیفتند؛ فقط اسنادِ خودِ سازنده
  /// کنار گذاشته می‌شود.
  static Future<String> _creatorExclude(String column) async {
    final db = await Db.instance();
    final rows = await db.query('users',
        columns: ['id'], where: 'role = ?', whereArgs: [kRoleCreator]);
    final ids = [for (final r in rows) r['id'] as int];
    if (ids.isEmpty) return '1 = 1';
    return '($column IS NULL OR $column NOT IN (${ids.join(',')}))';
  }

  /// آمار کامل یک بازه — [from]/[to] میلادی؛ null یعنی بی‌کران.
  /// [createdBy] — محدودسازی اختیاری به اسناد یک کاربر (تست/فیلتر خاص).
  static Future<PeriodStats> periodStats(
    DateTime? from,
    DateTime? to, {
    int? createdBy,
  }) async {
    final db = await Db.instance();
    final f = from == null ? null : _dayStart(from).toIso8601String();
    final t = to == null ? null : _nextDay(to).toIso8601String();
    final creatorTk = await _creatorExclude('tk.created_by');
    final creatorDoc = await _creatorExclude('created_by');

    // ── فروش — فاکتورهای قطعی غیرابطالی ──
    final salesWhere = <String>[
      "i.kind = 'final'",
      "(i.status IS NULL OR i.status != 'cancelled')",
      creatorTk,
    ];
    final salesArgs = <Object?>[];
    if (f != null) {
      salesWhere.add('i.issued_at >= ?');
      salesArgs.add(f);
    }
    if (t != null) {
      salesWhere.add('i.issued_at < ?');
      salesArgs.add(t);
    }
    if (createdBy != null) {
      salesWhere.add('tk.created_by = ?');
      salesArgs.add(createdBy);
    }
    final salesRows = await db.rawQuery(
      'SELECT i.total AS total, i.discount AS discount FROM invoices i '
      'LEFT JOIN tickets tk ON tk.id = i.ticket_id '
      'WHERE ${salesWhere.join(' AND ')}',
      salesArgs,
    );
    var gross = 0, disc = 0;
    for (final r in salesRows) {
      gross += (r['total'] ?? 0) as int;
      disc += (r['discount'] ?? 0) as int;
    }

    // ── برگشت از فروش — سندهای فعال ──
    final srWhere = <String>["status = 'active'", creatorDoc];
    final srArgs = <Object?>[];
    if (f != null) {
      srWhere.add('date >= ?');
      srArgs.add(f);
    }
    if (t != null) {
      srWhere.add('date < ?');
      srArgs.add(t);
    }
    if (createdBy != null) {
      srWhere.add('created_by = ?');
      srArgs.add(createdBy);
    }
    final srRows = await db.query('sales_returns',
        columns: ['goods_amount'],
        where: srWhere.join(' AND '),
        whereArgs: srArgs);
    final sReturns =
        srRows.fold<int>(0, (s, r) => s + ((r['goods_amount'] ?? 0) as int));

    // ── خرید — فاکتورهای خرید غیرابطالی ──
    final pWhere = <String>["(status IS NULL OR status != 'cancelled')", creatorDoc];
    final pArgs = <Object?>[];
    if (f != null) {
      pWhere.add('date >= ?');
      pArgs.add(f);
    }
    if (t != null) {
      pWhere.add('date < ?');
      pArgs.add(t);
    }
    if (createdBy != null) {
      pWhere.add('created_by = ?');
      pArgs.add(createdBy);
    }
    final pRows = await db.query('purchase_invoices',
        columns: ['total', 'discount'],
        where: pWhere.join(' AND '),
        whereArgs: pArgs);
    var pTotal = 0, pDisc = 0;
    for (final r in pRows) {
      pTotal += (r['total'] ?? 0) as int;
      pDisc += (r['discount'] ?? 0) as int;
    }

    // ── برگشت از خرید — سندهای فعال ──
    final prWhere = <String>["status = 'active'", creatorDoc];
    final prArgs = <Object?>[];
    if (f != null) {
      prWhere.add('date >= ?');
      prArgs.add(f);
    }
    if (t != null) {
      prWhere.add('date < ?');
      prArgs.add(t);
    }
    if (createdBy != null) {
      prWhere.add('created_by = ?');
      prArgs.add(createdBy);
    }
    final prRows = await db.query('purchase_returns',
        columns: ['goods_amount'],
        where: prWhere.join(' AND '),
        whereArgs: prArgs);
    final pReturns =
        prRows.fold<int>(0, (s, r) => s + ((r['goods_amount'] ?? 0) as int));

    return PeriodStats(
      grossSales: gross,
      salesDiscounts: disc,
      salesReturns: sReturns,
      netSales: gross - disc - sReturns,
      purchases: pTotal,
      purchaseDiscounts: pDisc,
      purchaseReturns: pReturns,
      netPurchases: pTotal - pDisc - pReturns,
      salesDocs: salesRows.length,
      salesReturnDocs: srRows.length,
      purchaseDocs: pRows.length,
      purchaseReturnDocs: prRows.length,
    );
  }

  /// روند روزانه فروش خالص در بازه — برچسب تاریخ شمسی کوتاه.
  /// حداکثر [maxPoints] نقطه آخر بازه (بازه‌های بلند به‌صورت پنجره آخر).
  /// v2.5.2 — حسابرسی عمیق: برگشت‌های فروش فعال هر روز هم کسر می‌شود تا
  /// «روند روزانه فروش خالص» دقیقاً با جدول بالای خودش یکی باشد —
  /// قبلاً فقط total−discount بود و با برگشت، از فروش خالص جدول بزرگ‌تر
  /// نشان می‌داد («اطلاعات غلط به مدیر»).
  static Future<List<TrendPoint>> salesTrend(
    DateTime? from,
    DateTime? to, {
    int? createdBy,
    int maxPoints = 31,
  }) async {
    final db = await Db.instance();
    final salesWhere = <String>[
      "i.kind = 'final'",
      "(i.status IS NULL OR i.status != 'cancelled')",
      await _creatorExclude('tk.created_by'),
    ];
    final salesArgs = <Object?>[];
    if (from != null) {
      salesWhere.add('i.issued_at >= ?');
      salesArgs.add(_dayStart(from).toIso8601String());
    }
    if (to != null) {
      salesWhere.add('i.issued_at < ?');
      salesArgs.add(_nextDay(to).toIso8601String());
    }
    if (createdBy != null) {
      salesWhere.add('tk.created_by = ?');
      salesArgs.add(createdBy);
    }
    final rows = await db.rawQuery(
      'SELECT i.issued_at AS issued_at, i.total AS total, i.discount AS discount '
      'FROM invoices i LEFT JOIN tickets tk ON tk.id = i.ticket_id '
      'WHERE ${salesWhere.join(' AND ')} ORDER BY i.issued_at ASC',
      salesArgs,
    );
    final perDay = <String, int>{};
    final order = <String>[];
    for (final r in rows) {
      final iso = (r['issued_at'] ?? '') as String;
      final d = DateTime.tryParse(iso);
      if (d == null) continue;
      final key = DateTime(d.year, d.month, d.day).toIso8601String();
      final net = ((r['total'] ?? 0) as int) - ((r['discount'] ?? 0) as int);
      if (!perDay.containsKey(key)) order.add(key);
      perDay[key] = (perDay[key] ?? 0) + net;
    }
    // v2.5.2 — کسر برگشت‌های فعال فروش از همان روزِ سند برگشت
    final srWhere = <String>["status = 'active'", await _creatorExclude('created_by')];
    final srArgs = <Object?>[];
    if (from != null) {
      srWhere.add('date >= ?');
      srArgs.add(_dayStart(from).toIso8601String());
    }
    if (to != null) {
      srWhere.add('date < ?');
      srArgs.add(_nextDay(to).toIso8601String());
    }
    if (createdBy != null) {
      srWhere.add('created_by = ?');
      srArgs.add(createdBy);
    }
    final srRows = await db.query('sales_returns',
        columns: ['date', 'goods_amount'],
        where: srWhere.join(' AND '),
        whereArgs: srArgs);
    for (final r in srRows) {
      final iso = (r['date'] ?? '') as String;
      final d = DateTime.tryParse(iso);
      if (d == null) continue;
      final key = DateTime(d.year, d.month, d.day).toIso8601String();
      if (!perDay.containsKey(key)) {
        order.add(key);
        perDay[key] = 0;
      }
      perDay[key] = (perDay[key] ?? 0) - ((r['goods_amount'] ?? 0) as int);
    }
    order.sort(); // برگشت ممکن است روزِ بدون فروش را هم وارد بازه کند
    // برچسب کوتاه شمسی: ۱۴۰۵/۰۹/۱۰
    String labelOf(String key) {
      final d = DateTime.tryParse(key);
      return d == null ? key : shamsiDate(d);
    }

    final pts = [
      for (final k in order) TrendPoint(labelOf(k), perDay[k] ?? 0),
    ];
    if (pts.length > maxPoints) return pts.sublist(pts.length - maxPoints);
    return pts;
  }
}
