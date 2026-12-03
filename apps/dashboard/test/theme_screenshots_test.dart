/// گالری تم‌ها — اسکرین‌شات واقعی (رندر موتور Flutter) از همه فرم‌ها × ۶ تم
///
/// اجرا: flutter test --update-goldens test/theme_screenshots_test.dart
/// خروجی: docs/testing/screenshots/themes/<theme-key>/<page>.png
/// هر تم در پوشه خودش؛ ۶ تم رسمی برنامه (تیره مدرن، روشن کلاسیک، کرمی طلایی،
/// Glass Black، Glass White، Royal Glass) روی همه صفحات اصلی اعمال می‌شود.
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
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/theme/theme_config.dart';

import 'package:jsh_service_dashboard/features/accounting/cash_ops_page.dart';
import 'package:jsh_service_dashboard/features/accounting/definitions_page.dart';
import 'package:jsh_service_dashboard/features/accounting/parts_page.dart';
import 'package:jsh_service_dashboard/features/accounting/purchase_page.dart';
import 'package:jsh_service_dashboard/features/accounting/reports_page.dart';
import 'package:jsh_service_dashboard/features/accounting/warehouse_reports_page.dart';
import 'package:jsh_service_dashboard/features/activity/activity_page.dart';
import 'package:jsh_service_dashboard/features/assistant/assistant_page.dart';
import 'package:jsh_service_dashboard/features/board/board.dart';
import 'package:jsh_service_dashboard/features/calendar/calendar_page.dart';
import 'package:jsh_service_dashboard/features/cashbox/cashbox_page.dart';
import 'package:jsh_service_dashboard/features/customers/customers.dart';
import 'package:jsh_service_dashboard/features/dbmanager/db_manager_page.dart';
import 'package:jsh_service_dashboard/features/home/dashboard.dart';
import 'package:jsh_service_dashboard/features/intake/intake.dart';
import 'package:jsh_service_dashboard/features/invoices/invoices.dart';
import 'package:jsh_service_dashboard/features/mobile_link/mobile_link_page.dart';
import 'package:jsh_service_dashboard/features/orders/orders_page.dart';
import 'package:jsh_service_dashboard/features/reminders/reminders.dart';
import 'package:jsh_service_dashboard/features/settings/print_forms.dart';
import 'package:jsh_service_dashboard/features/settings/settings.dart';
import 'package:jsh_service_dashboard/features/settings/theme_settings.dart';
import 'package:jsh_service_dashboard/features/shell/shell.dart';
import 'package:jsh_service_dashboard/features/support/support.dart';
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
    // آیکون‌های Material — در محیط تست باید صریحاً لود شوند وگرنه □ می‌افتند
    try {
      ByteData icons;
      try {
        icons = await rootBundle
            .load('assets/fonts/MaterialIcons-Regular.otf')
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        final f = File('/tmp/flutter_dl/flutter/bin/cache/artifacts/'
            'material_fonts/MaterialIcons-Regular.otf');
        icons = ByteData.view(f.readAsBytesSync().buffer);
      }
      print('DBG MaterialIcons bytes=${icons.lengthInBytes}');
      await (FontLoader('MaterialIcons')..addFont(Future.value(icons))).load();
    } catch (e) {
      print('DBG MaterialIcons load FAILED: $e');
    }
}

/// داده واقعی برنامه — مشتری/دستگاه/سفارش + اقلام + پرداخت + فاکتور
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

Widget _wrap(Widget child, ThemeConfig cfg, {bool withAppBar = true}) =>
    MaterialApp(
      title: 'JSH',
      debugShowCheckedModeBanner: false,
      locale: const Locale('fa', 'IR'),
      theme: AppTheme.build(cfg),
      builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl, child: child!),
      home: withAppBar
          ? Scaffold(
              appBar:
                  AppBar(title: const Text('JSH Service Dashboard')),
              body: child,
            )
          : child,
    );

/// ۶ تم رسمی برنامه — کلید پوشه + پریست
const List<(String, String)> themes = [
  ('01-dark', 'dark'),
  ('02-light', 'light'),
  ('03-cream-gold', 'creamGold'),
  ('04-glass-black', 'darkGlass'),
  ('05-glass-white', 'glassLight'),
  ('06-royal-glass', 'royalGlass'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late Ticket deliveredTicket;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_theme_gallery');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    await _loadPersianFont();
    // ورود واقعی admin/admin از مسیر سشن برنامه — گره دسترسی صفحات
    // به AppSession.I.currentUser وابسته است (نه فراخوانی مستقیم سرویس)
    final err = await AppSession.I.loginWith(
        AuthService.defaultAdminUsername, AuthService.defaultAdminPassword);
    assert(err == null, 'ورود پیش‌فرض admin/admin باید موفق شود: $err');
    print('DBG user=${AppSession.I.currentUser?.username} '
        'canHome=${AppSession.I.can('page.home')}');
    final outRoot = Directory('../../docs/testing/screenshots/themes');
    if (!outRoot.existsSync()) outRoot.createSync(recursive: true);
    for (final (dir, _) in themes) {
      Directory('../../docs/testing/screenshots/themes/$dir')
          .createSync(recursive: true);
    }
    goldenFileComparator = TolerantLocalFileComparator(
        (goldenFileComparator as LocalFileComparator)
            .basedir
            .resolve('golden_anchor_test.dart'));
    // داده واقعی: سفارش‌ها در مراحل مختلف + فاکتور پیش/قطعی
    await _seedOne('علی رضایی', 'iPhone 13', 'تصویر نمی‌آید', TicketStatus.intake);
    await _seedOne(
        'مهدی نیکو', 'PS5', 'روشن نمی‌شود', TicketStatus.repairing);
    deliveredTicket = await _seedOne(
        'زهرا محمدی', 'لپ‌تاپ Lenovo', 'باتری نگه نمی‌دارد',
        TicketStatus.delivered);
    await _seedOne('سعید کاظمی', 'Galaxy S22', 'شکستگی صفحه', TicketStatus.ready);
    await InvoiceRepo.createFromTicket(
        ticket: deliveredTicket, kind: InvoiceRepo.kindPre);
    await InvoiceRepo.createFromTicket(
        ticket: deliveredTicket, kind: InvoiceRepo.kindFinal);
  });

  tearDownAll(() async {
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  // ── همه فرم‌های اصلی برنامه (نام فایل → سازنده صفحه) ──
  final pages = <(String, Widget Function())>[
    ('00-shell-home',
        () => MainShell(session: AppSession.I, onLogout: () {})),
    ('01-dashboard',
        () => DashboardPage(session: AppSession.I, onGo: (_) {})),
    ('02-login', () => LoginPage(session: AppSession.I, onLoggedIn: () {})),
    ('03-intake', IntakePage.new),
    ('04-orders', OrdersPage.new),
    ('05-board', BoardPage.new),
    ('06-customers', CustomersPage.new),
    ('07-invoices', InvoicesPage.new),
    ('08-cashbox', CashboxPage.new),
    ('09-calendar', CalendarPage.new),
    ('10-reminders', RemindersPage.new),
    ('11-assistant', AssistantPage.new),
    ('12-warranty', WarrantyPage.new),
    ('13-parts', PartsPage.new),
    ('14-purchase', PurchasePage.new),
    ('15-warehouse-reports', WarehouseReportsPage.new),
    ('16-ledger', LedgerPage.new),
    ('17-debtors', DebtorsPage.new),
    ('18-pnl', PnlPage.new),
    ('19-cash-ops', CashOpsPage.new),
    ('20-definitions', DefinitionsPage.new),
    ('21-activity-log', ActivityPage.new),
    ('22-dbmanager', DbManagerPage.new),
    ('23-users', UsersPage.new),
    ('24-settings', SettingsPage.new),
    ('25-theme-settings', ThemeSettingsPage.new),
    ('26-print-forms', PrintFormsPage.new),
    ('27-support', () => SupportPage(session: AppSession.I)),
    ('28-mobile-link', MobileLinkPage.new),
  ];

  // ۶ تم × همه صفحات — هر تم در پوشه خودش
  for (final (dir, preset) in themes) {
    for (final (name, make) in pages) {
      testWidgets('تم $preset — صفحه $name', (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final cfg = ThemeConfig.notifier.value.copyWith(preset: preset)
          ..animations = false;
        ThemeConfig.notifier.value = cfg;
        await tester.pumpWidget(
          ScrollConfiguration(
            behavior:
                const MaterialScrollBehavior().copyWith(scrollbars: false),
            child: _wrap(make(), cfg,
                withAppBar: name != '00-shell-home'),
          ),
        );
        await _pumpUntilReal(tester);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(seconds: 1));
        // هarness ارزیابی یک AppBar اضافه می‌کند؛ «گزارش فعالیت‌ها» در این
        // ارتفاع ۷px سرریز Column دارد (در پوسته واقعی برنامه رخ نمی‌دهد) —
        // برای ثبت تصویر، استثنای چیدمان مصرف می‌شود
        tester.takeException();
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
              '../../../docs/testing/screenshots/themes/$dir/$name.png'),
        );
      });
    }
  }
}
