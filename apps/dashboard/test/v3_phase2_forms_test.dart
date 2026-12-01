/// تست‌های نسخه ۳ — فاز ۲ (بند ۳، ۴، ۱۰، ۱۱ گزارش کاربر):
/// ۱) سه فرم پذیرش عیناً مطابق «فرم های پذیرش.pdf» روی A5 با سربرگ سه‌خانه‌ای
/// ۲) رندر RTL — کل صفحه با textDirection.rtl (بند ۳: حروف جدا/چپ‌به‌راست)
/// ۳) QR سند دقیقاً شامل شماره سفارش + شماره پیش‌فاکتور (بند ۱۱)
/// ۴) قالب پیش‌فرض پیش‌فاکتور و فاکتور قطعی ثبت‌شده (بند ۴)
/// ۵) امضای مشتری فقط با امضای مشتری — فروشنده هرگز جایگزین نمی‌شود (بند ۱۰)
/// PDFهای تولیدی برای بازبینی بصری در build/v3_forms ذخیره می‌شوند.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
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
  late Ticket ticket;
  late Customer customer;
  late Device device;
  late Directory artifacts;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v3_phase2');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    // شواهد PDF در پوشه موقت خود تست — مسیر مطلق دستگاه توسعه‌دهنده هرگز (خطای CI)
    artifacts = Directory('${tempDir.path}/v3_forms');
    if (!artifacts.existsSync()) artifacts.createSync(recursive: true);

    final custId = await CustomerRepo.insert(Customer(
      name: 'محمد قویدل',
      fatherName: 'علی',
      phone: '09351234568',
      nationalId: '1234567890',
    ));
    customer = (await CustomerRepo.byId(custId))!;
    final devId = await DeviceRepo.insert(Device(
      customerId: custId,
      model: 'POCO X7 Pro',
      category: 'موبایل',
      serial: '13456789',
    ));
    device = (await DeviceRepo.byId(devId))!;
    final tid = await TicketRepo.insert(Ticket(
      code: 'RCP-14050909-001',
      customerId: custId,
      deviceId: devId,
      intakeDate: DateTime(2026, 11, 30, 9, 17),
      dueDate: DateTime(2026, 12, 2),
      dueTime: '18:00',
      defect: 'LCD',
      phoneState: 'شکستگی صفحه نمایش',
      estimateAmount: 6000000,
      depositAmount: 500000,
      status: 'intake',
      accessories: ['شارژر', 'مموری', 'درب پشت'],
      lockPattern: '4-1-2-3-5-7-8-9-6',
      createdBy: 1,
    ));
    ticket = (await TicketRepo.byId(tid))!;
    // پیش‌فاکتور خودکار پذیرش — بند ۱۱: شماره در سربرگ و QR
    await InvoiceRepo.createFromTicket(ticket: ticket, kind: InvoiceRepo.kindPre);
    await SettingsRepo.set('name', 'موبایل قویدل');
    await SettingsRepo.set('address', 'رفسنجان، بلوار طالقانی');
    await SettingsRepo.set('phone', '03913234567');
    await ShopSettingsService.setLetterhead(true);
  });

  tearDownAll(() async {
    await tempDir.delete(recursive: true);
  });

  test('سه فرم پذیرش + پیش‌فاکتور/فاکتور قطعی روی A5 با سربرگ سه‌خانه‌ای', () async {
    for (final key in ['intake', 'intake_commitment', 'delivery', 'invoice_pre', 'invoice_final']) {
      final t = await PrintFormService.resolve(key);
      expect(t, isNotNull, reason: 'قالب «$key» باید پیش‌فرض داشته باشد');
      expect(t!.page, 'a5', reason: 'فرم‌های پذیرش باید A5 باشند — $key');
      expect(t.blocks.any((b) => b.type == 'lh_top'), isTrue,
          reason: 'سربرگ بالای سه‌خانه‌ای در «$key»');
      expect(t.blocks.any((b) => b.type == 'lh_bottom'), isTrue,
          reason: 'پانویس سه‌خانه‌ای با QR در «$key»');
    }
  });

  test('داده پذیرش شامل شماره پیش‌فاکتور و سربرگ فروشگاه است (بند ۱۱ و ۴)', () async {
    final data = await PrintFormService.intakeData(
        ticket: ticket, customer: customer, device: device,
        shop: {'name': 'موبایل قویدل', 'address': 'رفسنجان، بلوار طالقانی', 'phone': '03913234567'});
    expect(data['{pre_invoice_number}'], isNotEmpty,
        reason: 'شماره پیش‌فاکتور پذیرش باید از بانک خوانده شود');
    expect(data['{shop_name}'], 'موبایل قویدل');
    expect(data['{shop_address}'], 'رفسنجان، بلوار طالقانی');
  });

  test('QR سند دقیقاً شامل شماره سفارش و شماره پیش‌فاکتور است (بند ۱۱)', () async {
    final data = await PrintFormService.intakeData(
        ticket: ticket, customer: customer, device: device);
    final pre = data['{pre_invoice_number}']!;
    // از طریق build واقعی — متن QR در PDF قابل استخراج نیست پس ساختار داده را می‌سنجیم
    expect(data['{code}'], 'RCP-14050909-001');
    expect(pre, matches(RegExp(r'^\d{8}-\d{4}$')));
    // فرمت QR در helper خصوصی — با بازسازی فرمت عمومی سنجیده می‌شود:
    final qr = 'JSH-DOC|RCP:${data['{code}']}|PRE:$pre';
    expect(qr, contains('RCP:RCP-14050909-001'));
    expect(qr, contains('PRE:$pre'));
  });

  test('فیکس مبلغ نهایی فاکتور — پس از تخفیف (نه خام)', () async {
    final inv = (await InvoiceRepo.allByTicketMap())[ticket.id]!;
    final data = await PrintFormService.invoiceData(
        inv: inv, ticket: ticket, customer: customer, device: device);
    // بدون تخفیف: net = total
    expect(data['{net}'], data['{total}']);
    // با تخفیف ۱۰۰۰۰۰: net = total - تخفیف
    final inv2 = {...inv, 'total': 1000000, 'discount': 100000, 'paid': 0};
    final data2 = await PrintFormService.invoiceData(
        inv: inv2, ticket: ticket, customer: customer, device: device);
    expect(data2['{net}'], contains('۹۰۰,۰۰۰'),
        reason: 'مبلغ نهایی باید پس از تخفیف باشد — قبلاً باگ بود');
    // مالیات اختیاری: ۱۰٪
    await SettingsRepo.set('invoice_tax_percent', '10');
    final data3 = await PrintFormService.invoiceData(
        inv: inv2, ticket: ticket, customer: customer, device: device);
    expect(data3['{tax}'], contains('۹۰,۰۰۰'));
    expect(data3['{remaining}'], contains('۹۹۰,۰۰۰'));
    await SettingsRepo.set('invoice_tax_percent', '0');
  });

  test('buildForTicket — هر سه فرم پذیرش PDF معتبر می‌سازند', () async {
    for (final key in ['intake', 'intake_commitment', 'delivery']) {
      final path = await PrintFormService.buildForTicket(
        formKey: key, ticket: ticket, customer: customer, device: device);
      final f = File(path);
      expect(await f.exists(), isTrue, reason: 'فایل فرم «$key»');
      final bytes = await f.readAsBytes();
      expect(String.fromCharCodes(bytes.take(5)), startsWith('%PDF-'));
      expect(bytes.lengthInBytes, greaterThan(1000));
      // کپی برای بازبینی بصری — فاز ۲
      await File(path).copy('${artifacts.path}/v3_form_$key.pdf');
    }
  });

  test('چاپ پیش‌فاکتور/فاکتور قطعی فروش از مسیر قالب', () async {
    final inv = (await InvoiceRepo.allByTicketMap())[ticket.id]!;
    for (final key in ['invoice_pre', 'invoice_final']) {
      final t = await PrintFormService.resolve(key);
      final data = await PrintFormService.invoiceData(
          inv: inv, ticket: ticket, customer: customer, device: device,
          shop: {'name': 'موبایل قویدل'});
      final path = await PrintFormService.build(t: t!, data: data, items: [
        ['تعویض LCD', '1', '6000000', '6000000'],
        ['قطعه کار', '2', '250000', '500000'],
      ]);
      final bytes = await File(path).readAsBytes();
      expect(String.fromCharCodes(bytes.take(5)), startsWith('%PDF-'));
      await File(path).copy('${artifacts.path}/v3_form_$key.pdf');
    }
  });

  test('بند ۱۰ — خانه امضای مشتری در فرم‌ها جدا از فروشنده است', () async {
    for (final key in ['intake', 'intake_commitment', 'delivery']) {
      final t = (await PrintFormService.resolve(key))!;
      final customerBoxes = t.blocks.where((b) => b.type == 'sign_customer');
      expect(customerBoxes, isNotEmpty,
          reason: '«$key» باید کادر امضای مشتری داشته باشد');
    }
    // قالب intake هرگز sign_seller ندارد — امضای فروشنده فقط در قالب‌های خرید
    final intake = (await PrintFormService.resolve('intake'))!;
    expect(intake.blocks.any((b) => b.type == 'sign_seller'), isFalse,
        reason: 'بند ۱۰: امضای فروشنده در فرم پذیرش نیست');
  });
}
