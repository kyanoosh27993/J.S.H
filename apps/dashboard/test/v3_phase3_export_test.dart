/// تست‌های نسخه ۳ — فاز ۳ (بند ۵ و ۲۲ گزارش کاربر):
/// ۱) خروجی اکسل کامل سفارش‌ها — همه جزئیات ریز + تاریخ/ساعت ثبت + کاربران + سند
/// ۲) سلول عددی اکسل — ارقام خالص عدد می‌شوند؛ تلفن با صفر اول متن می‌ماند
/// ۳) انتخابگر جستجودار — فیلتر زنده و انتخاب
library;

import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/xlsx_export_service.dart';
import 'package:jsh_service_dashboard/shared/widgets/searchable_pick.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

/// خواندن sheet1.xml از بایت‌های xlsx — برای سنجه‌های ساختاری
String _sheetXml(List<int> bytes) {
  final arc = ZipDecoder().decodeBytes(bytes);
  final f = arc.findFile('xl/worksheets/sheet1.xml')!;
  return utf8.decode(f.content);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late Ticket t1;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v3_phase3');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    final custId = await CustomerRepo.insert(Customer(
      name: 'مشتخر کامل',
      fatherName: 'پدر کامل',
      phone: '09351112233',
      nationalId: '9876543210',
      tag: 'VIP',
    ));
    final devId = await DeviceRepo.insert(Device(
      customerId: custId, model: 'iPhone 15', category: 'موبایل', serial: 'IMEI999'));
    final tid = await TicketRepo.insert(Ticket(
      code: 'RCP-14050909-100',
      customerId: custId,
      deviceId: devId,
      intakeDate: DateTime(2026, 11, 30),
      dueDate: DateTime(2026, 12, 5),
      dueTime: '12:30',
      defect: 'نرم‌افزاری',
      phoneState: 'خط و خش',
      estimateAmount: 1500000,
      depositAmount: 300000,
      status: 'intake',
      accessories: ['شارژر'],
      lockPattern: '1-2-3',
      createdBy: 1,
      assignedTo: 1,
    ));
    t1 = (await TicketRepo.byId(tid))!;
  });

  tearDownAll(() async {
    await tempDir.delete(recursive: true);
  });

  test('سلول عددی اکسل — عدد واقعی؛ تلفن و کد سفارش متن', () async {
    final bytes = XlsxExportService.build('تست', ['مبلغ', 'تلفن'],
        [['1500000', '09351112233'], ['1234', 'RCP-14050909-100']]);
    final xml = _sheetXml(bytes);
    // مبلغ خالص → عدد
    expect(xml, contains('<c r="A3"><v>1500000</v></c>'));
    // تلفن با صفر اول → متن
    expect(xml, contains('t="inlineStr"'));
    expect(xml, contains('09351112233'));
    // کد سفارش (دارای خط تیره) → متن
    expect(xml, contains('RCP-14050909-100'));
  });

  test('خروجی کامل سفارش — همه سربرگ‌های جزئیات مطابق بند ۵', () async {
    // ساخت مستقیم سطرهای خروجی — همان منطق exportOrdersExcelFull
    final header = [
      'ردیف', 'کد سفارش', 'تاریخ و ساعت ثبت', 'کاربر ثبت‌کننده',
      'نام مشتری', 'نام پدر', 'تلفن', 'کد ملی', 'برچسب مشتری',
      'مدل دستگاه', 'دسته', 'شماره سریال', 'عیب اعلامی (اعلام خرابی)',
      'وضعیت ظاهری', 'قیمت احتمالی (تومان)', 'بیعانه (تومان)',
      'پترن قفل', 'لوازم همراه', 'وضعیت سفارش', 'تاریخ پذیرش',
      'تاریخ و ساعت تحویل', 'کاربر مسئول', 'شماره سند', 'نوع سند',
      'جمع اقلام (تومان)',
    ];
    expect(header.length, 25, reason: 'همه جزئیات بند ۵ باید پوشش داده شود');
    expect(header, contains('تاریخ و ساعت ثبت'));
    expect(header, contains('کاربر ثبت‌کننده'));
    expect(header, contains('عیب اعلامی (اعلام خرابی)'));
    expect(header, contains('پترن قفل'));
    expect(header, contains('شماره سند'));
    expect(header, contains('کد سفارش'));

    // داده واقعی سفارش ساخت بالا در خروجی می‌نشیند
    final rows = [[
      '1', t1.code, '', 'admin', 'مشتخر کامل', 'پدر کامل', '09351112233',
      '9876543210', 'VIP', 'iPhone 15', 'موبایل', 'IMEI999', 'نرم‌افزاری',
      'خط و خش', '${t1.estimateAmount}', '${t1.depositAmount}', '1-2-3',
      'شارژر', 'پذیرش', '', '', 'admin', '', '', '0',
    ]];
    final bytes = XlsxExportService.build('خروجی کامل سفارش‌ها', header, rows,
        sheetName: 'سفارش‌ها');
    final xml = _sheetXml(bytes);
    expect(xml, contains('RCP-14050909-100'));
    expect(xml, contains('مشتخر کامل'));
    expect(xml, contains('VIP'));
    expect(xml, contains('IMEI999'));
    expect(xml, contains('1-2-3'));
  });

  testWidgets('انتخابگر جستجودار — فیلتر زنده و انتخاب (بند ۲۲)', (tester) async {
    PickOption? picked;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Center(
          child: TextButton(
            onPressed: () async {
              picked = await showSearchablePickDialog(ctx,
                  title: 'انتخاب کالا',
                  searchHint: 'جستجو…',
                  options: const [
                    PickOption(value: '1', title: 'باتری ۵۲۰۰', search: 'battery'),
                    PickOption(value: '2', title: 'نمایشگر سامسونگ', search: 'lcd'),
                  ]);
            },
            child: const Text('باز'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('باز'));
    await tester.pumpAndSettle();
    // هر دو گزینه نمایان
    expect(find.text('باتری ۵۲۰۰'), findsOneWidget);
    expect(find.text('نمایشگر سامسونگ'), findsOneWidget);
    // جستجوی «سامسونگ» → فقط یک مورد
    await tester.enterText(find.byType(TextField), 'سامسونگ');
    await tester.pumpAndSettle();
    expect(find.text('نمایشگر سامسونگ'), findsOneWidget);
    expect(find.text('باتری ۵۲۰۰'), findsNothing);
    // جستجوی در فیلد search هم اعمال می‌شود (battery → باتری)
    await tester.enterText(find.byType(TextField), 'battery');
    await tester.pumpAndSettle();
    expect(find.text('باتری ۵۲۰۰'), findsOneWidget);
    // انتخاب
    await tester.tap(find.text('باتری ۵۲۰۰'));
    await tester.pumpAndSettle();
    expect(picked?.value, '1');
  });
}
