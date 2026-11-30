/// تست‌های v0.14.3 — فرم‌های پیش‌فرض چاپ (فایل ورد)، مبلغ به حروف،
/// حذف کامل سازنده از گزارش‌ها (بند ۱ نسخه ۳) و رفع جابجایی منوی فرم‌ها
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/utils.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/home_stats_service.dart';
import 'package:jsh_service_dashboard/core/services/print_form_service.dart';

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
  late String tempBase;
  late int creatorId;
  late int userId;

  setUpAll(() async {
    final t = await Directory.systemTemp.createTemp('jsh_phase10_test');
    tempBase = t.path;
    PathProviderPlatform.instance = _FakePathProvider(tempBase);
    final db = await Db.instance();
    final creator = await db.query('users',
        where: 'role = ?', whereArgs: [kRoleCreator]);
    creatorId = creator.first['id'] as int;
    final (uid, err) = await UserRepo.create(
      username: 'karbar',
      displayName: 'کاربر فروشگاه',
      role: kRoleUser,
      password: 'pass1234',
    );
    expect(err, isEmpty);
    userId = uid!;
  });

  tearDownAll(() async {
    Db.reset();
    try {
      await Directory(tempBase).delete(recursive: true);
    } catch (_) {}
  });

  group('مبلغ به حروف فارسی (جمع به حروف فرم ورد)', () {
    test('مقدارهای پایه', () {
      expect(numberToPersianWords(0), 'صفر');
      expect(numberToPersianWords(1), 'یک');
      expect(numberToPersianWords(9), 'نه');
      expect(numberToPersianWords(10), 'ده');
      expect(numberToPersianWords(13), 'سیزده');
      expect(numberToPersianWords(20), 'بیست');
      expect(numberToPersianWords(21), 'بیست و یک');
      expect(numberToPersianWords(100), 'صد');
      expect(numberToPersianWords(101), 'صد و یک');
      expect(numberToPersianWords(200), 'دویست');
      expect(numberToPersianWords(315), 'سیصد و پانزده');
      expect(numberToPersianWords(999), 'نهصد و نود و نه');
    });

    test('هزار و میلیون و میلیارد', () {
      expect(numberToPersianWords(1000), 'هزار'); // «یک هزار» نمی‌گوییم
      expect(numberToPersianWords(1001), 'هزار و یک');
      expect(numberToPersianWords(200000), 'دویست هزار');
      expect(numberToPersianWords(2500000), 'دو میلیون و پانصد هزار');
      expect(numberToPersianWords(30000000), 'سی میلیون');
      expect(numberToPersianWords(1234567),
          'یک میلیون و دویست و سی و چهار هزار و پانصد و شصت و هفت');
      expect(numberToPersianWords(1000000000), 'یک میلیارد');
      expect(numberToPersianWords(2100000), 'دو میلیون و صد هزار');
    });
  });

  group('قالب‌های پیش‌فرض فایل ورد (v0.14.3)', () {
    test('هر چهار فرم پیش‌فرض وجود دارند', () {
      expect(PrintFormService.defaultTemplate('intake'), isNotNull);
      expect(
          PrintFormService.defaultTemplate('intake_commitment'), isNotNull);
      expect(PrintFormService.defaultTemplate('delivery'), isNotNull);
      expect(PrintFormService.defaultTemplate('test_ok'), isNotNull);
      // نسخه ۳ — فاز ۲ (بند ۴ گزارش کاربر): پیش‌فاکتور و فاکتور قطعی فروش
      // قالب پیش‌فرض A5 گرفتند (موارد استاندارد فاکتور + سربرگ سه‌خانه‌ای)
      expect(PrintFormService.defaultTemplate('invoice_final'), isNotNull);
      expect(PrintFormService.defaultTemplate('invoice_pre'), isNotNull);
    });

    test('فرم کارگاه: پترن + جدول عیوب و قطعات + امضاء', () {
      final t = PrintFormService.defaultTemplate('intake')!;
      final types = t.blocks.map((b) => b.type).toSet();
      expect(types.contains('pattern'), isTrue); // گراف + رشته اعداد
      expect(types.contains('workshop_table'), isTrue);
      expect(types.contains('lfield'), isTrue);
      // سطرهای فایل ورد: تاریخ ورود، نام مشتری، مدل، تعمیرکار، عیب، وضعیت ظاهری
      final labels = t.blocks.map((b) => b.label).join(' | ');
      expect(labels, contains('تاریخ ورود'));
      expect(labels, contains('نام مشتری'));
      expect(labels, contains('عیب دستگاه'));
      expect(labels, contains('وضعیت ظاهری دستگاه'));
    });

    test('فرم تعهد: توجه‌ها با تیک + چک‌لیست + اقرار با توکن مشتری', () {
      final t = PrintFormService.defaultTemplate('intake_commitment')!;
      final texts = t.blocks.where((b) => b.type == 'text').toList();
      final all = texts.map((b) => b.value).join('\n');
      expect(all, contains('توجه :'));
      expect(all, contains('✓ آوردن فیش تعمیر گوشی شناخته می شود'));
      expect(all, contains('هزینه تعمیر گوشی تا مبلغ ۲۰۰,۰۰۰ تومان'));
      expect(all, contains('منطقة تحویل داده شده به مشتری :'));
      expect(all, contains('{customer_name}')); // جای‌گذاری خودکار نام مشتری
      expect(all, contains('{national_id}'));
      expect(t.blocks.any((b) => b.type == 'checklist'), isTrue);
      // نام و امضاء تحویل گیرنده + امضاء مشتری
      expect(all, contains('نام و امضاء تحویل گیرنده:'));
      expect(all, contains('امضاء مشتری :'));
    });

    test('فرم تحویل و فرم تست — اقرارنامه با توکن نام و کدملی', () {
      final d = PrintFormService.defaultTemplate('delivery')!;
      final k = PrintFormService.defaultTemplate('test_ok')!;
      final dText = d.blocks.where((b) => b.type == 'text').map((b) => b.value).join('\n');
      final kText = k.blocks.where((b) => b.type == 'text').map((b) => b.value).join('\n');
      expect(dText, contains('اقلام تحویل شده به مشتری:'));
      expect(dText, contains('هیچگونه ادعایی ندارم'));
      expect(dText, contains('{customer_name}'));
      expect(kText, contains('کلیه قسمت های گوشی خود را تست کرده ام'));
      expect(kText, contains('{national_id}'));
      expect(d.blocks.any((b) => b.type == 'checklist'), isTrue);
    });

    test('بلوک با برچسب در JSON ذخیره و بازخوانی می‌شود', () {
      final b = PrintBlock(
        id: 'x1',
        type: 'lfield',
        value: '{customer_name}',
        label: 'نام مشتری',
      );
      final back = PrintBlock.fromJson(b.toJson());
      expect(back.label, 'نام مشتری');
      expect(back.value, '{customer_name}');
      expect(back.type, 'lfield');
    });

    test('resolve — بدون قالب شخصی، پیش‌فرض ورد برمی‌گردد؛ با ذخیره، شخصی', () async {
      final def = await PrintFormService.resolve('intake');
      expect(def, isNotNull);
      expect(def!.blocks, isNotEmpty);
      // ذخیره قالب شخصی — یک جزء اضافه
      final custom = PrintFormTemplate(formKey: 'intake');
      custom.blocks.add(PrintBlock(id: 'c1', type: 'text', value: 'سربرگ من'));
      await PrintFormService.save(custom);
      final now = await PrintFormService.resolve('intake');
      expect(now!.blocks.any((b) => b.id == 'c1'), isTrue);
      // حذف قالب شخصی — بازگشت به پیش‌فرض ورد
      await PrintFormService.remove('intake');
      final back = await PrintFormService.resolve('intake');
      expect(back!.blocks.any((b) => b.id == 'c1'), isFalse);
    });
  });

  group('داده‌های فرم — پترن، لوازم و تاریخ و ساعت تحویل', () {
    test('intakeData توکن‌های جدید را پر می‌کند', () async {
      final cId = await CustomerRepo.insert(Customer(
        name: 'مشتری فرم',
        phone: '09131234567',
        nationalId: '1234567890',
      ));
      final dId = await DeviceRepo.insert(
          Device(customerId: cId, model: 'iPhone 13', serial: '3567891'));
      final tid = await TicketRepo.insert(Ticket(
        code: 'T-FRM-1',
        customerId: cId,
        deviceId: dId,
        intakeDate: DateTime(2025, 1, 1, 10),
        dueDate: DateTime(2025, 1, 3),
        lockPattern: '1-5-9',
        accessories: ['درب پشت', 'سیم کارت'],
      ));
      final ticket = (await TicketRepo.byId(tid))!;
      final customer = (await CustomerRepo.byId(cId))!;
      final device = (await DeviceRepo.byId(dId))!;
      final data = await PrintFormService.intakeData(
          ticket: ticket, customer: customer, device: device);
      expect(data['{pattern}'], '1-5-9');
      expect(data['{accessories}'], contains('درب پشت'));
      expect(data['{accessories_all}'], contains('باتری')); // لیست کامل فروشگاه
      expect(data['{due_datetime}'], isNotEmpty);
      expect(data['{national_id}'], '1234567890');
    });

    test('چاپ آزمایشی واقعی فرم کارگاه — PDF معتبر با پترن و جدول و تیک', () async {
      final cId = await CustomerRepo.insert(Customer(name: 'مشتری چاپ'));
      final dId = await DeviceRepo.insert(
          Device(customerId: cId, model: 'A54 Samsung'));
      final tid = await TicketRepo.insert(Ticket(
        code: 'T-FRM-2',
        customerId: cId,
        deviceId: dId,
        intakeDate: DateTime(2025, 1, 1),
        dueDate: DateTime(2025, 1, 5),
        lockPattern: '2-4-6',
        defect: 'صفحه نمی‌آید',
        accessories: ['باتری'],
      ));
      final ticket = (await TicketRepo.byId(tid))!;
      final customer = (await CustomerRepo.byId(cId))!;
      final device = (await DeviceRepo.byId(dId))!;
      final path = await PrintFormService.buildForTicket(
        formKey: 'intake',
        ticket: ticket,
        customer: customer,
        device: device,
      );
      final f = File(path);
      expect(f.existsSync(), isTrue);
      final bytes = await f.readAsBytes();
      expect(bytes.length, greaterThan(2000));
      expect(String.fromCharCodes(bytes.sublist(0, 4)), '%PDF');
      // سه فرم دیگر هم بدون خطا PDF می‌سازند
      for (final fk in ['intake_commitment', 'delivery', 'test_ok']) {
        final p2 = await PrintFormService.buildForTicket(
          formKey: fk,
          ticket: ticket,
          customer: customer,
          device: device,
        );
        expect(File(p2).existsSync(), isTrue);
      }
    });
  });

  group('حذف سازنده از همه گزارش‌ها (بند ۱ نسخه ۳ — v0.14.3)', () {
    test('نام نمایشی سازنده هرگز برگردانده نمی‌شود', () async {
      expect(await UserRepo.displayNameOf(creatorId), '');
      expect(await UserRepo.displayNameOf(userId), 'کاربر فروشگاه');
      expect(await UserRepo.displayNameOf(9999), '');
    });

    test('گزارش عملکرد کاربران (activityReport) سازنده را فهرست نمی‌کند',
        () async {
      // سفارش و پرداخت توسط خود سازنده — باید در گزارش دیده نشود
      final cId = await CustomerRepo.insert(Customer(name: 'مشتری سازنده'));
      final dId =
          await DeviceRepo.insert(Device(customerId: cId, model: 'A15'));
      final tid = await TicketRepo.insert(Ticket(
        code: 'T-CRT-1',
        customerId: cId,
        deviceId: dId,
        intakeDate: DateTime.now(),
        dueDate: DateTime.now().add(const Duration(days: 1)),
        createdBy: creatorId,
      ));
      await TicketRepo.changeStatus(tid, 'delivered', userId: creatorId);
      final rows = await TicketRepo.activityReport(
        DateTime.now().subtract(const Duration(days: 1)).toIso8601String(),
        DateTime.now().add(const Duration(days: 1)).toIso8601String(),
      );
      final ids = rows.map((r) => r['id']).toSet();
      expect(ids.contains(creatorId), isFalse,
          reason: 'اکانت سازنده در هیچ گزارشی نباید دیده شود');
      // کاربر عادی که فعالیتی ندارد هم در گزارش نیست؛ فقط کاربر فعال
      // (سازنده فعالیت داشته ولی حذف شده — گزارش خالی هم قابل قبول است)
      expect(rows.any((r) => r['role'] == kRoleCreator), isFalse);
    });

    test('شاخص عملکرد خانه (employeeKpis) سازنده را شامل نمی‌شود', () async {
      final kpis = await HomeStatsService.employeeKpis(null, null);
      expect(kpis.any((k) => k.userId == creatorId), isFalse);
    });
  });
}
