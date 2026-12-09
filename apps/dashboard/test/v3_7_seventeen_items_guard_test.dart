/// v3.7 — گارد هفده اصلاح پرامپت 3.7 (۱۶ بند گزارش صاحب برنامه + آیکن)
/// بند ۱ — تغییر اجباری نام‌کاربری+رمز (admin حذف می‌شود و دیگر بازنمی‌گردد)
/// بند ۲ — تم پیش‌فرض Glass Black
/// بند ۳ — راهنمای ورد: توکن‌های جدید + قواعد سایز کاغذ/فونت/همگامی بوم
/// بند ۴ — سایز کاغذ ورد↔بوم + فونت هوشمند ویندوز
/// بند ۵ — چاپ فقط وردی + exportOne (همگامی بوم→ورد)
/// بند ۶ — docKey تحویل/اقرار در رجیستری
/// بند ۷-۱۶ — توکن‌ها: assigned_to، برآورد اولیه/مانده، قطعی/پرداختی/مانده،
///            QR ۹گانه، پترن گرافیکی، پترن ندارد، کد/رمز، اقلام انتخابی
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
import 'package:jsh_service_dashboard/core/utils.dart';
import 'package:jsh_service_dashboard/core/constants.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/doc_registry.dart';
import 'package:jsh_service_dashboard/core/services/docx_template_service.dart';
import 'package:jsh_service_dashboard/core/services/print_form_service.dart';
import 'package:jsh_service_dashboard/core/services/print_targets.dart';
import 'package:jsh_service_dashboard/core/services/windows_font_resolver.dart';
import 'package:jsh_service_dashboard/core/theme/theme_config.dart';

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

Uint8List _docx(String documentXml) {
  final arc = Archive();
  final xmlBytes = utf8.encode(documentXml);
  arc.addFile(ArchiveFile('word/document.xml', xmlBytes.length, xmlBytes));
  final ct = utf8.encode('<Types/>');
  arc.addFile(ArchiveFile('[Content_Types].xml', ct.length, ct));
  return Uint8List.fromList(ZipEncoder().encode(arc) as List<int>);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v37');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    AppSession.I.currentUser = const AuthUser(
        id: 1,
        username: 'tester',
        displayName: 'تستر',
        role: kRoleAdmin,
        isActive: true,
        perms: {});
  });

  // ───── بند ۱ — تغییر اجباری نام‌کاربری و رمز ─────
  test('بند ۱-الف: اعتبارسنجی‌های changeUsernameAndPassword', () async {
    final uid = (await UserRepo.byUsernameRow('admin'))!['id'] as int;
    expect(await AuthService.changeUsernameAndPassword(
        userId: uid, newUsername: 'ab', newPassword: 'Xy123456'),
        contains('۳'));
    expect(await AuthService.changeUsernameAndPassword(
        userId: uid, newUsername: 'admin', newPassword: 'Xy123456'),
        contains('admin'));
    expect(await AuthService.changeUsernameAndPassword(
        userId: uid, newUsername: 'ali reza', newPassword: 'Xy123456'),
        contains('انگلیسی'));
    expect(await AuthService.changeUsernameAndPassword(
        userId: uid, newUsername: 'shopadmin', newPassword: 'admin'),
        contains('admin'));
    expect(await AuthService.changeUsernameAndPassword(
        userId: uid, newUsername: 'shopadmin', newPassword: 'abc'),
        contains('۶'));
  });

  test('بند ۱-ب: تغییر موفق → admin حذف و دیگر بازنمی‌گردد + لاگین جدید', () async {
    final uid = (await UserRepo.byUsernameRow('admin'))!['id'] as int;
    final err = await AuthService.changeUsernameAndPassword(
        userId: uid, newUsername: 'shop-admin', newPassword: 'S3cure!pw');
    expect(err, isNull);
    // adminStillDefault دیگر true نیست
    expect(await AuthService.adminStillDefault(), isFalse);
    // username 'admin' دیگر وجود ندارد
    expect(await UserRepo.byUsernameRow('admin'), isNull);
    final row = await UserRepo.byUsernameRow('shop-admin');
    expect(row, isNotNull);
    // ensureSeeded دیگر admin بازنمی‌سازد (شرط جدید admin-role)
    await AuthService.ensureSeeded();
    expect(await UserRepo.byUsernameRow('admin'), isNull,
        reason: 'بذر admin نباید پس از تغییر اجباری دوباره ساخته شود');
    // ورود با اکانت جدید
    final (u, e) = await AuthService.login('shop-admin', 'S3cure!pw');
    expect(e, isEmpty);
    expect(u?.username, 'shop-admin');
  });

  test('بند ۱-ج: گارد سورسی — لاگین مرکزی گوشی admin پیش‌فرض را رد می‌کند', () {
    final src = _repoSrc('core/services/mobile_link_service.dart');
    expect(src.contains('adminStillDefault'), isTrue);
    expect(src.contains('ورود با admin پیش‌فرض ممنوع است'), isTrue);
    expect(src.contains("'must_change_password': false"), isTrue,
        reason: 'گوشی اجباری به تعویض رمز ندارد');
  });

  // ───── بند ۲ — تم پیش‌فرض Glass Black ─────
  test('بند ۲: تم پیش‌فرض Glass Black است نه تیره مدرن', () {
    expect(ThemeConfig().preset, 'darkGlass');
    expect(ThemePresetX.fromKey('unknown-key'), ThemePreset.darkGlass);
    expect(ThemeConfig().presetEnum.labelFa, 'Glass Black');
  });

  // ───── بند ۴ — سایز کاغذ ورد + فونت هوشمند ─────
  test('بند ۴-الف: تشخیص سایز کاغذ فایل ورد (twips → A4/A5/58/80)', () {
    expect(DocxTemplateService.detectPaperKind(
        _docx('<w:body><w:sectPr><w:pgSz w:w="11906" w:h="16838"/></w:sectPr></w:body>')),
        'a4');
    expect(DocxTemplateService.detectPaperKind(
        _docx('<w:sectPr><w:pgSz w:w="8391" w:h="11906"/></w:sectPr>')),
        'a5');
    expect(DocxTemplateService.detectPaperKind(
        _docx('<w:sectPr><w:pgSz w:w="4535" w:h="11338"/></w:sectPr>')),
        't80');
    expect(DocxTemplateService.detectPaperKind(
        _docx('<w:sectPr><w:pgSz w:w="3288" w:h="11338"/></w:sectPr>')),
        't58');
    expect(DocxTemplateService.detectPaperKind(
        _docx('<w:sectPr></w:sectPr>')), isNull);
    final pg = DocxTemplateService.docxPageSizeTwips(
        _docx('<w:sectPr><w:pgSz w:w="11906" w:h="16838"/></w:sectPr>'));
    expect(pg, isNotNull);
    expect(pg!.$1, 11906);
  });

  test('بند ۴-ب: استخراج فونت‌های فایل ورد + رزولور ویندوز', () {
    final names = DocxTemplateService.docxFontNames(_docx(
        '<w:rPr><w:rFonts w:ascii="B Nazanin" w:hAnsi="B Nazanin"/></w:rPr>'));
    expect(names, contains('B Nazanin'));
    expect(WindowsFontResolver.isBundled('Vazirmatn'), isTrue);
    // روی لینوکس (تست) همیشه null — فونت پیش‌فرض
    expect(() async => await WindowsFontResolver.findFile('B Nazanin'),
        returnsNormally);
  });

  // ───── بند ۳/۵ — exportOne + راهنمای جدید + همگامی بوم→ورد ─────
  test('بند ۳/۵: exportOne فایل‌های ورد و راهنمای کامل می‌سازد', () async {
    final n = await DocxTemplateService.exportOne('intake');
    expect(n, 4);
    final a4 = File('${tempDir.path}/support/templates/01_رسید-سپردن/A4.docx');
    expect(a4.existsSync(), isTrue);
    final guide = File('${tempDir.path}/support/templates/01_رسید-سپردن/راهنما.txt');
    expect(guide.existsSync(), isTrue);
    final g = guide.readAsStringSync();
    expect(g, contains('{qrcode}'));
    expect(g, contains('{pattern_graphic}'));
    expect(g, contains('{assigned_to}'));
    expect(g, contains('{device_code}'));
    expect(g, contains('اندازه کاغذ'));
    expect(g, contains('فونت هوشمند'));
    // پس از exportOne فایل «ویرایش کاربر» نیست (هش برابر)
    expect(await DocxTemplateService.isUserEdited('intake', PrintFormat.a4),
        isFalse);
    // ویرایش کاربر → هش عوض می‌شود → isUserEdited true
    await File('${tempDir.path}/support/templates/01_رسید-سپردن/A4.docx')
        .writeAsBytes([1, 2, 3], flush: true);
    expect(await DocxTemplateService.isUserEdited('intake', PrintFormat.a4),
        isTrue);
    // exportOne مجدد نسخه برنامه را برمی‌گرداند (همگامی بوم→ورد)
    await DocxTemplateService.exportOne('intake');
    expect(await DocxTemplateService.isUserEdited('intake', PrintFormat.a4),
        isFalse);
  });

  test('بند ۵-ب: گارد سورسی — دیالوگ گزینه پیش‌فرض داخلی را حذف می‌کند', () {
    final dlg = _repoSrc('shared/widgets/print_target_dialog.dart');
    expect(dlg.contains("c.\$1 != 'default'"), isTrue);
    final dp = _repoSrc('core/services/doc_print_service.dart');
    expect(dp.contains('DocxTemplateService.exportOne(formKey)'), isTrue,
        reason: 'فایل ورد غایب خودکار ساخته می‌شود');
    expect(dp.contains('patternGraphicBytes'), isTrue);
  });

  // ───── بند ۶ — docKey تحویل/اقرار ─────
  test('بند ۶: تحویل کالا و اقرار مشتری در رجیستری ورد هستند', () {
    expect(DocTemplateRegistry.byKey('ticket.delivery'), isNotNull);
    expect(DocTemplateRegistry.byKey('ticket.intake_commitment'), isNotNull);
    expect(DocTemplateRegistry.byKey('ticket.delivery')!.formKey, 'delivery');
  });

  // ───── بند ۷/۸/۱۶ — توکن‌های مالی و واگذاری از داده واقعی ─────
  test('بند ۷/۸/۱۶: intakeData — assigned_to، برآورد/مانده، قطعی/پرداختی/مانده',
      () async {
    final custId = await CustomerRepo.insert(Customer(name: 'مشتری گارد'));
    final devId = await DeviceRepo.insert(Device(customerId: custId, model: 'A54'));
    final adminRow = await UserRepo.byUsernameRow('shop-admin');
    final t = Ticket(
      code: 'G37-1',
      customerId: custId,
      deviceId: devId,
      intakeDate: DateTime(2026, 12, 9),
      dueDate: DateTime(2026, 12, 14),
      estimateAmount: 500000,
      depositAmount: 100000,
      lockPattern: '1-5-9',
      devicePassword: '',
      assignedTo: adminRow!['id'] as int,
    )
      ..phoneState = 'سالم';
    final tid = await TicketRepo.insert(t);
    t.id = tid;
    // خدمات ۲۰۰هزار + قطعه ۵۰هزار×۲ + تخفیف ۳۰هزار → قطعی ۲۷۰هزار
    await TicketItemRepo.insert(TicketItem(
        ticketId: tid, description: 'تعویض فیش', qty: 1, price: 200000));
    await TicketItemRepo.insert(TicketItem(
        ticketId: tid,
        description: 'باتری',
        qty: 2,
        price: 50000,
        kind: 'part'));
    await TicketItemRepo.insert(TicketItem(
        ticketId: tid,
        description: 'تخفیف وفاداری',
        qty: 1,
        price: 30000,
        type: 'discount'));
    // پرداختی‌ها: بیعانه ۱۰۰هزار + پرداخت بعدی ۵۰هزار
    await PaymentRepo.insert(
        Payment(ticketId: tid, amount: 100000, kind: 'deposit'));
    await PaymentRepo.insert(
        Payment(ticketId: tid, amount: 50000, kind: 'payment'));

    final data = await PrintFormService.intakeData(
        ticket: t, customer: (await CustomerRepo.byId(custId))!, device: (await DeviceRepo.byId(devId))!);
    expect(data['{assigned_to}'], isNotEmpty,
        reason: 'بند ۷ — نام کارمند واگذاری‌شده');
    expect(data['{estimate}'], moneyToman(500000));
    expect(data['{estimate_remaining}'], moneyToman(400000),
        reason: 'بند ۸ — مانده برآورد پس از بیعانه');
    expect(data['{final_cost}'], moneyToman(270000),
        reason: 'بند ۱۶ — هزینه قطعی از خدمات/قطعات');
    expect(data['{paid_total}'], moneyToman(150000));
    expect(data['{balance_due}'], moneyToman(120000));
    expect(data['{device_code}'], 'کد/رمز ندارد',
        reason: 'بند ۱۳ — پیام صریح نبود کد/رمز');
    expect(data['{pattern}'], '1-5-9');
    // QR بند ۱۰ — خط اول کد سفارش + ۸ ردیف با اینتر
    final qr = PrintFormService.intakeQrData(data);
    final lines = qr.split('\n');
    expect(lines.first, 'G37-1');
    expect(lines.length, 8);
    // بدون تاریخ پذیرش → خالی (سند غیرپذیرشی)
    expect(
        PrintFormService.intakeQrData({'{code}': 'X1'}), isEmpty);
  });

  // ───── بند ۱۱ — پترن گرافیکی در دیتابیس + توکن ─────
  test('بند ۱۱: ستون‌های پترن گرافیکی/کد رمز در DB و مدل (مهاجرت)', () async {
    final db = await Db.instance();
    final custId = await CustomerRepo.insert(Customer(name: 'مشتری پترن'));
    final devId = await DeviceRepo.insert(Device(customerId: custId, model: 'S23'));
    final t = Ticket(
      code: 'G37-2',
      customerId: custId,
      deviceId: devId,
      intakeDate: DateTime(2026, 12, 9),
      dueDate: DateTime(2026, 12, 15),
      lockPattern: '2-4-6',
      devicePassword: '1a2b',
      lockPatternPng: 'iVBORw0KGgo=',
    );
    final tid = await TicketRepo.insert(t);
    final rows = await db.query('tickets', where: 'id = ?', whereArgs: [tid]);
    expect(rows, hasLength(1));
    expect((rows.first['device_password'] ?? '') as String, '1a2b');
    expect((rows.first['lock_pattern_png'] ?? '') as String, 'iVBORw0KGgo=');
    final back = Ticket.fromMap(rows.first);
    expect(back.devicePassword, '1a2b');
    expect(back.lockPatternPng, 'iVBORw0KGgo=');
    // توکن‌ها در کاتالوگ
    expect(PrintFormService.fieldCatalog['intake']!.keys, contains('{pattern_graphic}'));
    expect(PrintFormService.fieldCatalog['intake']!.keys, contains('{qrcode}'));
    expect(PrintFormService.fieldCatalog['intake']!.keys, contains('{device_code}'));
    expect(PrintFormService.fieldCatalog['intake']!.keys, contains('{assigned_to}'));
    expect(PrintFormService.blockTypeLabels.keys, contains('pattern_graphic'));
    expect(PrintFormService.blockTypeLabels.keys, contains('services_table'));
  });

  // ───── بند ۱۲/۱۴ — برچسب برآورد اولیه ─────
  test('بند ۱۴: برچسب «هزینه برآورد اولیه» جایگزین احتمالی', () {
    expect(PrintFormService.fieldCatalog['intake']!['{estimate}'],
        'هزینه برآورد اولیه');
    expect(PrintFormService.fieldCatalog['intake_commitment']!['{estimate}'],
        'هزینه برآورد اولیه');
    expect(
        _repoSrc('features/intake/intake.dart').contains('هزینه برآورد اولیه'),
        isTrue);
    expect(
        _repoSrc('features/intake/intake.dart').contains('قیمت احتمالی'),
        isFalse);
  });

  // ───── بند ۱۵ — فقط اقلام انتخاب‌شده ─────
  test('بند ۱۵: گارد سورسی — چک‌لیست فقط انتخاب‌شده‌ها', () {
    final src = _repoSrc('core/services/print_form_service.dart');
    expect(src.contains("final chosen = allAcc.where((a) => selAcc.contains(a))"),
        isTrue);
    expect(src.contains('if (chosen.isEmpty) return pw.SizedBox();'), isTrue);
  });

  // ───── بند ۱۰ — QR موتورها از intakeQrData ─────
  test('بند ۱۰: گارد سورسی — موتور PDF/DOCX از intakeQrData استفاده می‌کنند', () {
    final src = _repoSrc('core/services/print_form_service.dart');
    expect(src.contains('final intakeQr = intakeQrData(data)'), isTrue);
    final dx = _repoSrc('core/services/docx_template_service.dart');
    expect(dx.contains('PrintFormService.intakeQrData(data)'), isTrue);
  });

  // ───── بند ۴/۱۰/۱۱/۱۲ — رندر دودویی قالب وردی با توکن‌های جدید ─────
  test('بند ۴-ج: رندر ورد با توکن‌های ساختاری جدید کرش نمی‌کند', () async {
    final userDocx = _docx(
        '<w:body><w:sectPr><w:pgSz w:w="11906" w:h="16838"/></w:sectPr>'
        '<w:p><w:r><w:t>رسید {code}</w:t></w:r></w:p>'
        '<w:p><w:r><w:t>{pattern}</w:t></w:r></w:p>'
        '<w:p><w:r><w:t>{pattern_graphic}</w:t></w:r></w:p>'
        '<w:p><w:r><w:t>{qrcode}</w:t></w:r></w:p>'
        '<w:p><w:r><w:t>{device_code}</w:t></w:r></w:p>'
        '<w:p><w:r><w:t>{services_table}</w:t></w:r></w:p>'
        '<w:p><w:r><w:t>{checklist}</w:t></w:r></w:p>'
        '<w:p><w:r><w:t>{totals}</w:t></w:r></w:p>'
        '</w:body>');
    final data = <String, String>{
      '{code}': 'G37-9',
      '{pattern}': '1-5-9',
      '{device_code}': '1234',
      '{intake_date}': '۱۴۰۵/۰۹/۱۸',
      '{final_cost}': moneyToman(270000),
      '{balance_due}': moneyToman(120000),
    };
    // نقطه‌یابی: هر توکن ساختاری به‌تنهایی رندر شود (اول اجرا می‌شود)
    final solo = <String>['{pattern}', '{pattern_graphic}', '{qrcode}',
        '{device_code}', '{services_table}', '{checklist}', '{totals}'];
    for (final tk in solo) {
      final doc = _docx('<w:p><w:r><w:t>$tk</w:t></w:r></w:p>');
      String? err;
      Uint8List? pdf;
      try {
        pdf = await DocxTemplateService.renderDocxBytes(
            docxBytes: doc, format: PrintFormat.a4, data: data);
      } catch (e) {
        err = e.toString();
      }
      expect(err, isNull, reason: 'token $tk → $err');
      expect(pdf, isNotEmpty, reason: 'token $tk');
    }
    final pdf1 = await DocxTemplateService.renderDocxBytes(
        docxBytes: userDocx, format: PrintFormat.a4, data: data);
    expect(pdf1, isNotEmpty);
    // پترن خالی → «پترن ندارد» در داده مؤثر (بند ۱۲) — رندر بدون خطا
    final pdf2 = await DocxTemplateService.renderDocxBytes(
        docxBytes: userDocx,
        format: PrintFormat.a4,
        data: <String, String>{'{code}': 'G37-9'});
    expect(pdf2, isNotEmpty);
    // گرافیک ذخیره‌شده → مسیر PNG (بند ۱۱)
    final pdf3 = await DocxTemplateService.renderDocxBytes(
        docxBytes: userDocx,
        format: PrintFormat.a4,
        data: data,
        patternGraphicBytes: Uint8List.fromList([1, 2, 3, 4]));
    expect(pdf3, isNotEmpty);
  });
}
