/// نسخه ۴ — فاز ۴: فرم‌ها و دکمه‌های چاپ/ذخیره در همه اسناد + برگشت‌ها
///   ۱) ماتریس چاپ ۸ سند × ۴ فرمت (A4/A5/فیش ۵۸/فیش ۸۰) — همه بایت PDF معتبر
///      رسید پذیرش | رسید تعهد مشتری | فرم تحویل کالا | پیش‌فاکتور فروش |
///      فاکتور فروش | فاکتور خرید | برگشت از فروش | برگشت از خرید
///   ۲) رندر حرارتی قالب توکن‌محور — عرض رول درست + بایت معتبر
///   ۳) فرم واقعی «ثبت برگشت از فروش»: انتخاب فاکتور با جستجو، سقف برگشت،
///      دلیل الزامی، ثبت → تراکنش کامل انبار/دفتر/صندوق/فاکتور بدون کرش
///   ۴) فرم واقعی «ثبت برگشت از خرید» — آینه فروشنده
///   ۵) سربرگ‌های «برگشت از فروش»/«برگشت از خرید» در صفحه فاکتورها (۷ سربرگ)
///   ۶) دیالوگ «قالب و مقصد چاپ» در لوله عمومی DocPrintService — لغو و انتخاب
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/repos_returns.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart' show AuthUser;
import 'package:jsh_service_dashboard/core/services/doc_print_service.dart';
import 'package:jsh_service_dashboard/core/services/print_form_service.dart';
import 'package:jsh_service_dashboard/core/services/print_targets.dart';
import 'package:jsh_service_dashboard/core/services/receipt_print_service.dart';
import 'package:jsh_service_dashboard/core/services/return_print_service.dart';
import 'package:jsh_service_dashboard/core/services/thermal_template_render.dart';
import 'package:jsh_service_dashboard/features/invoices/invoices.dart';
import 'package:jsh_service_dashboard/features/invoices/return_forms.dart';
import 'package:jsh_service_dashboard/shared/widgets/print_target_dialog.dart';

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
  late int cId;
  late int dId;
  late int whId;
  late int cashId;
  late int ticketId;
  late int salesInvoiceId;
  late int partDisplayId;
  late int vId;
  late int purchaseInvoiceId;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v4_phase4');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    final admin = await UserRepo.byUsernameRow('admin');
    final adminId = admin!['id'] as int;

    cId = await CustomerRepo.insert(Customer(name: 'مشتری فاز ۴'));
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
      code: 'T-V4F-1',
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
    // خروج قطعه در فروش — همان مسیر برنامه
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

    // دریافت وجه از مشتری + ثبت فاکتور در دفتر — همان مسیر برنامه تا
    // گارد «بازگشت وجه از مجموع دریافتی بیشتر ممنوع» در فرم واقعی پاس شود
    await AccountingService.receiveFromCustomer(
      customerId: cId,
      customerName: 'مشتری فاز ۴',
      amount: 6000000,
      source: 'cashbox',
      sourceId: cashId,
      fishNo: 'F-4',
      date: DateTime.now(),
      ticketId: ticketId,
      invoiceId: salesInvoiceId,
    );
    await db.update('invoices', {'paid': 6000000},
        where: 'id = ?', whereArgs: [salesInvoiceId]);
    await AccountingService.postSaleInvoice(
      customerId: cId,
      customerName: 'مشتری فاز ۴',
      netAmount: 9900000,
      date: DateTime.now(),
      ticketId: ticketId,
      invoiceId: salesInvoiceId,
    );

    // ── فاکتور خرید با دو قلم ──
    vId = await db.insert('vendors', {
      'name': 'فروشنده فاز ۴',
      'created_at': DateTime.now().toIso8601String(),
    });
    purchaseInvoiceId = await AccountingService.createPurchaseInvoice(
      number: 'PUR-V4F-1',
      vendorId: vId,
      vendorName: 'فروشنده فاز ۴',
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
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  /// اسکرول هدف به ناحیه امن وسط صفحه (دور از اپ‌بار و اسنک‌بار) و سپس تپ
  Future<void> centerAndTap(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 8; i++) {
      final rect = tester.getRect(f.first);
      if (rect.center.dy > 120 && rect.center.dy < 460) break;
      await tester.drag(find.byType(ListView).first,
          Offset(0, rect.center.dy >= 460 ? -220 : 220));
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(f.first, warnIfMissed: true);
    await tester.pump(const Duration(milliseconds: 200));
  }

  /// فلاتر ۳.۳۵ — دکمه‌های *.icon زیرکلاس خصوصی می‌سازند و byType دقیق
  /// نمی‌گیرد؛ جستجو با پیش‌داده «is Type» (زیرکلاس‌ها هم می‌گیرند)
  Finder outlinedBtn(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((w) => w is OutlinedButton));
  Finder filledBtn(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((w) => w is FilledButton));

  Uint8List expectPdf(Uint8List bytes, String tag) {
    expect(bytes.lengthInBytes, greaterThan(800),
        reason: '$tag — بایت خالی/کم');
    final head = String.fromCharCodes(bytes.take(5));
    expect(head, '%PDF-', reason: '$tag — امضای PDF');
    return bytes;
  }

  group('۱) ماتریس چاپ ۸ سند × ۴ فرمت', () {
    late Ticket ticket;
    late Customer customer;
    late Device device;
    late Map<String, Object?> salesInv;
    late Map<String, Object?> purchaseInv;
    late int salesReturnId;
    late int purchaseReturnId;

    setUpAll(() async {
      final db = await Db.instance();
      ticket = (await TicketRepo.byId(ticketId))!;
      customer = (await CustomerRepo.byId(cId))!;
      device = (await DeviceRepo.byId(dId))!;
      final d = await db;
      salesInv = (await d.query('invoices',
          where: 'id = ?', whereArgs: [salesInvoiceId], limit: 1)).first;
      purchaseInv = (await d.query('purchase_invoices',
          where: 'id = ?', whereArgs: [purchaseInvoiceId], limit: 1)).first;
      // سندهای برگشت برای چاپ — برگشت اعتباری جزئی
      salesReturnId = await SalesReturnRepo.create(
        ticketId: ticketId,
        invoiceId: salesInvoiceId,
        customerId: cId,
        customerName: customer.name,
        reason: 'تست چاپ سند برگشت از فروش',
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
        vendorName: 'فروشنده فاز ۴',
        reason: 'تست چاپ سند برگشت از خرید',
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
    });

    Future<Uint8List?> buildDoc(String docKey, PrintFormat f) async {
      switch (docKey) {
        case 'intake_receipt':
          return ReceiptPrintService.buildBytes(
            shop: {
              'name': 'مرکز تعمیرات نمونه',
              'address': 'تهران — پلاک ۱۲',
              'phone': '02112345678',
              'mobile': '09121112233',
            },
            ticket: ticket,
            customer: customer,
            device: device,
            items: await TicketItemRepo.byTicket(ticketId),
            format: f,
          );
        case 'ticket_commitment':
        case 'ticket_delivery':
          final formKey = docKey == 'ticket_commitment'
              ? 'intake_commitment'
              : 'delivery';
          if (f == PrintFormat.a4 || f == PrintFormat.a5) {
            final path = await PrintFormService.buildForTicket(
                formKey: formKey, ticket: ticket, customer: customer, device: device);
            return File(path).readAsBytes();
          }
          final tpl = await PrintFormService.resolve(formKey);
          final data = await PrintFormService.intakeData(
              ticket: ticket, customer: customer, device: device);
          return ThermalTemplateRender.build(t: tpl!, data: data, format: f);
        case 'invoice_pre':
        case 'invoice_final':
          final formKey = docKey; // invoice_pre | invoice_final
          final customer2 = customer;
          if (f == PrintFormat.a4 || f == PrintFormat.a5) {
            final tpl = await PrintFormService.load(formKey);
            if (tpl == null) {
              // بدون قالب سفارشی — همان مسیر رسیده‌ی فرمت‌محور
              return ReceiptPrintService.buildBytes(
                shop: {'name': 'مرکز تعمیرات نمونه', 'phone': '02112345678'},
                ticket: ticket,
                customer: customer2,
                device: device,
                items: await TicketItemRepo.byTicket(ticketId),
                format: f,
              );
            }
            final data = await PrintFormService.invoiceData(
                inv: salesInv, ticket: ticket, customer: customer2, device: device);
            final items = await PrintFormService.invoiceItemsRows(ticketId);
            final path =
                await PrintFormService.build(t: tpl, data: data, items: items);
            return File(path).readAsBytes();
          }
          final tpl = await PrintFormService.resolve(formKey);
          final data = await PrintFormService.invoiceData(
              inv: salesInv, ticket: ticket, customer: customer2, device: device);
          final items = await PrintFormService.invoiceItemsRows(ticketId);
          return ThermalTemplateRender.build(t: tpl!, data: data, items: items, format: f);
        case 'purchase_invoice':
          if (f == PrintFormat.a4 || f == PrintFormat.a5) {
            final path = await PrintFormService.buildForPurchase(
              formKey: 'purchase_invoice',
              inv: purchaseInv,
              items: await AccountingRepo.purchaseItems(purchaseInvoiceId),
              shop: await SettingsRepo.all(),
            );
            return File(path).readAsBytes();
          }
          final tpl = await PrintFormService.resolve('purchase_invoice');
          final data = await PrintFormService.purchaseData(
              inv: purchaseInv,
              items: await AccountingRepo.purchaseItems(purchaseInvoiceId),
              shop: await SettingsRepo.all());
          return ThermalTemplateRender.build(
              t: tpl!,
              data: data,
              items: PrintFormService.purchaseItemsRows(
                  await AccountingRepo.purchaseItems(purchaseInvoiceId)),
              format: f);
        case 'sales_return':
          final doc = await SalesReturnDoc.load(salesReturnId);
          return ReturnPrintService.buildSalesBytes(doc: doc, format: f);
        case 'purchase_return':
          final doc = await PurchaseReturnDoc.load(purchaseReturnId);
          return ReturnPrintService.buildPurchaseBytes(doc: doc, format: f);
      }
      return null;
    }

    const docs = [
      'intake_receipt',
      'ticket_commitment',
      'ticket_delivery',
      'invoice_pre',
      'invoice_final',
      'purchase_invoice',
      'sales_return',
      'purchase_return',
    ];

    test('همه ۸ سند در هر ۴ فرمت بایت PDF معتبر می‌سازند (۳۲ ترکیب)', () async {
      for (final doc in docs) {
        for (final f in PrintFormat.values) {
          final bytes = await buildDoc(doc, f);
          expect(bytes, isNotNull, reason: '$doc / ${f.key} — خروجی null');
          expectPdf(bytes!, '$doc / ${f.key}');
        }
      }
    });

    test('عرض رول حرارتی از قالب A4 مستقل است — فیش ۵۸ باریک‌تر از فیش ۸۰',
        () {
      expect(PrintFormat.t58.pageFormat.width,
          closeTo(57 * PdfPageFormat.mm, 0.01));
      expect(PrintFormat.t80.pageFormat.width,
          closeTo(80 * PdfPageFormat.mm, 0.01));
      expect(PrintFormat.t58.pageFormat.width,
          lessThan(PrintFormat.t80.pageFormat.width));
    });

    test('سند برگشت وضعیت ابطال را هم چاپ می‌کند — بایت معتبر پس از ابطال',
        () async {
      // برگشت دیگر ثبت و ابطال می‌شود؛ چاپ سند ابطالی نباید کرش کند
      final db2 = await Db.instance();
      final rid = await SalesReturnRepo.create(
        ticketId: ticketId,
        invoiceId: salesInvoiceId,
        customerId: cId,
        customerName: customer.name,
        reason: 'برگشت برای تست ابطال',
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
      await SalesReturnRepo.cancel(rid, 'تست ابطال');
      final doc = await SalesReturnDoc.load(rid);
      final bytes = await ReturnPrintService.buildSalesBytes(
          doc: doc, format: PrintFormat.t58);
      expectPdf(bytes, 'sales_return cancelled / t58');
      // اثر معکوس ابطال: مانده فاکتور برگشته — صحت «اطلاعات غلط ممنوع»
      final inv = (await db2.query('invoices',
              where: 'id = ?', whereArgs: [salesInvoiceId], limit: 1))
          .first;
      expect(inv['returned'], 1500000,
          reason: 'برگشت فعال فقط همان تست چاپ اول');
      expect(inv['refunded'], 0);
    });
  });

  group('۲) رندر حرارتی قالب توکن‌محور', () {
    test('قالب intake پیش‌فرض — بلوک‌ها به ترتیب y و بایت معتبر', () async {
      final tpl = await PrintFormService.resolve('intake');
      expect(tpl, isNotNull);
      expect(tpl!.blocks, isNotEmpty);
      final bytes = await ThermalTemplateRender.build(
        t: tpl,
        data: {
          '{shop_name}': 'مرکز تعمیرات نمونه',
          '{code}': 'T-TEST-1',
          '{customer_name}': 'مشتری تست',
          '{pattern}': '2-5-9',
          '{total}': '۱٫۰۰۰',
        },
        items: [
          ['قطعه تست', '2', '500000', '1000000', 'قطعه'],
        ],
        format: PrintFormat.t58,
      );
      expectPdf(bytes, 'thermal intake t58');
    });
  });

  group('۳) فرم واقعی ثبت برگشت از فروش', () {
    testWidgets('انتخاب فاکتور → انتخاب قلم با سقف → ثبت → تراکنش کامل',
        (tester) async {
      AppSession.I.currentUser = AuthUser(
        id: 1,
        username: 'admin',
        displayName: 'مدیر',
        role: 'admin',
        isActive: true,
      );
      final db = await Db.instance();
      final cashBefore = ((await tester.runAsync(() => db.query('cashboxes',
                  where: 'id = ?', whereArgs: [cashId], limit: 1)))!
          .first['balance'] ?? 0) as int;
      final partQtyBefore = ((await tester.runAsync(() => db.query('parts',
                  where: 'id = ?', whereArgs: [partDisplayId], limit: 1)))!
          .first['qty'] ?? 0) as int;

      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: SalesReturnFormPage())));
      await tester.pump(const Duration(milliseconds: 200));

      // انتخاب فاکتور فروش مرجع — دیالوگ جستجو با I/O واقعی
      await tester.tap(find.text('انتخاب فاکتور'));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.byType(AlertDialog), findsOneWidget,
          reason: 'دیالوگ انتخاب فاکتور باز شد');
      await tester.tap(find.byType(ListTile).first);
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.textContaining('سقف برگشت'), findsWidgets,
          reason: 'اقلام فروخته‌شده با سقف ظاهر شد');

      // یک عدد از قلم اول (قطعه) برگشت — کنترل سقف
      await tester.tap(find.byIcon(Icons.add_circle_outline).first);
      await tester.pump(const Duration(milliseconds: 100));

      // بازگشت وجه نقدی — مبلغ ۱٫۰۰۰٫۰۰۰ از ۴٫۲۰۰٫۰۰۰ ارزش قلم + مقصد صندوق
      await tester.tap(find.text('بازگشت نقدی'));
      await tester.pump(const Duration(milliseconds: 100));
      // اولین TextFormField فیلد مبلغ است (دوم مربوط به فیلد تاریخ شمسی)
      await tester.enterText(find.byType(TextFormField).first, '1000000');

      // مقصد وجه — دیالوگ انتخاب صندوق (گارد: بازگشت نقدی بدون مقصد ثبت نمی‌شود)
      final destBtn = outlinedBtn('مقصد وجه');
      for (var i = 0; i < 6 && destBtn.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -260));
        await tester.pump(const Duration(milliseconds: 150));
      }
      await tester.tap(destBtn.first);
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.textContaining('مقصد بازگشت وجه'), findsOneWidget,
          reason: 'دیالوگ مقصد بازگشت وجه باز شد');
      await tester.tap(find.byType(DropdownButtonFormField<int>).first);
      await tester.pump(const Duration(milliseconds: 300));
      final cashName = (await tester.runAsync(() async =>
          (await db.query('cashboxes', limit: 1)).first['name']))!;
      await tester.tap(find.text('$cashName').last);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(filledBtn('تایید').first,
          warnIfMissed: true);
      await tester.pump(const Duration(milliseconds: 250));

      // ListView فرم children را تنبل می‌سازد — اسکرول تا ساخته‌شدن پایین فرم
      final btn = filledBtn('ثبت برگشت از فروش');
      final reasonField =
          find.widgetWithText(TextField, 'دلیل برگشت (الزامی)');
      for (var i = 0; i < 6 && btn.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -280));
        await tester.pump(const Duration(milliseconds: 150));
      }
      await centerAndTap(tester, btn);
      expect(find.text('دلیل برگشت الزامی است'), findsOneWidget,
          reason: 'گارد دلیل الزامی');

      await tester.ensureVisible(reasonField.first);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(reasonField.first, 'قطعه معیوب بود');
      expect(find.text('قطعه معیوب بود'), findsOneWidget,
          reason: 'متن دلیل در فیلد نشست');
      await centerAndTap(tester, btn);
      // صبر تا تکمیل تراکنش کامل (poll تا آخرین اثر — returned فاکتور)
      // برگشت فیکسچر گروه ۱ (دستمزد ۱٫۵M اعتباری) هم روی فاکتور است
      Map<String, Object?> inv = {};
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 20));
        inv = (await tester.runAsync(() => db.query('invoices',
                where: 'id = ?', whereArgs: [salesInvoiceId], limit: 1)))!
            .first;
        if ((inv['returned'] ?? 0) == 1500000 + 4200000) break;
      }

      // فرم با نتیجه بسته شد — تراکنش کامل انبار/صندوق/فاکتور
      final rows = (await tester.runAsync(
              () => db.query('sales_returns',
                  where: 'reason = ?',
                  whereArgs: ['قطعه معیوب بود'])))!;
      expect(rows.length, 1,
          reason: 'سند برگشت فرم واقعی دقیقاً یک‌بار ثبت شد');
      final last = rows.first;
      expect(last['reason'], 'قطعه معیوب بود');
      expect(last['refund_kind'], 'cash');
      expect(last['refund_amount'], 1000000);
      // انبار: یک دیسپلی برگشت (قانون همگام‌سازی انبار)
      final partQtyAfter = ((await tester.runAsync(() => db.query('parts',
                  where: 'id = ?', whereArgs: [partDisplayId], limit: 1)))!
          .first['qty'] ?? 0) as int;
      expect(partQtyAfter, partQtyBefore + 1);
      // صندوق: خروج ۱٫۰۰۰٫۰۰۰
      final cashAfter = ((await tester.runAsync(() => db.query('cashboxes',
                  where: 'id = ?', whereArgs: [cashId], limit: 1)))!
          .first['balance'] ?? 0) as int;
      expect(cashAfter, cashBefore - 1000000);
      // فاکتور مرجع: returned مجموع (فیکسچر گروه ۱: ۱٫۵M + فرم: ۴٫۲M) + refunded ۱٫۰۰۰٫۰۰۰
      expect(inv['returned'], 1500000 + 4200000);
      expect(inv['refunded'], 1000000);
    });
  });

  group('۴) فرم واقعی ثبت برگشت از خرید', () {
    testWidgets('انتخاب فاکتور خرید → برگشت اعتباری → تراکنش کامل',
        (tester) async {
      AppSession.I.currentUser = AuthUser(
        id: 1,
        username: 'admin',
        displayName: 'مدیر',
        role: 'admin',
        isActive: true,
      );
      final db = await Db.instance();
      final vendorBefore = await tester
          .runAsync(() => AccountingRepo.personBalance('supplier', vId));

      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: PurchaseReturnFormPage())));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.text('انتخاب فاکتور'));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.tap(find.textContaining('PUR-V4F-1'));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.textContaining('لمس Galaxy S24'), findsWidgets,
          reason: 'اقلام خریداری‌شده ظاهر شد');

      // دو عدد از قلم اول
      await tester.tap(find.byIcon(Icons.add_circle_outline).first);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byIcon(Icons.add_circle_outline).first);
      await tester.pump(const Duration(milliseconds: 100));

      // اعتباری — پیش‌فرض؛ فقط دلیل (ListView تنبل — اسکرول تا ساختن پایین)
      final btn = filledBtn('ثبت برگشت از خرید');
      for (var i = 0; i < 6 && btn.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -280));
        await tester.pump(const Duration(milliseconds: 150));
      }
      await tester.ensureVisible(btn.first);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 300));
      final reasonField =
          find.widgetWithText(TextField, 'دلیل برگشت (الزامی)');
      await tester.enterText(reasonField.first, 'لمس ایراد فنی داشت');
      await tester.tap(btn.first);
      // صبر تا تکمیل تراکنش کامل — poll تا returned فاکتور خرید
      Map<String, Object?> inv = {};
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 20));
        inv = (await tester.runAsync(() => db.query('purchase_invoices',
                where: 'id = ?',
                whereArgs: [purchaseInvoiceId],
                limit: 1)))!
            .first;
        if ((inv['returned'] ?? 0) == 1600000 + 120000) break;
      }

      final rows = (await tester.runAsync(
              () => db.query('purchase_returns',
                  where: 'reason = ?',
                  whereArgs: ['لمس ایراد فنی داشت'])))!;
      expect(rows.length, 1,
          reason: 'سند برگشت جدید از فرم واقعی ثبت شد');
      expect(rows.first['goods_amount'], 1600000);
      expect(rows.first['refund_kind'], 'credit');
      expect(rows.first['refund_amount'], 0);
      // انبار: ۲ عدد خارج شد
      final moves = (await tester.runAsync(() => db.query('inventory_moves',
              where: "ref_kind='purchase_return' AND ref_id=?",
              whereArgs: [rows.first['id']])))!;
      expect(moves.length, 1);
      expect(moves.first['qty'], 2);
      // دفتر فروشنده: بدهکار ۱٫۶M — کاهش بدهی ما به اندازه ارزش اقلام برگشتی
      final vendorAfter = await tester
          .runAsync(() => AccountingRepo.personBalance('supplier', vId));
      expect(vendorAfter, (vendorBefore ?? 0) + 1600000,
          reason: 'بدهکار فروشنده = کاهش بدهی ما (بستانکار ۱٫۶M کم می‌شود)');
      // فاکتور خرید: returned مجموع دو برگشت (فیکسچر فاز چاپ + فرم واقعی)
      expect(inv['returned'], 1600000 + 120000,
          reason: 'برگشت فیکسچر گروه ۱ (کابل ۱۲۰٫۰۰۰) + برگشت فرم (لمس ۱٫۶M)');
    });
  });

  group('۵) سربرگ‌های برگشت در صفحه فاکتورها', () {
    testWidgets('۷ سربرگ + لیست سندهای برگشت + دکمه ثبت بدون کرش',
        (tester) async {
      AppSession.I.currentUser = AuthUser(
        id: 1,
        username: 'admin',
        displayName: 'مدیر',
        role: 'admin',
        isActive: true,
      );
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: InvoicesPage())));
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 20));
      }

      for (final tab in [
        'پیش‌فاکتورها',
        'فاکتورها',
        'خرید تسویه‌نشده',
        'خرید تسویه‌شده',
        'برگشت از فروش',
        'برگشت از خرید',
        'ابطال‌شده‌ها',
      ]) {
        expect(find.widgetWithText(Tab, tab), findsOneWidget,
            reason: 'سربرگ $tab');
      }

      // سربرگ‌ها روی TabBar اسکرول‌پذیر — ابتدا مرئی، سپس تپ
      final tabSales = find.widgetWithText(Tab, 'برگشت از فروش');
      await tester.ensureVisible(tabSales);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(tabSales);
      await tester.pump(const Duration(milliseconds: 400));
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(outlinedBtn('ثبت برگشت از فروش'), findsOneWidget);
      // سند برگشتِ ثبت‌شده در گروه ۳ در لیست دیده می‌شود
      expect(find.textContaining('قطعه معیوب بود'), findsWidgets);

      final tabPurchase = find.widgetWithText(Tab, 'برگشت از خرید');
      await tester.ensureVisible(tabPurchase);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(tabPurchase);
      await tester.pump(const Duration(milliseconds: 400));
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(outlinedBtn('ثبت برگشت از خرید'), findsOneWidget);
      expect(find.textContaining('لمس ایراد فنی داشت'), findsWidgets);
    });
  });

  group('۶) لوله عمومی چاپ DocPrintService', () {
    testWidgets('دیالوگ «قالب و مقصد چاپ» باز می‌شود؛ لغو = بدون چاپ',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (ctx) => Center(
            child: FilledButton(
              onPressed: () async {
                final ok = await DocPrintService.printDoc(
                  ctx,
                  docKey: 'intake_receipt',
                  docLabel: 'رسید پذیرش',
                  suggestedName: 'test',
                  build: (_, __) async =>
                      DocPrintResult(bytes: Uint8List.fromList([1])),
                );
              },
              child: const Text('چاپ تست'),
            ),
          )),
        ),
      ));
      // دیالوگ بعد از خواندن آخرین انتخاب از تنظیمات (I/O واقعی) ظاهر می‌شود
      await tester.tap(find.text('چاپ تست'));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 250)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.textContaining('قالب و مقصد را انتخاب کنید'), findsOneWidget);
      // چهار فرمت — برچسب دقیق فرمت‌ها
      expect(find.text(PrintFormat.a4.label), findsOneWidget);
      expect(find.text(PrintFormat.a5.label), findsOneWidget);
      expect(find.text(PrintFormat.t58.label), findsOneWidget);
      expect(find.text(PrintFormat.t80.label), findsOneWidget);

      await tester.tap(find.text('لغو'));
      // خروج دیالوگ با انیمیشن — چند پمپ تا حذف کامل روت
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('قالب و مقصد'), findsNothing);
    });

    test('PrintTargets به‌خاطرسپاری — انتخاب سند برگشت مستقل از رسید پذیرش',
        () async {
      await PrintTargets.remember('sales_return', PrintFormat.t80);
      await PrintTargets.remember('intake_receipt', PrintFormat.a4);
      expect(await PrintTargets.last('sales_return'), PrintFormat.t80);
      expect(await PrintTargets.last('intake_receipt'), PrintFormat.a4);
      expect(await PrintTargets.last('purchase_return'), isNull);
    });
  });
}
