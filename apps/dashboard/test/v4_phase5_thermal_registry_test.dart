/// نسخه ۴ — فاز ۵: رجیستری قالب سند (۸ سند × ۴ فرمت) + موتور ESC/POS
///   ۱) رجیستری — ۸ سند، ۳۲ ترکیب، کاتالوگ توکن کامل هر سند، نقشه رندر
///   ۲) بذر ۳۲ قالب پیش‌فرض — defaultTemplate غیرتهی برای همه ۸ سند
///      (شامل برگشت‌ها که از فاز ۵ قالب توکن دارند) + رندر واقعی قالب برگشت
///      در موتور PDF (PrintFormService.build) و موتور رول (ThermalTemplateRender)
///   ۳) موتور ESC/POS — شکل‌دهی فارسی، ارقام، شکست خط، CP1256 سازگاری،
///      ساختار بایت معتبر (ریست/چینش/QR/برش)
///   ۴) فیش ESC/POS هر ۸ سند از داده واقعی برنامه — EscPosDocService
///   ۵) دیالوگ «قالب و مقصد چاپ» فاز ۵ — سه مقصد + انتخاب قالب + خاطرماند +
///      قفل فرمت‌های A4/A5 در مقصد حرارتی + بدون کرش در عرض باریک
///   ۶) لوله DocPrintService — مقصد حرارتی تا دیالوگ دستگاه (بدون پرینتر واقعی)
///   ۷) گارد بومی — کانال jsh.thermal_printer در MainActivity و مجوزهای مانیفست
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/repos_returns.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/doc_print_service.dart';
import 'package:jsh_service_dashboard/core/services/doc_registry.dart';
import 'package:jsh_service_dashboard/core/services/print_form_service.dart';
import 'package:jsh_service_dashboard/core/services/print_targets.dart';
import 'package:jsh_service_dashboard/core/services/return_print_service.dart';
import 'package:jsh_service_dashboard/core/services/thermal_printer/escpos_doc_service.dart';
import 'package:jsh_service_dashboard/core/services/thermal_printer/escpos_engine.dart';
import 'package:jsh_service_dashboard/core/services/thermal_printer/thermal_device_dialog.dart';
import 'package:jsh_service_dashboard/core/services/thermal_template_render.dart';
import 'package:jsh_service_dashboard/shared/widgets/print_target_dialog.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

/// یافتن دنباله بایت در جریان
bool containsSeq(List<int> hay, List<int> needle) {
  for (var i = 0; i + needle.length <= hay.length; i++) {
    var ok = true;
    for (var j = 0; j < needle.length; j++) {
      if (hay[i + j] != needle[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late int cId;
  late int dId;
  late int whId;
  late int cashId;
  late int ticketId;
  late int salesInvoiceId;
  late int partDisplayId;
  late int vId;
  late int purchaseInvoiceId;
  late int salesReturnId;
  late int purchaseReturnId;
  late Ticket ticket;
  late Customer customer;
  late Device device;
  late Map<String, Object?> salesInv;
  late Map<String, Object?> purchaseInv;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v4_phase5');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    final admin = await UserRepo.byUsernameRow('admin');
    final adminId = admin!['id'] as int;

    // سربرگ فروشگاه — کلیدهای واقعی برنامه (settings.dart): name/phone/mobile/address
    await SettingsRepo.set('name', 'مرکز تعمیرات نمونه');
    await SettingsRepo.set('phone', '02112345678');
    await SettingsRepo.set('mobile', '09121112233');
    await SettingsRepo.set('address', 'تهران — خیابان نمونه، پلاک ۱۲');

    cId = await CustomerRepo.insert(Customer(name: 'مشتری فاز ۵'));
    dId = await DeviceRepo.insert(Device(customerId: cId, model: 'Galaxy S24'));
    whId = await AccountingRepo.defaultCentralWarehouse();
    cashId = (await AccountingRepo.cashboxes()).first['id'] as int;

    final db = await Db.instance();
    partDisplayId = await db.insert('parts', {
      'name': 'دیسپلی Galaxy S24',
      'buy_price': 3000000,
      'sell_price': 4200000,
    });
    await db.insert('inventory_moves', {
      'warehouse_id': whId,
      'kind': 'in',
      'part_id': partDisplayId,
      'item_name': 'دیسپلی Galaxy S24',
      'qty': 5,
      'cost_price': 3000000,
      'date': DateTime.now().toIso8601String(),
      'ref_kind': 'opening',
    });
    await db
        .update('parts', {'qty': 5}, where: 'id = ?', whereArgs: [partDisplayId]);

    final t = Ticket(
      code: 'T-V5-1',
      customerId: cId,
      deviceId: dId,
      intakeDate: DateTime.now(),
      dueDate: DateTime.now().add(const Duration(days: 2)),
      estimateAmount: 5700000,
      createdBy: adminId,
    );
    t.id = await TicketRepo.insert(t);
    ticketId = t.id!;
    await TicketItemRepo.insert(TicketItem(
      ticketId: ticketId,
      kind: 'part',
      partId: partDisplayId,
      description: 'دیسپلی Galaxy S24',
      qty: 2,
      price: 4200000,
    ));
    await TicketItemRepo.insert(TicketItem(
      ticketId: ticketId,
      kind: 'service',
      description: 'دستمزد تعمیر',
      qty: 1,
      price: 1500000,
    ));
    await db.insert('inventory_moves', {
      'warehouse_id': whId,
      'kind': 'out',
      'part_id': partDisplayId,
      'item_name': 'دیسپلی Galaxy S24',
      'qty': 2,
      'cost_price': 3000000,
      'date': DateTime.now().toIso8601String(),
      'ref_kind': 'sale',
      'ref_id': ticketId,
      'note': 'فروش — مصرف در سفارش',
    });
    await db.rawUpdate('UPDATE parts SET qty = qty - 2 WHERE id = ?',
        [partDisplayId]);

    salesInvoiceId =
        await InvoiceRepo.createFromTicket(ticket: t, kind: InvoiceRepo.kindFinal);
    await AccountingService.receiveFromCustomer(
      customerId: cId,
      customerName: 'مشتری فاز ۵',
      amount: 6000000,
      source: 'cashbox',
      sourceId: cashId,
      fishNo: 'F-5',
      date: DateTime.now(),
      ticketId: ticketId,
      invoiceId: salesInvoiceId,
    );
    await db.update('invoices', {'paid': 6000000},
        where: 'id = ?', whereArgs: [salesInvoiceId]);
    await AccountingService.postSaleInvoice(
      customerId: cId,
      customerName: 'مشتری فاز ۵',
      netAmount: 9900000,
      date: DateTime.now(),
      ticketId: ticketId,
      invoiceId: salesInvoiceId,
    );

    vId = await db.insert('vendors', {
      'name': 'فروشنده فاز ۵',
      'created_at': DateTime.now().toIso8601String(),
    });
    purchaseInvoiceId = await AccountingService.createPurchaseInvoice(
      number: 'PUR-V5-1',
      vendorId: vId,
      vendorName: 'فروشنده فاز ۵',
      date: DateTime.now(),
      items: [
        {
          'name': 'لمس Galaxy S24',
          'qty': 4,
          'unitCost': 800000,
          'partId': partDisplayId,
        },
        {
          'name': 'کابل شارژ عمومی',
          'qty': 3,
          'unitCost': 120000,
        },
      ],
    );

    // سندهای برگشت واقعی — داده فیش ESC/POS برگشت‌ها از همین می‌آید
    salesReturnId = await SalesReturnRepo.create(
      ticketId: ticketId,
      invoiceId: salesInvoiceId,
      customerId: cId,
      customerName: 'مشتری فاز ۵',
      reason: 'ناسازگاری قلم — تست فاز ۵',
      date: DateTime.now(),
      items: [
        SalesReturnItemInput(
            ticketItemId: null,
            partId: null,
            name: 'دستمزد تعمیر',
            qty: 1,
            price: 1500000),
      ],
    );
    purchaseReturnId = await PurchaseReturnRepo.create(
      invoiceId: purchaseInvoiceId,
      vendorId: vId,
      vendorName: 'فروشنده فاز ۵',
      reason: 'کالای معیوب — تست فاز ۵',
      date: DateTime.now(),
      items: [
        PurchaseReturnItemInput(
            purchaseItemId: null,
            partId: null,
            name: 'کابل شارژ عمومی',
            qty: 1,
            price: 120000),
      ],
    );

    ticket = (await TicketRepo.byId(ticketId))!;
    customer = (await CustomerRepo.byId(cId))!;
    device = (await DeviceRepo.byId(dId))!;
    final d = await Db.instance();
    salesInv = (await d.query('invoices',
        where: 'id = ?', whereArgs: [salesInvoiceId], limit: 1)).first;
    purchaseInv = (await d.query('purchase_invoices',
        where: 'id = ?', whereArgs: [purchaseInvoiceId], limit: 1)).first;
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  Uint8List expectEscPos(Uint8List bytes, String tag) {
    expect(bytes.lengthInBytes, greaterThan(200), reason: '$tag — فیش خالی');
    // ریست ESC @ در ابتدای جریان
    expect(containsSeq(bytes, [0x1B, 0x40]), isTrue,
        reason: '$tag — فرمان ریست ESC @');
    // برش GS V 66 نزدیک انتها
    final cutIdx = bytes.lastIndexOf(0x1D);
    expect(cutIdx, greaterThan(bytes.length - 40), reason: '$tag — فرمان برش');
    expect(bytes.sublist(cutIdx, cutIdx + 4), [0x1D, 0x56, 0x42, 3],
        reason: '$tag — GS V 66 n');
    return bytes;
  }

  group('۱) رجیستری قالب سند — ۸ سند × ۴ فرمت', () {
    // v3.6.6 (آیتم ۹) — سه docKey ناقص اضافه شد: ticket.intake / ticket.test_ok / purchase_pre
    test('۱۱ سند و ۴۴ ترکیب و نقشه رندر', () {
      expect(DocTemplateRegistry.docs.length, 11);
      expect(DocTemplateRegistry.combosCount, 44);
      expect(DocTemplateRegistry.allCombos().length, 44);
      // کلیدها یکتا
      final keys = DocTemplateRegistry.docs.map((d) => d.docKey).toSet();
      expect(keys.length, 11);
      // docKeyهای تازه باید نگاشت قالب ورد درست داشته باشند
      expect(DocTemplateRegistry.docxFormKeyOf('ticket.intake'), 'intake');
      expect(DocTemplateRegistry.docxFormKeyOf('ticket.test_ok'), 'test_ok');
      expect(DocTemplateRegistry.docxFormKeyOf('purchase_pre'), 'purchase_pre');

      final intake = DocTemplateRegistry.byKey('intake_receipt')!;
      expect(
          DocTemplateRegistry.defaultRenderer(intake), DocRenderer.receipt);
      final sr = DocTemplateRegistry.byKey('sales_return')!;
      expect(DocTemplateRegistry.defaultRenderer(sr), DocRenderer.returnDoc);
      final pr = DocTemplateRegistry.byKey('purchase_return')!;
      expect(DocTemplateRegistry.defaultRenderer(pr), DocRenderer.returnDoc);
      final inv = DocTemplateRegistry.byKey('invoice_final')!;
      expect(DocTemplateRegistry.defaultRenderer(inv), DocRenderer.token);
      expect(DocTemplateRegistry.byKey('NOT-EXIST'), isNull);
    });

    test('کاتالوگ توکن هر ۸ سند کامل است', () {
      for (final d in DocTemplateRegistry.docs) {
        final cat = DocTemplateRegistry.tokenCatalogOf(d);
        expect(cat.length, greaterThanOrEqualTo(10),
            reason: '${d.docKey} — کاتالوگ توکن ناقص');
        for (final k in cat.keys) {
          expect(k.startsWith('{') && k.endsWith('}'), isTrue,
              reason: '${d.docKey} — توکن بدشکل $k');
        }
        // سربرگ فروشگاه در همه سندها هست
        expect(cat.containsKey('{shop_name}'), isTrue,
            reason: '${d.docKey} — توکن سربرگ');
      }
    });

    test('به‌خاطرسپاری قالب برای (سند × فرمت)', () async {
      final a4 = PrintFormat.a4;
      await DocTemplateRegistry.rememberTemplate('invoice_final', a4, 'custom');
      expect(await DocTemplateRegistry.rememberedTemplate('invoice_final', a4),
          'custom');
      // فرمت دیگر انتخاب مستقل دارد
      expect(
          await DocTemplateRegistry.rememberedTemplate(
              'invoice_final', PrintFormat.t58),
          'default');
      // بازگشت به پیش‌فرض
      await DocTemplateRegistry.rememberTemplate('invoice_final', a4, 'default');
      expect(await DocTemplateRegistry.rememberedTemplate('invoice_final', a4),
          'default');
    });

    test('resolveTemplate — سفارشی طراح در اولویت، پیش‌فرض پشتیبان', () async {
      // قالب سفارشی برای برگشت از فروش ذخیره و «انتخاب» می‌شود
      final custom = PrintFormTemplate(
        formKey: 'sales_return',
        page: 'a4',
        blocks: [
          PrintBlock(id: 'c1', type: 'text', x: 5, y: 5, w: 90, h: 6)
            ..value = 'قالب سفارشی برگشت — تست فاز ۵',
        ],
      );
      await PrintFormService.save(custom);
      await DocTemplateRegistry.rememberTemplate(
          'sales_return', PrintFormat.a4, 'custom');
      final sr = DocTemplateRegistry.byKey('sales_return')!;
      final picked =
          await DocTemplateRegistry.resolveTemplate('sales_return', PrintFormat.a4);
      expect(picked, isNotNull);
      expect(picked!.blocks.first.value, contains('قالب سفارشی برگشت'));
      // انتخاب پیش‌فرض → قالب پیش‌فرض داخلی (نه سفارشی)
      await DocTemplateRegistry.rememberTemplate(
          'sales_return', PrintFormat.a5, 'default');
      final def =
          await DocTemplateRegistry.resolveTemplate('sales_return', PrintFormat.a5);
      expect(def, isNotNull);
      expect(def!.blocks.any((b) => b.value.contains('قالب سفارشی برگشت')), isFalse);
      // گزینه‌های دیالوگ — پیش‌فرض + سفارشی
      final choices = await DocTemplateRegistry.templateChoices('sales_return');
      expect(choices.map((c) => c.$1), containsAll(['default', 'custom']));
      // پاک‌سازی قالب سفارشی برای بقیه تست‌ها
      await PrintFormService.save(PrintFormTemplate(
        formKey: 'sales_return',
        page: 'a4',
        blocks: PrintFormService.defaultTemplate('sales_return')!.blocks,
      ));
    });
  });

  group('۲) بذر ۳۲ قالب پیش‌فرض (۸×۴)', () {
    test('قالب پیش‌فرض هر ۸ سند موجود و بلوک‌دار است', () {
      for (final d in DocTemplateRegistry.docs) {
        final tpl = PrintFormService.defaultTemplate(d.formKey);
        expect(tpl, isNotNull,
            reason: '${d.docKey} — قالب پیش‌فرض ندارد (بذر ۸×۴ ناقص)');
        expect(tpl!.blocks, isNotEmpty, reason: '${d.docKey} — بلوک خالی');
        expect(tpl.formKey, d.formKey);
        for (final b in tpl.blocks) {
          expect(b.value.contains('{{'), isFalse,
              reason: '${d.docKey} — توکن بدشکل {{ در ${b.type}');
        }
        // جدول اقلام در سندهای فاکتور/برگشت
        final needsItems = [
          'invoice_pre',
          'invoice_final',
          'purchase_invoice',
          'sales_return',
          'purchase_return',
        ];
        if (needsItems.contains(d.formKey)) {
          expect(tpl.blocks.any((b) => b.type == 'items_table'), isTrue,
              reason: '${d.docKey} — جدول اقلام در قالب نیست');
        }
      }
    });

    test('رندر واقعی قالب توکن برگشت‌ها در موتور PDF — بایت معتبر', () async {
      final srDoc = await SalesReturnDoc.load(salesReturnId);
      final data = await PrintFormService.salesReturnData(doc: srDoc);
      expect(data['{r_number}'], isNotEmpty);
      expect(data['{customer_name}'], 'مشتری فاز ۵');
      expect(data['{shop_name}'], 'مرکز تعمیرات نمونه');
      final tpl = PrintFormService.defaultTemplate('sales_return')!;
      final path = await PrintFormService.build(
        t: tpl,
        data: data,
        items: PrintFormService.returnItemsRows(srDoc.items),
        tableTitle: 'اقلام برگشتی',
      );
      final bytes = await File(path).readAsBytes();
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(bytes.lengthInBytes, greaterThan(800));

      // قالب برگشت خرید
      final prDoc = await PurchaseReturnDoc.load(purchaseReturnId);
      final pData = await PrintFormService.purchaseReturnData(doc: prDoc);
      expect(pData['{vendor_name}'], 'فروشنده فاز ۵');
      final pPath = await PrintFormService.build(
        t: PrintFormService.defaultTemplate('purchase_return')!,
        data: pData,
        items: PrintFormService.returnItemsRows(prDoc.items),
        tableTitle: 'اقلام برگشتی',
      );
      expect(String.fromCharCodes(
          (await File(pPath).readAsBytes()).take(5)), '%PDF-');

      // رندر رول حرارتی همان قالب برگشت — موتور ThermalTemplateRender
      final roll = await ThermalTemplateRender.build(
          t: tpl, data: data, format: PrintFormat.t58);
      expect(String.fromCharCodes(roll.take(5)), '%PDF-');
    });
  });

  group('۳) موتور ESC/POS — بایت مستقل و تست‌پذیر', () {
    test('شکل‌دهی فارسی به شکل‌های نمایشی', () {
      final shaped = EscPosPersian.shape('سلام');
      // همه رون‌ها در بازه Presentation Forms-B یا فاصله
      var inRange = 0;
      for (final r in shaped.runes) {
        if (r >= 0xFE80 && r <= 0xFEFF) inRange++;
      }
      expect(inRange, greaterThanOrEqualTo(3), reason: 'سلام — سه حرف چسبان');
      // لیگاتور لا
      expect(EscPosPersian.shape('لا'), contains('\uFEFB'));
      // ارقام
      expect(EscPosPersian.asciiDigits('۱۲۳۴'), '1234');
      expect(EscPosPersian.asciiDigits('٤٥'), '45');
      expect(EscPosPersian.persianDigits('1234'), '۱۲۳۴');
      // عرض نمایشی
      expect(EscPosPersian.displayWidth('سلام'), 4);
    });

    test('شکست خط در عرض ستون‌ها — کلمه‌ای و کاراکتری', () {
      final b = EscPosBuilder(cols: 32);
      final lines = b.wrap('این یک متن آزمایشی برای شکست خط در رول پرینتر حرارتی است', 14);
      expect(lines, isNotEmpty);
      for (final l in lines) {
        expect(EscPosPersian.displayWidth(l), lessThanOrEqualTo(14),
            reason: 'خط بیش از عرض: «$l»');
      }
      // کلمه خیلی بلند — قطع کاراکتری
      final hard = b.wrap('کلمهبسیارطویلبدونفاصلهبرایآزمایشقطع', 10);
      for (final l in hard) {
        expect(EscPosPersian.displayWidth(l), lessThanOrEqualTo(10));
      }
    });

    test('ساختار بایت معتبر — ریست/چینش/متن UTF-8/QR/برش', () {
      final b = EscPosBuilder(cols: 32)
        ..reset()
        ..line('مرکز تعمیرات', align: EscAlign.center, bold: true, big: true)
        ..row2('شماره: ', 'RTR-1405-1')
        ..itemsTable([
          ['دیسپلی Galaxy S24', '2', '4200000', '8400000'],
          ['دستمزد تعمیر طولانی که باید شکسته شود درون ستون شرح رول ۵۸ میلی‌متری', '1', '1500000', '1500000'],
        ])
        ..qr('JSH-TEST|123')
        ..feed(2)
        ..cut();
      final bytes = b.build();
      expectEscPos(bytes, 'builder خام');
      // QR — GS ( k
      expect(containsSeq(bytes, [0x1D, 0x28, 0x6B]), isTrue, reason: 'فرمان QR');
      // متن فارسی شکل‌داده‌شده در جریان (UTF-8)
      final shapedTitle = utf8.encode(EscPosPersian.shape('مرکز تعمیرات'));
      expect(containsSeq(bytes, shapedTitle), isTrue,
          reason: 'متن شکل‌داده در جریان بایت');
      // بولد ESC E 1
      expect(containsSeq(bytes, [0x1B, 0x45, 1]), isTrue);
    });

    test('حالت سازگاری CP1256 — ترتیب دیداری و بازگشت‌پذیری', () {
      final bytes = EscPosPersian.encode('سلام', EscCodepage.cp1256);
      final decoded = EscPosPersian.cp1256Decode(bytes);
      expect(decoded, 'سلام');
      // بایت‌ها معکوس (دیداری) هستند — بایت اول مربوط به آخرین حرف (م) است
      final map = {'ا': 0xC7, 'م': 0xE3, 'ل': 0xE1, 'س': 0xD3};
      expect(bytes.first, map['م'], reason: 'حرف آخر در بایت اول (دیداری)');
      expect(bytes.last, map['س'], reason: 'حرف اول در بایت آخر');
      // ارقام ASCII در حالت کدپیج
      final digits = EscPosPersian.encode('۱۲۳', EscCodepage.cp1256);
      expect(EscPosPersian.cp1256Decode(digits), '123');
    });

    test('عرض سطر جدول اقلام رول ۵۸ — همه خطوط در ۳۲ ستون', () {
      // مستقیم روی سطح API عمومی: wrap با عرض ستون شرح
      final descW = 32 - 5 - 9 - 9; // ۹ ستون برای ۵۸mm
      final lines = EscPosBuilder(cols: 32)
          .wrap('دیسپلی Galaxy S24 اورجینال با گارانتی معتبر شرکت', descW);
      for (final l in lines) {
        expect(EscPosPersian.displayWidth(l), lessThanOrEqualTo(descW));
      }
      // رول ۸۰ — ۴۸ ستون
      final descW80 = 48 - 7 - 13 - 13;
      final lines80 = EscPosBuilder(cols: 48)
          .wrap('دیسپلی Galaxy S24 اورجینال با گارانتی معتبر شرکت', descW80);
      for (final l in lines80) {
        expect(EscPosPersian.displayWidth(l), lessThanOrEqualTo(descW80));
      }
    });
  });

  group('۴) فیش ESC/POS هر ۸ سند از داده واقعی برنامه', () {
    Future<void> expectDocFish(Future<Uint8List> Function() build, String title,
        String tag) async {
      final bytes = expectEscPos(await build(), tag);
      // عنوان سند در فیش هست
      final shapedTitle = utf8.encode(EscPosPersian.shape(title));
      expect(containsSeq(bytes, shapedTitle), isTrue,
          reason: '$tag — عنوان «$title» در فیش نیست');
      // نام فروشگاه در سربرگ فیش هست
      final shop = utf8.encode(EscPosPersian.shape('مرکز تعمیرات نمونه'));
      expect(containsSeq(bytes, shop), isTrue, reason: '$tag — سربرگ فروشگاه');
    }

    test('رسید پذیرش — هر دو رول', () async {
      final items = await TicketItemRepo.byTicket(ticketId);
      await expectDocFish(
        () => EscPosDocService.fromIntakeReceipt(
            ticket: ticket,
            customer: customer,
            device: device,
            items: items,
            format: PrintFormat.t58),
        'رسید پذیرش',
        'intake_receipt@58',
      );
      await expectDocFish(
        () => EscPosDocService.fromIntakeReceipt(
            ticket: ticket,
            customer: customer,
            device: device,
            items: items,
            format: PrintFormat.t80),
        'رسید پذیرش',
        'intake_receipt@80',
      );
    });

    test('رسید تعهد مشتری + فرم تحویل کالا', () async {
      for (final formKey in ['intake_commitment', 'delivery']) {
        await expectDocFish(
          () => EscPosDocService.fromTicketForm(
              formKey: formKey,
              ticket: ticket,
              customer: customer,
              device: device,
              format: PrintFormat.t58),
          PrintFormService.forms[formKey]!,
          'ticket.$formKey@58',
        );
      }
    });

    test('پیش‌فاکتور فروش + فاکتور فروش', () async {
      for (final formKey in ['invoice_pre', 'invoice_final']) {
        await expectDocFish(
          () => EscPosDocService.fromSalesInvoice(
              inv: salesInv,
              ticket: ticket,
              customer: customer,
              device: device,
              formKey: formKey,
              format: PrintFormat.t80),
          PrintFormService.forms[formKey]!,
          '$formKey@80',
        );
      }
    });

    test('فاکتور خرید (تسویه‌شده) + پیش‌فاکتور خرید', () async {
      await expectDocFish(
        () async => EscPosDocService.fromPurchaseInvoice(
            inv: purchaseInv,
            items: await AccountingRepo.purchaseItems(purchaseInvoiceId),
            settled: true,
            format: PrintFormat.t58),
        'فاکتور خرید',
        'purchase_invoice@58',
      );
      await expectDocFish(
        () async => EscPosDocService.fromPurchaseInvoice(
            inv: purchaseInv,
            items: await AccountingRepo.purchaseItems(purchaseInvoiceId),
            settled: false,
            format: PrintFormat.t58),
        'پیش‌فاکتور خرید',
        'purchase_pre@58',
      );
    });

    test('برگشت از فروش + برگشت از خرید', () async {
      final srDoc = await SalesReturnDoc.load(salesReturnId);
      await expectDocFish(
        () => EscPosDocService.fromSalesReturn(srDoc, format: PrintFormat.t58),
        'برگشت از فروش',
        'sales_return@58',
      );
      final prDoc = await PurchaseReturnDoc.load(purchaseReturnId);
      await expectDocFish(
        () => EscPosDocService.fromPurchaseReturn(prDoc, format: PrintFormat.t80),
        'برگشت از خرید',
        'purchase_return@80',
      );
    });
  });

  group('۵) دیالوگ «قالب و مقصد چاپ» فاز ۵', () {
    /// باز کردن دیالوگ با I/O واقعی تنظیمات — الگوی فاز ۴:
    /// تپ بیرون از runAsync + حلقه runAsync برای تکمیل sqflite
    Future<void> openDialog(WidgetTester tester, Finder target,
        {int rounds = 10}) async {
      await tester.tap(target, warnIfMissed: true);
      await tester.pump(const Duration(milliseconds: 30));
      for (var i = 0; i < rounds; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pump(const Duration(milliseconds: 100));
    }

    /// pumpAndSettle امن — حداکثر N پام؛ هیچ‌وقت معلق نمی‌شود
    Future<void> settle(WidgetTester tester,
        {int rounds = 6, int ms = 120}) async {
      for (var i = 0; i < rounds; i++) {
        await tester.pump(Duration(milliseconds: ms));
      }
    }

    testWidgets('سه مقصد + انتخاب قالب + قفل A4/A5 در مقصد حرارتی',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      PrintTargetDecision? decision;
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: FilledButton(
                onPressed: () async {
                  decision = await PrintTargetDialog.show(
                    ctx,
                    docKey: 'intake_receipt',
                    docLabel: 'رسید پذیرش',
                    thermal: true,
                    withTemplates: true,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await openDialog(tester, find.text('open'));

      // هر چهار فرمت
      expect(find.text('A4 — کاغذ معمولی'), findsOneWidget);
      expect(find.text('A5 — نصف A4'), findsOneWidget);
      expect(find.text('فیش حرارتی ۵۸mm'), findsOneWidget);
      expect(find.text('فیش حرارتی ۸۰mm'), findsOneWidget);
      // سه مقصد فاز ۵
      expect(find.text('چاپ مستقیم — پنجره چاپ سیستم'), findsOneWidget);
      expect(find.text('ذخیره PDF در مسیر دلخواه'), findsOneWidget);
      expect(find.text('ارسال به پرینتر حرارتی (ESC/POS)'), findsOneWidget);
      // intake_receipt قالب سفارشی ندارد → بخش قالب پنهان
      expect(find.text('پیش‌فرض برنامه'), findsNothing);

      // مقصد حرارتی → فرمت A4/A5 قفل می‌شوند و فیش ۵۸ انتخاب می‌شود
      await tester.tap(find.text('ارسال به پرینتر حرارتی (ESC/POS)'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('ادامه'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(decision, isNotNull);
      expect(decision!.destination, PrintDestination.thermalDevice);
      expect(decision!.format, PrintFormat.t58);
      expect(decision!.template, 'default');
      // مقصد حرارتی انتخابی به‌خاطر سپرده شد
      await tester.runAsync(() async {
        expect(await PrintTargets.last('intake_receipt'), PrintFormat.t58);
      });
    });

    testWidgets('انتخاب قالب سفارشی طراح + خاطرماند', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      // قالب سفارشی برای invoice_final ذخیره می‌شود تا بخش قالب بیاید
      // (sqflite داخل testWidgets فقط در runAsync تکمیل می‌شود)
      await tester.runAsync(() async {
        await PrintFormService.save(PrintFormTemplate(
          formKey: 'invoice_final',
          page: 'a4',
          blocks: [
            PrintBlock(id: 'cx', type: 'text', x: 5, y: 5, w: 90, h: 6)
              ..value = 'قالب سفارشی فاکتور — فاز ۵',
          ],
        ));
      });
      PrintTargetDecision? decision;
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: FilledButton(
                onPressed: () async {
                  decision = await PrintTargetDialog.show(
                    ctx,
                    docKey: 'invoice_final',
                    docLabel: 'فاکتور قطعی',
                    thermal: true,
                    withTemplates: true,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await openDialog(tester, find.text('open'));

      // بخش قالب — دو گزینه
      expect(find.text('قالب چاپ:'), findsOneWidget);
      expect(find.text('پیش‌فرض برنامه'), findsOneWidget);
      expect(find.text('قالب سفارشی طراح'), findsOneWidget);

      // انتخاب قالب سفارشی + مقصد ذخیره PDF + خاطرماند خاموش
      await tester.tap(find.text('قالب سفارشی طراح'));
      await tester.pump(const Duration(milliseconds: 150));
      final rememberTile = tester.widget<CheckboxListTile>(
          find.widgetWithText(CheckboxListTile, 'به‌خاطرسپاری برای دفعه بعد'));
      rememberTile.onChanged!(false);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('ذخیره PDF در مسیر دلخواه'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('ادامه'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(decision!.destination, PrintDestination.savePdf);
      expect(decision!.template, 'custom');
      expect(decision!.directPrint, isFalse);

      // خاطرماند خاموش — هیچ کلیدی ذخیره نشده
      await tester.runAsync(() async {
        final remembered = await DocTemplateRegistry.rememberedTemplate(
            'invoice_final', PrintFormat.a4);
        expect(remembered, 'default');
      });

      // حالا با خاطرماند روشن — انتخاب سفارشی می‌ماند
      await openDialog(tester, find.text('open'));
      await tester.tap(find.text('قالب سفارشی طراح'));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('ادامه'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final remembered = await DocTemplateRegistry.rememberedTemplate(
            'invoice_final', PrintFormat.a4);
        expect(remembered, 'custom');
      });
      // پاک‌سازی
      await tester.runAsync(() async {
        await DocTemplateRegistry.rememberTemplate(
            'invoice_final', PrintFormat.a4, 'default');
        await PrintFormService.save(PrintFormTemplate(
          formKey: 'invoice_final',
          page: 'a5',
          blocks: PrintFormService.defaultTemplate('invoice_final')!.blocks,
        ));
      });
    });

    testWidgets('بدون کرش در عرض باریک', (tester) async {
      tester.view.physicalSize = const Size(380, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: FilledButton(
                onPressed: () async {
                  await PrintTargetDialog.show(
                    ctx,
                    docKey: 'intake_receipt',
                    docLabel: 'رسید پذیرش',
                    thermal: true,
                    withTemplates: true,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      // دیالوگ با I/O تنظیمات کامل بار می‌شود — در ۳۸۰px بدون اورفلو
      await openDialog(tester, find.text('open'));
      expect(find.text('A4 — کاغذ معمولی'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('۶) لوله DocPrintService — مقصد حرارتی', () {
    testWidgets('انتخاب مقصد حرارتی تا دیالوگ دستگاه — بدون پرینتر واقعی',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      var thermalBuilt = false;
      var pdfBuilt = false;
      var ok = false;
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: FilledButton(
                onPressed: () async {
                  ok = await DocPrintService.printDoc(
                    ctx,
                    docKey: 'intake_receipt',
                    docLabel: 'رسید پذیرش',
                    build: (fmt, template) async {
                      pdfBuilt = true;
                      return DocPrintResult(bytes: Uint8List(0));
                    },
                    buildThermal: (fmt, template) async {
                      thermalBuilt = true;
                      return Uint8List.fromList([0x1B, 0x40, 27, 91, 116]);
                    },
                  );
                },
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ));
      // باز کردن دیالوگ مقصد
      await tester.tap(find.text('go'), warnIfMissed: true);
      await tester.pump(const Duration(milliseconds: 30));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pump(const Duration(milliseconds: 100));

      // مقصد حرارتی
      await tester.tap(find.text('ارسال به پرینتر حرارتی (ESC/POS)'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('ادامه'));
      await tester.pump(const Duration(milliseconds: 100));

      // دیالوگ دستگاه حرارتی — خواندن آخرین دستگاه از تنظیمات (I/O واقعی)
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      // بایت فیش ساخته شد (PDF هرگز ساخته نشد)
      expect(thermalBuilt, isTrue);
      expect(pdfBuilt, isFalse);
      expect(find.text('پرینتر حرارتی — انتخاب دستگاه'), findsOneWidget);

      // ارسال به آدرس بسته — خطای اتصال (بدون کرش) و نتیجه false
      final ipField = find.widgetWithText(
          TextField, 'آدرس IP پرینتر (پورت پیش‌فرض ۹۱۰۰)');
      expect(ipField, findsOneWidget);
      await tester.showKeyboard(ipField);
      await tester.pump(const Duration(milliseconds: 100));
      tester.testTextInput.enterText('127.0.0.1');
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('ارسال'), warnIfMissed: true);
      // بسته شدن ناهم‌زمان دیالوگ + پیشرفت سوکت — چند پمپ و runAsync
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(seconds: 2));
      });
      await tester.pump(const Duration(milliseconds: 400));
      // خطای اتصال به پرینتر نشانه داده شد؛ برنامه کرش نکرد
      // ignore: avoid_print
      // خروج دیالوگ با انیمیشن — دو پام کامل برای قطعیت
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(ok, isFalse);
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('۷) گارد بومی اندروید', () {
    test('کانال پرینتر حرارتی در MainActivity + مجوزهای مانیفست', () {
      final kt = File(
          'android/app/src/main/kotlin/com/example/jsh_service_dashboard/MainActivity.kt');
      expect(kt.existsSync(), isTrue, reason: 'MainActivity.kt یافت نشد');
      final src = kt.readAsStringSync();
      expect(src.contains('jsh.thermal_printer'), isTrue,
          reason: 'کانال jsh.thermal_printer در MainActivity نیست');
      expect(src.contains('createRfcommSocketToServiceRecord'), isTrue,
          reason: 'اتصال بلوتوث SPP در MainActivity نیست');
      expect(src.contains('bulkTransfer'), isTrue,
          reason: 'ارسال USB در MainActivity نیست');
      expect(src.contains('BLUETOOTH_CONNECT'), isTrue,
          reason: 'درخواست مجوز BLUETOOTH_CONNECT نیست');

      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest.contains('android.permission.BLUETOOTH_CONNECT'), isTrue,
          reason: 'مجوز BLUETOOTH_CONNECT در مانیفست نیست');
      expect(manifest.contains('android.hardware.usb.host'), isTrue,
          reason: 'uses-feature usb.host در مانیفست نیست');
    });
  });
}
