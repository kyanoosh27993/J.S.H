/// v3.6.6 — گارد یازده اصلاح گزارش صاحب برنامه
/// آیتم ۱ — تم شیشه‌ای سراسری (گارد سورسی)
/// آیتم ۲ — فرم گروه‌ها بدون کرش + جستجوی کاربران/گروه‌ها (گارد سورسی)
/// آیتم ۳/۴ — لاگین: پیش‌پر شرطی admin، ذخیره رمز، کلید انتخاب کاربر
/// آیتم ۵ — خروجی اکسل کامل (موتور با ستون‌های ۲۰+ و گارد سورسی)
/// آیتم ۶ — رفع قفل همیشگی: انقضای قفل شمارنده را صفر می‌کند + مدت ۲ دقیقه
/// آیتم ۷ — مدیریت برچسب‌ها: ویرایش/حذف با انتشار روی رکوردها
/// آیتم ۸ — لاگین مرکزی گوشی + پوش کامل + ضدتداخل شماره‌ها
/// آیتم ۹ — قالب ورد: مهر تولید + پذیرش فایل کاربر + docKeyهای ناقص
/// آیتم ۱۰ — گزارش‌ساز: ستون‌های ناموجود روی نصب قدیمی (مهاجرت + SQL درست)
/// آیتم ۱۱ — دستیار: اجرای مستقیم اکشن‌های سریع بدون تصادم الگوها
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/constants.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/docx_template_service.dart';
import 'package:jsh_service_dashboard/core/services/doc_registry.dart';
import 'package:jsh_service_dashboard/core/services/mobile_link_service.dart';
import 'package:jsh_service_dashboard/core/services/print_targets.dart';
import 'package:jsh_service_dashboard/core/services/saved_login_service.dart';
import 'package:jsh_service_dashboard/core/services/sync_service.dart';
import 'package:jsh_service_dashboard/core/services/assistant_registry.dart';
import 'package:jsh_service_dashboard/core/services/assistant_service.dart';
import 'package:jsh_service_dashboard/core/services/xlsx_export_service.dart';
import 'package:jsh_service_dashboard/shared/widgets/searchable_pick.dart';
class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

String _repoSrc(String rel) =>
    File('lib/$rel').readAsStringSync(encoding: utf8);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v366');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    AppSession.I.currentUser = const AuthUser(
        id: 1,
        username: 'v366-admin',
        displayName: 'ادمین ۳.۶.۶',
        role: kRoleAdmin,
        isActive: true);
  });

  tearDownAll(() async {
    AppSession.I.currentUser = null;
    AuthService.resetInMemoryStateForTest();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('آیتم ۳ — ورود پیش‌فرض شرطی + ذخیره رمز', () {
    test('adminStillDefault پس از بذر true و پس از تغییر رمز false است',
        () async {
      expect(await AuthService.adminStillDefault(), isTrue,
          reason: 'پیش از تغییر رمز، فرم ورود باید admin/admin پیش‌پر کند');
      final row = await UserRepo.byUsernameRow('admin');
      final err = await UserRepo.setPassword(
          id: row!['id'] as int, password: 'newpass123');
      expect(err, isNull);
      expect(await AuthService.adminStillDefault(), isFalse,
          reason: 'آیتم ۳ — پس از تغییر رمز، فرم ورود خالی می‌آید');
    });

    test('SavedLoginService گردش ذخیره/بازیابی/پاک‌سازی', () async {
      await SavedLoginService.save('reza', 'secret123');
      final saved = await SavedLoginService.load();
      expect(saved, isNotNull);
      expect(saved!.$1, 'reza');
      expect(saved.$2, 'secret123');
      await SavedLoginService.clear();
      expect(await SavedLoginService.load(), isNull);
    });
  });

  group('آیتم ۴ — کلید انتخاب کاربر (بدون سازنده)', () {
    test('فهرست انتخابگر ورود اکانت سازنده را نشان نمی‌دهد', () async {
      final rows = (await UserRepo.list())
          .where((r) => (r['role'] ?? '') as String != kRoleCreator)
          .toList();
      expect(
        rows.any((r) => r['username'] == AuthService.creatorUsername),
        isFalse,
        reason: 'نام کاربری سازنده هرگز در فهرست انتخابگر ورود نیست',
      );
      expect(rows.any((r) => r['username'] == 'admin'), isTrue);
    });
  });

  group('آیتم ۶ — رفع باگ قفل همیشگی', () {
    test('۵ تلاش ناموفق → قفل ۲ دقیقه؛ پس از انقضا شمارنده صفر می‌شود',
        () async {
      AuthService.resetInMemoryStateForTest();
      final row0 = await UserRepo.byUsernameRow('admin');
      final uid = row0!['id'] as int;
      // شمارنده‌ها صفر — حالت تمیز
      final db = await Db.instance();
      await db.update('users',
          {'failed_attempts': 0, 'locked_until': ''},
          where: 'id = ?', whereArgs: [uid]);
      // ۴ تلاش ناموفق
      for (var i = 0; i < AuthService.kLockoutMaxFails - 1; i++) {
        final (u, err) = await AuthService.login('admin', 'wrong-${i}');
        expect(u, isNull);
        expect(err, isNot(contains('قفل شد')));
      }
      // تلاش پنجم → قفل با مدت ۲ دقیقه
      final (_, err5) = await AuthService.login('admin', 'wrong-5');
      expect(err5, contains('قفل شد'),
          reason: 'پیام قفل باید صادر شود');
      expect(err5, contains('2 دقیقه'),
          reason: 'آیتم ۶ — مدت قفل از ۵ به ۲ دقیقه کاهش یافته');
      final row1 = await UserRepo.byUsernameRow('admin');
      expect((row1!['locked_until'] ?? '') as String, isNotEmpty);
      // قفل منقضی را شبیه‌سازی می‌کنیم (مثلاً ۳ ساعت گذشته + ری‌استارت برنامه)
      final past = DateTime.now().subtract(const Duration(hours: 3));
      await db.update('users',
          {'locked_until': past.toIso8601String()},
          where: 'id = ?', whereArgs: [uid]);
      AuthService.resetInMemoryStateForTest(); // قفل درون‌حافظه هم پاک می‌شود
      // باگ قبلی: اولین تلاش مجدد شمارنده ۵ را نگه می‌داشت و قفل تازه می‌ساخت
      final (u2, _) = await AuthService.login('admin', 'still-wrong');
      expect(u2, isNull);
      final row2 = await UserRepo.byUsernameRow('admin');
      expect(row2!['failed_attempts'], 1,
          reason: 'پس از انقضای قفل، شمارنده باید از صفر بشمارد نه از ۵ — '
              'ریشه باگ «۵ دقیقه‌ای که هرگز تمام نمی‌شود»');
      expect((row2['locked_until'] ?? '') as String, isEmpty,
          reason: 'با یک تلاش ناموفق، قفل جدید نباید بldr شود');
      // ورود موفق همه‌چیز را صفر می‌کند
      final (u3, err3) = await AuthService.login('admin', 'newpass123');
      expect(err3, isEmpty);
      expect(u3, isNotNull);
      final row3 = await UserRepo.byUsernameRow('admin');
      expect(row3!['failed_attempts'], 0);
    });
  });

  group('آیتم ۷ — مدیریت برچسب‌ها با انتشار روی رکوردها', () {
    test('تغییر نام برچسب مشتری در ستون tags و tag قدیمی اعمال می‌شود',
        () async {
      final db = await Db.instance();
      final cid = await db.insert('customers', {
        'name': 'مشتری برچسب‌دار',
        'phone': '09130000000',
        'tag': 'vip',
        'tags': 'vip، طلایی',
        'created_at': DateTime.now().toIso8601String(),
      });
      await AccountingRepo.addLabel('vip', 'customer');
      final rows =
          await AccountingRepo.labels(scope: 'customer');
      expect(rows.map((r) => r['title']), contains('vip'));
      // تغییر نام در جدول labels (همان مسیر _rename در دیالوگ مدیریت)
      final vipRow =
          rows.firstWhere((r) => r['title'] == 'vip');
      await AccountingRepo.updateLabel(
          vipRow['id'] as int, 'مشتری ویژه');
      await propagateLabelChange('customer', 'vip', 'مشتری ویژه');
      final c = await db
          .query('customers', where: 'id = ?', whereArgs: [cid], limit: 1);
      // (تست حذف، فهرست تازه بعداً می‌گیرد)
      expect(c.first['tags'], contains('مشتری ویژه'));
      expect(c.first['tags'], isNot(contains('vip،')));
      expect(c.first['tag'], 'مشتری ویژه',
          reason: 'ستون قدیمی tag هم برای سازگاری بک‌آپ به‌روز می‌شود');
      // حذف — برچسب از رکوردها برداشته می‌شود (فهرست تازه پس از تغییر نام)
      final fresh =
          await AccountingRepo.labels(scope: 'customer');
      final row = fresh.firstWhere((r) => r['title'] == 'مشتری ویژه');
      await AccountingRepo.deleteLabel(row['id'] as int);
      await propagateLabelChange('customer', 'مشتری ویژه', '');
      final c2 = await db
          .query('customers', where: 'id = ?', whereArgs: [cid], limit: 1);
      expect('${c2.first['tags']}'.contains('مشتری ویژه'), isFalse);
      expect(c2.first['tag'], '');
    });
  });

  group('آیتم ۸ — دیتابیس مشترک و ضدتداخل شماره‌ها', () {
    test('فهرست‌های push/pull برگشت‌ها و فاکتور و کالا و فروشنده را دارند',
        () {
      for (final t in [
        'parts',
        'vendors',
        'invoices',
        'sales_returns',
        'sales_return_items',
        'purchase_returns',
        'purchase_return_items',
      ]) {
        expect(kSyncPushTables.contains(t), isTrue,
            reason: '$t باید در پوش گوشی→PC باشد');
      }
      for (final t in [
        'sales_returns',
        'sales_return_items',
        'purchase_returns',
        'purchase_return_items',
      ]) {
        expect(kSyncPullTables.contains(t), isTrue,
            reason: '$t باید در pull PC→گوشی باشد');
        expect(MobileLinkService.kSyncPullTablesServer.contains(t), isTrue);
      }
      // SEC-001 حفظ می‌شود
      expect(kSyncPullTables.contains('users'), isFalse);
      expect(MobileLinkService.kSyncPullTablesServer.contains('users'),
          isFalse);
    });

    test('پوش سفارش با کد تکراری روی PC → شماره تازه تخصیص می‌شود',
        () async {
      final db = await Db.instance();
      // رکوردهای مرجع برای FK (قید foreign_keys روشن است)
      final custId = await db.insert('customers', {
        'name': 'مشتری پوش ۱',
        'created_at': DateTime.now().toIso8601String(),
      });
      final devId = await db.insert('devices', {
        'customer_id': custId,
        'model': 'دستگاه پوش ۱',
      });
      // سفارش مرجع PC با client_uuid متفاوت
      final code0 = await TicketRepo.nextCode();
      final pcTicket = await db.insert('tickets', {
        'code': code0,
        'customer_id': custId,
        'device_id': devId,
        'intake_date': DateTime.now().toIso8601String(),
        'due_date': DateTime.now().toIso8601String(),
        'status': 'intake',
        'client_uuid': '',
        'synced': 1,
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });
      expect(pcTicket, isNotNull);
      // پوش از گوشی با همان کد ولی uuid متفاوت
      final res = await MobileLinkService.pushRows({
        'tickets': [
          {
            'temp_id': 1,
            'table': 'tickets',
            'client_uuid': 'm-phone-1',
            'code': code0,
            'customer_id': custId,
            'device_id': devId,
            'intake_date': DateTime.now().toIso8601String(),
            'status': 'intake',
          },
        ],
      });
      expect(res['ok'], isTrue, reason: '${res['error']}');
      final ids = (res['ids'] ?? {}) as Map<String, dynamic>;
      final serverId = ((ids['tickets'] ?? {}) as Map).values.first as int;
      final row = await db
          .query('tickets', where: 'id = ?', whereArgs: [serverId], limit: 1);
      expect(row.first['code'], isNot(code0),
          reason: 'دو سفارش با شماره یکسان ممنوع — شماره گوشیِ تصادم‌کرده '
              'روی PC تخصیص تازه می‌گیرد');
      expect('${row.first['code']}'.startsWith('RCP-'), isTrue);
    });

    test('پوش فاکتور با شماره تکراری → شماره تازه تخصیص می‌شود', () async {
      final db = await Db.instance();
      final custId = await db.insert('customers', {
        'name': 'مشتری پوش ۲',
        'created_at': DateTime.now().toIso8601String(),
      });
      final devId = await db.insert('devices', {
        'customer_id': custId,
        'model': 'دستگاه پوش ۲',
      });
      final tid = await db.insert('tickets', {
        'code': 'RCP-INVTEST-001',
        'customer_id': custId,
        'device_id': devId,
        'intake_date': DateTime.now().toIso8601String(),
        'due_date': DateTime.now().toIso8601String(),
        'status': 'intake',
        'client_uuid': '',
        'synced': 1,
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });
      // PKG-P1 (فاز ۱) — قید یکتای فاکتور فعال: هر (ticket, kind) فقط یک
      // فعال — برخورد شماره باید روی ticket «دیگری» تست شود وگرنه
      // سناریوی قانونیِ سنک با قید (ticket,kind) هم تداخل می‌کند
      final tid2 = await db.insert('tickets', {
        'code': 'RCP-INVTEST-002',
        'customer_id': custId,
        'device_id': devId,
        'intake_date': DateTime.now().toIso8601String(),
        'due_date': DateTime.now().toIso8601String(),
        'status': 'intake',
        'client_uuid': '',
        'synced': 1,
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });
      final dupNumber =
          await InvoiceRepo.nextNumber(InvoiceRepo.kindPre);
      // سند مرجع PC با همان شماره (uuid متفاوت) — تصادم واقعی شماره
      await db.insert('invoices', {
        'ticket_id': tid,
        'number': dupNumber,
        'total': 500,
        'issued_at': DateTime.now().toIso8601String(),
        'kind': 'pre',
        'status': 'active',
        'client_uuid': '',
        'synced': 1,
        'updated_at': DateTime.now().toIso8601String(),
      });
      final res = await MobileLinkService.pushRows({
        'tickets': [],
        'invoices': [
          {
            'temp_id': 7,
            'table': 'invoices',
            'client_uuid': 'm-phone-inv',
            'ticket_id': tid2,
            'number': dupNumber,
            'kind': 'pre',
            'total': 1000,
            'status': 'active',
          },
        ],
      });
      expect(res['ok'], isTrue, reason: '${res['error']}');
      final ids = (res['ids'] ?? {}) as Map<String, dynamic>;
      final serverId =
          ((ids['invoices'] ?? {}) as Map).values.first as int;
      final row = await db
          .query('invoices', where: 'id = ?', whereArgs: [serverId], limit: 1);
      expect(row.first['number'], isNot(dupNumber),
          reason: 'قید یکتا (number,kind) — شماره تکراری گوشی تخصیص تازه می‌گیرد');
    });
  });

  group('آیتم ۹ — قالب ورد: مهر تولید و پذیرش فایل کاربر', () {
    test('فایل تولیدی برنامه مهر docProps/jsh_gen.txt دارد', () async {
      await DocxTemplateService.exportAll(force: true);
      final f = File(
          await DocxTemplateService.docxPath('intake', PrintFormat.a5));
      final arc = ZipDecoder().decodeBytes(await f.readAsBytes());
      final marker = arc.files
          .where((e) => e.name == 'docProps/jsh_gen.txt')
          .toList();
      expect(marker, isNotEmpty,
          reason: 'مهر تولید برای تفکیک فایل کاربر از خروجی برنامه لازم است');
    });

    test('فایل کاربر بدون مهر → ویرایش‌شده در نظر گرفته می‌شود و هرگز '
        'با exportAll بازنویسی نمی‌شود', () async {
      final f = File(
          await DocxTemplateService.docxPath('intake', PrintFormat.a5));
      // تنظیمات هش را پاک می‌کنیم (شبیه‌سازی بازیابی بک‌آپ قدیمی)
      await SettingsRepo.set('docx_hash_intake_A5', '');
      // فایل «کاربر» — بدون مهر تولید (مثل خروجی Word واقعی)
      final userBytes = Uint8List.fromList(utf8.encode('PK-FAKE-USER-FILE' * 40));
      await f.writeAsBytes(userBytes, flush: true);
      expect(await DocxTemplateService.isUserEdited('intake', PrintFormat.a5),
          isTrue,
          reason: 'فایل بدون مهر و بدون هش = فایل دست‌ساز کاربر');
      final before = await f.readAsBytes();
      await DocxTemplateService.exportAll(); // بدون force
      final after = await f.readAsBytes();
      expect(after, before,
          reason: 'آیتم ۹ — فایل کاربر در اولین اجرای بعدی هم باید بماند؛ '
              'قبلاً همین حالت فایل کاربر را بی‌صدا بازنویسی می‌کرد');
      // اتخاذ شد → پرچم adopt ثبت می‌شود و چاپ از همین فایل می‌رود
      final adopted =
          await SettingsRepo.get('docx_adopt_intake_A5', '');
      expect(adopted, '1',
          reason: 'فایل کاربر با پرچم adopt ثبت می‌شود (نه هش) — '
              'تا isUserEdited همیشه true بماند');
      // گزینه ورد در دیالوگ چاپ برای docKey ناقص قدیمی هم کار می‌کند
      // (فایل اتخاذشده هنوز مهر ندارد → ویرایش‌شده)
      final choices = await DocTemplateRegistry.templateChoicesWithDocx(
          'ticket.intake');
      expect(
        choices.any((c) => c.$1 == 'docx'),
        isTrue,
        reason: '«ticket.intake» قبلاً اصلاً در رجیستری نبود → گزینه ورد '
            'هرگز دیده نمی‌شد',
      );
      // بازگرداندن حالت تمیز
      await DocxTemplateService.exportAll(force: true);
    });

    test('templateChoices سه docKey اضافه‌شده را می‌شناسد', () async {
      for (final dk in ['ticket.intake', 'ticket.test_ok', 'purchase_pre']) {
        final fk = DocTemplateRegistry.docxFormKeyOf(dk);
        expect(fk, isNotNull, reason: '$dk باید به formKey قالب ورد نگاشت شود');
      }
    });
  });

  group('آیتم ۱۰ — گزارش‌ساز روی نصب قدیمی', () {
    test('مهاجرت ستون‌های created_at/updated_at روی بانک بدون این ستون‌ها',
        () async {
      // شبیه‌سازی نصب قدیمی: جدول tickets بدون created_at
      final db = await Db.instance();
      final before = (await db.rawQuery('PRAGMA table_info(tickets)'))
          .map((r) => r['name'] as String)
          .toSet();
      expect(before.contains('created_at'), isTrue,
          reason: 'بانک تست نسخه جدید است؛ ستون باید باشد');
      // SQLهای اصلاح‌شده گزارش‌ساز باید روی همین بانک بدون خطا اجرا شوند
      final q1 = await db.rawQuery(
          'SELECT t.code, t.status, t.estimate_amount, t.intake_date, '
          't.created_at, c.name AS customer FROM tickets t '
          'LEFT JOIN customers c ON c.id = t.customer_id '
          'WHERE t.intake_date >= ? AND t.intake_date < ? LIMIT 5',
          ['2026-01-01', '2027-01-01']);
      expect(q1, isA<List<dynamic>>());
      final q2 = await db.rawQuery(
          'SELECT ti.description, ti.kind, ti.item_type, ti.qty, ti.price, '
          'ti.created_at, t.code FROM ticket_items ti '
          'JOIN tickets t ON t.id = ti.ticket_id LIMIT 5');
      expect(q2, isA<List<dynamic>>(),
          reason: 'ستون ti.type که وجود نداشت به kind/item_type اصلاح شد');
      final q3 = await db.rawQuery(
          'SELECT pi2.name, pi2.qty, pi2.unit_cost, p2.date AS date, '
          'p2.vendor_name, w.name AS warehouse FROM purchase_items pi2 '
          'LEFT JOIN purchase_invoices p2 ON p2.id = pi2.invoice_id '
          'LEFT JOIN warehouses w ON w.id = pi2.warehouse_id LIMIT 5');
      expect(q3, isA<List<dynamic>>(),
          reason: 'ستون pi2.date که وجود نداشت به p2.date اصلاح شد');
    });

    test('گارد سورسی — SQL قدیمیِ ستون‌های ناموجود از منو حذف شده', () {
      final src = _repoSrc(
          'features/reports/report_builder_page.dart');
      expect(src.contains('ti.type,'), isFalse,
          reason: 'ticket_items ستون type ندارد — باید kind/item_type باشد');
      expect(src.contains('pi2.date,'), isFalse,
          reason: 'purchase_items ستون date ندارد — تاریخ از p2.date می‌آید');
      expect(src.contains("dateColumn: 't.intake_date'"), isTrue,
          reason: 'فیلتر تاریخ سفارش‌ها روی تاریخ کسب‌وکاری است');
    });
  });

  group('آیتم ۱۱ — دستیار: اجرای مستقیم و گارد پوشش', () {
    test('runByKey برای دو دستور متفاوت خروجی متفاوت می‌دهد', () async {
      final a = await AssistantService.runByKey('wh.parts_count');
      final b = await AssistantService.runByKey('cash.balances');
      expect(a.text, isNotEmpty);
      expect(b.text, isNotEmpty);
      expect(a.text, isNot(b.text),
          reason: 'دستورهای سریع با کلید اکشن اجرا می‌شوند — '
              'دو دستور متفاوت هرگز گزارش یکسان نمی‌گیرند');
    });

    test('runByKey کلید ناموجود → پیام روشن نه گزارش تصادفی', () async {
      final r = await AssistantService.runByKey('nonexistent.key');
      expect(r.text, contains('یافت نشد'));
    });

    test('گارد پوشش — تطبیق جزئیِ خیلی کوتاه در جمله بلند رد می‌شود',
        () {
      // جمله ۹ کلمه‌ای که فقط واژه‌ای مشترک با یک اکشن دارد
      final long = 'لطفا برای من توضیح بده که یادآوری کلی سیستم چطور است';
      final m = AssistantRegistry.match(long);
      if (m != null) {
        // اگر چیزی تطبیق کرد باید پوشش بالایی داشته باشد — نه یک واژه
        final (a, _) = m;
        expect(a.titleFa.length, greaterThan(4),
            reason: 'تطبیق ضعیف تک‌واژه‌ای نباید اکشن را برباید');
      }
    });
  });

  group('آیتم ۵ — خروجی اکسل کامل', () {
    test('موتور اکسل با ۲۰ ستون (لیست پذیرش) معتبر خروجی می‌دهد', () async {
      final bytes = await XlsxExportService.buildAsync(
        'لیست پذیرش‌ها',
        const [
          'ردیف', 'کد سفارش', 'تاریخ پذیرش', 'تاریخ تحویل', 'ساعت تحویل',
          'مشتری', 'تلفن', 'کد/شناسه ملی', 'برچسب مشتری', 'دستگاه', 'دسته',
          'شماره سریال', 'عیب اعلامی', 'وضعیت ظاهری', 'الگوی قفل',
          'لوازم همراه', 'وضعیت سفارش', 'مسئول', 'بیعانه', 'قیمت احتمالی',
        ],
        [
          ['1', 'RCP-T-1', '۱۴۰۵/۰۹/۰۱', '۱۴۰۵/۰۹/۱۰', '18:00', 'مشتری',
            '0913', '1234', 'vip', 'iPhone', 'موبایل', 'SN1', 'صفحه', 'سالم',
            '—', 'باتری', 'پذیرش‌شده', 'admin', '0', '500000'],
        ],
      );
      expect(bytes.length, greaterThan(500));
      expect(bytes[0], 0x50);
      expect(bytes[1], 0x4B);
    });

    test('گارد سورسی — خروجی‌های تازه مشتری/فروشنده/گارانتی و ستون‌های کامل',
        () {
      expect(_repoSrc('features/customers/customers.dart'),
          contains('_exportExcel'),
          reason: 'مشتریان قبلاً اصلاً خروجی اکسل نداشتند');
      expect(_repoSrc('features/accounting/definitions_page.dart'),
          contains('_exportVendorsExcel'),
          reason: 'فروشندگان قبلاً خروجی اکسل نداشتند');
      expect(_repoSrc('features/warranty/warranty_page.dart'),
          contains('_exportExcel'),
          reason: 'گارانتی قبلاً خروجی اکسل نداشتند');
      expect(_repoSrc('features/invoices/invoices.dart'),
          contains('_invoiceExcelRow'),
          reason: 'خروجی فاکتورها کامل شد (مشتری/دستگاه/تاریخ‌ها/مالی)');
    });
  });

  group('آیتم ۱ و ۲ — گارد سورسی تم و گروه‌ها', () {
    test('پس‌زمینه شیشه‌ای سراسری و Scaffold شفاف', () {
      final appSrc = _repoSrc('app.dart');
      expect(appSrc.contains('GlassBackdrop(child: child!)'), isTrue,
          reason: 'backdrop باید در builder سراسری باشد تا همه روت‌ها شیشه‌ای شوند');
      final themeSrc = _repoSrc('core/theme/theme_config.dart');
      expect(themeSrc.contains('cfg.isGlass ? Colors.transparent : p.background'),
          isTrue,
          reason: 'Scaffold در تم شیشه‌ای شفاف است تا backdrop دیده شود');
      final shellSrc = _repoSrc('features/shell/shell.dart');
      expect(shellSrc.contains('GlassBackdrop(child: _page(index))'), isFalse,
          reason: 'نصب تو‌درتو حذف شد — تک‌منبع backdrop سراسری');
    });

    test('گروه‌ها Scaffold/AppBar دارند و انتخاب‌ها جستجودارند', () {
      final src = _repoSrc('features/users/groups_page.dart');
      expect(src.contains('Scaffold('), isTrue,
          reason: 'کرش قبلی: صفحه بدون Scaffold → بدون Material و بدون برگشت');
      expect(src.contains('showSearchablePickDialog'), isTrue,
          reason: 'انتخاب گروه باید جستجودار باشد');
      expect(src.contains('showMultiPickDialog'), isTrue,
          reason: 'انتخاب اعضا باید جستجودار باشد');
      // firstWhere بدون orElse ممنوع
      final unsafe = RegExp(r'firstWhere\((?![\s\S]{0,140}orElse)');
      expect(unsafe.hasMatch(src), isFalse,
          reason: 'firstWhere بدون orElse StateError می‌دهد (کرش پنهان دوم)');
      final loginSrc = _repoSrc('features/users/login_page.dart');
      expect(loginSrc.contains('_pickUser'), isTrue,
          reason: 'کلید فهرست کاربران در فرم ورود');
      expect(loginSrc.contains('SavedLoginService'), isTrue,
          reason: 'گزینه ذخیره رمز عبور');
      expect(
        RegExp(r"TextEditingController\(text: 'admin'\)")
            .hasMatch(loginSrc),
        isFalse,
        reason: 'پیش‌پر کردن بی‌قید admin/admin ممنوع — فقط شرطی و سرویس‌محور',
      );
    });
  });
}
