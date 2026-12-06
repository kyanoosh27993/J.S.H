/// v3.6.1 — فاز ۶: دستیار هوشمند (گارد فاز)
/// AI-001: رزولور شماره فقط با فعل سند فعال است — تاریخ/مبلغ نیت را نمی‌رباید.
/// AI-003: گیت دستیار دوپذیرنده view.<page> | page.<page> هم‌سو با کل برنامه.
/// AI-004: اکشن‌های حساس ماژول سیستم با مجوز per-action گیت می‌شوند.
/// AI-005: هر اجرای اکشن دستیار در audit_log ثبت می‌شود.
/// AI-006: تایید فقط با واژه دقیق؛ انتخاب گزینه فقط روی پیام کوتاه.
/// AI-007: بک‌آپ دستی از دستیار فقط با تایید صریح.
/// AI-008: ماتریس ≥۳۰ مثال انسانی — هر مثال به نیت خودش می‌رسد.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/assistant_registry.dart';
import 'package:jsh_service_dashboard/core/services/assistant_service.dart';
import 'package:jsh_service_dashboard/core/services/supervisor_service.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

AuthUser _user(Set<String> perms, [String username = 'phase6-user']) =>
    AuthUser(
        id: 9,
        username: username,
        displayName: 'کاربر فاز ۶',
        role: kRoleUser,
        isActive: true,
        perms: perms);

AuthUser _admin([String username = 'phase6-admin']) => AuthUser(
    id: 1,
    username: username,
    displayName: 'ادمین فاز ۶',
    role: kRoleAdmin,
    isActive: true);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_phase6_ai');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    AppSession.I.currentUser = null;
    AssistantRegistry.pendingConfirm = null;
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('AI-001 — گیت فعل سند روی رزولور شماره', () {
    test('سوال مالی با تاریخ صریح به نیت مالی می‌رسد نه رزولور', () async {
      AppSession.I.currentUser = _admin();
      final r = await AssistantService.handle('سود خالص از ۱۴۰۵/۰۸/۰۱ تا ۱۴۰۵/۰۹/۰۱');
      expect(r.text.contains('سندی با شماره'), isFalse,
          reason: 'تاریخ نباید به‌عنوان شماره سند ربوده شود');
      expect(r.text.contains('مالی'), isTrue,
          reason: 'نیت مالی باید اجرا شود');
    });

    test('سوال مبلغی بدون فعل سند — نیت مالی پاسخ می‌دهد', () async {
      AppSession.I.currentUser = _admin('phase6-admin2');
      final r = await AssistantService.handle('فروش این ماه چقدر بود؟');
      expect(r.text.contains('سندی با شماره'), isFalse);
    });

    test('فرمان چاپ با فعل سند به جریان سند می‌رسد (prompt/رزولور)', () async {
      AppSession.I.currentUser = _user(const {'view.orders'}, 'phase6-printer');
      final r = await AssistantService.handle('چاپ رسید ۱۰۲');
      // مسیر سند: اکشن Registry با نیاز به تایید
      expect(
          r.text.contains('درخواست: چاپ رسید') ||
              r.text.contains('سندی با شماره'),
          isTrue,
          reason: 'با فعل چاپ، جریان سند (Registry/رزولور) فعال است');
      AssistantRegistry.pendingConfirm = null;
    });
  });

  group('AI-003 — گیت دوپذیرنده view.* | page.*', () {
    test('کاربر با view.orders از دستیار انکار نمی‌شود (رفع اشکال)', () async {
      AppSession.I.currentUser = _user(const {'view.orders'});
      final r = await AssistantService.handle('خلاصه سفارش های باز');
      expect(r.text.contains('دسترسی لازم را نداری'), isFalse,
          reason: 'view.orders باید مثل page.orders پذیرفته شود');
    });

    test('کاربر با page.orders همچنان مجاز است (سازگاری رو به عقب)', () async {
      AppSession.I.currentUser = _user(const {'page.orders'});
      final r = await AssistantService.handle('خلاصه سفارش های باز');
      expect(r.text.contains('دسترسی لازم را نداری'), isFalse);
    });

    test('کاربر بدون هیچ مجوزی رد می‌شود', () async {
      AppSession.I.currentUser = _user(const {}, 'phase6-nobody');
      final r = await AssistantService.handle('خلاصه سفارش های باز');
      expect(r.text.contains('دسترسی لازم را نداری'), isTrue);
    });
  });

  group('AI-004 — گیت per-action ماژول سیستم', () {
    test('کاربر بدون مجوز تنظیمات — «حجم دیتابیس» رد می‌شود', () async {
      AppSession.I.currentUser = _user(const {'view.orders'}, 'phase6-noconfig');
      final r = await AssistantService.handle('حجم دیتابیس برنامه');
      expect(r.text.contains('دسترسی لازم را نداری'), isTrue,
          reason: 'AI-004: حجم دیتابیس بدون گارد نبود');
    });

    test('کاربر با view.settings — حجم دیتابیس پاسخ می‌دهد', () async {
      AppSession.I.currentUser = _user(const {'view.settings'}, 'phase6-config');
      final r = await AssistantService.handle('حجم دیتابیس برنامه');
      expect(r.text.contains('حجم دیتابیس'), isTrue);
    });

    test('کاربر بدون مجوز کاربران — شمار کاربران رد می‌شود', () async {
      AppSession.I.currentUser = _user(const {'view.orders'}, 'phase6-nousers');
      final r = await AssistantService.handle('تعداد کاربران برنامه');
      expect(r.text.contains('دسترسی لازم را نداری'), isTrue);
    });
  });

  group('AI-005 — ثبت audit برای اکشن‌های دستیار', () {
    test('اجرای اکشن مجاز یک ردیف assistant_run در audit_log می‌گذارد',
        () async {
      AppSession.I.currentUser = _user(const {'view.settings'}, 'phase6-audit');
      final db = await Db.instance();
      final before = (await db.rawQuery(
              "SELECT COUNT(*) n FROM audit_log WHERE action='assistant_run'"))
          .first['n'] as int;
      await AssistantService.handle('حجم دیتابیس برنامه');
      final after = (await db.rawQuery(
              "SELECT COUNT(*) n FROM audit_log WHERE action='assistant_run'"))
          .first['n'] as int;
      expect(after, greaterThan(before),
          reason: 'هر اجرای اکشن دستیار باید رد گسترش‌پذیر audit داشته باشد');
    });
  });

  group('AI-006 — تایید دقیق و انتخاب گزینه', () {
    test('جمله طولانی با واژه تایید اکشن در انتظار را اجرا نمی‌کند',
        () async {
      AppSession.I.currentUser = _user(const {'view.orders'}, 'phase6-confirm');
      AssistantRegistry.ensureSeeded();
      var executed = 0;
      AssistantRegistry.register(AssistantRegistryAction(
        key: 'phase6.test_action',
        module: 'سیستم',
        titleFa: 'اکشن تستی فاز ۶',
        needsConfirm: true,
        patterns: [RegExp('اکشن تستی فاز ?6')],
        handler: (_) async {
          executed++;
          return const AssistantResult(true, 'اجرا شد');
        },
      ));
      await AssistantService.handle('اکشن تستی فاز ۶');
      expect(AssistantRegistry.pendingConfirm, isNotNull);
      // جمله حاوی «تایید» اما نه واژه دقیق تایید
      final r = await AssistantService.handle(
          'وضعیت اکشن تستی فاز ۶ را بررسی و تایید کن لطفا');
      expect(executed, 0,
          reason: 'contains(تایید) قبلاً اکشن را بدون تایید واقعی اجرا می‌کرد');
      expect(r.text.contains('اجرا شد'), isFalse);
      // تایید دقیق اجرا می‌کند
      final r2 = await AssistantService.handle('تایید');
      expect(executed, 1);
    });
  });

  group('AI-007 — بک‌آپ فقط با تایید صریح', () {
    test('کاربر بدون مجوز dbmanager — قبل از تایید رد می‌شود', () async {
      AppSession.I.currentUser = _user(const {'view.orders'}, 'phase6-nobk');
      final r = await AssistantService.handle('بک آپ بگیر');
      expect(r.text.contains('دسترسی لازم را نداری'), isTrue);
    });

    test('«بک آپ بگیر» فوراً اجرا نمی‌کند؛ «تایید» اجرا می‌کند', () async {
      AppSession.I.currentUser = _admin('phase6-backup');
      final r = await AssistantService.handle('بک آپ بگیر');
      expect(r.text.contains('برای اجرا بنویسید'), isTrue,
          reason: 'بک‌آپ دستی = خروجی کامل داده — باید تایید بگیرد');
      final r2 = await AssistantService.handle('تایید');
      expect(
          r2.text.contains('بک‌آپ کامل گرفته شد') ||
              r2.text.contains('بک‌آپ'),
          isTrue,
          reason: 'پس از تایید، بک‌آپ اجرا می‌شود');
    });

    test('پس از تایید، ردیف assistant_backup در audit ثبت می‌شود', () async {
      final db = await Db.instance();
      final rows = await db.rawQuery(
          "SELECT COUNT(*) n FROM audit_log WHERE action='assistant_backup'");
      expect((rows.first['n'] as int), greaterThanOrEqualTo(1));
    });
  });

  group('AI-008 — ماتریس مثال‌های انسانی', () {
    test('مجموع مثال‌ها ≥ ۳۰ و یکتا', () {
      final all = AssistantService.intentExamples.values
          .expand((e) => e)
          .toSet();
      expect(all.length, greaterThanOrEqualTo(30));
    });

    test('هر نیت دست‌کم ۲ مثال دارد', () {
      for (final e in AssistantService.intentExamples.entries) {
        expect(e.value.length, greaterThanOrEqualTo(2),
            reason: 'نیت ${e.key} کمتر از ۲ مثال دارد');
      }
      expect(AssistantService.intentExamples.length, greaterThanOrEqualTo(12));
    });

    test('هر مثال انسانی با موتور نیت به نیت خودش می‌رسد', () {
      for (final e in AssistantService.intentExamples.entries) {
        for (final ex in e.value) {
          final got = AssistantService.detectIntent(ex);
          expect(got, e.key,
              reason: 'مثال «$ex» به نیت «$got» رفت — باید «${e.key}» می‌بود');
        }
      }
    });
  });
}
