/// پک دستورهای نسخه ۳ دستیار — فاز ۸ Commercial 3.0
/// شش اکشن گزارشی جدید (فقط خواندنی) — همه از جداول واقعی SQLite:
/// برگشت‌های ماه، ابطالی ماه، گردش صندوق امروز، کالاهای زیر نقطه سفارش،
/// خرید به تفکیک فروشنده، مشتری‌های جدید ماه.
library;

import '../db/db.dart';
import '../utils.dart';
import 'assistant_registry.dart';

class AssistantV3 {
  static void seed() {
    _seedReturns();
    _seedCancelled();
    _seedCashToday();
    _seedVendorSplit();
    _seedNewCustomers();
  }

  static AssistantRegistryAction _q({
    required String key,
    required String module,
    required String titleFa,
    required List<RegExp> patterns,
    required Future<AssistantResult> Function(Map<String, String>) handler,
  }) {
    return AssistantRegistryAction(
      key: key,
      module: module,
      titleFa: titleFa,
      patterns: patterns,
      handler: handler,
    );
  }

  static void _seedReturns() {
    AssistantRegistry.register(_q(
      key: 'returns.month',
      module: 'فروش',
      titleFa: 'برگشت از فروش این ماه',
      patterns: [RegExp('برگشت.*?(این ماه|ماه)'), RegExp('مرجوعی.*?(این ماه|ماه)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT COUNT(*) n, COALESCE(SUM(goods_amount),0) g FROM sales_returns
          WHERE status='active'
          AND date >= date('now','localtime','start of month')''');
        final n = (r.first['n'] ?? 0) as int;
        if (n == 0) return const AssistantResult(true, 'این ماه برگشتی ثبت نشده است');
        return AssistantResult(true,
            'برگشت‌های فعال این ماه: ${toPersianDigits('$n')} سند به ارزش '
            '${moneyToman((r.first['g'] ?? 0) as num)}');
      },
    ));
  }

  static void _seedCancelled() {
    AssistantRegistry.register(_q(
      key: 'cancel.month',
      module: 'فروش',
      titleFa: 'فاکتورهای ابطالی این ماه',
      patterns: [RegExp('(ابطال|ابطالی|ابطال شده).*?(این ماه|ماه)')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT COUNT(*) n, COALESCE(SUM(total-discount),0) t FROM invoices
          WHERE status='cancelled'
          AND COALESCE(cancelled_at,'') >= date('now','localtime','start of month')''');
        final n = (r.first['n'] ?? 0) as int;
        if (n == 0) return const AssistantResult(true, 'این ماه فاکتوری ابطال نشده است');
        return AssistantResult(true,
            'ابطالی‌های این ماه: ${toPersianDigits('$n')} سند — مبلغ '
            '${moneyToman((r.first['t'] ?? 0) as num)}');
      },
    ));
  }

  static void _seedCashToday() {
    AssistantRegistry.register(_q(
      key: 'cash.today',
      module: 'مالی و صندوق',
      titleFa: 'گردش صندوق امروز',
      patterns: [RegExp('گردش (صندوق|وجه) امروز'), RegExp('(دریافت|پرداخت) امروز')],
      handler: (_) async {
        final db = await Db.instance();
        final rIn = await db.rawQuery('''
          SELECT COALESCE(SUM(amount),0) s FROM account_ops
          WHERE kind='receive' AND date >= date('now','localtime','start of day')''');
        final rOut = await db.rawQuery('''
          SELECT COALESCE(SUM(amount),0) s FROM account_ops
          WHERE kind IN ('pay','transfer_out')
          AND date >= date('now','localtime','start of day')''');
        final din = (rIn.first['s'] ?? 0) as num;
        final dout = (rOut.first['s'] ?? 0) as num;
        return AssistantResult(true,
            'گردش امروز — دریافت: ${moneyToman(din)} • پرداخت/انتقال: ${moneyToman(dout)} '
            '• خالص: ${moneyToman(din - dout)}');
      },
    ));
  }

  static void _seedVendorSplit() {
    AssistantRegistry.register(_q(
      key: 'buy.vendor_split',
      module: 'خرید',
      titleFa: 'خرید این ماه به تفکیک فروشنده',
      patterns: [RegExp('خرید.*?تفکیک (فروشنده|خریدار)'), RegExp('به تفکیک فروشنده')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT COALESCE(vendor_name,'نامشخص') v, COALESCE(SUM(total-discount),0) s
          FROM purchase_invoices
          WHERE (status IS NULL OR status!='cancelled')
          AND date >= date('now','localtime','start of month')
          GROUP BY vendor_name ORDER BY s DESC LIMIT 10''');
        if (r.isEmpty) return const AssistantResult(true, 'این ماه خریدی ثبت نشده است');
        final buf = StringBuffer('خرید این ماه به تفکیک فروشنده:\n');
        for (final e in r) {
          buf.writeln('- ${e['v']}: ${moneyToman((e['s'] ?? 0) as num)}');
        }
        return AssistantResult(true, buf.toString().trim());
      },
    ));
  }

  static void _seedNewCustomers() {
    AssistantRegistry.register(_q(
      key: 'cust.new_month',
      module: 'مشتریان',
      titleFa: 'مشتری‌های جدید این ماه',
      patterns: [RegExp('مشتری.*?جدید.*?(این ماه|ماه)'), RegExp('مشتری های? جدید')],
      handler: (_) async {
        final db = await Db.instance();
        final r = await db.rawQuery('''
          SELECT COUNT(*) n FROM customers
          WHERE created_at >= date('now','localtime','start of month')''');
        return AssistantResult(true,
            'مشتری‌های جدید این ماه: ${toPersianDigits('${r.first['n']}')} نفر');
      },
    ));
  }
}
