/// تست‌های فاز ۱۳ (K-8) — دستیار با معماری Registry:
/// ۱) حداقل ۳ اکشن از هر ماژول ثبت‌شده
/// ۲) تطبیق متن → اکشن + استخراج پارامتر (کد سفارش، نام قطعه)
/// ۳) اجرا با تایید کاربر برای اکشن تغییردهنده (چاپ)
/// ۴) اتصال اکشن چاپ به PrintFormService (PDF واقعی)
/// ۵) گزارش نتیجه/خطا در پاسخ
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/assistant_registry.dart';
import 'package:jsh_service_dashboard/core/services/assistant_service.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';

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
  const testCode = 'RCP-14050913-999';

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_phase13_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    await AppSession.I.loginWith('admin', 'admin');
    AssistantRegistry.ensureSeeded();

    final cId = await CustomerRepo.insert(Customer(name: 'مشتری دستیار'));
    final dId =
        await DeviceRepo.insert(Device(customerId: cId, model: 'دستگاه دستیار'));
    await TicketRepo.insert(Ticket(
      code: testCode,
      customerId: cId,
      deviceId: dId,
      intakeDate: DateTime.now(),
      dueDate: DateTime.now().add(const Duration(days: 1)),
      estimateAmount: 800000,
      createdBy: 1,
    ));
  });

  tearDownAll(() async {
    await tempDir.delete(recursive: true);
  });

  group('فاز ۱۳ — کاتالوگ Registry', () {
    test('هر ماژول حداقل ۳ اکشن ثبت‌شده دارد', () {
      final modules = <String>{for (final a in AssistantRegistry.items) a.module};
      expect(modules.length, greaterThanOrEqualTo(6),
          reason: 'حداقل ۶ ماژول باید ثبت شده باشند');
      for (final m in modules) {
        expect(AssistantRegistry.byModule(m).length, greaterThanOrEqualTo(3),
            reason: 'ماژول «$m» باید حداقل ۳ دستور داشته باشد');
      }
    });

    test('نمونه‌های راهنما برای همه ماژول‌ها هست', () {
      final samples = AssistantRegistry.samples();
      for (final a in AssistantRegistry.items) {
        expect(samples.containsKey(a.module), isTrue);
      }
    });
  });

  group('فاز ۱۳ — تطبیق و استخراج پارامتر', () {
    test('چاپ رسید → اکشن چاپ با کد سفارش', () {
      final m = AssistantRegistry.match('چاپ رسید سفارش $testCode');
      expect(m, isNotNull);
      expect(m!.$1.key, 'orders.print_receipt');
      expect(m.$2['code'], testCode);
      expect(m.$1.needsConfirm, isTrue,
          reason: 'چاپ اکشن تغییردهنده است — تایید لازم دارد');
    });

    test('موجودی قطعه → نام قطعه استخراج می‌شود', () {
      final m = AssistantRegistry.match('موجودی باتری لپ تاپ');
      expect(m, isNotNull);
      expect(m!.$1.key, 'warehouse.part_qty');
      expect(m.$2['name'], 'باتری لپ تاپ');
    });

    test('تعداد سفارش‌های باز → بدون پارامتر', () {
      final m = AssistantRegistry.match('چند سفارش باز داریم');
      expect(m, isNotNull);
      expect(m!.$1.key, 'orders.open_count');
    });
  });

  group('فاز ۱۳ — اجرای دستورها از مسیر AssistantService.handle', () {
    test('دستور وضعیت سفارش — اجرای مستقیم با گزارش نتیجه', () async {
      final reply = await AssistantService.handle('وضعیت سفارش $testCode');
      expect(reply.text, contains('وضعیت'));
      expect(reply.text, contains(testCode));
    });

    test('چاپ رسید — اول تایید، بعد PDF واقعی از PrintFormService', () async {
      final ask = await AssistantService.handle('چاپ رسید سفارش $testCode');
      expect(ask.text, contains('تایید'));
      expect(AssistantRegistry.pendingConfirm?.key, 'orders.print_receipt');
      final reply = await AssistantService.handle('تایید');
      expect(AssistantRegistry.pendingConfirm, isNull);
      // PDF ساخته شده — مسیر در پاسخ است؛ فایل هم واقعا موجود است
      final pathMatch = RegExp(r'(\S+\.pdf)').firstMatch(reply.text);
      expect(pathMatch, isNotNull, reason: 'مسیر PDF در پاسخ باشد');
      final f = File(pathMatch!.group(1)!);
      expect(await f.exists(), isTrue, reason: 'PDF واقعی ساخته شده باشد');
      final bytes = await f.readAsBytes();
      expect(String.fromCharCodes(bytes.take(5)), startsWith('%PDF-'));
    });

    test('لغو تایید با پیام دیگر — اکشن اجرا نمی‌شود', () async {
      await AssistantService.handle('چاپ رسید سفارش $testCode');
      expect(AssistantRegistry.pendingConfirm, isNotNull);
      await AssistantService.handle('گارانتی های فعال');
      expect(AssistantRegistry.pendingConfirm, isNull,
          reason: 'پیام دیگر تایید منقضی می‌کند');
    });

    test('دستور ناشناخته → خطا یا پاسخ راهنما، هرگز کرش', () async {
      final reply = await AssistantService.handle('xyz qwerty');
      expect(reply.text, isNotEmpty);
    });
  });
}
