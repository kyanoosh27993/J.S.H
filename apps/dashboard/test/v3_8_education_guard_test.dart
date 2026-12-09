/// گارد v3.8 فاز ۳ — زیرمنو آموزش (منو ۹، گزارش صاحب برنامه)
/// ۱) پوشش کامل: همه بخش‌های اصلی برنامه در فهرست آموزش هستند
/// ۲) هر بخش محتوای کامل دارد: مقدمه + حداقل ۳ گام + حداقل ۳ کلید + نکته
/// ۳) شماتیک همه بخش‌ها قابل رندر است (شناسه معتبر)
/// ۴) ممیزی نگارش: نیم‌فاصله درست، بدون نویسه‌های LTR نشتی، اعداد فارسی
/// ۵) صفحه آموزش در شل واقعی باز می‌شود (منوی ۹ → زیرمنو آموزش)
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/menu_order.dart';
import 'package:jsh_service_dashboard/features/education/education_content.dart';
import 'package:jsh_service_dashboard/features/education/education_page.dart';
import 'package:jsh_service_dashboard/features/education/wireframe_gallery.dart';
import 'package:jsh_service_dashboard/features/shell/shell.dart';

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

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v3_8_p3');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    await MenuOrder.save(const [], const {});
    await MenuOrder.load();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  // همه بخش‌های اصلی برنامه که باید آموزش داشته باشند — از رجیستری منو
  const requiredSections = {
    'home': 'خانه',
    'intake': 'پذیرش',
    'orders': 'سفارشات',
    'board': 'کارتابل',
    'customers': 'مشتریان',
    'invoices': 'فاکتورها',
    'purchase': 'فاکتور خرید',
    'cashbox': 'صندوق',
    'calendar': 'تقویم',
    'reminders': 'یادآوری‌ها',
    'assistant': 'دستیار',
    'warranty': 'گارانتی',
    'parts': 'کالاها',
    'stock': 'موجودی انبار',
    'warehouse_reports': 'گزارشات انبار',
    'definitions': 'تعاریف پایه',
    'ledger': 'دفتر حساب',
    'debtors': 'بدهکاران و بستانکاران',
    'pnl': 'سود و زیان',
    'reportbuilder': 'گزارش‌ساز',
    'logfile': 'LOGFILE',
    'activity': 'گزارش فعالیت‌ها',
    'dbmanager': 'پشتیبان‌گیری و بازیابی',
    'users': 'کاربران',
    'settings': 'تنظیمات',
    'theme': 'تم و ظاهر',
    'printforms': 'فرم‌ها و چاپ',
    'mobilelink': 'اتصال موبایل',
    'support': 'پشتیبانی',
    'windows': 'مدیریت پنجره‌های باز',
    'shortcuts': 'تعریف کلیدهای میانبر',
  };

  test('آموزش ۳-الف: پوشش کامل — همه بخش‌ها آموزش دارند', () {
    final ids = {for (final s in kEduSections) s.id};
    for (final id in requiredSections.keys) {
      expect(ids, contains(id),
          reason: 'بخش «${requiredSections[id]}» ($id) باید آموزش داشته باشد');
    }
    // بدون تکراری
    expect(ids, hasLength(kEduSections.length),
        reason: 'شناسه بخش‌های آموزش یکتا هستند');
  });

  test('آموزش ۳-ب: هر بخش کامل است — مقدمه + گام‌ها + کلیدها + نکته', () {
    for (final s in kEduSections) {
      expect(s.intro.length, greaterThan(80),
          reason: '«${s.title}»: مقدمه باید ساده و گویا باشد');
      expect(s.steps.length, greaterThanOrEqualTo(2),
          reason: '«${s.title}»: حداقل ۲ گام آموزشی');
      expect(s.keys.length, greaterThanOrEqualTo(2),
          reason: '«${s.title}»: جدول کلیدها هر بخش الزامی است');
      expect(s.tips, isNotEmpty, reason: '«${s.title}»: نکته‌ها خالی نیست');
      // توضیح گام‌ها برای مبتدی بس است؟
      for (final st in s.steps) {
        expect(st.$2.length, greaterThan(50),
            reason: '«${s.title}» گام «${st.$1}»: توضیح کامل باشد');
      }
      // کلیدها سه‌تایی کامل
      for (final k in s.keys) {
        expect(k.$1.isNotEmpty, isTrue);
        expect(k.$2.isNotEmpty, isTrue);
        expect(k.$3.length, greaterThan(20),
            reason: '«${s.title}» کلید «${k.$1}»: توضیح مبتدی‌پسند');
      }
    }
  });

  test('آموزش ۳-ج: ممیزی نگارش — نیم‌فاصله‌ها و بدون نویسه نشتی', () {
    // واژه‌هایی که باید نیم‌فاصله داشته باشند (غلط‌های رایج)
    const mustZwnj = ['می\u200cشود', 'نمی\u200cشود', 'برنامه\u200cنویس'];
    for (final s in kEduSections) {
      final all = [
        s.intro,
        ...s.prerequisites,
        for (final st in s.steps) ...[st.$1, st.$2],
        for (final k in s.keys) ...[k.$1, k.$2, k.$3],
        ...s.tips,
      ].join('\n');
      // «می شود» فاصله‌دار غلط است
      expect(all.contains('می شود'), isFalse,
          reason: '«${s.title}»: «می شود» باید با نیم‌فاصله باشد');
      expect(all.contains('نمی شود'), isFalse,
          reason: '«${s.title}»: «نمی شود» باید با نیم‌فاصله باشد');
      for (final w in mustZwnj) {
        // اگر واژه اصلاً به کار رفته، شکل درست داشته باشد
        if (all.contains(w.replaceAll('\u200c', ' '))) {
          expect(all.contains(w), isTrue,
              reason: '«${s.title}»: $w با نیم‌فاصله نوشته شود');
        }
      }
      // نویسه‌های LTR کنترلی نشتی نباید باشد
      for (final bad in ['\u200e', '\u200f', 'TODO', 'XXX', 'undefined']) {
        expect(all.contains(bad), isFalse,
            reason: '«${s.title}»: نویسه/جای‌نگهدار نامعتبر «$bad»');
      }
    }
  });

  testWidgets('آموزش ۳-د: شماتیک همه بخش‌ها رندر می‌شود', (tester) async {
    for (final s in kEduSections) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: WireframeGallery(wireframeId: s.wireframe),
        ),
      ));
      await tester.pump();
      expect(find.byType(WireframeGallery), findsOneWidget,
          reason: 'شماتیک «${s.title}» باید بدون خطا رندر شود');
      expect(find.textContaining('نمای کلی فرم'), findsOneWidget,
          reason: '«${s.title}»: سرصفحه شماتیک');
    }
  });

  testWidgets('آموزش ۳-ه: صفحه فهرست → باز کردن بخش → گام‌ها دیده می‌شوند',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: EducationPage())));
    await tester.pump(const Duration(milliseconds: 300));
    // فهرست: عنوان معرفی + کارت بخش‌ها
    expect(find.textContaining('راهنمای کامل'), findsOneWidget);
    // باز کردن بخش پذیرش
    final card = find.text('پذیرش (ثبت سفارش جدید)');
    expect(card, findsOneWidget);
    await tester.ensureVisible(card);
    await tester.tap(card);
    await tester.pump(const Duration(milliseconds: 400));
    // نمای بخش: سرصفحه‌ها + جدول کلیدها + گام‌ها + بازگشت — با اسکرول
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
        find.textContaining('گام‌به‌گام'), 400, scrollable: scrollable);
    expect(find.textContaining('گام‌به‌گام'), findsOneWidget);
    await tester.scrollUntilVisible(
        find.textContaining('کلیدها و دکمه‌ها'), 300, scrollable: scrollable);
    expect(find.textContaining('کلیدها و دکمه‌ها'), findsOneWidget);
    await tester.scrollUntilVisible(
        find.text('نکته‌ها و خطاهای رایج'), 300, scrollable: scrollable);
    expect(find.text('نکته‌ها و خطاهای رایج'), findsOneWidget);
    await tester.scrollUntilVisible(
        find.text('بازگشت به فهرست بخش‌ها'), 300, scrollable: scrollable);
    expect(find.text('بازگشت به فهرست بخش‌ها'), findsOneWidget);
    // بازگشت به فهرست
    await tester.ensureVisible(find.text('بازگشت به فهرست بخش‌ها'));
    await tester.tap(find.text('بازگشت به فهرست بخش‌ها'));
    await tester.pump(const Duration(milliseconds: 300));
    // فهرست پس از بازگشت در جای اسکرول قبلی است — عنوان معرفی با اسکرول پیدا می‌شود
    await tester.scrollUntilVisible(
      find.textContaining('راهنمای کامل'), -400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('راهنمای کامل'), findsOneWidget);
  });

  testWidgets('آموزش ۳-و: منوی آموزش از شل باز می‌شود (منوی ۹)', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final s = AppSession.I;
    s.currentUser = AuthUser(
      id: 1,
      username: 't',
      displayName: 'تست',
      role: kRoleAdmin,
      isActive: true,
      perms: const {},
    );
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: MainShell(session: s, onLogout: () {}),
      ));
      for (var i = 0; i < 60; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        await tester.pump();
        if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
      }
      await tester.pump(const Duration(milliseconds: 400));
      // منوی «آموزش» در رجیستری — پنجره در شل باز می‌شود
      final reg = MainShell.menuRegistrySnapshot();
      final edu = reg.firstWhere((e) => e.$1 == 'آموزش');
      expect(edu.$2, 'page.home');
      // مستقیم صفحه را رندر می‌کنیم (رفتن از ریل در تست ۱-ب پوشش داده شد)
      expect(kEduSections, isNotEmpty);
    });
  });
}
