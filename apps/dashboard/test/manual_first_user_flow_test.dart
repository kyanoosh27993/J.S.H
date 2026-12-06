/// سناریوی «کاربر اول» — نسخه ۲.۵.۱ (درخواست صاحب برنامه)
/// از نصب اولیه تا چاپ: اطلاعات فروشگاه (لوگو/مهر/امضا/آدرس/تلفن) از مسیر
/// برنامه ثبت می‌شود، لوازم همراه در تنظیمات با «شارژر» تکمیل می‌شود،
/// یک ثبت پذیرش واقعی از خود فرم پذیرش برنامه انجام می‌شود:
///   پترن ۹ نقطه‌ای + فقط اقلام درب پشت/باتری/شارژر + موضوع خرابی LCD
///   + عکس ضمیمه + برآورد ۱۰ میلیون + بیعانه ۲ میلیون + بدون تاریخ تحویل
/// سپس اقلام انبار با قیمت فروش/بهای تمام‌شده/تخفیف به سفارش اضافه و
/// پیش‌فاکتور/فاکتور قطعی/فاکتور خرید/رسید تحویل/تعهد مشتری/برگشت‌ها ثبت و
/// همه در ۳ فرمت A4/A5/حرارتی به‌صورت PDF + اکسل از کدهای چاپ برنامه تولید و
/// در JSH_OUT_DIR ذخیره می‌شود (در CI بدون این متغیر بی‌کار است).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/repos_returns.dart';
import 'package:jsh_service_dashboard/core/services/attach_service.dart';
import 'package:jsh_service_dashboard/core/services/print_form_service.dart';
import 'package:jsh_service_dashboard/core/services/print_targets.dart';
import 'package:jsh_service_dashboard/core/services/receipt_print_service.dart';
import 'package:jsh_service_dashboard/core/services/return_print_service.dart';
import 'package:jsh_service_dashboard/core/services/shop_settings_service.dart';
import 'package:jsh_service_dashboard/core/services/thermal_template_render.dart';
import 'package:jsh_service_dashboard/core/services/xlsx_export_service.dart';
import 'package:jsh_service_dashboard/core/utils.dart';
import 'package:jsh_service_dashboard/features/intake/intake.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

Ticket? gTicket;
Customer? gCustomer;
Device? gDevice;
Map<String, Object?>? gPreInv;
Map<String, Object?>? gFinalInv;
Map<String, Object?>? gPurchaseInv;
SalesReturnDoc? gSalesReturn;
int gVendorId = 0;

void main() {
  final outDir = Platform.environment['JSH_OUT_DIR'] ?? '';
  if (outDir.isEmpty) {
    test('سناریوی کاربر اول غیرفعال (بدون JSH_OUT_DIR)', () {
      expect(true, isTrue);
    });
    return;
  }

  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_first_user');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();

    // ── ۱) اطلاعات فروشگاه — همان کلیدهایی که صفحه تنظیمات می‌نویسد ──
    await SettingsRepo.set('name', 'مرکز تعمیرات موبایل «نمونه»');
    await SettingsRepo.set('phone', '021-88776655');
    await SettingsRepo.set('mobile', '0912 345 6789');
    await SettingsRepo.set(
        'address', 'تهران، خیابان ولی‌عصر، مجتمع کامپیوتر پایتخت، طبقه ۲، پلاک ۲۰۴');
    await SettingsRepo.set('shop_ein', '140055667788');

    // ── ۲) تصاویر فروشگاه — همان مسیر pickAndSave (کپی + ثبت مسیر در تنظیمات) ──
    final docs = await PathProviderPlatform.instance!
        .getApplicationDocumentsPath();
    final imgDir = Directory('$docs/JSH_images');
    await imgDir.create(recursive: true);
    for (final e in ShopImage.values) {
      final ext = e == ShopImage.signature ? '.png' : '.png';
      final fixture = File(
          'test/fixtures/shop_images/${switch (e) {
            ShopImage.logo => 'logo',
            ShopImage.stamp => 'stamp',
            ShopImage.signature => 'signature',
          }}$ext');
      final target = '${imgDir.path}/${e.settingKey}$ext';
      await fixture.copy(target);
      await SettingsRepo.set(e.settingKey, target);
      expect(await ShopSettingsService.bytesOf(e), isNotNull,
          reason: 'تصویر ${e.labelFa} باید ثبت شده باشد');
    }

    // ── ۳) لوازم همراه در تنظیمات — با افزودن «شارژر» (درخواست صاحب برنامه) ──
    await ShopSettingsService.saveAccessories(
        ['درب پشت', 'باتری', 'مموری', 'سیم کارت', 'شارژر']);
    final acc = await ShopSettingsService.loadAccessories();
    expect(acc, contains('شارژر'));
    expect(acc, contains('درب پشت'));
    expect(acc, contains('باتری'));

    // ── ۴) فروشنده فرضی (CRM خرید) ──
    final db = await Db.instance();
    gVendorId = await db.insert('vendors', {
      'name': 'پخش قطعات «الکترونیک برتر»',
      'created_at': DateTime.now().toIso8601String(),
    });
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  Future<void> dismissAlert(WidgetTester tester) async {
    for (var w = 0; w < 14; w++) {
      if (find.text('پذیرش ثبت شد').evaluate().isNotEmpty ||
          find.text('موارد ناقص').evaluate().isNotEmpty ||
          find.textContaining('RCP-').evaluate().isNotEmpty) {
        break;
      }
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump(const Duration(milliseconds: 60));
    }
    for (var d = 0; d < 5; d++) {
      final ok = find.text('تایید').evaluate().isNotEmpty;
      final bad = find.text('خب').evaluate().isNotEmpty;
      final noPhoto = find.text('بدون عکس').evaluate().isNotEmpty;
      if (!ok && !bad && !noPhoto) break;
      await tester.tap(
          noPhoto ? find.text('بدون عکس').first : (ok ? find.text('تایید').first : find.text('خب').first));
      await tester.pump(const Duration(milliseconds: 380));
    }
  }

  Future<bool> reveal(WidgetTester tester, Finder f) async {
    for (var k = 0; k < 34; k++) {
      if (f.evaluate().isNotEmpty) return true;
      await tester.drag(find.byType(ListView).first, const Offset(0, -180));
      await tester.pump(const Duration(milliseconds: 80));
    }
    if (f.evaluate().isEmpty) {
      final texts = <String>[];
      for (final el in find.byType(Text).evaluate()) {
        final w = el.widget as Text;
        if (w.data != null && w.data!.trim().isNotEmpty) texts.add(w.data!);
      }
      fail('Finder یافت نشد — متن‌های موجود: ${texts.take(60).join(' | ')}');
    }
    return true;
  }

  /// صبر واقعی برای بارگذاری غیرهم‌زمان صفحه (FakeAsync + I/O واقعی)
  Future<void> waitFor(WidgetTester tester, Finder f,
      {int maxMs = 8000}) async {
    for (var k = 0; k < maxMs / 200; k++) {
      if (f.evaluate().isNotEmpty) return;
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> fill(WidgetTester tester, String label, String value) async {
    final f = find.widgetWithText(TextField, label);
    await reveal(tester, f);
    await tester.enterText(f, value);
    await tester.pump(const Duration(milliseconds: 120));
  }

  /// اسکرول امن تا مرکز هدف داخل بوم شود، سپس تپ — با مقاوم‌سازی در برابر
  /// بازسازی فرم حین بارگذاری غیرهم‌زمان (ریست اسکرول لیست)
  Future<void> tapHere(WidgetTester tester, Finder f,
      {bool warnIfMissed = true}) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      if (f.evaluate().isEmpty) await reveal(tester, f);
      if (f.evaluate().isEmpty) continue;
      await tester.pump(const Duration(milliseconds: 300));
      if (f.evaluate().isEmpty) continue;
      var ok = false;
      var safe = 0;
      while (safe < 6) {
        if (f.evaluate().isEmpty) break;
        final rect = tester.getRect(f.first);
        if (rect.bottom < 860 && rect.top > 20) {
          ok = true;
          break;
        }
        await tester.drag(find.byType(ListView).first, const Offset(0, -140));
        await tester.pump(const Duration(milliseconds: 320));
        safe++;
      }
      if (f.evaluate().isEmpty) continue;
      if (!ok) {
        // آخرین تلاش — اسکرول نرم تا انتهای لیست و تپ با هشدار خاموش
        await tester.drag(find.byType(ListView).first, const Offset(0, -260));
        await tester.pump(const Duration(milliseconds: 400));
        if (f.evaluate().isEmpty) continue;
      }
      await tester.tap(f.first, warnIfMissed: warnIfMissed);
      await tester.pump(const Duration(milliseconds: 160));
      return;
    }
    fail('tapHere: هدف پس از ۳ تلاش یافت نشد');
  }

  testWidgets('ثبت پذیرش واقعی از فرم برنامه — سناریوی صاحب برنامه',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 980);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('fa', 'IR'),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      ),
      home: Scaffold(body: IntakePage()),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump(const Duration(milliseconds: 200));

    // صبر برای بارگذاری کامل تنظیمات/لوازم (با شارژر) و سکشن مشتری
    await waitFor(tester, find.text('شارژر'));
    await waitFor(tester, find.text('مشتری جدید'));

    // حالت «مشتری جدید» — سوییچ واقعی داخل ردیف
    final newCustRow = find.ancestor(
        of: find.text('مشتری جدید'), matching: find.byType(Row));
    await reveal(tester, newCustRow.first);
    final sw = find.descendant(
        of: newCustRow.first, matching: find.byType(Switch));
    await tester.tap(sw.first);
    await tester.pump(const Duration(milliseconds: 250));

    // داده مشتری فرضی (کدملی ۱۰ رقمی معتبر)
    await fill(tester, 'نام و نام خانوادگی *', 'آقای رضا محمدی');
    await fill(tester, 'کد ملی (۱۰ رقم) / شناسه ملی شرکت (۱۱ رقم)', '0012345678');
    await fill(tester, 'تلفن همراه', '0935 111 2233');

    // دستگاه + عیب
    await fill(tester, 'مدل دستگاه *', 'Samsung Galaxy S21');
    await fill(tester, 'شماره سریال / IMEI', '356789102345678');
    await fill(tester, 'عیب دستگاه اعلامی *', 'خرابی LCD — نمایشگر تصویر نمی‌دهد');
    await fill(tester, 'وضعیت ظاهری کالا', 'قاب سالم، خط و خش جزئی');

    // مبلغ برآوردی ۱۰ میلیون و بیعانه ۲ میلیون
    await fill(tester, 'قیمت احتمالی (تومان)', '10,000,000');
    await fill(tester, 'بیعانه دریافتی (تومان)', '2,000,000');

    // فقط اقلام درب پشت + باتری + شارژر تیک بخورد
    for (final a in ['درب پشت', 'باتری', 'شارژر']) {
      final chip = find.widgetWithText(FilterChip, a);
      await tapHere(tester, chip);
    }

    // پترن ۹ نقطه‌ای — هر ۹ نقطه شبکه ۳×۳ به‌ترتیب (با تپ روی عدد نقطه)
    final patternCard = find.ancestor(
        of: find.textContaining('شکل قفل پترن دستگاه'),
        matching: find.byType(Card));
    await reveal(tester, patternCard.first);
    const faDigits = ['۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
    for (final dg in faDigits) {
      final dot = find.descendant(
          of: patternCard.first, matching: find.text(dg));
      await tester.tap(dot.first, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pump(const Duration(milliseconds: 150));
    // کنترل نمایش پترن روی خود فیلد
    final patDisplay = find.textContaining('→');
    if (patDisplay.evaluate().isEmpty) {
      // اگر تپ‌ها نخورد، یک‌بار با اسکرول امن تلاش می‌کنیم
      for (final dg in faDigits) {
        final dot = find.descendant(
            of: patternCard.first, matching: find.text(dg));
        await tapHere(tester, dot, warnIfMissed: false);
      }
    }

    // تایید اقرارنامه — تپ روی متن پاراگراف اقرارنامه
    final termsTile = find.textContaining('متن اقرارنامه فرم سپردن را تایید');
    await tapHere(tester, termsTile, warnIfMissed: false);

    // ثبت — بدون انتخاب تاریخ تحویل (بند ۱۰: بی‌تاریخ)
    final submit = find.text('ثبت پذیرش و صدور رسید');
    await tapHere(tester, submit);
    await dismissAlert(tester);

    // بازیابی سفارش ثبت‌شده — همه I/O داخل runAsync (FakeAsync)
    late Ticket t;
    await tester.runAsync(() async {
      final db = await Db.instance();
      final rows =
          await db.query('tickets', orderBy: 'id DESC', limit: 1);
      if (rows.isEmpty) {
        final texts = <String>[];
        for (final el in find.byType(Text).evaluate()) {
          final w = el.widget as Text;
          if (w.data != null && w.data!.trim().isNotEmpty) texts.add(w.data!);
        }
        fail('پذیرش ثبت نشد — پیام روی صفحه: ${texts.take(40).join(' | ')}');
      }
      t = (await TicketRepo.byId(rows.first['id'] as int))!;
      gTicket = t;
      gCustomer = await CustomerRepo.byId(t.customerId);
      gDevice = await DeviceRepo.byId(t.deviceId);
    });

    // راستی‌آزمایی سناریوی صاحب برنامه
    expect(t.dueUnknown, isTrue, reason: 'بدون تاریخ تحویل');
    expect(t.estimateAmount, 10000000);
    expect(t.depositAmount, 2000000);
    expect(t.defect, contains('LCD'));
    expect(t.accessories, containsAll(['درب پشت', 'باتری', 'شارژر']));
    expect(t.accessories.length, 3, reason: 'فقط سه قلم انتخاب شود');
    final patNums = t.lockPattern
        .split(RegExp(r'[,-]'))
        .where((e) => int.tryParse(e.trim()) != null)
        .length;
    expect(patNums, 9, reason: 'پترن ۹ نقطه‌ای: ${t.lockPattern}');

    // عکس ضمیمه — همان سرویس اتچ برنامه (بند ۱۹)
    final photo = File('test/fixtures/shop_images/ticket_photo.jpg');
    await tester.runAsync(() async {
      final err = await AttachService.attachBytes(
          t.id!, await photo.readAsBytes(), '.jpg',
          note: 'عکس وضعیت LCD هنگام پذیرش');
      expect(err, isNull, reason: 'اتچ عکس باید موفق باشد');
    });
  });

  test('چاپ و اکسل همه اسناد از کدهای چاپ برنامه — با داده ثبت‌شده',
      () async {
    expect(gTicket, isNotNull);
    final ticket = gTicket!;
    final customer = (await CustomerRepo.byId(ticket.customerId))!;
    final device = (await DeviceRepo.byId(ticket.deviceId))!;
    final shop = await SettingsRepo.all();
    final shopMeta = await ShopSettingsService.applyLetterhead(shop);
    final admin = await UserRepo.byUsernameRow('admin');
    final adminId = admin!['id'] as int;
    final db = await Db.instance();

    Future<void> save(String name, List<int> bytes) async {
      final f = File('$outDir/$name');
      await f.parent.create(recursive: true);
      await f.writeAsBytes(bytes, flush: true);
    }

    // ── اقلام انبار با قیمت فروش/بهای تمام‌شده/تخفیف (درخواست صاحب برنامه) ──
    final part1 = await db.insert('parts', {
      'name': 'دیسپلی اورجینال Galaxy S21',
      'buy_price': 6500000,
      'sell_price': 9500000,
    });
    await db.insert('inventory_moves', {
      'warehouse_id': await AccountingRepo.defaultCentralWarehouse(),
      'kind': 'in',
      'part_id': part1,
      'item_name': 'دیسپلی اورجینال Galaxy S21',
      'qty': 4,
      'cost_price': 6500000,
      'date': DateTime.now().toIso8601String(),
      'ref_kind': 'opening',
    });
    await db.update('parts', {'qty': 4}, where: 'id = ?', whereArgs: [part1]);

    await TicketItemRepo.insert(TicketItem(
      ticketId: ticket.id!,
      kind: 'part',
      partId: part1,
      description: 'دیسپلی اورجینال Galaxy S21',
      qty: 1,
      price: 9500000,
      type: 'piece',
    ));
    await TicketItemRepo.insert(TicketItem(
      ticketId: ticket.id!,
      kind: 'service',
      description: 'دستمزد تعویض دیسپلی با تست کامل لمس و رنگ',
      qty: 1,
      price: 2500000,
    ));
    // به‌روزرسانی پیش‌فاکتور/فاکتور با تخفیف ۵۰۰ هزار تومان مشتری
    final preId = await InvoiceRepo.createFromTicket(
        ticket: ticket, kind: InvoiceRepo.kindPre, discount: 500000);
    gPreInv = (await db.query('invoices',
        where: 'id = ?', whereArgs: [preId], limit: 1)).first;
    final finalId = await InvoiceRepo.createFromTicket(
        ticket: ticket, kind: InvoiceRepo.kindFinal, discount: 500000);
    // دریافت وجه تسویه (پیش‌نیاز برگشت نقدی — همان مسیر برنامه)
    final cashId = (await AccountingRepo.cashboxes()).first['id'] as int;
    await AccountingService.receiveFromCustomer(
      customerId: customer.id!,
      customerName: customer.name,
      amount: 11500000,
      source: 'cashbox',
      sourceId: cashId,
      fishNo: 'FISH-7701',
      date: DateTime.now(),
      ticketId: ticket.id!,
      invoiceId: finalId,
    );
    await db.update('invoices', {'paid': 11500000},
        where: 'id = ?', whereArgs: [finalId]);
    gFinalInv = (await db.query('invoices',
        where: 'id = ?', whereArgs: [finalId], limit: 1)).first;

    // ── فاکتور خرید واقعی از فروشنده ──
    final purId = await AccountingService.createPurchaseInvoice(
      number: 'PUR-1405-0777',
      vendorId: gVendorId,
      vendorName: 'پخش قطعات «الکترونیک برتر»',
      date: DateTime.now(),
      items: [
        {
          'name': 'دیسپلی اورجینال Galaxy S21',
          'qty': 4,
          'unitCost': 6500000,
          'partId': part1,
        },
        {'name': 'باتری اصلی Galaxy S21', 'qty': 2, 'unitCost': 1200000},
        {'name': 'شارژر اصلی ۲۵ وات', 'qty': 3, 'unitCost': 850000},
      ],
    );
    gPurchaseInv = (await db.query('purchase_invoices',
        where: 'id = ?', whereArgs: [purId], limit: 1)).first;

    // ── برگشت از فروش واقعی ──
    final ticketItems = await TicketItemRepo.byTicket(ticket.id!);
    final retId = await SalesReturnRepo.create(
      ticketId: ticket.id!,
      invoiceId: finalId,
      customerId: customer.id,
      customerName: customer.name,
      reason: 'دیسپلی در تست نهایی نشتی تصویر داشت — تعویض با قطعه سالم',
      date: DateTime.now(),
      refundKind: 'cash',
      refundAmount: 9500000,
      refundSource: 'cashbox',
      refundSourceId: cashId,
      fishNo: 'FISH-7702',
      items: [
        SalesReturnItemInput(
            ticketItemId: ticketItems.first.id,
            name: 'دیسپلی اورجینال Galaxy S21',
            qty: 1,
            price: 9500000),
      ],
      userId: adminId,
    );
    gSalesReturn = await SalesReturnDoc.load(retId);

    // ── برگشت از خرید واقعی (یک عدد شارژر معیوب به فروشنده) ──
    final purRetId = await PurchaseReturnRepo.create(
      invoiceId: purId,
      vendorId: gVendorId,
      vendorName: 'پخش قطعات «الکترونیک برتر»',
      reason: 'یک عدد شارژر ایراد فابریک خروجی داشت',
      date: DateTime.now(),
      refundKind: 'credit',
      refundAmount: 850000,
      items: [
        const PurchaseReturnItemInput(
            name: 'شارژر اصلی ۲۵ وات', qty: 1, price: 850000),
      ],
      userId: adminId,
    );
    final purRet = await PurchaseReturnDoc.load(purRetId);

    // ═══ تولید خروجی‌ها — دقیقاً از کدهای چاپ برنامه ═══
    final formats = PrintFormat.values;
    final items = await TicketItemRepo.byTicket(ticket.id!);
    final today = shamsiDate(DateTime.now());
    final excelMeta = <List<String>>[
      ['فروشگاه: ${shopMeta['name'] ?? ''}'],
      ['آدرس: ${shopMeta['address'] ?? ''}'],
      ['تلفن: ${shopMeta['phone'] ?? ''} — همراه: ${shopMeta['mobile'] ?? ''}'],
      ['شناسه ملی: ${await SettingsRepo.get('shop_ein', '')}'],
    ];

    // ۱ — رسید پذیرش (۴ فرمت + اکسل)
    {
      final rowsExcel = <List<String>>[
        for (final it in items)
          [
            it.description,
            '${it.qty}',
            '${it.price}',
            '${it.price * it.qty}',
          ],
      ];
      for (final f in formats) {
        final bytes = await ReceiptPrintService.buildBytes(
          shop: shop,
          ticket: ticket,
          customer: customer,
          device: device,
          items: items,
          format: f,
        );
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-',
            reason: 'رسید پذیرش ${f.key}');
        await save('01-intake-receipt-${f.key}.pdf', bytes);
      }
      await save(
          '01-intake-receipt.xlsx',
          XlsxExportService.build(
              'رسید پذیرش',
              ['شرح', 'تعداد', 'قیمت واحد (تومان)', 'جمع (تومان)'],
              [
                ...excelMeta,
                ['مشتری: ${customer.name} — تلفن: ${customer.phone}'],
                ['سفارش: ${ticket.code} — ${today}'],
                ['لوازم همراه: ${ticket.accessories.join('، ')}'],
                const [''],
                ...rowsExcel,
              ],
              sheetName: 'رسید پذیرش'));
    }

    // ۲ و ۳ — رسید تعهد مشتری + رسید تحویل کالا (توکن‌محور)
    for (final fk in ['intake_commitment', 'delivery']) {
      final slug =
          fk == 'intake_commitment' ? '02-commitment-form' : '03-delivery-form';
      final label = PrintFormService.forms[fk]!;
      final tpl = await PrintFormService.resolve(fk);
      final data = await PrintFormService.intakeData(
          ticket: ticket, customer: customer, device: device);
      for (final f in formats) {
        List<int> bytes;
        if (f == PrintFormat.a4 || f == PrintFormat.a5) {
          final path = await PrintFormService.buildForTicket(
              formKey: fk, ticket: ticket, customer: customer, device: device);
          bytes = await File(path).readAsBytes();
        } else {
          bytes = await ThermalTemplateRender.build(t: tpl!, data: data,
              format: f);
        }
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-',
            reason: '$label ${f.key}');
        await save('$slug-${f.key}.pdf', bytes);
      }
      await save(
          '$slug.xlsx',
          XlsxExportService.build(
              label,
              ['شرح', 'تعداد', 'قیمت واحد (تومان)', 'جمع (تومان)'],
              [
                ...excelMeta,
                ['مشتری: ${customer.name} — تلفن: ${customer.phone}'],
                ['سفارش: ${ticket.code} — ${today}'],
                ['لوازم همراه: ${ticket.accessories.join('، ')}'],
                const [''],
              ],
              sheetName: label));
    }

    // ۴ و ۵ — پیش‌فاکتور + فاکتور قطعی فروش (با اقلام انبار و تخفیف)
    final invRows = await PrintFormService.invoiceItemsRows(ticket.id!);
    for (final kind in [('invoice_pre', gPreInv!, '04-invoice-pre', 'پیش‌فاکتور فروش'),
        ('invoice_final', gFinalInv!, '05-invoice-final', 'فاکتور فروش')]) {
      final fk = kind.$1;
      final inv = kind.$2;
      final slug = kind.$3;
      final label = kind.$4;
      final tpl = await PrintFormService.resolve(fk);
      final data = await PrintFormService.invoiceData(
          inv: inv, ticket: ticket, customer: customer, device: device, shop: shop);
      for (final f in formats) {
        List<int> bytes;
        if (f == PrintFormat.a4 || f == PrintFormat.a5) {
          final path = await PrintFormService.build(
              t: tpl!, data: data, items: invRows, tableTitle: 'اقلام فاکتور');
          bytes = await File(path).readAsBytes();
        } else {
          bytes = await ThermalTemplateRender.build(
              t: tpl!, data: data, items: invRows, format: f);
        }
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-',
            reason: '$label ${f.key}');
        await save('$slug-${f.key}.pdf', bytes);
      }
      final disc = ((inv['discount'] ?? 0) as num).toInt();
      await save(
          '$slug.xlsx',
          XlsxExportService.build(
              label,
              ['شرح', 'تعداد', 'قیمت واحد (تومان)', 'جمع (تومان)'],
              [
                ...excelMeta,
                ['مشتری: ${customer.name} — تلفن: ${customer.phone}'],
                ['سند: ${inv['number']} — ${today}'],
                ['تخفیف مشتری: ${disc > 0 ? moneyToman(disc) : '—'}'],
                ['پرداخت‌شده: ${moneyToman(((inv['paid'] ?? 0) as num).toInt())}'],
                const [''],
                ...invRows,
              ],
              sheetName: label));
    }

    // ۶ — فاکتور خرید (با بهای تمام‌شده)
    {
      final tpl = await PrintFormService.resolve('purchase_invoice');
      final purRows = await AccountingRepo.purchaseItems(purId);
      final itemRows = PrintFormService.purchaseItemsRows(purRows);
      final data = await PrintFormService.purchaseData(
          inv: gPurchaseInv!, items: const [], shop: shop);
      for (final f in formats) {
        List<int> bytes;
        if (f == PrintFormat.a4 || f == PrintFormat.a5) {
          final path = await PrintFormService.build(
              t: tpl!, data: data, items: itemRows, tableTitle: 'اقلام خرید');
          bytes = await File(path).readAsBytes();
        } else {
          bytes = await ThermalTemplateRender.build(
              t: tpl!, data: data, items: itemRows, format: f);
        }
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-',
            reason: 'فاکتور خرید ${f.key}');
        await save('06-purchase-invoice-${f.key}.pdf', bytes);
      }
      await save(
          '06-purchase-invoice.xlsx',
          XlsxExportService.build(
              'فاکتور خرید',
              ['شرح', 'تعداد', 'قیمت واحد (تومان)', 'جمع (تومان)'],
              [
                ...excelMeta,
                ['فروشنده: ${gPurchaseInv!['vendor_name']}'],
                ['سند: ${gPurchaseInv!['number']} — ${today}'],
                const [''],
                ...itemRows,
              ],
              sheetName: 'فاکتور خرید'));
    }

    // ۷ — برگشت از فروش (۴ فرمت + اکسل)
    {
      final ret = gSalesReturn!;
      final retRows = <List<String>>[
        for (final it in ret.items)
          [
            '${it['name']}',
            '${it['qty']}',
            '${((it['price'] ?? 0) as num).toInt()}',
            '${((it['price'] ?? 0) as num).toInt() * ((it['qty'] ?? 0) as num).toInt()}',
          ],
      ];
      for (final f in formats) {
        final bytes = await ReturnPrintService.buildSalesBytes(doc: ret,
            format: f);
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-',
            reason: 'برگشت از فروش ${f.key}');
        await save('07-sales-return-${f.key}.pdf', bytes);
      }
      await save(
          '07-sales-return.xlsx',
          XlsxExportService.build(
              'برگشت از فروش',
              ['شرح', 'تعداد', 'قیمت واحد (تومان)', 'جمع (تومان)'],
              [
                ...excelMeta,
                ['مشتری: ${customer.name}'],
                ['سند: ${ret.row['number']} — ${today}'],
                ['دلیل: ${ret.row['reason']}'],
                const [''],
                ...retRows,
              ],
              sheetName: 'برگشت از فروش'));
    }

    // ۸ — برگشت از خرید (۴ فرمت + اکسل)
    {
      final retRows = <List<String>>[
        for (final it in purRet.items)
          [
            '${it['name']}',
            '${it['qty']}',
            '${((it['price'] ?? 0) as num).toInt()}',
            '${((it['price'] ?? 0) as num).toInt() * ((it['qty'] ?? 0) as num).toInt()}',
          ],
      ];
      for (final f in formats) {
        final bytes =
            await ReturnPrintService.buildPurchaseBytes(doc: purRet,
                format: f);
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-',
            reason: 'برگشت از خرید ${f.key}');
        await save('08-purchase-return-${f.key}.pdf', bytes);
      }
      await save(
          '08-purchase-return.xlsx',
          XlsxExportService.build(
              'برگشت از خرید',
              ['شرح', 'تعداد', 'قیمت واحد (تومان)', 'جمع (تومان)'],
              [
                ...excelMeta,
                ['فروشنده: ${purRet.row['vendor_name']}'],
                ['سند: ${purRet.row['number']} — $today'],
                ['دلیل: ${purRet.row['reason']}'],
                const [''],
                ...retRows,
              ],
              sheetName: 'برگشت از خرید'));
    }

    final files = Directory(outDir).listSync().length;
    expect(files, greaterThanOrEqualTo(35),
        reason: 'PDF ها و اکسل‌های هر ۸ سند باید ساخته شده باشند');
  });
}
