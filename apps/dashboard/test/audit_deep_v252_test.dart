/// حسابرسی عمیق v2.5.2 — گاردهای نتیجه حسابرسی ۰–۱۰۰ (درخواست صاحب برنامه)
/// هر تست معادل یکی از ایرادهای واقعی کشف‌شده است و نباید سبز بیفتد:
///  ۱) بذر تکراری انبار/صندوق در هر اجرا (INSERT OR IGNORE بدون UNIQUE)
///  ۲) ادغام صندوق‌های تکراری قدیمی با تجمیع موجودی و انتقال مراجع
///  ۳) روند روزانه داشبورد مدیر بدون کسر برگشت («اطلاعات غلط به مدیر»)
///  ۴) فرمان‌های دستیار: فروش امروز (پیش‌فاکتور!) و قابل وصول (ستون قدیمی)
///  ۵) بدهی فاکتورهای باز بدهکاران با فرمول مانده نسخه ۴
///  ۶) فاکتورهای باز صندوق بعد از برگشت — نباید «باز» بمانند/بیفتند
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/services/assistant_registry.dart';
import 'package:jsh_service_dashboard/core/services/manager_stats_service.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

Future<int> countOf(String table) async {
  final db = await Db.instance();
  final r = await db.rawQuery('SELECT COUNT(*) c FROM `$table`');
  return (r.first['c'] ?? 0) as int;
}

/// نخستین عدد موجود در متن فارسی (با جداکننده هزارگان) → int
int parseFa(String s) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  final eng = s.replaceAllMapped(RegExp('[۰-۹]'),
      (m) => '${fa.indexOf(m.group(0)!)}');
  final m = RegExp(r'(\d{1,3}(?:,\d{3})+|\d+)').firstMatch(eng);
  return m == null ? 0 : int.parse(m.group(1)!.replaceAll(',', ''));
}

/// اجرای یک فرمان دستیار از روی متن — الگوی رسمی تست فاز ۱۳
Future<AssistantResult> askAssistant(String text) async {
  final m = AssistantRegistry.match(text);
  expect(m, isNotNull, reason: 'فرمان «$text» باید به اکشن دستیار بخورد');
  return AssistantRegistry.run(m!.$1, m.$2);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_audit_deep_v252');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    AssistantRegistry.ensureSeeded();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('۱) بذر پیش‌فرض — بدون تکرار در باز و بست بانک', () {
    test('دو بار باز و بسته کردن بانک تعداد انبار/صندوق/واحد را ثابت نگه می‌دارد',
        () async {
      final wh1 = await countOf('warehouses');
      final cb1 = await countOf('cashboxes');
      final u1 = await countOf('units');
      // شبیه‌سازی اجرای دوم برنامه — باز و بسته کردن واقعی بانک
      await Db.reset();
      await Db.instance();
      final wh2 = await countOf('warehouses');
      final cb2 = await countOf('cashboxes');
      final u2 = await countOf('units');
      expect(wh2, wh1, reason: 'باز و بسته کردن بانک نباید انبار تکراری بسازد');
      expect(cb2, cb1, reason: 'باز و بسته کردن بانک نباید صندوق تکراری بسازد');
      expect(u2, u1, reason: 'واحدها هم نباید تکراری شوند');
    });

    test('صندوق تکراری قدیمی ادغام می‌شود: موجودی تجمیع و مراجع منتقل',
        () async {
      final db = await Db.instance();
      await db.execute('PRAGMA foreign_keys = OFF');
      // شبیه‌سازی بانک قدیمیِ آلوده — شاخص یکتا موقتاً حذف تا مثل نسخه‌های
      // قبل از اصلاح، ردیف تکراری بپذیرد
      await db.execute('DROP INDEX IF EXISTS idx_cashboxes_name');
      await db.insert('cashboxes', {'name': 'صندوق پیش‌فرض', 'balance': 700});
      final boxes = await db.query('cashboxes',
          columns: ['id', 'balance'],
          where: "name = 'صندوق پیش‌فرض'",
          orderBy: 'id');
      final kept = boxes.first['id'] as int;
      final dup = boxes.last['id'] as int;
      await db
          .update('cashboxes', {'balance': 1000}, where: 'id = ?', whereArgs: [kept]);
      await db
          .update('cashboxes', {'balance': 700}, where: 'id = ?', whereArgs: [dup]);
      // مرجع نرم به صندوق تکراری
      await db.insert('account_ops', {
        'kind': 'expense', 'amount': 300,
        'date': DateTime.now().toIso8601String(),
        'source': 'cashbox', 'source_id': dup,
        'created_at': DateTime.now().toIso8601String(),
      });
      await db.execute('PRAGMA foreign_keys = ON');
      // باز و بست بانک — مهاجرت ادغام اجرا می‌شود
      await Db.reset();
      final db2 = await Db.instance();
      final after = await db2.query('cashboxes',
          columns: ['id', 'balance'], where: "name = 'صندوق پیش‌فرض'");
      expect(after.length, 1,
          reason: 'صندوق تکراری باید حذف و به ردیف اصلی ادغام شود');
      expect((after.first['balance'] ?? 0) as int, 1700,
          reason: 'موجودی صندوق تکراری به ردیف اصلی منتقل شود');
      final ref = await db2.rawQuery(
          'SELECT source_id FROM account_ops WHERE source = ?', ['cashbox']);
      expect((ref.first['source_id'] ?? 0) as int, after.first['id'],
          reason: 'مرجع نرم account_ops باید به ردیف اصلی انتقال یابد');
    });
  });

  group('۲) داشبورد مدیریتی — روند روزانه فروش خالص با برگشت', () {
    test('برگشت فعال روز، از نقطه روند همان روز کسر می‌شود', () async {
      final db = await Db.instance();
      await db.execute('PRAGMA foreign_keys = OFF');
      final custId = await db.insert('customers',
          {'name': 'مشتری روند', 'created_at': DateTime.now().toIso8601String()});
      final devId = await db.insert(
          'devices', {'model': 'دستگاه روند', 'customer_id': custId});
      final tkId = await db.insert('tickets', {
        'code': 'RCP-AUD-T1', 'customer_id': custId, 'device_id': devId,
        'status': 'delivered',
        'intake_date': DateTime.now().toIso8601String(),
        'due_date': DateTime.now().toIso8601String(),
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });
      await db.insert('invoices', {
        'ticket_id': tkId, 'number': 'AUD-INV-1', 'kind': 'final',
        'total': 5000000, 'discount': 500000, 'paid': 4500000, 'remaining': 0,
        'issued_at': DateTime.now().toIso8601String(), 'status': 'active',
      });
      final day = DateTime.now().toIso8601String().substring(0, 10);
      await db.insert('sales_returns', {
        'ticket_id': tkId, 'number': 'RTR-AUD-1', 'goods_amount': 1200000,
        'refund_kind': 'credit', 'reason': 'برگشت گارد',
        'date': '${day}T10:00:00.000', 'status': 'active',
        'created_at': DateTime.now().toIso8601String(),
      });
      await db.execute('PRAGMA foreign_keys = ON');

      final trend = await ManagerStatsService.salesTrend(null, null);
      expect(trend, isNotEmpty);
      // مقدار آخرین روز (امروز) باید خالصِ جدول باشد: 5M − 0.5M − 1.2M = 3.3M
      expect(trend.last.value, 3300000,
          reason: 'روند روزانه باید با فروش خالص جدول یکی باشد '
              '(برگشت ۱.۲M کسر شود — قبلاً 3.8M نشان می‌داد)');
    });
  });

  group('۳) دستیار هوشمند — فرمان‌های مالی', () {
    test('فروش امروز: پیش‌فاکتور شمرده نمی‌شود و تخفیف کسر می‌شود', () async {
      final v1 = parseFa((await askAssistant('امروز فروش چقدر بود؟')).message);
      final db = await Db.instance();
      await db.execute('PRAGMA foreign_keys = OFF');
      final custId = await db.insert('customers',
          {'name': 'مشتری فروش امروز', 'created_at': DateTime.now().toIso8601String()});
      final devId = await db.insert(
          'devices', {'model': 'دستگاه فروش امروز', 'customer_id': custId});
      final tkId = await db.insert('tickets', {
        'code': 'RCP-AUD-T2', 'customer_id': custId, 'device_id': devId,
        'status': 'intake', 'intake_date': DateTime.now().toIso8601String(),
        'due_date': DateTime.now().toIso8601String(),
        'due_date': DateTime.now().toIso8601String(),
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });
      // فاکتور قطعی 4M با تخفیف 1M → فروش امروز باید 3M اضافه شود
      await db.insert('invoices', {
        'ticket_id': tkId, 'number': 'AUD-INV-2', 'kind': 'final',
        'total': 4000000, 'discount': 1000000, 'paid': 0, 'remaining': 3000000,
        'issued_at': DateTime.now().toIso8601String(), 'status': 'active',
      });
      // پیش‌فاکتور 10M — قبلاً در «فروش امروز» شمرده می‌شد (ایراد!)
      await db.insert('invoices', {
        'ticket_id': tkId, 'number': 'AUD-PRE-2', 'kind': 'pre',
        'total': 10000000, 'discount': 0, 'paid': 0, 'remaining': 10000000,
        'issued_at': DateTime.now().toIso8601String(), 'status': 'active',
      });
      await db.execute('PRAGMA foreign_keys = ON');

      final v2 = parseFa((await askAssistant('امروز فروش چقدر بود؟')).message);
      expect(v2, v1 + 3000000,
          reason: 'فقط فاکتور قطعی پس از تخفیف (+۳M) — '
              'کد قدیمی +۱۴M می‌دید (پیش‌فاکتور ۱۰M هم شمرده می‌شد)');
    });

    test('مجموع قابل وصول: فرمول نسخه ۴ با کف صفر (نه ستون remaining قدیمی)',
        () async {
      final v1 = parseFa((await askAssistant('مجموع قابل وصول')).message);
      final db = await Db.instance();
      await db.execute('PRAGMA foreign_keys = OFF');
      final custId = await db.insert('customers',
          {'name': 'مشتری قابل وصول', 'created_at': DateTime.now().toIso8601String()});
      final devId = await db.insert(
          'devices', {'model': 'دستگاه قابل وصول', 'customer_id': custId});
      final tkId = await db.insert('tickets', {
        'code': 'RCP-AUD-T6', 'customer_id': custId, 'device_id': devId,
        'status': 'delivered', 'intake_date': DateTime.now().toIso8601String(),
        'due_date': DateTime.now().toIso8601String(),
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });
      // ستون remaining عمداً کهنه (۰) اما مانده واقعی نسخه ۴ = 1.5M
      // (2M − برگشت 0.5M) — کد قدیمی ۰ اضافه می‌کرد (ستون را می‌خواند)
      await db.insert('invoices', {
        'ticket_id': tkId, 'number': 'AUD-INV-6', 'kind': 'final',
        'total': 2000000, 'discount': 0, 'paid': 0, 'remaining': 0,
        'returned': 500000, 'refunded': 0,
        'issued_at': DateTime.now().toIso8601String(), 'status': 'active',
      });
      await db.execute('PRAGMA foreign_keys = ON');

      final v2 = parseFa((await askAssistant('مجموع قابل وصول')).message);
      expect(v2, v1 + 1500000,
          reason: 'قابل وصول با فرمول نسخه ۴ (+۱.۵M) — '
              'کد قدیمی با ستون remaining=۰ هیچ تغییری نمی‌دید');
    });
  });

  group('۴) بدهکاران و فاکتورهای باز — فرمول مانده نسخه ۴', () {
    test('invoiceDebtsByCustomer برگشت را از بدهی مشتری کسر می‌کند', () async {
      final db = await Db.instance();
      await db.execute('PRAGMA foreign_keys = OFF');
      final custId = await db.insert('customers',
          {'name': 'مشتری برگشت‌دار', 'created_at': DateTime.now().toIso8601String()});
      final devId = await db.insert(
          'devices', {'model': 'دستگاه برگشت‌دار', 'customer_id': custId});
      final tkId = await db.insert('tickets', {
        'code': 'RCP-AUD-T3', 'customer_id': custId, 'device_id': devId,
        'status': 'delivered', 'intake_date': DateTime.now().toIso8601String(),
        'due_date': DateTime.now().toIso8601String(),
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });
      // فاکتور 6M، پرداخت 2M، برگشت کالای 3M → بدهی واقعی = 1M
      // (فرمول قدیمی: 6M − 0 − 2M = 4M — ایراد)
      await db.insert('invoices', {
        'ticket_id': tkId, 'number': 'AUD-INV-3', 'kind': 'final',
        'total': 6000000, 'discount': 0, 'paid': 2000000, 'remaining': 4000000,
        'returned': 3000000, 'refunded': 0,
        'issued_at': DateTime.now().toIso8601String(), 'status': 'active',
      });
      final day = DateTime.now().toIso8601String().substring(0, 10);
      await db.insert('sales_returns', {
        'ticket_id': tkId, 'number': 'RTR-AUD-3', 'goods_amount': 3000000,
        'refund_kind': 'credit', 'reason': 'برگشت بدهی',
        'date': '${day}T11:00:00.000', 'status': 'active',
        'created_at': DateTime.now().toIso8601String(),
      });
      await db.execute('PRAGMA foreign_keys = ON');

      final debts = await AccountingRepo.invoiceDebtsByCustomer();
      final mine = debts.where((e) => e['customer_id'] == custId).toList();
      expect(mine, isNotEmpty);
      expect((mine.first['inv_debt'] ?? 0) as int, 1000000,
          reason: 'بدهکاران باید با فرمول نسخه ۴ برگشت را کسر کند (۱M نه ۴M)');
    });

    test('openSalesInvoices: فاکتورِ تسویه‌شده با برگشت دیگر «باز» نیست',
        () async {
      final db = await Db.instance();
      await db.execute('PRAGMA foreign_keys = OFF');
      final custId = await db.insert('customers',
          {'name': 'مشتری باز', 'created_at': DateTime.now().toIso8601String()});
      final devId = await db
          .insert('devices', {'model': 'دستگاه باز', 'customer_id': custId});
      final tkId = await db.insert('tickets', {
        'code': 'RCP-AUD-T4', 'customer_id': custId, 'device_id': devId,
        'status': 'delivered', 'intake_date': DateTime.now().toIso8601String(),
        'due_date': DateTime.now().toIso8601String(),
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });
      // تسویه‌شده روی کاغذ (remaining=0) اما برگشت 4M → مانده واقعی −4M → باز نیست
      await db.insert('invoices', {
        'ticket_id': tkId, 'number': 'AUD-INV-4', 'kind': 'final',
        'total': 8000000, 'discount': 0, 'paid': 8000000, 'remaining': 0,
        'returned': 4000000, 'refunded': 0,
        'issued_at': DateTime.now().toIso8601String(), 'status': 'active',
      });
      // فاکتور واقعاً باز: 5M بدون پرداخت → باز است
      final tkId2 = await db.insert('tickets', {
        'code': 'RCP-AUD-T5', 'customer_id': custId, 'device_id': devId,
        'status': 'delivered', 'intake_date': DateTime.now().toIso8601String(),
        'due_date': DateTime.now().toIso8601String(),
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });
      await db.insert('invoices', {
        'ticket_id': tkId2, 'number': 'AUD-INV-5', 'kind': 'final',
        'total': 5000000, 'discount': 0, 'paid': 0, 'remaining': 5000000,
        'issued_at': DateTime.now().toIso8601String(), 'status': 'active',
      });
      await db.execute('PRAGMA foreign_keys = ON');

      final open = await AccountingRepo.openSalesInvoices();
      final numbers = open.map((e) => '${e['number']}').toSet();
      expect(numbers.contains('AUD-INV-5'), isTrue,
          reason: 'فاکتور واقعاً باز باید در فهرست صندوق بیاید');
      expect(numbers.contains('AUD-INV-4'), isFalse,
          reason: 'فاکتور با مانده واقعی منفی (برگشت فعال) نباید «باز» دیده شود');
    });
  });
}
