/// تست‌های فاز ۱۱ (باقیمانده) — قالب چاپ خرید + کلید سربرگ:
/// ۱) قالب‌های پیش‌فرض «پیش‌فاکتور خرید / فاکتور خرید» در موتور قالب
/// ۲) ساخت PDF معتبر با buildForPurchase (تسویه‌نشده → پیش‌فاکتور خرید)
/// ۳) کلید سربرگ برای همه قالب‌ها — خاموش: سربرگ و لوگو حذف می‌شوند
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/services/print_form_service.dart';
import 'package:jsh_service_dashboard/core/services/shop_settings_service.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late int invId;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_phase11_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    final vId = await AccountingRepo.addVendor({'name': 'فروشنده چاپ ۱۱'});
    invId = await AccountingService.createPurchaseInvoice(
      number: 'PI-PR11-1',
      vendorId: vId,
      vendorName: 'فروشنده چاپ ۱۱',
      date: DateTime.now(),
      items: [
        {
          'name': 'لنزموبایل',
          'qty': 2,
          'unitId': null,
          'unitName': 'عدد',
          'unitCost': 250000,
          'has_warranty': true,
          'warranty_months': 6,
        },
      ],
    );
  });

  tearDownAll(() async {
    await tempDir.delete(recursive: true);
  });

  test('قالب‌های پیش‌فرض خرید در موتور قالب ثبت شده‌اند', () async {
    expect(PrintFormService.forms.containsKey('purchase_pre'), isTrue);
    expect(PrintFormService.forms.containsKey('purchase_invoice'), isTrue);
    final t = await PrintFormService.resolve('purchase_invoice');
    expect(t, isNotNull);
    expect(t!.blocks.any((b) => b.type == 'items_table'), isTrue,
        reason: 'قالب خرید باید جدول اقلام داشته باشد');
    final pre = await PrintFormService.resolve('purchase_pre');
    expect(pre, isNotNull);
    final cat = PrintFormService.fieldCatalog['purchase_pre'];
    expect(cat, isNotNull);
    expect(cat!.containsKey('{p_number}'), isTrue);
    expect(cat.containsKey('{shop_name}'), isTrue,
        reason: 'توکن‌های سربرگ باید در کاتالوگ باشند');
  });

  test('buildForPurchase — PDF معتبر می‌سازد (فاکتور خرید)', () async {
    final inv = (await AccountingRepo.purchaseInvoices())
        .firstWhere((r) => r['id'] == invId);
    final items = await AccountingRepo.purchaseItems(invId);
    final shop = await SettingsRepo.all();
    final path = await PrintFormService.buildForPurchase(
      formKey: 'purchase_invoice',
      inv: inv,
      items: items,
      shop: shop,
    );
    final f = File(path);
    expect(await f.exists(), isTrue);
    final bytes = await f.readAsBytes();
    expect(bytes.lengthInBytes, greaterThan(1000));
    // امضای PDF
    final head = String.fromCharCodes(bytes.take(5));
    expect(head, startsWith('%PDF-'));
  });

  test('buildForPurchase — پیش‌فاکتور خرید برای سند باز', () async {
    final inv = (await AccountingRepo.purchaseInvoices())
        .firstWhere((r) => r['id'] == invId);
    final items = await AccountingRepo.purchaseItems(invId);
    final path = await PrintFormService.buildForPurchase(
      formKey: 'purchase_pre',
      inv: inv,
      items: items,
      shop: const {'name': 'فروشگاه تست', 'address': 'آدرس تست'},
    );
    expect(await File(path).exists(), isTrue);
  });

  test('purchaseData — توکن‌ها درست پر می‌شوند', () async {
    final inv = (await AccountingRepo.purchaseInvoices())
        .firstWhere((r) => r['id'] == invId);
    final data = await PrintFormService.purchaseData(
      inv: inv,
      items: await AccountingRepo.purchaseItems(invId),
      shop: const {'name': 'فروشگاه تست', 'mobile': '0913'},
    );
    expect(data['{p_number}'], 'PI-PR11-1');
    expect(data['{vendor_name}'], 'فروشنده چاپ ۱۱');
    expect(data['{shop_name}'], 'فروشگاه تست');
    expect(data['{p_total}'], contains('۵۰۰'),
        reason: 'مبلغ با ارقام فارسی: ۵۰۰,۰۰۰ تومان');
    expect(data['{p_paid}'], isNotNull);
  });

  test('کلید سربرگ — خاموش/روشن برای همه قالب‌ها', () async {
    await ShopSettingsService.setLetterhead(false);
    expect(await ShopSettingsService.letterheadEnabled(), isFalse);
    final shop2 = await ShopSettingsService.applyLetterhead(
        {'name': 'فروشگاه تست', 'address': 'آدرس', 'mobile': '0913'});
    expect(shop2['name'] ?? '', isEmpty,
        reason: 'با سربرگ خاموش، فیلدهای سربرگ حذف می‌شوند');
    // PDF بدون سربرگ هم ساخته می‌شود
    final inv = (await AccountingRepo.purchaseInvoices())
        .firstWhere((r) => r['id'] == invId);
    final items = await AccountingRepo.purchaseItems(invId);
    final path = await PrintFormService.buildForPurchase(
      formKey: 'purchase_invoice',
      inv: inv,
      items: items,
      shop: const {'name': 'فروشگاه تست'},
    );
    final bytes = await File(path).readAsBytes();
    expect(String.fromCharCodes(bytes.take(5)), startsWith('%PDF-'));
    // بازگشت به روشن
    await ShopSettingsService.setLetterhead(true);
    expect(await ShopSettingsService.letterheadEnabled(), isTrue);
    final shop3 = await ShopSettingsService.applyLetterhead({'name': 'X'});
    expect(shop3['name'], 'X');
  });
}
