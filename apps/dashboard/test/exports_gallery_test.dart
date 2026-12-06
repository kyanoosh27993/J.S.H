/// گالری خروجی‌ها — تولید PDF و Excel واقعی از موتور خود برنامه
///
/// اجرا: flutter test test/exports_gallery_test.dart
/// خروجی PDF → docs/testing/exports/pdf/
/// خروجی Excel → docs/testing/exports/excel/
/// همه فایل‌ها با همان سرویس‌هایی ساخته می‌شوند که دکمه‌های چاپ/خروجی برنامه
/// صدا می‌زنند (بدون دست‌کاری دستی) — روی داده واقعی دیتابیس برنامه.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/constants.dart';
import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/services/pdf_service.dart';
import 'package:jsh_service_dashboard/core/services/print_form_service.dart';
import 'package:jsh_service_dashboard/core/services/print_targets.dart';
import 'package:jsh_service_dashboard/core/services/receipt_print_service.dart';
import 'package:jsh_service_dashboard/core/services/xlsx_export_service.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

const _shop = {
  'shop_name': 'آورین سگال بی همتا',
  'shop_address': 'کرمان، رفسنجان، بلوار طالقانی نبش کوچه ۵۶ و ۵۸',
  'shop_phone': '09130356250',
  'shop_email': 'avrinsegal@gmail.com',
};

String _pdfDir = '';
String _xlsxDir = '';

Future<void> _keepBytes(Uint8List bytes, String name) async {
  await File('$_pdfDir/$name').writeAsBytes(bytes, flush: true);
}

Future<void> _keep(String src, String name) async {
  await File(src).copy('$_pdfDir/$name');
}

Future<void> _keepXlsx(List<int> bytes, String name) async {
  await File('$_xlsxDir/$name').writeAsBytes(bytes, flush: true);
}

String _m(int amount) =>
    '${amount.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => '،')} ریال';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late Ticket deliveredTicket;
  late Customer deliveredCustomer;
  late Device deliveredDevice;
  late Map<String, Object?> preInv;
  late Map<String, Object?> finalInv;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_exports_gallery');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();

    final outPdf = Directory('../../docs/testing/exports/pdf');
    if (!outPdf.existsSync()) outPdf.createSync(recursive: true);
    _pdfDir = outPdf.path;
    final outX = Directory('../../docs/testing/exports/excel');
    if (!outX.existsSync()) outX.createSync(recursive: true);
    _xlsxDir = outX.path;

    // ── داده واقعی برنامه ──
    Future<Ticket> seed(String name, String model, String defect,
        String target) async {
      final c =
          Customer(name: name, phone: '09131234500', nationalId: '1234567890');
      c.id = await CustomerRepo.insert(c);
      final d = Device(customerId: c.id!, model: model);
      d.id = await DeviceRepo.insert(d);
      final t = Ticket(
        code: await TicketRepo.nextCode(),
        customerId: c.id!,
        deviceId: d.id!,
        intakeDate: DateTime.now().subtract(const Duration(days: 6)),
        dueDate: DateTime.now().add(const Duration(days: 2)),
        dueTime: '18:00',
        defect: defect,
        estimateAmount: 1200000,
        depositAmount: 200000,
        accessories: ['درب پشت', 'شارژر'],
        termsAccepted: true,
      );
      t.id = await TicketRepo.insert(t);
      await TicketItemRepo.insert(TicketItem(
          ticketId: t.id!,
          description: 'تعویض LCD اصلی',
          qty: 1,
          price: 850000));
      await TicketItemRepo.insert(TicketItem(
          ticketId: t.id!, description: 'دستمزد تعمیر', qty: 1, price: 150000));
      await PaymentRepo.insert(
          Payment(ticketId: t.id!, amount: 200000, kind: 'deposit'));
      for (var s = TicketStatus.order.indexOf(t.status);
          s < TicketStatus.order.indexOf(target);
          s++) {
        await TicketRepo.changeStatus(t.id!, TicketStatus.order[s + 1]);
      }
      return t;
    }

    await seed('علی رضایی', 'iPhone 13', 'تصویر نمی‌آید', TicketStatus.intake);
    await seed('مهدی نیکو', 'PS5', 'روشن نمی‌شود', TicketStatus.repairing);
    deliveredTicket = await seed('زهرا محمدی', 'لپ‌تاپ Lenovo',
        'باتری نگه نمی‌دارد', TicketStatus.delivered);
    deliveredCustomer =
        (await CustomerRepo.byId(deliveredTicket.customerId))!;
    deliveredDevice = (await DeviceRepo.byId(deliveredTicket.deviceId))!;
    final preId = await InvoiceRepo.createFromTicket(
        ticket: deliveredTicket, kind: InvoiceRepo.kindPre);
    final finalId = await InvoiceRepo.createFromTicket(
        ticket: deliveredTicket, kind: InvoiceRepo.kindFinal);
    final db = await Db.instance();
    final invRows = await db.query('invoices', orderBy: 'id ASC');
    preInv = invRows.firstWhere((r) => r['id'] == preId);
    finalInv = invRows.firstWhere((r) => r['id'] == finalId);

    // فاکتور خرید واقعی — همان مسیر صفحه خرید برنامه
    await AccountingService.createPurchaseInvoice(
      number: 'P-101',
      vendorId: null,
      vendorName: 'تأمین قطعات پارس',
      date: DateTime.now().subtract(const Duration(days: 3)),
      items: [
        {
          'name': 'باتری لپ‌تاپ Lenovo',
          'qty': 2,
          'unitCost': 950000,
          'partId': null,
          'warehouseId': null,
        },
        {
          'name': 'LCD اصلی iPhone 13',
          'qty': 1,
          'unitCost': 2400000,
          'partId': null,
          'warehouseId': null,
        },
      ],
    );
  });

  tearDownAll(() async {
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  // ═══ PDF — از موتور چاپ خود برنامه ═══
  test('PDF-1 رسید پذیرش A5 سه‌برگی (PdfService)', () async {
    final p = await PdfService.buildIntakeReceipt(
      shop: _shop,
      ticket: deliveredTicket,
      customer: deliveredCustomer,
      device: deliveredDevice,
      signatureBytes: Uint8List(0),
    );
    expect(File(p).existsSync(), isTrue);
    await _keep(p, '1-intake-receipt-A5-3part.pdf');
  }, timeout: const Timeout(Duration(minutes: 3)));

  // فیکس PDF-2/3: ReceiptPrintService نقشه shop را از SettingsRepo می‌خواند
  // (همان مسیر واقعی DocPrintService در برنامه: shop: await SettingsRepo.all())
  Future<void> _seedShopSettings() async {
    await SettingsRepo.set('name', _shop['shop_name']!);
    await SettingsRepo.set('address', _shop['shop_address']!);
    await SettingsRepo.set('phone', _shop['shop_phone']!);
    await SettingsRepo.set('mobile', '09130356250');
    await SettingsRepo.set('email', _shop['shop_email']!);
  }

  test('PDF-2 رسید پذیرش A4 (ReceiptPrintService)', () async {
    await _seedShopSettings();
    final items =
        await TicketItemRepo.byTicket(deliveredTicket.id!);
    final bytes = await ReceiptPrintService.buildBytes(
      shop: await SettingsRepo.all(),
      ticket: deliveredTicket,
      customer: deliveredCustomer,
      device: deliveredDevice,
      items: items,
      format: PrintFormat.a4,
    );
    expect(bytes, isNotEmpty);
    await _keepBytes(bytes, '2-intake-receipt-A4.pdf');
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('PDF-3 رسید پذیرش فیش حرارتی ۵۸ (ReceiptPrintService)', () async {
    await _seedShopSettings();
    final items =
        await TicketItemRepo.byTicket(deliveredTicket.id!);
    final bytes = await ReceiptPrintService.buildBytes(
      shop: await SettingsRepo.all(),
      ticket: deliveredTicket,
      customer: deliveredCustomer,
      device: deliveredDevice,
      items: items,
      format: PrintFormat.t58,
    );
    expect(bytes, isNotEmpty);
    await _keepBytes(bytes, '3-intake-receipt-thermal58.pdf');
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('PDF-4..7 فرم‌های کارگاهی (سپردن/تعهد/تحویل/تست)', () async {
    final p1 = await PrintFormService.buildForTicket(
        formKey: 'intake',
        ticket: deliveredTicket,
        customer: deliveredCustomer,
        device: deliveredDevice,
        shop: _shop);
    expect(File(p1).existsSync(), isTrue);
    await _keep(p1, '4-deposit-form.pdf');

    final p2 = await PrintFormService.buildForTicket(
        formKey: 'intake_commitment',
        ticket: deliveredTicket,
        customer: deliveredCustomer,
        device: deliveredDevice,
        shop: _shop);
    expect(File(p2).existsSync(), isTrue);
    await _keep(p2, '5-commitment-form.pdf');

    final p3 = await PrintFormService.buildForTicket(
        formKey: 'delivery',
        ticket: deliveredTicket,
        customer: deliveredCustomer,
        device: deliveredDevice,
        shop: _shop);
    expect(File(p3).existsSync(), isTrue);
    await _keep(p3, '6-delivery-form.pdf');

    final p4 = await PrintFormService.buildForTicket(
        formKey: 'test_ok',
        ticket: deliveredTicket,
        customer: deliveredCustomer,
        device: deliveredDevice,
        shop: _shop);
    expect(File(p4).existsSync(), isTrue);
    await _keep(p4, '7-test-ok-form.pdf');
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('PDF-8..9 پیش‌فاکتور و فاکتور قطعی فروش', () async {
    for (final (key, inv, name) in [
      ('invoice_pre', preInv, '8-preinvoice.pdf'),
      ('invoice_final', finalInv, '9-final-invoice.pdf'),
    ]) {
      final t = await PrintFormService.resolve(key);
      expect(t, isNotNull, reason: 'قالب $key');
      final tpl = t!;
      final data = await PrintFormService.invoiceData(
          inv: inv,
          ticket: deliveredTicket,
          customer: deliveredCustomer,
          device: deliveredDevice,
          shop: _shop);
      final items = await PrintFormService.invoiceItemsRows(
          deliveredTicket.id!);
      final path = await PrintFormService.build(
        t: tpl,
        data: data,
        items: items,
        tableTitle: 'اقلام فاکتور',
      );
      expect(File(path).existsSync(), isTrue, reason: name);
      await _keep(path, name);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('PDF-10 فاکتور خرید (PrintFormService.buildForPurchase)', () async {
    final list =
        await AccountingRepo.purchaseInvoices(from: null, to: null);
    expect(list, isNotEmpty);
    final inv = list.first;
    final items =
        await AccountingRepo.purchaseItems(inv['id'] as int);
    final path = await PrintFormService.buildForPurchase(
      formKey: 'purchase_invoice',
      inv: inv,
      items: items,
      shop: _shop,
    );
    expect(File(path).existsSync(), isTrue);
    await _keep(path, '10-purchase-invoice.pdf');
  }, timeout: const Timeout(Duration(minutes: 3)));

  // ═══ Excel — از موتور خروجی خود برنامه (XlsxExportService) ═══
  test('Excel — گزارش‌های واقعی از دیتابیس برنامه', () async {
    // ۱) سفارشات
    final tickets = await TicketRepo.all();
    final orderRows = <List<String>>[];
    for (final t in tickets) {
      final c = await CustomerRepo.byId(t.customerId);
      final d = await DeviceRepo.byId(t.deviceId);
      orderRows.add([
        t.code,
        c?.name ?? '',
        d?.model ?? '',
        t.status,
        t.defect,
        _m(t.estimateAmount),
        _m(t.depositAmount),
      ]);
    }
    await _keepXlsx(
      XlsxExportService.build(
        'گزارش سفارشات',
        ['کد سفارش', 'مشتری', 'دستگاه', 'وضعیت', 'عیب', 'برآورد', 'بیعانه'],
        orderRows,
      ),
      '1-orders.xlsx',
    );

    // ۲) مشتریان
    final customers = (await CustomerRepo.search(''))!;
    await _keepXlsx(
      XlsxExportService.build(
        'فهرست مشتریان',
        ['نام', 'تلفن', 'کد ملی'],
        [
          for (final c in customers) [c.name, c.phone, c.nationalId],
        ],
      ),
      '2-customers.xlsx',
    );

    // ۳) فاکتورهای فروش
    final invMap = await InvoiceRepo.allByTicketMap();
    final invRows = <List<String>>[];
    for (final e in invMap.entries) {
      final inv = e.value;
      invRows.add([
        '${inv['number'] ?? ''}',
        '${inv['kind'] ?? ''}',
        _m((inv['total'] ?? 0) as int),
        _m(((inv['paid'] ?? 0) as num).toInt()),
      ]);
    }
    await _keepXlsx(
      XlsxExportService.build(
        'فاکتورهای فروش',
        ['شماره', 'نوع', 'جمع', 'پرداخت‌شده'],
        invRows,
      ),
      '3-sales-invoices.xlsx',
    );

    // ۴) دفتر حساب اشخاص (بدهکاران/بستانکاران)
    final parties = await AccountingRepo.allParties();
    await _keepXlsx(
      XlsxExportService.build(
        'دفتر حساب اشخاص — بدهکاران و بستانکاران',
        ['نوع', 'نام', 'بدهکار', 'بستانکار', 'مانده'],
        [
          for (final p in parties)
            [
              '${p['party_type'] ?? ''}',
              '${p['name'] ?? ''}',
              _m(((p['debit'] ?? 0) as num).toInt()),
              _m(((p['credit'] ?? 0) as num).toInt()),
              _m(((p['balance'] ?? 0) as num).toInt()),
            ],
        ],
      ),
      '4-parties-ledger.xlsx',
    );

    // ۵) فاکتورهای خرید
    final purchases =
        await AccountingRepo.purchaseInvoices(from: null, to: null);
    final purchaseRows = <List<String>>[];
    for (final p in purchases) {
      purchaseRows.add([
        '${p['number'] ?? ''}',
        '${p['vendor_name'] ?? ''}',
        _m(((p['total'] ?? 0) as num).toInt()),
        '${p['status'] ?? ''}',
      ]);
    }
    await _keepXlsx(
      XlsxExportService.build(
        'فاکتورهای خرید',
        ['شماره', 'فروشنده', 'جمع', 'وضعیت'],
        purchaseRows,
      ),
      '5-purchase-invoices.xlsx',
    );

    // ۶) سود و زیان دوره
    final now = DateTime.now();
    final pnl = await AccountingService.profitLoss(
      DateTime(now.year, now.month, 1),
      now.add(const Duration(days: 1)),
    );
    final pnlRows = <List<String>>[
      for (final e in pnl.entries) [e.key, '${e.value}'],
    ];
    await _keepXlsx(
      XlsxExportService.build('سود و زیان ماه جاری', ['قلم', 'مبلغ'], pnlRows),
      '6-profit-loss.xlsx',
    );

    // ۷) انبارها و صندوق‌ها
    final whs = await AccountingRepo.warehouses();
    await _keepXlsx(
      XlsxExportService.build(
        'انبارها',
        ['نام انبار', 'نوع'],
        [for (final w in whs) ['${w['name'] ?? ''}', '${w['kind'] ?? ''}']],
      ),
      '7-warehouses.xlsx',
    );
    final boxes = await AccountingRepo.cashboxes();
    await _keepXlsx(
      XlsxExportService.build(
        'صندوق‌ها',
        ['نام صندوق', 'موجودی اول دوره'],
        [
          for (final b in boxes)
            ['${b['name'] ?? ''}', _m(((b['opening'] ?? 0) as num).toInt())],
        ],
      ),
      '8-cashboxes.xlsx',
    );
  }, timeout: const Timeout(Duration(minutes: 3)));
}
