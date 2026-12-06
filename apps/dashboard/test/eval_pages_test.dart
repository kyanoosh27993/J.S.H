/// ارزیابی QA — فازهای E-3 (ورود)، E-6..E-10 (پیمایش صفحات) و تحویل ۳ فرم خروجی
///
/// بخش ۱: جریان واقعی ورود admin/admin از فرم LoginPage برنامه
/// بخش ۲: اسکرین‌شات واقعی (رندر موتور Flutter) از ۱۴ صفحه‌ی هنوز پوشش‌نشده
/// بخش ۳: تولید ۳ فرم خروجی واقعی PDF — رسید پذیرش ۳برگی A5، پیش‌فاکتور، فاکتور قطعی
@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/constants.dart';
import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/pdf_service.dart';
import 'package:jsh_service_dashboard/core/services/print_form_service.dart';
import 'package:jsh_service_dashboard/core/theme/theme_config.dart';
import 'package:jsh_service_dashboard/core/utils.dart';
import 'package:jsh_service_dashboard/features/accounting/cash_ops_page.dart';
import 'package:jsh_service_dashboard/features/accounting/definitions_page.dart';
import 'package:jsh_service_dashboard/features/accounting/purchase_page.dart';
import 'package:jsh_service_dashboard/features/accounting/reports_page.dart';
import 'package:jsh_service_dashboard/features/accounting/warehouse_reports_page.dart';
import 'package:jsh_service_dashboard/features/cashbox/cashbox_page.dart';
import 'package:jsh_service_dashboard/features/intake/intake.dart';
import 'package:jsh_service_dashboard/features/invoices/invoices.dart';
import 'package:jsh_service_dashboard/features/mobile_link/mobile_link_page.dart';
import 'package:jsh_service_dashboard/features/orders/orders_page.dart';
import 'package:jsh_service_dashboard/features/settings/settings.dart';
import 'package:jsh_service_dashboard/features/users/login_page.dart';
import 'package:jsh_service_dashboard/features/users/users_page.dart';
import 'package:jsh_service_dashboard/features/warranty/warranty_page.dart';

import 'tolerant_golden_comparator.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

Future<void> _loadPersianFont() async {
  final regular = await rootBundle.load('assets/fonts/Vazirmatn-Regular.ttf');
  final bold = await rootBundle.load('assets/fonts/Vazirmatn-Bold.ttf');
  final loader = FontLoader('Vazirmatn')
    ..addFont(Future.value(regular))
    ..addFont(Future.value(bold));
  await loader.load();
}

/// داده واقعی: ۴ مشتری/سفارش + اقلام + پرداخت + پیش‌فاکتور و فاکتور قطعی
Future<Ticket> _seedOne(
    String name, String model, String defect, String target) async {
  final c = Customer(name: name, phone: '09131234500', nationalId: '1234567890');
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

Future<void> _pumpUntilReal(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
}

Widget _wrap(Widget child, ThemeConfig cfg) => MaterialApp(
      title: 'JSH',
      debugShowCheckedModeBanner: false,
      locale: const Locale('fa', 'IR'),
      theme: AppTheme.build(cfg),
      builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(
        appBar: AppBar(title: const Text('JSH Service Dashboard')),
        body: child,
      ),
    );

Future<void> _goldenPage(
  WidgetTester tester,
  String name,
  Widget Function() make,
) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final cfg = ThemeConfig.notifier.value
      .copyWith(preset: 'darkGlass')
    ..animations = false;
  ThemeConfig.notifier.value = cfg;
  await tester.pumpWidget(
    ScrollConfiguration(
      behavior:
          const MaterialScrollBehavior().copyWith(scrollbars: false),
      child: _wrap(make(), cfg),
    ),
  );
  await _pumpUntilReal(tester);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(seconds: 1));
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('../../../docs/testing/screenshots/eval_page_$name.png'),
  );
}

/// نگه‌داشتن خروجی واقعی در مخزن برای تحویل به صاحب برنامه
Future<void> _keep(String src, String name) async {
  final dir = Directory('../../docs/testing/pdf');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  await File(src).copy('${dir.path}/$name');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late Ticket deliveredTicket;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_eval_pages');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    await _loadPersianFont();
    goldenFileComparator = TolerantLocalFileComparator(
        (goldenFileComparator as LocalFileComparator)
            .basedir
            .resolve('golden_anchor_test.dart'));
    // داده‌ی واقعی از مخازن برنامه
    await _seedOne('علی رضایی', 'iPhone 13', 'تصویر نمی‌آید', TicketStatus.intake);
    await _seedOne(
        'مهدی نیکو', 'PS5', 'روشن نمی‌شود', TicketStatus.repairing);
    deliveredTicket = await _seedOne(
        'زهرا محمدی', 'لپ‌تاپ Lenovo', 'باتری نگه نمی‌دارد',
        TicketStatus.delivered);
    // پیش‌فاکتور + فاکتور قطعی روی سفارش تحویل‌شده (جریان واقعی فاکتورسازی)
    await InvoiceRepo.createFromTicket(ticket: deliveredTicket, kind: InvoiceRepo.kindPre);
    await InvoiceRepo.createFromTicket(ticket: deliveredTicket, kind: InvoiceRepo.kindFinal);
  });

  tearDownAll(() async {
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  // ── بخش ۱: ورود واقعی admin/admin از فرم برنامه (E-3) ──
  testWidgets('E-3 — ورود واقعی با admin/admin از LoginPage برنامه',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    var logged = false;
    final cfg = ThemeConfig.notifier.value.copyWith(preset: 'darkGlass')
      ..animations = false;
    ThemeConfig.notifier.value = cfg;
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('fa', 'IR'),
      theme: AppTheme.build(cfg),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: LoginPage(
          session: AppSession.I, onLoggedIn: () => logged = true),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // فرم از قبل با admin/admin پر است (بند ۸) — کاربر فقط دکمه ورود می‌زند
    expect(find.widgetWithText(TextField, 'نام کاربری'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'رمز عبور'), findsOneWidget);
    final userField =
        tester.widget<TextField>(find.widgetWithText(TextField, 'نام کاربری'));
    expect(userField.controller!.text, 'admin');

    await tester.tap(find.byWidgetPredicate((w) => w is FilledButton).first);
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      await tester.pump(const Duration(milliseconds: 40));
    }
    // v3.5 — تغییر رمز اجباری پس از ورود با رمز پیش‌فرض (فاز ۱ Commercial 3.0):
    // کاربر واقعی باید رمز جدید بگذارد تا ادامه دهد — تست هم همان مسیر را می‌رود
    final dlgTitle = find.text('تغییر رمز اجباری');
    if (dlgTitle.evaluate().isNotEmpty) {
      final p1 = find.widgetWithText(TextField, 'رمز جدید (حداقل ۶ نویسه)');
      final p2 = find.widgetWithText(TextField, 'تکرار رمز جدید');
      await tester.enterText(p1, 'admin123');
      await tester.enterText(p2, 'admin123');
      await tester.tap(find.text('تغییر رمز و ادامه'));
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 120));
        });
        await tester.pump(const Duration(milliseconds: 40));
      }
    }
    expect(logged, isTrue, reason: 'ورود admin/admin باید موفق شود');
    final u = AppSession.I.currentUser;
    expect(u, isNotNull);
    expect(u!.username, 'admin');
    print('LOGIN-OK: ${u.username} role=${u.roleLabelFa}');
  });

  // ── بخش ۲: اسکرین‌شات واقعی صفحات (E-6..E-10) ──
  final pages = <(String, Widget Function())>[
    ('intake', IntakePage.new),
    ('orders', OrdersPage.new),
    ('invoices', InvoicesPage.new),
    ('cashbox', CashboxPage.new),
    ('warranty', WarrantyPage.new),
    ('users', UsersPage.new),
    ('settings', SettingsPage.new),
    ('purchase', PurchasePage.new),
    ('warehouse_reports', WarehouseReportsPage.new),
    ('ledger', LedgerPage.new),
    ('debtors', DebtorsPage.new),
    ('pnl', PnlPage.new),
    ('cash_ops', CashOpsPage.new),
    ('definitions', DefinitionsPage.new),
    ('mobile_link', MobileLinkPage.new),
  ];
  for (final (name, make) in pages) {
    testWidgets('E — صفحه $name رندر و ثبت می‌شود', (tester) async {
      await _goldenPage(tester, name, make);
    });
  }

  // ── بخش ۳: سه فرم خروجی واقعی PDF (E-10) ──
  test('E-10 — تولید ۳ فرم خروجی واقعی (رسید پذیرش A5/رسید سپردن/رسید تحویل)',
      () async {
    final customer = (await CustomerRepo.search(''))!.first;
    final device = (await DeviceRepo.byId(deliveredTicket.deviceId))!;
    final shop = {
      'shop_name': 'آورین سگال بی همتا',
      'shop_address': 'کرمان، رفسنجان، بلوار طالقانی نبش کوچه ۵۶ و ۵۸',
      'shop_phone': '09130356250',
      'shop_email': 'avrinsegal@gmail.com',
    };

    // ۱) رسید پذیرش ۳برگی A5 — همان مسیر ثبت پذیرش برنامه
    final receiptPath = await PdfService.buildIntakeReceipt(
      shop: shop,
      ticket: deliveredTicket,
      customer: customer,
      device: device,
      signatureBytes: Uint8List(0),
    );
    expect(File(receiptPath).existsSync(), isTrue, reason: 'رسید پذیرش');
    print('PDF-1 رسید پذیرش: $receiptPath');
    await _keep(receiptPath, 'form1_receipt_a5.pdf');

    // ۲) رسید سپردن (فرم ۱ ورد) و ۳) رسید تحویل (فرم ۳ ورد) — همان مسیر
    // منوی چاپ سفارش (PrintFormService.buildForTicket — v0.14.3)
    final depositPath = await PrintFormService.buildForTicket(
        formKey: 'intake',
        ticket: deliveredTicket,
        customer: customer,
        device: device,
        shop: shop);
    expect(File(depositPath).existsSync(), isTrue, reason: 'رسید سپردن');
    print('PDF-2 رسید سپردن: $depositPath');
    await _keep(depositPath, 'form2_deposit_receipt.pdf');

    final deliveryPath = await PrintFormService.buildForTicket(
        formKey: 'delivery',
        ticket: deliveredTicket,
        customer: customer,
        device: device,
        shop: shop);
    expect(File(deliveryPath).existsSync(), isTrue, reason: 'رسید تحویل');
    print('PDF-3 رسید تحویل: $deliveryPath');
    await _keep(deliveryPath, 'form3_delivery_receipt.pdf');
  }, timeout: const Timeout(Duration(minutes: 2)));
}
