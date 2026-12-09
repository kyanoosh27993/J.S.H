/// v3.6.5 — گارد هفت اصلاح گزارش صاحب برنامه
/// آیتم ۱ — یادداشت فروشنده در جستجو (و نمایش)
/// آیتم ۲ — سیستم برچسب‌ها: جدول متمرکز + ستون‌های tags + سازگاری بک‌آپ قدیمی
/// آیتم ۳ — حذف امن مشتری + ثبت همه جدول‌ها در بک‌آپ
/// آیتم ۴ — امضای مشتری مجزا از امضای فروشگاه (signature_kind + مرجع واقعی)
/// آیتم ۵ — تاریخ و ساعت تحویل کالا در همه قالب‌های پیش‌فرض
/// آیتم ۶ — قالب‌های ورد: خروجی/پارس/رندر + اولویت فایل ویرایش‌شده
/// آیتم ۷ — بخش مستقل انبار در منو
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/backup_service.dart';
import 'package:jsh_service_dashboard/core/services/doc_print_service.dart';
import 'package:jsh_service_dashboard/core/services/docx_template_service.dart';
import 'package:jsh_service_dashboard/core/services/print_form_service.dart';
import 'package:jsh_service_dashboard/core/services/print_targets.dart';
import 'package:jsh_service_dashboard/core/utils.dart';
import 'package:jsh_service_dashboard/core/services/rbac_service.dart';
import 'package:jsh_service_dashboard/features/shell/shell.dart';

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

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v365');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    AppSession.I.currentUser = const AuthUser(
        id: 1,
        username: 'v365-admin',
        displayName: 'ادمین ۳.۶.۵',
        role: kRoleAdmin,
        isActive: true);
  });

  tearDownAll(() async {
    AppSession.I.currentUser = null;
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('آیتم ۲ — سیستم برچسب‌ها', () {
    test('جدول labels با شاخص یکتا ساخته شده است', () async {
      final db = await Db.instance();
      final tables =
          (await db.rawQuery(
                  "SELECT name FROM sqlite_master WHERE type='table' AND name='labels'"))
              .toList();
      expect(tables, isNotEmpty, reason: 'جدول متمرکز برچسب‌ها باید باشد');
      final idx = (await db.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='index' AND name='idx_labels_scope_title'"))
          .toList();
      expect(idx, isNotEmpty);
    });

    test('CRUD برچسب با scope + جلوگیری از تکرار', () async {
      final id1 = await AccountingRepo.addLabel('مشتری قدیمی', 'customer');
      expect(id1, greaterThan(0));
      // تکرار همان عنوان → ignore
      await AccountingRepo.addLabel('مشتری قدیمی', 'customer');
      final titles = await AccountingRepo.labelTitles('customer');
      expect(titles.where((t) => t == 'مشتری قدیمی'), hasLength(1));
      // scope جداست
      await AccountingRepo.addLabel('مشتری قدیمی', 'vendor');
      expect(await AccountingRepo.labelTitles('vendor'),
          contains('مشتری قدیمی'));
      // ویرایش و حذف
      await AccountingRepo.updateLabel(id1, 'مشتری ویژه');
      expect(await AccountingRepo.labelTitles('customer'), contains('مشتری ویژه'));
      await AccountingRepo.deleteLabel(id1);
      expect(await AccountingRepo.labelTitles('customer'),
          isNot(contains('مشتری ویژه')));
      // پاک‌سازی scope فروشنده برای تست‌های بعدی
      for (final r in await AccountingRepo.labels(scope: 'vendor')) {
        await AccountingRepo.deleteLabel(r['id'] as int);
      }
    });

    test('بذر خودکار: برچسب‌های قدیمی مشتری (ستون tag) به فهرست مدیریت می‌آیند',
        () async {
      final db = await Db.instance();
      final id = await db.insert('customers', {
        'name': 'مشتری برچسب‌دار قدیمی',
        'tag': 'بازاریابی',
        'created_at': DateTime.now().toIso8601String(),
      });
      await Db.runLabelSeeds(await Db.instance());
      // هم ستون tags پر شده (سازگاری) هم برچسب در فهرست مدیریت ثبت شده
      final rows = await db
          .query('customers', where: 'id = ?', whereArgs: [id]);
      expect(rows.first['tags'], 'بازاریابی');
      expect(await AccountingRepo.labelTitles('customer'), contains('بازاریابی'));
      await db.delete('customers', where: 'id = ?', whereArgs: [id]);
      final labels = await AccountingRepo.labels(scope: 'customer');
      for (final l in labels) {
        if (l['title'] == 'بازاریابی') {
          await AccountingRepo.deleteLabel(l['id'] as int);
        }
      }
    });

    test('جستجوی مشتری با برچسب چندگانه و یادداشت (آیتم ۱+۲)', () async {
      final c = Customer(name: 'جستجوی برچسبی')
        ..tags = 'VIP، همکار'
        ..note = 'شماره ویژه فروش تلفنی';
      final id = await CustomerRepo.insert(c);
      final byTag = await CustomerRepo.search('همکار');
      expect(byTag.any((x) => x.id == id), isTrue,
          reason: 'جستجو باید tags را بپوشاند');
      final byNote = await CustomerRepo.search('فروش تلفنی');
      expect(byNote.any((x) => x.id == id), isTrue,
          reason: 'جستجو باید note را بپوشاند');
      await CustomerRepo.deleteIfNoDocs(id);
    });

    test('فرم کاربر هم ستون tags دارد (سازگاری بک‌آپ قدیمی)', () async {
      final db = await Db.instance();
      final cols = (await db.rawQuery('PRAGMA table_info(users)'))
          .map((r) => r['name'] as String)
          .toList();
      expect(cols, contains('tags'));
      final vcols = (await db.rawQuery('PRAGMA table_info(vendors)'))
          .map((r) => r['name'] as String)
          .toList();
      expect(vcols, contains('tags'));
      expect(vcols, contains('note'));
    });
  });

  group('آیتم ۱ — یادداشت و جستجوی فروشنده', () {
    test('جستجوی فروشنده بر اساس یادداشت و کد ملی و برچسب', () async {
      final id = await AccountingRepo.addVendor({
        'name': 'فروشنده آزمون یادداشت',
        'phone': '09120000000',
        'national_id': '1234567890',
        'tags': 'لوازم جانبی',
        'note': 'همیشه عصرها تماس بگیر',
      });
      final byNote = await AccountingRepo.vendors(q: 'عصرها تماس');
      expect(byNote.any((v) => v['id'] == id), isTrue,
          reason: 'یادداشت فروشنده باید در جستجو باشد');
      final byNid = await AccountingRepo.vendors(q: '1234567890');
      expect(byNid.any((v) => v['id'] == id), isTrue);
      final byTag = await AccountingRepo.vendors(q: 'لوازم جانبی');
      expect(byTag.any((v) => v['id'] == id), isTrue);
      await AccountingRepo.deleteVendor(id);
    });
  });

  group('آیتم ۳ — حذف امن مشتری', () {
    test('مشتری بدون سند حذف می‌شود؛ مشتری دارای سفارش حذف نمی‌شود', () async {
      final c = Customer(name: 'مشتری حذف‌پذیر');
      final id = await CustomerRepo.insert(c);
      expect(await CustomerRepo.docCountOf(id), 0);
      expect(await CustomerRepo.deleteIfNoDocs(id), isTrue);
      expect(await CustomerRepo.byId(id), isNull);

      final c2 = Customer(name: 'مشتری صاحب سند');
      final id2 = await CustomerRepo.insert(c2);
      final dId = await (await Db.instance()).insert('devices', {
        'customer_id': id2,
        'model': 'A54',
      });
      final code = await TicketRepo.nextCode();
      final t = Ticket(
        code: code,
        customerId: id2,
        deviceId: dId,
        intakeDate: DateTime.now(),
        dueDate: DateTime.now().add(const Duration(days: 2)),
        dueTime: '18:00',
      );
      final tid = await TicketRepo.insert(t);
      expect(await CustomerRepo.deleteIfNoDocs(id2), isFalse,
          reason: 'مشتری دارای سفارش نباید حذف شود');
      await TicketRepo.delete(tid);
      await CustomerRepo.deleteIfNoDocs(id2);
    });

    test('جدول labels در گزارش سلامت بک‌آپ ثبت شده است', () {
      // قاعده همیشگی: هر جدول جدید باید در _countTables باشد — بررسی انعکاسی
      // از طریق wipeAllData در تست زیر و count در verify
      expect(BackupService.countTablesForTest, contains('labels'));
    });
  });

  group('آیتم ۴ — امضای مشتری', () {
    test('ثبت امضا روی تیکت (مسیر + نحوه اخذ) و رفت‌وبرگشت مدل', () async {
      final db = await Db.instance();
      final cId = await db.insert('customers', {
        'name': 'مشتری امضا',
        'created_at': DateTime.now().toIso8601String(),
      });
      final dId = await db.insert('devices', {
        'customer_id': cId,
        'model': 'iPhone 13',
      });
      final code = await TicketRepo.nextCode();
      final t = Ticket(
        code: code,
        customerId: cId,
        deviceId: dId,
        intakeDate: DateTime.now(),
        dueDate: DateTime.now().add(const Duration(days: 1)),
        dueTime: '18:00',
      );
      final tid = await TicketRepo.insert(t);

      // فایل امضای آزمایشی (PNG مینیمال ۱×۱)
      final png = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      ]);
      final sigFile =
          File('${tempDir.path}/sig_test_${DateTime.now().millisecondsSinceEpoch}.png');
      await sigFile.writeAsBytes(png);

      await TicketRepo.updateSignature(tid, sigFile.path, 'stylus');
      final loaded = await TicketRepo.byId(tid);
      expect(loaded!.signaturePath, sigFile.path);
      expect(loaded.signatureKind, 'stylus');

      // قانون ۱۷ — مرجع امضای مشتری فقط خودش است؛ خالی = کادر خالی
      await TicketRepo.updateSignature(tid, '', '');
      final empty = await TicketRepo.byId(tid);
      expect(empty!.signaturePath, isEmpty);
      expect(empty.signatureKind, isEmpty);
    });

    test('گارد سورسی: موتورهای چاپ امضای فروشگاه را در کادر مشتری نمی‌گذارند',
        () async {
      // قانون ۱۷ — در موتورهای رسید/برگشت، تصویر ShopImage.signature فقط
      // باید برای کادر فروشگاه استفاده شود، نه متغیر امضای مشتری
      final receipt = await File(
              'lib/core/services/receipt_print_service.dart')
          .readAsString();
      final a5 = await File('lib/core/services/a5_receipt_service.dart')
          .readAsString();
      final ret =
          await File('lib/core/services/return_print_service.dart')
              .readAsString();
      // فروشگاه‌محور: متغیر امضای مشتری از CustomerSignatureService می‌آید
      expect(receipt, contains('CustomerSignatureService.bytesForTicket'),
          reason: 'کادر امضای مشتری رسید از مرجع تیکت می‌آید');
      expect(a5, contains('CustomerSignatureService.bytesForTicket'));
      expect(ret, contains('CustomerSignatureService.bytesForTicket'));
      // دیگر هیچ متغیری مستقیماً «امضای فروشگاه» را در کادر مشتری نمی‌گذارد:
      // متغیر sigBytes = ShopImage.signature دیگر نباید وجود داشته باشد
      for (final (name, src) in [
        ('receipt', receipt),
        ('a5', a5),
        ('return', ret),
      ]) {
        expect(src.contains('sigBytes = await ShopSettingsService'),
            isFalse,
            reason: '$name: تصویر فروشگاه نباید در متغیر امضای مشتری بریزد');
      }
    });
  });

  group('آیتم ۵ — تاریخ و ساعت تحویل در همه قالب‌ها', () {
    test('توکن تحویل در کاتالوگ همه قالب‌ها هست', () {
      final cat = PrintFormService.fieldCatalog;
      // سفارش‌محور → {due_datetime}
      for (final k in [
        'intake',
        'intake_commitment',
        'delivery',
        'invoice_pre',
        'invoice_final',
        'sales_return',
      ]) {
        expect(cat[k], isNotNull, reason: '$k باید کاتالوگ داشته باشد');
        expect(cat[k]!.containsKey('{due_datetime}'), isTrue,
            reason: '$k باید توکن تحویل داشته باشد');
      }
      // خرید → {p_datetime}
      for (final k in ['purchase_pre', 'purchase_invoice']) {
        expect(cat[k]!.containsKey('{p_datetime}'), isTrue,
            reason: '$k باید توکن تحویل داشته باشد');
      }
      // برگشت خرید → {r_datetime}
      expect(cat['purchase_return']!.containsKey('{r_datetime}'), isTrue);
    });

    test('قالب‌های پیش‌فرض بلوک تحویل دارند', () {
      for (final k in [
        'intake',
        'intake_commitment',
        'delivery',
        'invoice_pre',
        'invoice_final',
        'purchase_pre',
        'purchase_invoice',
        'sales_return',
        'purchase_return',
      ]) {
        final t = PrintFormService.defaultTemplate(k);
        expect(t, isNotNull, reason: '$k');
        final hasDelivery = t!.blocks.any((b) =>
            b.value.contains('{due_datetime}') ||
            b.value.contains('{p_datetime}') ||
            b.value.contains('{r_datetime}'));
        expect(hasDelivery, isTrue,
            reason: 'قالب پیش‌فرض $k باید تاریخ و ساعت تحویل کالا داشته باشد');
      }
    });

    test('داده فاکتور فروش توکن تحویل را با مقدار واقعی پر می‌کند', () async {
      final db = await Db.instance();
      final cId = await db.insert('customers', {
        'name': 'مشتری تحویل',
        'created_at': DateTime.now().toIso8601String(),
      });
      final dId = await db.insert('devices', {
        'customer_id': cId,
        'model': 'S24',
      });
      final code = await TicketRepo.nextCode();
      final t = Ticket(
        code: code,
        customerId: cId,
        deviceId: dId,
        intakeDate: DateTime.now(),
        dueDate: DateTime(2026, 3, 10),
        dueTime: '17:45',
      );
      final tid = await TicketRepo.insert(t);
      final loaded = await TicketRepo.byId(tid);
      final customer = (await CustomerRepo.byId(cId))!;
      final device = (await DeviceRepo.byId(dId))!;
      final data = await PrintFormService.invoiceData(
        inv: {
          'number': 'INV-1',
          'issued_at': DateTime.now().toIso8601String(),
          'total': 100000,
          'discount': 0,
          'paid': 0,
          'note': '',
        },
        ticket: loaded!,
        customer: customer,
        device: device,
      );
      expect(data['{due_datetime}'], isNot(isEmpty));
      expect(data['{due_datetime}']!, contains('17:45'.convertDigitsFa()));
      await TicketRepo.delete(tid);
    });
  });

  group('آیتم ۶ — قالب‌های ورد', () {
    test('خروجی همه قالب‌ها × همه کاغذها ساخته می‌شود (۴۰ فایل + راهنما)',
        () async {
      final n = await DocxTemplateService.exportAll(force: true);
      expect(n, 40, reason: '۱۰ قالب × ۴ کاغذ');
      final root = await DocxTemplateService.templatesRoot();
      final dirs = Directory(root).listSync().whereType<Directory>().toList();
      expect(dirs.length, greaterThanOrEqualTo(10));
      for (final d in dirs) {
        final files = d.listSync().map((e) => e.path).toList();
        expect(files.any((f) => f.endsWith('راهنما.txt')), isTrue,
            reason: 'هر پوشه قالب باید راهنما داشته باشد: ${d.path}');
      }
    });

    test('فایل docx ساخته‌شده ساختار ZIP/OOXML معتبر دارد', () async {
      final f = File(await DocxTemplateService.docxPath(
          'invoice_final', PrintFormat.a4));
      expect(await f.exists(), isTrue);
      final bytes = await f.readAsBytes();
      // امضای ZIP
      expect(bytes[0], 0x50);
      expect(bytes[1], 0x4B);
      // پارس پاراگراف‌ها
      final elements = DocxTemplateService.parseDocx(bytes);
      expect(elements.whereType<dynamic>(), isNotEmpty);
      final texts =
          elements.whereType<DocxPara>().map((e) => e.text).join('\n');
      expect(texts, contains('{items_table}'),
          reason: 'قالب فاکتور باید جدول اقلام را نگه دارد');
      expect(texts, contains('{due_datetime}'),
          reason: 'قالب ورد هم باید توکن تحویل را داشته باشد');
    });

    test('رندر فایل ورد → PDF معتبر با داده واقعی', () async {
      final f = File(await DocxTemplateService.docxPath(
          'invoice_final', PrintFormat.a4));
      final pdf = await DocxTemplateService.renderDocxBytes(
        docxBytes: await f.readAsBytes(),
        format: PrintFormat.a4,
        data: {
          '{shop_name}': 'فروشگاه آزمون',
          '{invoice_number}': 'INV-100',
          '{invoice_date}': '۱۴۰۵/۰۹/۱۷',
          '{due_datetime}': '۱۴۰۵/۰۹/۲۰ — ۱۷:۴۵',
          '{customer_name}': 'مشتری آزمون',
          '{total}': '۱۰۰٬۰۰۰',
          '{net}': '۱۰۰٬۰۰۰',
        },
        items: [
          ['صفحه نمایش', '1', '50000', '50000'],
        ],
      );
      expect(pdf.length, greaterThan(500));
      // امضای PDF
      expect(pdf[0], 0x25); // %
      expect(pdf[1], 0x50); // P
      expect(pdf[2], 0x44); // D
      expect(pdf[3], 0x46); // F
    });

    test('اولویت ورد v3.7: چاپ فقط از فایل ورد — حتی دست‌نخورده و حتی انتخاب قدیمی «پیش‌فرض»',
        () async {
      await DocxTemplateService.exportAll(force: true);
      // دست‌نخورده: ویرایش‌شده نیست
      expect(
          await DocxTemplateService.isUserEdited(
              'purchase_invoice', PrintFormat.a4),
          isFalse);
      // v3.7 بند ۵ — چاپ فقط وردی: حتی مقدار قدیمی 'default' به فایل ورد
      // هدایت می‌شود (فایلِ تولیدِ برنامه همان قالب وردی پیش‌فرض است)
      final r0 = await DocPrintService.tryDocxRender(
        formKey: 'purchase_invoice',
        format: PrintFormat.a4,
        template: 'default',
        dataBuilder: () async => {'{p_number}': 'P1'},
      );
      expect(r0, isNotNull, reason: 'چاپ فقط وردی — فایل ورد مبناست');
      expect(r0!.bytes, isNotNull);
      // فایل دست‌نخورده + قالب custom → باز هم ورد (موتور داخلی مسیر چاپ نیست)
      final r1 = await DocPrintService.tryDocxRender(
        formKey: 'purchase_invoice',
        format: PrintFormat.a4,
        template: 'custom',
        dataBuilder: () async => {'{p_number}': 'P1'},
      );
      expect(r1, isNotNull, reason: 'چاپ فقط وردی — فایل ورد غایب نیست');
      // حالا کاربر فایل را در «Word» ویرایش می‌کند (بایت متفاوت)
      final f = File(await DocxTemplateService.docxPath(
          'purchase_invoice', PrintFormat.a4));
      final orig = await f.readAsBytes();
      final edited = Uint8List.fromList([...orig, ...utf8.encode('<!-- edited -->')]);
      await f.writeAsBytes(edited, flush: true);
      expect(
          await DocxTemplateService.isUserEdited(
              'purchase_invoice', PrintFormat.a4),
          isTrue);
      final r2 = await DocPrintService.tryDocxRender(
        formKey: 'purchase_invoice',
        format: PrintFormat.a4,
        template: 'custom',
        dataBuilder: () async => {
          '{p_number}': 'P-9',
          '{p_date}': '۱۴۰۵/۰۹/۱۷',
          '{p_datetime}': '۱۴۰۵/۰۹/۱۷ — ۰۹:۳۰',
          '{vendor_name}': 'فروشنده آزمون',
        },
        items: [
          ['قلم ۱', '2', '1000', '2000', 'انبار مرکزی'],
        ],
        itemColumns: const ['شرح', 'تعداد', 'مبلغ واحد', 'جمع', 'انبار'],
      );
      expect(r2, isNotNull, reason: 'فایل ویرایش‌شده باید رندر ورد شود');
      expect(r2!.bytes![0], 0x25, reason: 'خروجی PDF است');
      // بازگشت به پیش‌فرض: حذف فایل
      await f.delete();
      expect(
          await DocxTemplateService.isUserEdited(
              'purchase_invoice', PrintFormat.a4),
          isFalse);
    });

    test('اندازه صفحه هر کاغذ در خود فایل ورد ثبت شده است', () async {
      for (final (fmt, w) in [
        (PrintFormat.a4, '11906'),
        (PrintFormat.a5, '8390'),
        (PrintFormat.t58, '3288'),
        (PrintFormat.t80, '4536'),
      ]) {
        final f = File(
            await DocxTemplateService.docxPath('intake', fmt));
        final arc =
            ZipDecoder().decodeBytes(await f.readAsBytes());
        final xml = String.fromCharCodes(
            arc.files.firstWhere((e) => e.name == 'word/document.xml').content
                as List<int>);
        expect(xml.contains('w:w="$w"'), isTrue,
            reason: '${fmt.name} باید pgSz عرض $w داشته باشد');
      }
    });
  });

  group('آیتم ۷ — بخش مستقل انبار در منو', () {
    test('آیتم‌های انبار در منو هستند و گروه انبار دارد', () {
      final snap = MainShell.menuRegistrySnapshot();
      final labels = snap.map((e) => e.$1).toList();
      expect(labels, contains('کالاها'));
      expect(labels, contains('موجودی انبار'),
          reason: 'دسترسی یک‌کلیکی موجودی انبار (آیتم ۷)');
      expect(labels, contains('گزارشات انبار'),
          reason: 'گزارشات انبار باید آیتم مستقل باشد (آیتم ۷)');
      // کلیدها در RbacPages — ممیزی رجیستری
      final violations = RbacPages.auditMenuConsistency(snap);
      expect(violations, isEmpty);
    });
  });
}

extension on String {
  /// تبدیل ارقام برای مقایسه — «17:45» → «۱۷:۴۵»
  String convertDigitsFa() {
    const fa = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
    final sb = StringBuffer();
    for (final ch in runes) {
      if (ch >= 0x30 && ch <= 0x39) {
        sb.write(fa[ch - 0x30]);
      } else {
        sb.writeCharCode(ch);
      }
    }
    return sb.toString();
  }
}
