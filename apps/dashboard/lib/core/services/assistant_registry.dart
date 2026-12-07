/// دستیار هوشمند — فاز ۱۳ (K-8) — معماری Registry
///
/// هر ماژول اکشن‌های خود را با نام/الگو/پارامتر/handler در Registry ثبت
/// می‌کند؛ متن کاربر → تطبیق با الگوها → اجرا با گزارش نتیجه/خطا.
/// اکشن‌های تغییردهنده (چاپ، تغییر وضعیت) فقط با تایید کاربر اجرا می‌شوند
/// (پاسخ اول = درخواست تایید؛ پیام «تایید» = اجرا).
/// اکشن «چاپ» مستقیماً به PrintFormService وصل است (تضمین بند ۲۱).
library;

import '../db/db.dart';
import 'assistant_commands_v23.dart';
import 'assistant_commands_v3.dart';
import '../models.dart';
import '../repos.dart';
import '../repos_accounting.dart';
import '../utils.dart';
import 'app_session.dart';
import 'print_form_service.dart';
import 'reminder_service.dart';

class AssistantResult {
  final bool ok;
  final String message;
  final bool silentError;
  const AssistantResult(this.ok, this.message, {this.silentError = false});
}

/// پارامتر اکشن — استخراج‌کننده مقدار از متن نرمال‌شده
class AssistantParam {
  final String name;
  final String label;
  final RegExp extractor;
  const AssistantParam(this.name, this.label, this.extractor);
}

class AssistantRegistryAction {
  final String key; // 'orders.print_receipt'
  final String module; // «سفارش‌ها»
  final String titleFa;
  final List<RegExp> patterns; // تطبیق متن نرمال‌شده
  final List<AssistantParam> params;
  final bool needsConfirm; // اکشن تغییردهنده — اجرا فقط با تایید
  // AI-004 (v3.6.1) — گیت مجوز per-action برای اکشن‌های حساس
  // (حجم دیتابیس/آمار رکوردها/کاربران/بک‌آپ) — گیت دوپذیرنده view.<page>|page.<page>
  final String? permPageKey;
  final Future<AssistantResult> Function(Map<String, String> params) handler;
  const AssistantRegistryAction({
    required this.key,
    required this.module,
    required this.titleFa,
    required this.patterns,
    this.params = const [],
    this.needsConfirm = false,
    this.permPageKey,
    required this.handler,
  });

  Map<String, String> extract(String norm) {
    final out = <String, String>{};
    for (final p in params) {
      final m = p.extractor.firstMatch(norm);
      if (m != null) {
        final v = m.groupCount >= 1 ? (m.group(1) ?? '').trim() : m.group(0)!.trim();
        if (v.isNotEmpty) out[p.name] = v;
      }
    }
    return out;
  }
}

class AssistantRegistry {
  static final List<AssistantRegistryAction> items = [];
  static bool _seeded = false;

  /// اکشن در انتظار تایید — پیام «تایید» آن را اجرا می‌کند
  static AssistantRegistryAction? pendingConfirm;
  static Map<String, String> pendingParams = const {};

  static void register(AssistantRegistryAction a) => items.add(a);

  static void ensureSeeded() {
    if (_seeded) return;
    _seedOrders();
    _seedWarranty();
    _seedWarehouse();
    _seedFinance();
    _seedReminders();
    _seedCustomers();
    // v2.3 — پک ۶۲ اکشن جدید: خرید/فروش/انبار/مالی/سیستم/تقویم (موارد ۱۱ و ۱۲)
    try {
      AssistantV23.seed();
    } catch (_) {}
    // فاز ۸ Commercial 3.0 — پک نسخه ۳ (شش گزارش جدید)
    try {
      AssistantV3.seed();
    } catch (_) {}
    _seeded = true;
  }

  /// تطبیق متن با اکشن‌های ثبت‌شده — اولویت با اکشن‌های کلیدواژه‌دار دقیق‌تر
  /// v3.6.6 (آیتم ۱۱) — گارد پوشش: تطبیقِ خیلی جزئی در جمله‌های بلند رد
  /// می‌شود؛ پیش‌تر کلمه‌ای مثل «گزارش» داخل یک سوال طولانی، اکشن اشتباه
  /// را می‌ربود و برای دستورهای متفاوت خروجی یکسان می‌ساخت.
  static (AssistantRegistryAction, Map<String, String>)? match(String norm) {
    ensureSeeded();
    (AssistantRegistryAction, Map<String, String>)? best;
    var bestScore = -1.0;
    final words =
        norm.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    for (final a in items) {
      for (final re in a.patterns) {
        final m = re.firstMatch(norm);
        if (m == null) continue;
        final span = m.end - m.start;
        final cover = norm.isEmpty ? 0.0 : span / norm.length;
        if (words >= 6 && cover < 0.25) continue; // تطبیق خیلی ضعیف — رد
        // طول الگوی تطبیق‌یافته + پاداش پوشش بالا = دقت بیشتر
        final score = span * (cover >= 0.6 ? 1.5 : 1.0);
        if (score > bestScore) {
          bestScore = score;
          best = (a, a.extract(norm));
        }
      }
    }
    return best;
  }

  static List<AssistantRegistryAction> byModule(String module) =>
      [for (final a in items) if (a.module == module) a];

  /// نمونه دستورها برای راهنمای دستیار — «۳ دستور موفق از هر ماژول»
  static Map<String, List<String>> samples() => const {
        'سفارش‌ها': [
          'چاپ رسید سفارش RCP-14050904-001',
          'وضعیت سفارش RCP-14050904-001',
          'چند سفارش باز داریم',
        ],
        'گارانتی': [
          'چند گارانتی فعال داریم',
          'گارانتی های نزدیک انقضا',
          'گارانتی های منقضی',
        ],
        'انبار': [
          'موجودی باتری لپ تاپ',
          'اقلام زیر نقطه سفارش',
          'مجموع اقلام انبار',
        ],
        'مالی و صندوق': [
          'فروش امروز چقدر بود',
          'موجودی صندوق ها',
          'مجموع قابل وصول',
        ],
        'یادآوری‌ها': [
          'یادآوری های امروز',
          'یادآوری های فردا',
          'یادآوری های معوقه',
        ],
        'مشتریان': [
          'چند مشتری داریم',
          'جستجوی مشتری ۰۹۱۳',
          'برچسب مشتری های vip',
        ],
        // v2.3 — ماژول‌های پک جدید
        'خرید': [
          'چند فاکتور خرید باز داریم؟',
          'مجموع خرید این ماه',
          'فروشندگانی که از ما طلب دارند',
        ],
        'فروش': [
          'چند پیش‌فاکتور باز داریم؟',
          'درآمد فروش این ماه',
          'سود خالص این ماه',
        ],
        'تقویم': [
          'سفارش‌های با موعد این هفته',
          'موعد امروز',
          'تعطیلات رسمی پیش رو',
        ],
        'سیستم': [
          'حجم دیتابیس برنامه',
          'راهنمای گزارش‌ساز',
          'آمار کل رکوردهای برنامه',
        ],
      };

  /// اجرای اکشن — با تایید برای تغییردهنده‌ها؛ خطا همیشه گزارش می‌شود.
  /// بدون نشست سخت‌گیری نمی‌کنیم (هم‌خوان با لایه _guard قدیمی دستیار)
  static Future<AssistantResult> run(
      AssistantRegistryAction a, Map<String, String> params) async {
    try {
      return await a.handler(params);
    } catch (e) {
      return AssistantResult(false, 'خطا در اجرای «${a.titleFa}»: $e');
    }
  }

  // ═══ ماژول سفارش‌ها — چاپ به PrintFormService وصل است ═══
  static void _seedOrders() {
    register(AssistantRegistryAction(
      key: 'orders.print_receipt',
      module: 'سفارش‌ها',
      titleFa: 'چاپ رسید سفارش',
      needsConfirm: true,
      patterns: [
        RegExp(r'چاپ (رسید|فیش|فاکتور) (سفارش|) ?'),
        RegExp(r'(پرینت|چاپ) (رسید|فیش)'),
        RegExp(r'رسید (سفارش|را) چاپ'),
      ],
      params: [
        AssistantParam('code', 'کد سفارش',
            RegExp(r'([A-Za-z]{2,5}[-]?[0-9/\-]{3,})')),
      ],
      handler: (p) async {
        final code = p['code'] ?? '';
        final t = code.isEmpty ? null : await _ticketByCode(code);
        if (t == null) {
          return AssistantResult(false,
              'سفارشی با کد «$code» پیدا نشد — کد را از کارتابل چک کنید.');
        }
        final c = (await CustomerRepo.byId(t.customerId))!;
        final d = (await DeviceRepo.byId(t.deviceId))!;
        final shop = await SettingsRepo.all();
        // تضمین اتصال چاپ به PrintService — قالب رسید پذیرش (بند ۲۱)
        // (امضای ثبت‌شده پذیرش خودکار از مسیر سفارش خوانده می‌شود)
        final path = await PrintFormService.buildForTicket(
          formKey: 'intake',
          ticket: t,
          customer: c,
          device: d,
          shop: shop,
        );
        return AssistantResult(true,
            'رسید سفارش ${t.code} با قالب «رسید سپردن دستگاه» ساخته شد:\n$path');
      },
    ));
    register(AssistantRegistryAction(
      key: 'orders.status',
      module: 'سفارش‌ها',
      titleFa: 'وضعیت سفارش',
      patterns: [
        RegExp(r'وضعیت (سفارش|) ?'),
        RegExp(r'(سفارش|پیگیری).*(کجاست|چی شده)'),
      ],
      params: [
        AssistantParam('code', 'کد سفارش',
            RegExp(r'([A-Za-z]{2,5}[-]?[0-9/\-]{3,})')),
      ],
      handler: (p) async {
        final code = p['code'] ?? '';
        final t = code.isEmpty ? null : await _ticketByCode(code);
        if (t == null) {
          return AssistantResult(false, 'سفارشی با کد «$code» پیدا نشد.');
        }
        return AssistantResult(true,
            'سفارش ${t.code}: وضعیت «${_statusFa(t.status)}» — '
            'موعد تحویل: ${shamsiDate(t.dueDate)}');
      },
    ));
    register(AssistantRegistryAction(
      key: 'orders.open_count',
      module: 'سفارش‌ها',
      titleFa: 'تعداد سفارش‌های باز',
      patterns: [
        RegExp(r'(چند|تعداد) سفارش (باز|فعال|باز داریم)'),
        RegExp(r'سفارش های باز'),
      ],
      handler: (p) async {
        final tickets = await TicketRepo.all();
        final open = tickets.where((t) => t.status != 'delivered').length;
        return AssistantResult(true,
            '${toPersianDigits('$open')} سفارش باز از مجموع '
            '${toPersianDigits('${tickets.length}')} سفارش.');
      },
    ));
  }

  // ═══ ماژول گارانتی ═══
  static void _seedWarranty() {
    register(AssistantRegistryAction(
      key: 'warranty.active_count',
      module: 'گارانتی',
      titleFa: 'تعداد گارانتی‌های فعال',
      patterns: [
        RegExp(r'(چند|تعداد) گارانتی (فعال|داریم)'),
        RegExp(r'گارانتی های فعال'),
      ],
      handler: (p) async {
        final rows = await (await Db.instance()).query('warranty_records');
        final now = DateTime.now();
        final active = rows.where((r) {
          final end = DateTime.tryParse('${r['end_date']}');
          return end != null && end.isAfter(now);
        }).length;
        return AssistantResult(true,
            '${toPersianDigits('$active')} گارانتی فعال داریم.');
      },
    ));
    register(AssistantRegistryAction(
      key: 'warranty.expiring',
      module: 'گارانتی',
      titleFa: 'گارانتی‌های نزدیک انقضا',
      patterns: [
        RegExp(r'گارانتی (های|های) (نزدیک انقضا|در حال انقضا)'),
        RegExp(r'نزدیک انقضا گارانتی'),
      ],
      handler: (p) async {
        final rows = await (await Db.instance()).query('warranty_records');
        final now = DateTime.now();
        final soon = rows.where((r) {
          final end = DateTime.tryParse('${r['end_date']}');
          if (end == null) return false;
          final days = end.difference(now).inDays;
          return days >= 0 && days <= 30;
        }).length;
        return AssistantResult(true,
            '${toPersianDigits('$soon')} گارانتی در ۳۰ روز آینده منقضی می‌شود.');
      },
    ));
    register(AssistantRegistryAction(
      key: 'warranty.expired',
      module: 'گارانتی',
      titleFa: 'گارانتی‌های منقضی',
      patterns: [
        RegExp(r'گارانتی های منقضی'),
        RegExp(r'(چند|تعداد) گارانتی منقضی'),
      ],
      handler: (p) async {
        final rows = await (await Db.instance()).query('warranty_records');
        final now = DateTime.now();
        final exp = rows.where((r) {
          final end = DateTime.tryParse('${r['end_date']}');
          return end != null && end.isBefore(now);
        }).length;
        return AssistantResult(true,
            '${toPersianDigits('$exp')} گارانتی منقضی‌شده ثبت شده است.');
      },
    ));
  }

  // ═══ ماژول انبار ═══
  static void _seedWarehouse() {
    register(AssistantRegistryAction(
      key: 'warehouse.part_qty',
      module: 'انبار',
      titleFa: 'موجودی یک قطعه',
      patterns: [
        RegExp(r'موجودی (قطعه|کالا|) ?'),
      ],
      params: [
        AssistantParam('name', 'نام قطعه', RegExp(r'موجودی (?:قطعه|کالا)?\s*(.+)')),
      ],
      handler: (p) async {
        final name = (p['name'] ?? '').trim();
        if (name.isEmpty) {
          return const AssistantResult(false,
              'نام قطعه را بگویید؛ مثال: «موجودی باتری لپ تاپ»');
        }
        final parts = await (await Db.instance()).query('parts');
        Map<String, Object?>? found;
        for (final pt in parts) {
          if ('${pt['name']}'.contains(name)) {
            found = pt;
            break;
          }
        }
        if (found == null) {
          return AssistantResult(false, 'قطعه‌ای با نام «$name» یافت نشد.');
        }
        return AssistantResult(true,
            'موجودی «${found['name']}»: ${toPersianDigits('${found['qty']}')} عدد — '
            'بای خرید میانگین: ${moneyToman((found['buy_price'] ?? 0) as num)}');
      },
    ));
    register(AssistantRegistryAction(
      key: 'warehouse.reorder',
      module: 'انبار',
      titleFa: 'اقلام زیر نقطه سفارش',
      patterns: [
        RegExp(r'(اقلام|قطعات) زیر نقطه سفارش'),
        RegExp(r'نقطه سفارش'),
      ],
      handler: (p) async {
        final db = await Db.instance();
        final rows = await db.rawQuery(
            'SELECT name, qty, reorder_point FROM parts '
            'WHERE reorder_point > 0 AND qty < reorder_point '
            'ORDER BY qty ASC LIMIT 10');
        if (rows.isEmpty) {
          return const AssistantResult(true,
              'هیچ قطعه‌ای زیر نقطه سفارش نیست.');
        }
        final buf = StringBuffer('اقلام زیر نقطه سفارش:\n');
        for (final r in rows) {
          final name = '${r['name']}';
          final qty = toPersianDigits('${r['qty']}');
          final rp = toPersianDigits('${r['reorder_point']}');
          buf.writeln('- $name: موجودی $qty از نقطه $rp');
        }
        return AssistantResult(true, buf.toString().trim());
      },
    ));
    register(AssistantRegistryAction(
      key: 'warehouse.total_items',
      module: 'انبار',
      titleFa: 'مجموع اقلام انبار',
      patterns: [
        RegExp(r'مجموع (اقلام|موجودی) انبار'),
        RegExp(r'(جمع|مجموع) موجودی انبار'),
      ],
      handler: (p) async {
        final db = await Db.instance();
        final r = await db.rawQuery(
            'SELECT COUNT(*) n, COALESCE(SUM(qty),0) q FROM parts');
        final n = ((r.first['n'] ?? 0) as num).toInt();
        final q = ((r.first['q'] ?? 0) as num).toInt();
        return AssistantResult(true,
            'انبار: ${toPersianDigits('$n')} قلم کالا — مجموع ${toPersianDigits('$q')} عدد موجودی.');
      },
    ));
  }

  // ═══ ماژول مالی و صندوق ═══
  static void _seedFinance() {
    register(AssistantRegistryAction(
      key: 'finance.today_sales',
      module: 'مالی و صندوق',
      titleFa: 'فروش امروز',
      patterns: [
        RegExp(r'(فروش|درآمد) (امروز|امروز چقدر)'),
        RegExp(r'امروز (فروش|درآمد)'),
      ],
      handler: (p) async {
        final db = await Db.instance();
        final today = DateTime.now();
        final from = DateTime(today.year, today.month, today.day);
        // v2.5.2 — حسابرسی عمیق: «فروش» فقط فاکتور قطعی است (پیش‌فاکتور
        // فروش نیست) و پس از تخفیف — هم‌مبنای خلاصه مالی خانه
        final rows = await db.rawQuery(
            'SELECT COALESCE(SUM(total - COALESCE(discount,0)),0) t, COUNT(*) n FROM invoices '
            "WHERE kind = 'final' AND (status IS NULL OR status != 'cancelled') "
            'AND issued_at >= ?',
            [from.toIso8601String()]);
        final t = ((rows.first['t'] ?? 0) as num).toInt();
        final n = ((rows.first['n'] ?? 0) as num).toInt();
        return AssistantResult(true,
            'فروش امروز (فاکتور قطعی پس از تخفیف): ${moneyToman(t)} در ${toPersianDigits('$n')} سند.');
      },
    ));
    register(AssistantRegistryAction(
      key: 'finance.cashboxes',
      module: 'مالی و صندوق',
      titleFa: 'موجودی صندوق‌ها',
      patterns: [
        RegExp(r'موجودی (صندوق ها|صندوق)'),
        RegExp(r'(جمع|موجودی) (نقدی|صندوق ها)'),
      ],
      handler: (p) async {
        final cbs = await AccountingRepo.cashboxes();
        final bks = await AccountingRepo.bankAccounts();
        final sumC = cbs.fold<int>(0, (s, c) => s + ((c['balance'] ?? 0) as num).toInt());
        final sumB = bks.fold<int>(0, (s, b) => s + ((b['balance'] ?? 0) as num).toInt());
        final buf = StringBuffer();
        for (final c in cbs) {
          buf.writeln('- صندوق ${c['name']}: ${moneyToman((c['balance'] ?? 0) as num)}');
        }
        for (final b in bks) {
          buf.writeln('- بانک ${b['name']}: ${moneyToman((b['balance'] ?? 0) as num)}');
        }
        buf.write('جمع کل: ${moneyToman(sumC + sumB)}');
        return AssistantResult(true, buf.toString().trim());
      },
    ));
    register(AssistantRegistryAction(
      key: 'finance.receivable',
      module: 'مالی و صندوق',
      titleFa: 'مجموع قابل وصول',
      patterns: [
        RegExp(r'مجموع (قابل وصول|طلب)'),
        RegExp(r'(چقدر|چند) (طلب|قابل وصول)'),
      ],
      handler: (p) async {
        final db = await Db.instance();
        // v2.5.2 — حسابرسی عمیق: فرمول مانده نسخه ۴ به‌ازای هر فاکتور با
        // کف صفر — ستون ذخیره‌شده remaining بعد از برگشت قدیمی است
        final r = await db.rawQuery(
            'SELECT COALESCE(SUM(r),0) v FROM ('
            'SELECT MAX((total - COALESCE(discount,0) - COALESCE(returned,0)) '
            '- (paid - COALESCE(refunded,0)), 0) AS r FROM invoices '
            "WHERE (status IS NULL OR status != 'cancelled'))");
        final v = ((r.first['v'] ?? 0) as num).toInt();
        return AssistantResult(true,
            'مجموع قابل وصول از فاکتورهای فعال: ${moneyToman(v.clamp(0, 1 << 62))}');
      },
    ));
  }

  // ═══ ماژول یادآوری‌ها ═══
  static void _seedReminders() {
    register(AssistantRegistryAction(
      key: 'reminders.today',
      module: 'یادآوری‌ها',
      titleFa: 'یادآوری‌های امروز',
      patterns: [
        RegExp(r'یاداوری های امروز'),
        RegExp(r'(موعد|تحویل) های امروز'),
      ],
      handler: (p) => _remindersOf(0),
    ));
    register(AssistantRegistryAction(
      key: 'reminders.tomorrow',
      module: 'یادآوری‌ها',
      titleFa: 'یادآوری‌های فردا',
      patterns: [
        RegExp(r'یاداوری های فردا'),
        RegExp(r'(موعد|تحویل) های فردا'),
      ],
      handler: (p) => _remindersOf(1),
    ));
    register(AssistantRegistryAction(
      key: 'reminders.overdue',
      module: 'یادآوری‌ها',
      titleFa: 'یادآوری‌های معوقه',
      patterns: [
        RegExp(r'یاداوری های معوق'),
        RegExp(r'یاداوری های عقب افتاده'),
      ],
      handler: (p) => _remindersOf(-1),
    ));
  }

  static Future<AssistantResult> _remindersOf(int offset) async {
    final list = await ReminderService.duePending();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = today.add(Duration(days: offset));
    final filtered = list.where((r) {
      final d = DateTime(r.remindAt.year, r.remindAt.month, r.remindAt.day);
      if (offset == -1) return d.isBefore(today);
      return d.isAtSameMomentAs(target);
    }).toList();
    if (filtered.isEmpty) {
      return AssistantResult(true,
          offset == 0
              ? 'برای امروز یادآوری‌ای ندارید.'
              : offset == 1
                  ? 'برای فردا یادآوری‌ای ندارید.'
                  : 'یادآوری معوقه‌ای ندارید.');
    }
    final buf = StringBuffer(
        '${toPersianDigits('${filtered.length}')} یادآوری:\n');
    for (final r in filtered.take(10)) {
      buf.writeln('- ${r.message} (${shamsiDate(r.remindAt)})');
    }
    return AssistantResult(true, buf.toString().trim());
  }

  // ═══ ماژول مشتریان ═══
  static void _seedCustomers() {
    register(AssistantRegistryAction(
      key: 'customers.count',
      module: 'مشتریان',
      titleFa: 'تعداد مشتریان',
      patterns: [
        RegExp(r'(چند|تعداد) مشتری'),
      ],
      handler: (p) async {
        final db = await Db.instance();
        final r = await db.rawQuery('SELECT COUNT(*) n FROM customers');
        return AssistantResult(true,
            '${toPersianDigits('${r.first['n']}')} مشتری ثبت شده است.');
      },
    ));
    register(AssistantRegistryAction(
      key: 'customers.search',
      module: 'مشتریان',
      titleFa: 'جستجوی مشتری',
      patterns: [
        RegExp(r'جستجوی مشتری'),
        RegExp(r'(مشتری|شماره).*( پیدا| جستجو)'),
      ],
      params: [
        AssistantParam('q', 'نام یا شماره',
            RegExp(r'جستجوی مشتری\s*(\S.*)?')),
      ],
      handler: (p) async {
        final q = (p['q'] ?? '').trim();
        if (q.isEmpty) {
          return const AssistantResult(false,
              'عبارت جستجو را بگویید؛ مثال: «جستجوی مشتری ۰۹۱۳»');
        }
        final list = await CustomerRepo.search(q);
        if (list.isEmpty) {
          return AssistantResult(false, 'مشتری‌ای برای «$q» پیدا نشد.');
        }
        final buf =
            StringBuffer('${toPersianDigits('${list.length}')} مشتری:\n');
        for (final c in list.take(10)) {
          buf.writeln('- ${c.name} — ${toPersianDigits(c.phone)}');
        }
        return AssistantResult(true, buf.toString().trim());
      },
    ));
    register(AssistantRegistryAction(
      key: 'customers.top',
      module: 'مشتریان',
      titleFa: 'مشتریان با بیشترین سفارش',
      patterns: [
        RegExp(r'مشتری (بیشترین|برتر|سفارش زیاد)'),
        RegExp(r'بیشترین سفارش (از|برای) مشتری'),
      ],
      handler: (p) async {
        final db = await Db.instance();
        final rows = await db.rawQuery(
            'SELECT c.name, COUNT(t.id) n FROM tickets t '
            'JOIN customers c ON c.id = t.customer_id '
            'GROUP BY t.customer_id ORDER BY n DESC LIMIT 5');
        if (rows.isEmpty) {
          return const AssistantResult(true, 'هنوز سفارشی ثبت نشده است.');
        }
        final buf = StringBuffer('مشتریان با بیشترین سفارش:\n');
        for (final r in rows) {
          buf.writeln(
              '- ${r['name']}: ${toPersianDigits('${r['n']}')} سفارش');
        }
        return AssistantResult(true, buf.toString().trim());
      },
    ));
  }

  // ── ابزارهای مشترک ──
  static Future<Ticket?> _ticketByCode(String code) async {
    final tickets = await TicketRepo.all();
    final c = code.replaceAll(' ', '').toUpperCase();
    for (final t in tickets) {
      if (t.code.replaceAll(' ', '').toUpperCase() == c) return t;
    }
    return null;
  }

  static String _statusFa(String s) => switch (s) {
        'intake' => 'پذیرش',
        'diagnosis' => 'تشخیص',
        'waiting_part' => 'انتظار قطعه',
        'repairing' => 'تعمیر',
        'testing' => 'تست',
        'ready' => 'آماده تحویل',
        'delivered' => 'تحویل شده',
        _ => s,
      };
}
