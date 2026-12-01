/// ابزار تولید نمونه‌خروجی واقعی از فرم‌های برنامه — نسخه ۲.۵.۰
/// فقط وقتی متغیر محیطی JSH_SAMPLES_DIR تنظیم شده باشد اجرا می‌شود
/// (در رگرسیون CI بدون این متغیر، بی‌کار است).
/// همه فایل‌ها دقیقاً از همان کدهای چاپ برنامه ساخته می‌شوند:
///   ReceiptPrintService / PrintFormService / ThermalTemplateRender /
///   ReturnPrintService / XlsxExportService — با داده واقعی ثبت‌شده در
///   بانک برنامه (مشتری، سفارش، فاکتور، خرید و برگشت‌ها از repos واقعی).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/repos_returns.dart';
import 'package:jsh_service_dashboard/core/utils.dart';
import 'package:jsh_service_dashboard/core/services/print_form_service.dart';
import 'package:jsh_service_dashboard/core/services/print_targets.dart';
import 'package:jsh_service_dashboard/core/services/receipt_print_service.dart';
import 'package:jsh_service_dashboard/core/services/return_print_service.dart';
import 'package:jsh_service_dashboard/core/services/shop_settings_service.dart';
import 'package:jsh_service_dashboard/core/services/thermal_template_render.dart';
import 'package:jsh_service_dashboard/core/services/xlsx_export_service.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

void main() {
  final outDir = Platform.environment['JSH_SAMPLES_DIR'] ?? '';
  if (outDir.isEmpty) {
    test('نمونه‌ساز غیرفعال (بدون JSH_SAMPLES_DIR)', () {
      expect(true, isTrue);
    });
    return;
  }

  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late Ticket ticket;
  late Customer customer;
  late Device device;
  late Map<String, Object?> salesInv;
  late Map<String, Object?> purchaseInv;
  late SalesReturnDoc salesReturn;
  late PurchaseReturnDoc purchaseReturn;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_samples');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();

    // اطلاعات واقعی فروشگاه — سربرگ همه خروجی‌ها
    await SettingsRepo.set('name', 'مرکز تعمیرات موبایل «نمونه»');
    await SettingsRepo.set('phone', '021-88776655');
    await SettingsRepo.set('mobile', '0912 345 6789');
    await SettingsRepo.set('address',
        'تهران، خیابان ولی‌عصر، مجتمع کامپیوتر پایتخت، طبقه ۲، پلاک ۲۰۴');
    await SettingsRepo.set('shop_ein', '140055667788');

    final admin = await UserRepo.byUsernameRow('admin');
    final adminId = admin!['id'] as int;
    final db = await Db.instance();

    // ── داده واقعی از مسیر برنامه ──
    customer = Customer(
      name: 'آقای رضا محمدی',
      phone: '0935 111 2233',
      nationalId: '0012345678',
      tag: 'مشتری دائم',
    );
    customer.id = await CustomerRepo.insert(customer);
    device = Device(
      customerId: customer.id!,
      model: 'Samsung Galaxy S24 Ultra',
      serial: '356789102345678',
    );
    device.id = await DeviceRepo.insert(device);

    final part = await db.insert('parts', {
      'name': 'دیسپلی اورجینال Galaxy S24 Ultra',
      'buy_price': 8500000,
      'sell_price': 12000000,
    });
    await db.insert('inventory_moves', {
      'warehouse_id': await AccountingRepo.defaultCentralWarehouse(),
      'kind': 'in',
      'part_id': part,
      'item_name': 'دیسپلی اورجینال Galaxy S24 Ultra',
      'qty': 5,
      'cost_price': 8500000,
      'date': DateTime.now().toIso8601String(),
      'ref_kind': 'opening',
    });
    await db.update('parts', {'qty': 5}, where: 'id = ?', whereArgs: [part]);

    ticket = Ticket(
      code: 'T-1405-1024',
      customerId: customer.id!,
      deviceId: device.id!,
      intakeDate: DateTime.now(),
      dueDate: DateTime.now().add(const Duration(days: 3)),
      defect: 'نمایشگر شکسته و لمس بالا کار نمی‌کند؛ بدنه سالم است',
      phoneState: 'خط و خش جزئی روی قاب؛ دوربین و باتری سالم',
      estimateAmount: 14000000,
      depositAmount: 3000000,
      lockPattern: 'L,1,4,2,7,5',
      accessories: ['قاب محافظ', 'شارژر اصلی'],
      termsAccepted: true,
      createdBy: adminId,
    );
    ticket.id = await TicketRepo.insert(ticket);
    await TicketItemRepo.insert(TicketItem(
      ticketId: ticket.id!,
      kind: 'part',
      partId: part,
      description: 'دیسپلی اورجینال Galaxy S24 Ultra',
      qty: 1,
      price: 12000000,
    ));
    await TicketItemRepo.insert(TicketItem(
      ticketId: ticket.id!,
      kind: 'service',
      description: 'دستمزد تعویض دیسپلی با تست کامل لمس و رنگ',
      qty: 1,
      price: 2000000,
    ));

    final salesInvoiceId = await InvoiceRepo.createFromTicket(
        ticket: ticket, kind: InvoiceRepo.kindFinal);
    // دریافت وجه از مشتری — پیش‌نیاز گارد برگشت نقدی (همان مسیر برنامه)
    final cashId = (await AccountingRepo.cashboxes()).first['id'] as int;
    await AccountingService.receiveFromCustomer(
      customerId: customer.id!,
      customerName: customer.name,
      amount: 14000000,
      source: 'cashbox',
      sourceId: cashId,
      fishNo: 'FISH-9001',
      date: DateTime.now(),
      ticketId: ticket.id!,
      invoiceId: salesInvoiceId,
    );
    await db.update('invoices', {'paid': 14000000},
        where: 'id = ?', whereArgs: [salesInvoiceId]);
    salesInv = (await db.query('invoices',
        where: 'id = ?', whereArgs: [salesInvoiceId], limit: 1)).first;

    final vId = await db.insert('vendors', {
      'name': 'پخش قطعات «الکترونیک برتر»',
      'created_at': DateTime.now().toIso8601String(),
    });
    final purchaseInvoiceId = await AccountingService.createPurchaseInvoice(
      number: 'PUR-1405-0512',
      vendorId: vId,
      vendorName: 'پخش قطعات «الکترونیک برتر»',
      date: DateTime.now(),
      items: [
        {
          'name': 'دیسپلی اورجینال Galaxy S24 Ultra',
          'qty': 5,
          'unitCost': 8500000,
          'partId': part,
        },
        {'name': 'لمس A54 مشابه', 'qty': 3, 'unitCost': 2100000},
      ],
    );
    purchaseInv = (await db.query('purchase_invoices',
        where: 'id = ?', whereArgs: [purchaseInvoiceId], limit: 1)).first;

    final salesReturnId = await SalesReturnRepo.create(
      ticketId: ticket.id!,
      invoiceId: salesInvoiceId,
      customerId: customer.id,
      customerName: customer.name,
      reason: 'قطعه در تست نهایی نشتی تصویر داشت — تعویض با قطعه دیگر',
      date: DateTime.now(),
      refundKind: 'cash',
      refundAmount: 12000000,
      refundSource: 'cashbox',
      refundSourceId: (await AccountingRepo.cashboxes()).first['id'] as int,
      fishNo: 'FISH-9012',
      items: [
        SalesReturnItemInput(
            ticketItemId: (await TicketItemRepo.byTicket(ticket.id!)).first.id,
            name: 'دیسپلی اورجینال Galaxy S24 Ultra',
            qty: 1,
            price: 12000000),
      ],
      userId: adminId,
    );
    salesReturn = await SalesReturnDoc.load(salesReturnId);

    final purchaseReturnId = await PurchaseReturnRepo.create(
      invoiceId: purchaseInvoiceId,
      vendorId: vId,
      vendorName: 'پخش قطعات «الکترونیک برتر»',
      reason: 'دو عدد لمس A54 ایراد فابریک تاچ‌دراپ داشت',
      date: DateTime.now(),
      refundKind: 'credit',
      refundAmount: 4200000,
      items: [
        const PurchaseReturnItemInput(
            name: 'لمس A54 مشابه', qty: 2, price: 2100000),
      ],
      userId: adminId,
    );
    purchaseReturn = await PurchaseReturnDoc.load(purchaseReturnId);
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  Future<void> save(String name, List<int> bytes) async {
    final f = File('$outDir/$name');
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes, flush: true);
  }

  Uint8List expectPdf(Uint8List bytes, String tag) {
    expect(bytes.lengthInBytes, greaterThan(700), reason: '$tag — بایت کم');
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-',
        reason: '$tag — امضای PDF');
    return bytes;
  }

  final excelCache = <String, List<List<String>>>{};

  Future<List<List<String>>> excelRowsFor(String slug) async {
    if (excelCache.containsKey(slug)) return excelCache[slug]!;
    final items = await PrintFormService.invoiceItemsRows(ticket.id!);
    List<List<String>> rows;
    switch (slug) {
      case '01-intake-receipt':
      case '04-invoice-pre':
      case '05-invoice-final':
        rows = items;
        break;
      case '06-purchase-invoice':
        final items2 = await AccountingRepo.purchaseItems(purchaseInv['id'] as int);
        rows = [
          for (final it in items2)
            [
              '${it['name'] ?? ''}',
              '${it['qty'] ?? 0}',
              '${((it['unit_cost'] ?? 0) as num).toInt()}',
              '${((it['unit_cost'] ?? 0) as num).toInt() * ((it['qty'] ?? 0) as num).toInt()}',
            ],
        ];
        break;
      case '07-sales-return':
        rows = [
          for (final it in salesReturn.items)
            [
              '${it['name'] ?? ''}',
              '${it['qty'] ?? 0}',
              '${((it['price'] ?? 0) as num).toInt()}',
              '${((it['price'] ?? 0) as num).toInt() * ((it['qty'] ?? 0) as num).toInt()}',
            ],
        ];
        break;
      case '08-purchase-return':
        rows = [
          for (final it in purchaseReturn.items)
            [
              '${it['name'] ?? ''}',
              '${it['qty'] ?? 0}',
              '${((it['price'] ?? 0) as num).toInt()}',
              '${((it['price'] ?? 0) as num).toInt() * ((it['qty'] ?? 0) as num).toInt()}',
            ],
        ];
        break;
      default:
        rows = [
          [ticket.code, '1', '0', '0'],
        ];
    }
    excelCache[slug] = rows;
    return rows;
  }

  /// PDF هر سند در هر ۴ فرمت — دقیقاً از مسیر چاپ برنامه
  Map<String, String> shopMeta = {};
  List<List<String>> docMeta = const [];

  Future<void> emitDoc({
    required String slug,
    required String label,
    required Future<Uint8List> Function(PrintFormat f) build,
  }) async {
    for (final f in PrintFormat.values) {
      final bytes =
          expectPdf(await build(f), '$label (${f.key})');
      await save('${slug}-${f.key}.pdf', bytes);
    }
    // اکسل سند — اطلاعات فروشگاه و مشتری/فروشنده + اقلام (همان سازنده اکسل برنامه)
    final meta = <List<String>>[
      ['فروشگاه: ${shopMeta['name'] ?? ''}'],
      ['آدرس: ${shopMeta['address'] ?? ''}'],
      ['تلفن: ${shopMeta['phone'] ?? ''} — همراه: ${shopMeta['mobile'] ?? ''}'],
      ['شناسه ملی: ${await SettingsRepo.get('shop_ein', '')}'],
      ...docMeta,
    ];
    final xlsx = XlsxExportService.build(
      label,
      const ['شرح', 'تعداد', 'قیمت واحد (تومان)', 'جمع (تومان)'],
      [...meta, const [''], ...await excelRowsFor(slug)],
      sheetName: label,
    );
    await save('$slug.xlsx', xlsx);
  }


  test('تولید همه نمونه‌ها', () async {
    final shop = await SettingsRepo.all();
    shopMeta = await ShopSettingsService.applyLetterhead(shop);
    final items = await TicketItemRepo.byTicket(ticket.id!);
    final customerDb = (await CustomerRepo.byId(customer.id!))!;
    final deviceDb = (await DeviceRepo.byId(device.id!))!;
    List<List<String>> metaFor(String party, String number, String date) => [
          ['نوع سند — شماره: $number — تاریخ: $date'],
          ['$party'],
        ];
    final today = shamsiDate(DateTime.now());

    // ۱ — رسید پذیرش (موتور اختصاصی فاز ۱)
    docMeta = metaFor('مشتری: ${customerDb.name} — تلفن: ${customerDb.phone}', ticket.code, today);
    await emitDoc(
      slug: '01-intake-receipt',
      label: 'رسید پذیرش',
      build: (f) => ReceiptPrintService.buildBytes(
        shop: shop,
        ticket: ticket,
        customer: customerDb,
        device: deviceDb,
        items: items,
        format: f,
      ),
    );

    // ۲ و ۳ — رسید تعهد مشتری و فرم تحویل کالا (موتور توکن)
    for (final fk in ['intake_commitment', 'delivery']) {
      final slug = fk == 'intake_commitment'
          ? '02-commitment-form'
          : '03-delivery-form';
      final label = PrintFormService.forms[fk]!;
      docMeta = metaFor('مشتری: ${customerDb.name} — تلفن: ${customerDb.phone}', ticket.code, today);
      final tpl = await PrintFormService.resolve(fk);
      final data = await PrintFormService.intakeData(
          ticket: ticket, customer: customerDb, device: deviceDb);
      final sig = <int>[];
      await emitDoc(
        slug: slug,
        label: label,
        build: (f) async {
          if (f == PrintFormat.a4 || f == PrintFormat.a5) {
            final path = await PrintFormService.buildForTicket(
              formKey: fk,
              ticket: ticket,
              customer: customerDb,
              device: deviceDb,
              shop: shop,
            );
            return await File(path).readAsBytes();
          }
          return expectPdf(
              await ThermalTemplateRender.build(
                  t: tpl!, data: data, format: f),
              '$label حرارتی');
        },
      );
    }

    // ۴ و ۵ — پیش‌فاکتور و فاکتور فروش
    for (final fk in ['invoice_pre', 'invoice_final']) {
      final slug = fk == 'invoice_pre' ? '04-invoice-pre' : '05-invoice-final';
      final label = fk == 'invoice_pre' ? 'پیش‌فاکتور فروش' : 'فاکتور فروش';
      docMeta = metaFor('مشتری: ${customerDb.name} — تلفن: ${customerDb.phone}',
          '${salesInv['number'] ?? ''}', today);
      final tpl = await PrintFormService.resolve(fk);
      final data = await PrintFormService.invoiceData(
          inv: salesInv,
          ticket: ticket,
          customer: customerDb,
          device: deviceDb,
          shop: shop);
      final rows = await PrintFormService.invoiceItemsRows(ticket.id!);
      await emitDoc(
        slug: slug,
        label: label,
        build: (f) async {
          if (f == PrintFormat.a4 || f == PrintFormat.a5) {
            final path = await PrintFormService.build(
                t: tpl!, data: data, items: rows, tableTitle: 'اقلام فاکتور');
            return await File(path).readAsBytes();
          }
          return expectPdf(
              await ThermalTemplateRender.build(
                  t: tpl!, data: data, items: rows, format: f),
              '$label حرارتی');
        },
      );
    }

    // ۶ — فاکتور خرید
    {
      docMeta = metaFor('فروشنده: ${purchaseInv['vendor_name'] ?? ''}',
          '${purchaseInv['number'] ?? ''}', today);
      final tpl = await PrintFormService.resolve('purchase_invoice');
      final data = await PrintFormService.purchaseData(
          inv: purchaseInv, items: const [], shop: shop);
      final rows = await AccountingRepo.purchaseItems(purchaseInv['id'] as int);
      final itemRows = PrintFormService.purchaseItemsRows(rows);
      await emitDoc(
        slug: '06-purchase-invoice',
        label: 'فاکتور خرید',
        build: (f) async {
          if (f == PrintFormat.a4 || f == PrintFormat.a5) {
            final path = await PrintFormService.build(
                t: tpl!, data: data, items: itemRows, tableTitle: 'اقلام خرید');
            return await File(path).readAsBytes();
          }
          return expectPdf(
              await ThermalTemplateRender.build(
                  t: tpl!, data: data, items: itemRows, format: f),
              'فاکتور خرید حرارتی');
        },
      );
    }

    // ۷ و ۸ — برگشت‌ها (موتور اختصاصی فاز ۴ در هر ۴ فرمت)
    docMeta = metaFor('مشتری: ${customerDb.name} — تلفن: ${customerDb.phone}',
        '${salesReturn.row['number'] ?? ''}', today);
    await emitDoc(
      slug: '07-sales-return',
      label: 'برگشت از فروش',
      build: (f) => ReturnPrintService.buildSalesBytes(doc: salesReturn, format: f),
    );
    docMeta = metaFor('فروشنده: ${purchaseReturn.row['vendor_name'] ?? ''}',
        '${purchaseReturn.row['number'] ?? ''}', today);
    await emitDoc(
      slug: '08-purchase-return',
      label: 'برگشت از خرید',
      build: (f) =>
          ReturnPrintService.buildPurchaseBytes(doc: purchaseReturn, format: f),
    );

    expect(Directory(outDir).listSync().length, greaterThanOrEqualTo(40));
  });
}
