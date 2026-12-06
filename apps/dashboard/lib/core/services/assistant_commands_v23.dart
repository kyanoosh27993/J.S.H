/// پک دستورهای v2.3 دستیار — پوشش کامل خرید/فروش/انبار/گارانتی/مالی/سیستم
/// (گزارش کاربر، مورد ۱۱ و ۱۲) — همه اکشن‌ها آفلاین روی دیتابیس محلی اجرا
/// می‌شوند و پاسخ فارسی با عدد واقعی می‌دهند.
library;

import '../db/db.dart';
import '../utils.dart';
import 'assistant_registry.dart';

class AssistantV23 {
  static void seed() {
    _seedPurchases();
    _seedSales();
    _seedPartsWarehouse();
    _seedCustomers();
    _seedCash();
    _seedOrdersExtra();
    _seedWarrantyExtra();
    _seedSystem();
    _seedCalendarExtra();
  }

  static AssistantRegistryAction _q({
    required String key,
    required String module,
    required String titleFa,
    required List<RegExp> patterns,
    String? permPageKey, // AI-004 (v3.6.1) — گیت per-action
    required Future<AssistantResult> Function(Map<String, String>) handler,
  }) {
    return AssistantRegistryAction(
      key: key,
      module: module,
      titleFa: titleFa,
      patterns: patterns,
      permPageKey: permPageKey,
      handler: handler,
    );
  }

  // ═══ خرید ═══
  static void _seedPurchases() {
    AssistantRegistry.register(_q(
      key: 'buy.open_count',
      module: 'خرید',
      titleFa: 'چند فاکتور خرید باز داریم؟',
      patterns: [RegExp('فاکتورهای? خرید (باز|تسویه نشده)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            "SELECT COUNT(*) n FROM purchase_invoices WHERE status='open'");
        return AssistantResult(true,
            'فاکتورهای خرید باز (تسویه‌نشده): ${toPersianDigits('${r.first['n']}')} فاکتور');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'buy.today',
      module: 'خرید',
      titleFa: 'مجموع خرید امروز',
      patterns: [RegExp('(مجموع|جمع) خرید (امروز|دیروز)?')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            "SELECT COALESCE(SUM(total-discount),0) s, COUNT(*) n FROM purchase_invoices WHERE date >= date('now','localtime','start of day')");
        return AssistantResult(true,
            'خرید امروز: ${moneyToman((r.first['s'] ?? 0) as num)} تومان در ${toPersianDigits('${r.first['n']}')} فاکتور');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'buy.month',
      module: 'خرید',
      titleFa: 'مجموع خرید این ماه',
      patterns: [RegExp('(مجموع|جمع) خرید این ماه')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            "SELECT COALESCE(SUM(total-discount),0) s FROM purchase_invoices WHERE date >= date('now','localtime','start of month')");
        return AssistantResult(true,
            'خرید این ماه: ${moneyToman((r.first['s'] ?? 0) as num)}');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'buy.creditors',
      module: 'خرید',
      titleFa: 'فروشندگانی که از ما طلب دارند',
      patterns: [RegExp('فروشنده.*(طلب|طلبکار|بستانکار)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT vendor_name, COALESCE(SUM(total-discount-paid),0) s
          FROM purchase_invoices WHERE status='open'
          GROUP BY vendor_name HAVING s > 0 ORDER BY s DESC LIMIT 10''');
        if (r.isEmpty) return const AssistantResult(true, 'هیچ فروشنده‌ای طلبکار نیست');
        final buf = StringBuffer('فروشندگان طلبکار:\n');
        for (final e in r) {
          buf.writeln('- ${e['vendor_name']}: ${moneyToman((e['s'] ?? 0) as num)}');
        }
        return AssistantResult(true, buf.toString().trim());
      },
    ));
    AssistantRegistry.register(_q(
      key: 'buy.items_today',
      module: 'خرید',
      titleFa: 'اقلام خریداری‌شده امروز',
      patterns: [RegExp('(اقلام|کالاها?ی?) خرید(اری)? امروز')],
      handler: (_) async {
        final db = await Db.instance();
        // فاز ۴ Commercial 3.0 — purchase_items ستون date ندارد؛
        // تاریخ از فاکتور خرید مرجع می‌آید (باگ کشف‌شده با ماتریس خودکار)
        final r = await db.rawQuery('''
          SELECT pi.name, pi.qty, pi.unit_cost FROM purchase_items pi
          JOIN purchase_invoices pinv ON pinv.id = pi.invoice_id
          WHERE pinv.date >= date('now','localtime','start of day')
          ORDER BY pi.id DESC LIMIT 15''');
        if (r.isEmpty) return const AssistantResult(true, 'امروز قلمی خریداری نشده است');
        final buf = StringBuffer('اقلام خرید امروز:\n');
        for (final e in r) {
          buf.writeln('- ${e['name']} × ${toPersianDigits('${e['qty']}')} — ${moneyToman((e['unit_cost'] ?? 0) as num)}');
        }
        return AssistantResult(true, buf.toString().trim());
      },
    ));
    AssistantRegistry.register(_q(
      key: 'buy.payments_month',
      module: 'خرید',
      titleFa: 'پرداخت‌های به فروشندگان این ماه',
      // فاز ۴ — «فروشندگان/فروشنده» و میان‌واژه‌ها هم گرفته شود (ماتریس خودکار)
      patterns: [
        RegExp('پرداخت.*?(فروشنده|فروشندگان|خرید).*?(این ماه|ماه)'),
        RegExp('پرداخت های? ماه'),
      ],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT COALESCE(SUM(amount),0) s FROM account_ops
          WHERE kind='pay' AND date >= date('now','localtime','start of month')''');
        return AssistantResult(true,
            'پرداخت به فروشندگان این ماه: ${moneyToman((r.first['s'] ?? 0) as num)}');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'buy.avg_cost',
      module: 'خرید',
      titleFa: 'میانگین بهای خرید کالاها',
      patterns: [RegExp('میانگین بهای? خرید')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            'SELECT COALESCE(AVG(buy_price),0) a FROM parts WHERE buy_price > 0');
        return AssistantResult(true,
            'میانگین بهای خرید کالاها: ${moneyToman((r.first['a'] ?? 0) as num)}');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'buy.overhead',
      module: 'خرید',
      titleFa: 'مجموع هزینه سربار خرید',
      patterns: [RegExp('(مجموع|جمع) (هزینه )?سربار')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            'SELECT COALESCE(SUM(overhead_total),0) s FROM purchase_invoices');
        return AssistantResult(true,
            'مجموع هزینه سربار فاکتورهای خرید: ${moneyToman((r.first['s'] ?? 0) as num)}');
      },
    ));
  }

  // ═══ فروش و فاکتورها ═══
  static void _seedSales() {
    AssistantRegistry.register(_q(
      key: 'sale.pre_open',
      module: 'فروش',
      titleFa: 'چند پیش‌فاکتور باز داریم؟',
      patterns: [RegExp('پیش ?فاکتورهای? (باز|تسویه نشده)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            "SELECT COUNT(*) n, COALESCE(SUM(remaining),0) s FROM invoices WHERE kind='pre' AND status!='cancelled' AND remaining > 0");
        return AssistantResult(true,
            'پیش‌فاکتورهای باز: ${toPersianDigits('${r.first['n']}')} سند — مانده کل ${moneyToman((r.first['s'] ?? 0) as num)}');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'sale.remain_all',
      module: 'فروش',
      titleFa: 'مجموع مانده قابل وصول فروش',
      patterns: [RegExp('(مجموع|کل) (مانده|قابل وصول)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            "SELECT COALESCE(SUM(remaining),0) s FROM invoices WHERE status!='cancelled' AND remaining > 0");
        return AssistantResult(true,
            'کل مانده قابل وصول از فروش: ${moneyToman((r.first['s'] ?? 0) as num)}');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'sale.invoices_today',
      module: 'فروش',
      titleFa: 'فاکتورهای امروز',
      patterns: [RegExp('فاکتورهای? (امروز|ایجاد شده امروز)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            "SELECT COUNT(*) n, COALESCE(SUM(total-discount),0) s FROM invoices WHERE status!='cancelled' AND issued_at >= date('now','localtime','start of day')");
        return AssistantResult(true,
            'فاکتورهای امروز: ${toPersianDigits('${r.first['n']}')} سند — جمع ${moneyToman((r.first['s'] ?? 0) as num)}');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'sale.top_invoice',
      module: 'فروش',
      titleFa: 'بزرگ‌ترین فاکتور ثبت‌شده',
      patterns: [RegExp('(بزرگ ?ترین|بالاترین) فاکتور')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            "SELECT number, total FROM invoices WHERE status!='cancelled' ORDER BY total DESC LIMIT 1");
        if (r.isEmpty) return const AssistantResult(true, 'فاکتوری ثبت نشده است');
        return AssistantResult(true,
            'بزرگ‌ترین فاکتور: ${r.first['number']} — ${moneyToman((r.first['total'] ?? 0) as num)}');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'sale.discount_month',
      module: 'فروش',
      titleFa: 'مجموع تخفیف‌های این ماه',
      patterns: [RegExp('(مجموع|جمع) تخفیف')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            "SELECT COALESCE(SUM(discount),0) s FROM invoices WHERE status!='cancelled' AND issued_at >= date('now','localtime','start of month')");
        return AssistantResult(true,
            'تخفیف‌های این ماه: ${moneyToman((r.first['s'] ?? 0) as num)}');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'sale.profit_month',
      module: 'فروش',
      titleFa: 'سود خالص این ماه',
      patterns: [RegExp('سود (خالص |)این ماه')],
      handler: (_) async {
        final db = await Db.instance();
        // فاز ۴ — درآمد = فاکتور قطعی پس از تخفیف − برگشت فعال (هم‌مبنای گزارش رسمی)
        final inv = await db.rawQuery('''
          SELECT COALESCE(SUM(total-discount),0) rev, COALESCE(SUM(cost),0) c
          FROM invoices WHERE kind='final' AND (status IS NULL OR status!='cancelled')
          AND issued_at >= date('now','localtime','start of month')''');
        final sr = await db.rawQuery('''
          SELECT COALESCE(SUM(goods_amount),0) r FROM sales_returns
          WHERE status='active'
          AND date >= date('now','localtime','start of month')''');
        final returns = ((sr.first['r'] ?? 0) as num).toInt();
        final moves = await db.rawQuery('''
          SELECT COALESCE(SUM(cost_price*qty),0) c FROM inventory_moves
          WHERE kind='out' AND date >= date('now','localtime','start of month')''');
        final rev0 = ((inv.first['rev'] ?? 0) as num).toInt();
        final rev = rev0 - returns;
        final realCogs = ((moves.first['c'] ?? 0) as num).toInt();
        final cogs = ((inv.first['c'] ?? 0) as num).toInt();
        final best = cogs > realCogs ? cogs : realCogs;
        return AssistantResult(true,
            'سود خالص این ماه: ${moneyToman(rev - best)} تومان '
            '(درآمد پس از تخفیف و برگشت ${moneyToman(rev)} − بهای تمام‌شده ${moneyToman(best)})');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'sale.settled_count',
      module: 'فروش',
      titleFa: 'چند فاکتور کامل تسویه شده؟',
      patterns: [RegExp('فاکتورهای? (کامل )?تسویه شده')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            "SELECT COUNT(*) n FROM invoices WHERE status!='cancelled' AND remaining <= 0");
        return AssistantResult(true,
            'فاکتورهای تسویه‌شده: ${toPersianDigits('${r.first['n']}')} سند');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'sale.net_month',
      module: 'فروش',
      titleFa: 'فروش خالص این ماه',
      patterns: [RegExp('فروش خالص'), RegExp('خالص فروش')],
      handler: (_) async {
        final db = await Db.instance();
        // فاز ۴ — تعریف رسمی ManagerStatsService: ناخالص − تخفیف − برگشت فعال
        final r = await db.rawQuery('''
          SELECT COALESCE(SUM(total),0) g, COALESCE(SUM(discount),0) d FROM invoices
          WHERE kind='final' AND (status IS NULL OR status!='cancelled')
          AND issued_at >= date('now','localtime','start of month')''');
        final sr = await db.rawQuery('''
          SELECT COALESCE(SUM(goods_amount),0) r FROM sales_returns
          WHERE status='active'
          AND date >= date('now','localtime','start of month')''');
        final g = ((r.first['g'] ?? 0) as num).toInt();
        final d = ((r.first['d'] ?? 0) as num).toInt();
        final ret = ((sr.first['r'] ?? 0) as num).toInt();
        return AssistantResult(true,
            'فروش خالص این ماه: ${moneyToman(g - d - ret)} تومان '
            '(ناخالص ${moneyToman(g)} − تخفیف ${moneyToman(d)} − برگشت ${moneyToman(ret)})');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'sale.revenue_month',
      module: 'فروش',
      titleFa: 'درآمد (ناخالص) فروش این ماه',
      patterns: [RegExp('(درآمد|فروش|ناخالص) (این ماه|ماه)')],
      handler: (_) async {
        final db = await Db.instance();
        // فاز ۴ — فقط فاکتور قطعی (پیش‌فاکتور فروش نیست) — هم‌مبنای داشبورد مدیریتی
        final r = await db.rawQuery('''
          SELECT COALESCE(SUM(total),0) g, COALESCE(SUM(discount),0) d FROM invoices
          WHERE kind='final' AND (status IS NULL OR status!='cancelled')
          AND issued_at >= date('now','localtime','start of month')''');
        final g = ((r.first['g'] ?? 0) as num).toInt();
        final d = ((r.first['d'] ?? 0) as num).toInt();
        return AssistantResult(true,
            'فروش ناخالص این ماه: ${moneyToman(g)} تومان '
            '(تخفیف: ${moneyToman(d)} — فروش خالص را با «فروش خالص این ماه» بپرسید)');
      },
    ));
  }

  // ═══ انبار و کالا ═══
  static void _seedPartsWarehouse() {
    AssistantRegistry.register(_q(
      key: 'wh.parts_count',
      module: 'انبار',
      titleFa: 'چند کالا تعریف شده؟',
      patterns: [RegExp('(چند|تعداد) کالا(ها)? (تعریف شده|داریم)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('SELECT COUNT(*) n FROM parts');
        return AssistantResult(true,
            'کالاهای تعریف‌شده: ${toPersianDigits('${r.first['n']}')} کالا — از منوی «کالاها» می‌توانید کالای جدید تعریف کنید');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'wh.value',
      module: 'انبار',
      titleFa: 'ارزش ریالی موجودی انبار',
      patterns: [RegExp('(ارزش|مجموع) (موجودی|انبار) (ریالی|)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            'SELECT COALESCE(SUM(qty * buy_price),0) v FROM parts');
        return AssistantResult(true,
            'ارزش موجودی انبار (به بها خرید): ${moneyToman((r.first['v'] ?? 0) as num)}');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'wh.below_min',
      module: 'انبار',
      titleFa: 'کالاهای زیر حداقل موجودی',
      patterns: [RegExp('کالا(ها)?ی? (زیر|کمتر از) (حداقل|نقطه سفارش)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            'SELECT name, qty, min_qty FROM parts WHERE min_qty > 0 AND qty <= min_qty LIMIT 15');
        if (r.isEmpty) return const AssistantResult(true, 'کالایی زیر حداقل موجودی نیست');
        final buf = StringBuffer('کالاهای زیر حداقل:\n');
        for (final e in r) {
          buf.writeln('- ${e['name']}: موجودی ${toPersianDigits('${e['qty']}')} (حداقل ${toPersianDigits('${e['min_qty']}')})');
        }
        return AssistantResult(true, buf.toString().trim());
      },
    ));
    AssistantRegistry.register(_q(
      key: 'wh.out_today',
      module: 'انبار',
      titleFa: 'خروجی انبار امروز',
      patterns: [RegExp('(خروج|گردش خروج) (انبار |کالا )?(امروز)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT item_name, SUM(qty) q FROM inventory_moves
          WHERE kind='out' AND date >= date('now','localtime','start of day')
          GROUP BY item_name ORDER BY q DESC LIMIT 15''');
        if (r.isEmpty) return const AssistantResult(true, 'امروز خروجی از انبار ثبت نشده است');
        final buf = StringBuffer('خروج انبار امروز:\n');
        for (final e in r) {
          buf.writeln('- ${e['item_name']}: ${toPersianDigits('${e['q']}')} عدد');
        }
        return AssistantResult(true, buf.toString().trim());
      },
    ));
    AssistantRegistry.register(_q(
      key: 'wh.by_warehouse',
      module: 'انبار',
      titleFa: 'موجودی به تفکیک انبارها',
      patterns: [RegExp('موجودی (به تفکیک )?انبار(ها|ها)؟')],
      handler: (_) async {
        final db = await Db.instance();
        final rows = await db.rawQuery('''
          SELECT w.name, COUNT(DISTINCT im.part_id) items,
                 COALESCE(SUM(CASE WHEN im.kind='in' THEN im.qty ELSE -im.qty END),0) q
          FROM warehouses w LEFT JOIN inventory_moves im
            ON im.warehouse_id = w.id AND COALESCE(im.part_id,0) > 0 AND COALESCE(im.is_deleted,0)=0
          GROUP BY w.id ORDER BY w.name''');
        if (rows.isEmpty) return const AssistantResult(true, 'هنوز انباری تعریف نشده است');
        final buf = StringBuffer('موجودی به تفکیک انبار:\n');
        for (final e in rows) {
          buf.writeln('- ${e['name']}: ${toPersianDigits('${e['q']}')} عدد کالا (${toPersianDigits('${e['items']}')} نوع)');
        }
        return AssistantResult(true, buf.toString().trim());
      },
    ));
    AssistantRegistry.register(_q(
      key: 'wh.most_stock',
      module: 'انبار',
      titleFa: 'پرموجودی‌ترین کالاها',
      patterns: [RegExp('(پرموجودی ?ترین|بیشترین موجودی)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            'SELECT name, qty FROM parts ORDER BY qty DESC LIMIT 10');
        final buf = StringBuffer('پرموجودی‌ترین کالاها:\n');
        for (final e in r) {
          buf.writeln('- ${e['name']}: ${toPersianDigits('${e['qty']}')} عدد');
        }
        return AssistantResult(true, buf.toString().trim());
      },
    ));
  }

  // ═══ مشتریان ═══
  static void _seedCustomers() {
    AssistantRegistry.register(_q(
      key: 'cust.count',
      module: 'مشتریان',
      titleFa: 'چند مشتری داریم؟',
      patterns: [RegExp('(چند|تعداد) (مشتری|مشتریان)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('SELECT COUNT(*) n FROM customers');
        return AssistantResult(true,
            'مشتریان ثبت‌شده: ${toPersianDigits('${r.first['n']}')} نفر');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'cust.top_debtors',
      module: 'مشتریان',
      titleFa: 'بدهکارترین مشتریان',
      patterns: [RegExp('(بدهکار ?ترین|بی?شترین بدهی) (مشتری|ها)')],
      handler: (_) async {
        final db = await Db.instance();
        // v2.5.2 — حسابرسی عمیق: فرمول مانده نسخه ۴ (برگشت‌ها لحاظ شود؛
        // پیش‌فاکتورها مثل صفحه بدهکاران در بدهی می‌مانند)
        final r = await db.rawQuery('''
          SELECT c.name, COALESCE(SUM((i.total - COALESCE(i.discount,0) - COALESCE(i.returned,0)) - (i.paid - COALESCE(i.refunded,0))),0) s
          FROM invoices i JOIN tickets t ON t.id = i.ticket_id
          JOIN customers c ON c.id = t.customer_id
          WHERE (i.status IS NULL OR i.status != 'cancelled')
          GROUP BY c.id HAVING s > 0 ORDER BY s DESC LIMIT 10''');
        if (r.isEmpty) return const AssistantResult(true, 'مشتری بدهکاری نیست');
        final buf = StringBuffer('بدهکارترین مشتریان:\n');
        for (final e in r) {
          buf.writeln('- ${e['name']}: ${moneyToman((e['s'] ?? 0) as num)}');
        }
        return AssistantResult(true, buf.toString().trim());
      },
    ));
    AssistantRegistry.register(_q(
      key: 'cust.most_orders',
      module: 'مشتریان',
      titleFa: 'مشتریان با بیشترین سفارش',
      patterns: [RegExp('(بی?شترین|پر ?تکرار ?ترین) سفارش')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT c.name, COUNT(*) n FROM tickets t
          JOIN customers c ON c.id = t.customer_id
          GROUP BY c.id ORDER BY n DESC LIMIT 10''');
        final buf = StringBuffer('مشتریان با بیشترین سفارش:\n');
        for (final e in r) {
          buf.writeln('- ${e['name']}: ${toPersianDigits('${e['n']}')} سفارش');
        }
        return AssistantResult(true, buf.toString().trim());
      },
    ));
    AssistantRegistry.register(_q(
      key: 'cust.new_this_month',
      module: 'مشتریان',
      titleFa: 'مشتریان جدید این ماه',
      patterns: [RegExp('مشتریان? (جدید|تازه) این ماه')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            "SELECT COUNT(*) n FROM customers WHERE created_at >= date('now','localtime','start of month')");
        return AssistantResult(true,
            'مشتریان جدید این ماه: ${toPersianDigits('${r.first['n']}')} نفر');
      },
    ));
  }

  // ═══ صندوق و بانک ═══
  static void _seedCash() {
    AssistantRegistry.register(_q(
      key: 'cash.balances',
      module: 'مالی و صندوق',
      titleFa: 'موجودی همه صندوق‌ها و بانک‌ها',
      patterns: [RegExp('موجودی (صندوق ها|بانک ها|صندوق‌ها|بانک‌ها|منابع)')],
      handler: (_) async {
        final db = await Db.instance();
        final c = await db.query('cashboxes');
        final b = await db.query('bank_accounts');
        final buf = StringBuffer('موجودی منابع:\n');
        for (final e in c) {
          buf.writeln('- صندوق «${e['name']}»: ${moneyToman((e['balance'] ?? 0) as num)}');
        }
        for (final e in b) {
          buf.writeln('- بانک «${e['name']}»: ${moneyToman((e['balance'] ?? 0) as num)}');
        }
        if (c.isEmpty && b.isEmpty) {
          return const AssistantResult(true, 'هنوز صندوق یا بانکی تعریف نشده است');
        }
        return AssistantResult(true, buf.toString().trim());
      },
    ));
    AssistantRegistry.register(_q(
      key: 'cash.in_today',
      module: 'مالی و صندوق',
      titleFa: 'ورودی صندوق امروز',
      patterns: [RegExp('(ورودی|دریافتی) (صندوق|امروز)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT COALESCE(SUM(amount),0) s FROM account_ops
          WHERE kind='receive' AND date >= date('now','localtime','start of day')''');
        return AssistantResult(true,
            'دریافتی امروز: ${moneyToman((r.first['s'] ?? 0) as num)}');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'cash.out_today',
      module: 'مالی و صندوق',
      titleFa: 'خروجی صندوق امروز',
      patterns: [RegExp('خروجی صندوق')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT COALESCE(SUM(amount),0) s FROM account_ops
          WHERE kind='pay' AND date >= date('now','localtime','start of day')''');
        return AssistantResult(true,
            'خروجی امروز: ${moneyToman((r.first['s'] ?? 0) as num)}');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'cash.receive_month',
      module: 'مالی و صندوق',
      titleFa: 'جمع دریافت‌های این ماه',
      patterns: [RegExp('(جمع|مجموع) دریافت')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT COALESCE(SUM(amount),0) s FROM account_ops
          WHERE kind='receive' AND date >= date('now','localtime','start of month')''');
        return AssistantResult(true,
            'دریافتی‌های این ماه: ${moneyToman((r.first['s'] ?? 0) as num)}');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'cash.deposits_month',
      module: 'مالی و صندوق',
      titleFa: 'بیعانه‌های ثبت‌شده این ماه',
      patterns: [RegExp('(بیعانه|پیش پرداخت)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT COALESCE(SUM(amount),0) s, COUNT(*) n FROM payments
          WHERE kind='deposit'
          AND created_at >= date('now','localtime','start of month')''');
        return AssistantResult(true,
            'بیعانه‌های این ماه: ${toPersianDigits('${r.first['n']}')} مورد — جمع ${moneyToman((r.first['s'] ?? 0) as num)}');
      },
    ));
  }

  // ═══ سفارش‌ها ═══
  static void _seedOrdersExtra() {
    AssistantRegistry.register(_q(
      key: 'ord.ready',
      module: 'سفارش‌ها',
      titleFa: 'سفارش‌های آماده تحویل',
      patterns: [RegExp('(سفارش‌ها?ی? )?(آماده تحویل)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            "SELECT COUNT(*) n FROM tickets WHERE status='ready'");
        return AssistantResult(true,
            'سفارش‌های آماده تحویل: ${toPersianDigits('${r.first['n']}')} سفارش');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'ord.waiting_part',
      module: 'سفارش‌ها',
      titleFa: 'سفارش‌های در انتظار قطعه',
      patterns: [RegExp('(انتظار قطعه|منتظر قطعه)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            "SELECT COUNT(*) n FROM tickets WHERE status='waiting_part'");
        return AssistantResult(true,
            'سفارش‌های در انتظار قطعه: ${toPersianDigits('${r.first['n']}')} سفارش');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'ord.today_count',
      module: 'سفارش‌ها',
      titleFa: 'سفارش‌های ثبت‌شده امروز',
      patterns: [RegExp('سفارش‌ها?ی? ثبت شده امروز')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            "SELECT COUNT(*) n FROM tickets WHERE created_at >= date('now','localtime','start of day')");
        return AssistantResult(true,
            'سفارش‌های امروز: ${toPersianDigits('${r.first['n']}')} سفارش');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'ord.repairing',
      module: 'سفارش‌ها',
      titleFa: 'سفارش‌های در حال تعمیر',
      patterns: [RegExp('(در حال تعمیر|در تعمیرگاه)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            "SELECT COUNT(*) n FROM tickets WHERE status='repairing'");
        return AssistantResult(true,
            'سفارش‌های در حال تعمیر: ${toPersianDigits('${r.first['n']}')} سفارش');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'ord.delivered_month',
      module: 'سفارش‌ها',
      titleFa: 'تحویل‌شده‌های این ماه',
      patterns: [RegExp('تحویل شده (های |های) این ماه')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT COUNT(*) n FROM tickets
          WHERE status='delivered'
          AND updated_at >= date('now','localtime','start of month')''');
        return AssistantResult(true,
            'تحویل‌شده‌های این ماه: ${toPersianDigits('${r.first['n']}')} سفارش');
      },
    ));
  }

  // ═══ گارانتی ═══
  static void _seedWarrantyExtra() {
    AssistantRegistry.register(_q(
      key: 'war.count',
      module: 'گارانتی',
      titleFa: 'مجموع گارانتی‌های ثبت‌شده',
      patterns: [RegExp('(مجموع|تعداد) گارانتی')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('SELECT COUNT(*) n FROM warranty_records');
        return AssistantResult(true,
            'گارانتی‌های ثبت‌شده: ${toPersianDigits('${r.first['n']}')} مورد');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'war.expiring_7',
      module: 'گارانتی',
      titleFa: 'گارانتی‌های در حال انقضا (۷ روز)',
      patterns: [RegExp('گارانتی.*(۷|7|هفته) (روز|انقضا)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT COUNT(*) n FROM warranty_records
          WHERE end_date BETWEEN date('now','localtime') AND date('now','localtime','+7 day')''');
        return AssistantResult(true,
            'گارانتی‌های با انقضا تا ۷ روز آینده: ${toPersianDigits('${r.first['n']}')} مورد');
      },
    ));
  }

  // ═══ سیستم و ابزار ═══
  static void _seedSystem() {
    AssistantRegistry.register(_q(
      key: 'sys.backup_recent',
      module: 'سیستم',
      titleFa: 'آخرین بک‌آپ‌های گرفته‌شده',
      // AI-004 (v3.6.1) — اطلاعات عملیاتی بک‌آپ با مجوز صفحع dbmanager
      permPageKey: 'dbmanager',
      patterns: [RegExp('(آخرین|لیست) بک ?آپ')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            "SELECT value FROM settings WHERE key='last_backup_at'");
        return AssistantResult(true,
            'آخرین بک‌آپ: ${r.isEmpty || '${r.first['value'] ?? ''}'.isEmpty ? 'ثبت نشده' : toPersianDigits('${r.first['value']}')} — بک‌آپ دستی از منوی «دیتابیس»');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'sys.db_size',
      module: 'سیستم',
      titleFa: 'حجم دیتابیس برنامه',
      // AI-004 (v3.6.1) — اطلاعات زیرساختی با مجوز تنظیمات
      permPageKey: 'settings',
      patterns: [RegExp('(حجم|اندازه) دیتابیس')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery("SELECT page_count * page_size AS size FROM pragma_page_count(), pragma_page_size()");
        final kb = ((r.first['size'] ?? 0) as num).toInt() ~/ 1024;
        return AssistantResult(true,
            'حجم دیتابیس: ${toPersianDigits('$kb')} کیلوبایت');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'sys.users_count',
      module: 'سیستم',
      titleFa: 'تعداد کاربران برنامه',
      // AI-004 (v3.6.1) — شمار کاربران با مجوز صفحع کاربران
      permPageKey: 'users',
      patterns: [RegExp('(تعداد|چند) کاربر')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('SELECT COUNT(*) n FROM users');
        return AssistantResult(true,
            'کاربران برنامه: ${toPersianDigits('${r.first['n']}')} نفر');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'sys.records',
      module: 'سیستم',
      titleFa: 'آمار کل رکوردهای برنامه',
      // AI-004 (v3.6.1) — آمار کل داده‌های کسب‌وکار با مجوز تنظیمات
      permPageKey: 'settings',
      patterns: [RegExp('آمار (کل )?رکورد')],
      handler: (_) async {
        final db = await Db.instance();
        int n(String t) {
          return 0; // جای‌گذاری در زیر
        }

        final t = await db.rawQuery('SELECT COUNT(*) n FROM tickets');
        final c = await db.rawQuery('SELECT COUNT(*) n FROM customers');
        final i = await db.rawQuery('SELECT COUNT(*) n FROM invoices');
        final p = await db.rawQuery('SELECT COUNT(*) n FROM parts');
        final buf = StringBuffer('آمار رکوردها:\n');
        buf.writeln('- سفارش‌ها: ${toPersianDigits('${t.first['n']}')}');
        buf.writeln('- مشتریان: ${toPersianDigits('${c.first['n']}')}');
        buf.writeln('- اسناد مالی: ${toPersianDigits('${i.first['n']}')}');
        buf.writeln('- کالاها: ${toPersianDigits('${p.first['n']}')}');
        return AssistantResult(true, buf.toString().trim());
      },
    ));
    AssistantRegistry.register(_q(
      key: 'sys.report_builder',
      module: 'سیستم',
      titleFa: 'راهنمای گزارش‌ساز',
      patterns: [RegExp('(گزارش ساز|گزارش‌ساز) (چیست|چطور|راهنما|کجاست)')],
      handler: (_) async => const AssistantResult(true,
          'گزارش‌ساز از منوی «گزارش‌ساز» باز می‌شود: منبع داده را انتخاب کنید (۱۲ منبع)، فیلدها و فیلترها را بزنید، «اجرا» کنید و خروجی PDF/اکسل بگیرید. قالب‌ها را می‌توانید ذخیره و دوباره اجرا کنید.'),
    ));
    AssistantRegistry.register(_q(
      key: 'sys.logfile',
      module: 'سیستم',
      titleFa: 'راهنمای گزارش LOGFILE',
      patterns: [RegExp('LOG ?FILE (چیست|چطور|راهنما|کجاست)')],
      handler: (_) async => const AssistantResult(true,
          'گزارش LOGFILE از منوی «LOGFILE» باز می‌شود: کاربر و بازه تاریخ را انتخاب کنید تا ریز فعالیت‌ها با تاریخ و ساعت بیاید؛ خروجی PDF و اکسل دارد. دسترسی فقط با مجوز «گزارش LOGFILE» باز می‌شود.'),
    ));
    AssistantRegistry.register(_q(
      key: 'sys.parts_help',
      module: 'سیستم',
      titleFa: 'راهنمای تعریف کالا',
      patterns: [RegExp('(تعریف کالا|کالای جدید) (چطور|راهنما|چگونه)')],
      handler: (_) async => const AssistantResult(true,
          'تعریف کالا از منوی «کالاها» یا دکمه «کالای جدید» داخل فرم فاکتور خرید انجام می‌شود؛ هر کالا قیمت خرید/فروش و حداقل موجودی دارد و با فاکتور خرید به انبار مقصد اضافه می‌شود.'),
    ));
    AssistantRegistry.register(_q(
      key: 'sys.menu_order',
      module: 'سیستم',
      titleFa: 'راهنمای جابجایی منوها',
      patterns: [RegExp('(جابجا|ترتیب) منو')],
      handler: (_) async => const AssistantResult(true,
          'از آیکن «ترتیب منوها و زیرمنوها» در نوار بالای برنامه، منوها را با کشیدن جابجا کنید؛ زیرمنوی هر منو هم با دکمه «مرتب‌سازی زیرمنوها» ترتیب‌پذیر است. ترتیب ذخیره می‌شود.'),
    ));
  }

  // ═══ تقویم و یادآوری ═══
  static void _seedCalendarExtra() {
    AssistantRegistry.register(_q(
      key: 'cal.due_today',
      module: 'یادآوری‌ها',
      titleFa: 'سفارش‌هایی که موعدشان امروز است',
      patterns: [RegExp('موعد (امروز|سفارش‌های امروز)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT COUNT(*) n FROM tickets
          WHERE due_date = date('now','localtime') AND status != 'delivered' ''');
        return AssistantResult(true,
            'سفارش‌های با موعد امروز: ${toPersianDigits('${r.first['n']}')} سفارش');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'rem.week',
      module: 'یادآوری‌ها',
      titleFa: 'یادآوری‌های هفته آینده',
      patterns: [RegExp('یادآوری.*هفته')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT COUNT(*) n FROM reminders
          WHERE remind_at BETWEEN date('now','localtime') AND date('now','localtime','+7 day')''');
        return AssistantResult(true,
            'یادآوری‌های ۷ روز آینده: ${toPersianDigits('${r.first['n']}')} مورد');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'cal.today',
      module: 'تقویم',
      titleFa: 'رویدادهای امروز تقویم',
      patterns: [RegExp('رویدادهای? امروز')],
      handler: (_) async => const AssistantResult(true,
          'رویدادهای امروز در منوی «تقویم» با رنگ‌بندی تعطیلات (جمعه/پنج‌شنبه) قابل مشاهده است؛ سفارش‌های با موعد امروز را با دستور «موعد امروز» ببینید.'),
    ));
    AssistantRegistry.register(_q(
      key: 'cal.month_orders',
      module: 'تقویم',
      titleFa: 'سفارش‌های با موعد این هفته',
      patterns: [RegExp('موعد این هفته|سفارش‌های? این هفته')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT COUNT(*) n FROM tickets
          WHERE due_date BETWEEN date('now','localtime')
            AND date('now','localtime','+7 day') AND status != 'delivered' ''');
        return AssistantResult(true,
            'سفارش‌های با موعد ۷ روز آینده: ${toPersianDigits('${r.first['n']}')} سفارش');
      },
    ));
    AssistantRegistry.register(_q(
      key: 'cal.holidays',
      module: 'تقویم',
      titleFa: 'تعطیلات رسمی پیش رو',
      patterns: [RegExp('تعطیلات (رسمی |)پیش ?رو')],
      handler: (_) async => const AssistantResult(true,
          'تعطیلات رسمی در تقویم برنامه از منوی «تقویم» با رنگ قرمز مشخص می‌شوند؛ روزهای پنج‌شنبه کهربایی و جمعه‌ها قرمز هستند.'),
    ));
  }
}
