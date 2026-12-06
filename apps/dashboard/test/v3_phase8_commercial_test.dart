/// فاز ۸ Commercial 3.0 — قابلیت‌های تجاری:
///   ۱) رمز دوم عملیات حساس — فقط نسخه advanced+ ؛ حذف کامل بدون رمز رد می‌شود
///   ۲) پک دستیار نسخه ۳ — شش اکشن جدید با داده واقعی و مقایسه دستی
library;
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/services/assistant_registry.dart';
import 'package:jsh_service_dashboard/core/services/license_v2_service.dart';
import 'package:jsh_service_dashboard/core/services/sensitive_op_pin.dart';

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
  late Directory tempDir;
  final now = DateTime.now();

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v3comm');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    AssistantRegistry.ensureSeeded();
  });

  tearDownAll(() async {
    await SensitiveOpPin.clear();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('۱ — رمز دوم: بدون entitlement در دسترس نیست', () async {
    // مسیر قدیمی بدون لایسنس نسخه ۲ → امکانات جدید بسته
    expect(await SensitiveOpPin.featureAvailable(), isFalse);
    expect((await SensitiveOpPin.setPin('123456')) != null, isTrue,
        reason: 'تعیین رمز باید رد شود');
    expect(await SensitiveOpPin.isEnabled(), isFalse);
  });

  test('۲ — با نسخه advanced: رمز دوم فعال و گارد حذف کار می‌کند', () async {
    // RT-007 (v3.6.1) — entitlement فقط از توکن امضاشده می‌آید؛ بازنویسی
    // نسخه برای تست فقط با فلگ صریح testEntitlementOverride (نه دستکاری settings)
    LicenseV2Service.testEntitlementOverride = 'advanced';
    try {
      expect(await SensitiveOpPin.featureAvailable(), isTrue);
      expect(await SensitiveOpPin.setPin('123456'), isNull);
      expect(await SensitiveOpPin.isEnabled(), isTrue);
      expect(await SensitiveOpPin.verify('123456'), isTrue);
      expect(await SensitiveOpPin.verify('999999'), isFalse);
      // گارد روی deleteFully — فاکتور بی‌اثر، فقط گارد رمز
      final err = await InvoiceRepo.deleteFully(999999);
      expect(err, contains('رمز دوم'));
      final err2 = await InvoiceRepo.deleteFully(999999, sensitivePin: '999999');
      expect(err2, contains('رمز دوم'));
    } finally {
      LicenseV2Service.testEntitlementOverride = null; // بازگردانی پیش‌فرض
    }
  });

  test('۳ — پک دستیار v3: شش اکشن ثبت و اجرا می‌شوند', () async {
    final db = await Db.instance();
    // داده آزمون واقعی — با رعایت FK
    final custId = await db.insert('customers',
        {'name': 'مشتری برگشت', 'created_at': now.toIso8601String()});
    final devId = await db.insert('devices',
        {'customer_id': custId, 'model': 'دستگاه برگشت'});
    final tId = await db.insert('tickets', {
      'customer_id': custId,
      'device_id': devId,
      'code': 'RCP-P8-1',
      'status': 'delivered',
      'intake_date': now.toIso8601String(),
      'due_date': now.toIso8601String(),
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    });
    await db.insert('sales_returns', {
      'ticket_id': tId,
      'reason': 'تست',
      'goods_amount': 500000,
      'status': 'active',
      'date': now.toIso8601String(),
      'created_at': now.toIso8601String(),
    });
    await db.insert('account_ops', {
      'kind': 'receive',
      'amount': 700000,
      'date': now.toIso8601String(),
      'source': 'cashbox',
      'created_at': now.toIso8601String(),
    });
    await db.insert('account_ops', {
      'kind': 'pay',
      'amount': 200000,
      'date': now.toIso8601String(),
      'source': 'cashbox',
      'created_at': now.toIso8601String(),
    });
    await db.insert('parts', {'name': 'کالای کم', 'qty': 1, 'reorder_point': 5});
    await db.insert('customers',
        {'name': 'مشتری تازه', 'created_at': now.toIso8601String()});
    final keys = [
      ('returns.month', 'برگشت از فروش این ماه'),
      ('cancel.month', 'فاکتورهای ابطالی این ماه'),
      ('cash.today', 'گردش صندوق امروز'),
      // قاعده ضدتکرار: «زیر نقطه سفارش» از قبل با wh.below_min پوشش دارد
      ('wh.below_min', 'کالاهای زیر نقطه سفارش'),
      ('buy.vendor_split', 'خرید این ماه به تفکیک فروشنده'),
      ('cust.new_month', 'مشتری‌های جدید این ماه'),
    ];
    for (final (key, phrase) in keys) {
      final m = AssistantRegistry.match(phrase);
      expect(m, isNotNull, reason: '«$phrase» مسیریابی نشد');
      expect(m!.$1.key, key, reason: '«$phrase» → ${m.$1.key}');
      final res = await AssistantRegistry.run(m.$1, m.$2);
      expect(res.ok, isTrue, reason: '$key: ${res.message}');
      expect(res.message.contains('خطا در اجرای'), isFalse);
    }
    // مقایسه دستی گردش صندوق: ۷۰۰٫۰۰۰ دریافت − ۲۰۰٫۰۰۰ پرداخت = ۵۰۰٫۰۰۰ خالص
    final cash = await AssistantRegistry.run(
        AssistantRegistry.items.firstWhere((a) => a.key == 'cash.today'), {});
    expect(cash.message, contains('۵۰۰,۰۰۰'));
    // بازگشتی: ۵۰۰٫۰۰۰
    final ret = await AssistantRegistry.run(
        AssistantRegistry.items.firstWhere((a) => a.key == 'returns.month'), {});
    expect(ret.message, contains('۵۰۰,۰۰۰'));
  });
}
