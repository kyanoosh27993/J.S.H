/// تست‌های پیش از نسخه نهایی — K-10 (کارتابل: پاک‌سازی فیلتر + برچسب)
/// و K-11 (QR جفت‌سازی دسکتاپ → گوشی)
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/pair_service.dart';
import 'package:jsh_service_dashboard/features/board/board.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

Future<void> _waitLoaded(WidgetTester tester) async {
  for (var k = 0; k < 25; k++) {
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      return;
    }
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late int ticketId;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_phase15a_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    await AppSession.I.loginWith('admin', 'admin');
    final cId = await CustomerRepo.insert(Customer(name: 'مشتری K-10'));
    final dId =
        await DeviceRepo.insert(Device(customerId: cId, model: 'دستگاه K10'));
    ticketId = await TicketRepo.insert(Ticket(
      code: 'T-K10-1',
      customerId: cId,
      deviceId: dId,
      intakeDate: DateTime.now(),
      dueDate: DateTime.now(),
      estimateAmount: 100000,
      createdBy: 1,
    ));
  });

  tearDownAll(() async {
    await tempDir.delete(recursive: true);
  });

  group('K-11 — QR جفت‌سازی دسکتاپ', () {
    test('رمزگشایی قالب JSH-PAIR', () {
      final parsed = PairService.parsePairingQr(
          'JSH-PAIR:http://192.168.1.5:3000|654321');
      expect(parsed, isNotNull);
      expect(parsed!.$1, '192.168.1.5:3000');
      expect(parsed.$2, '654321');
      // با http بدون اسلش و فاصله هم کار می‌کند
      final p2 =
          PairService.parsePairingQr('JSH-PAIR: 192.168.1.5:3000 |123456');
      expect(p2!.$1, '192.168.1.5:3000');
      // محتوای دیگر — null
      expect(PairService.parsePairingQr('T-K10-1'), isNull);
      expect(PairService.parsePairingQr('JSH-PAIR:|123'), isNull);
    });

    test('ذخیره هاست خوانده‌شده از QR — مسیر همان کلیدPairService', () async {
      final parsed = PairService.parsePairingQr(
          'JSH-PAIR:http://10.0.0.44:3000|112233');
      await SettingsRepo.set(PairService.keyHost, parsed!.$1);
      expect(await PairService.host(), '10.0.0.44:3000');
    });
  });

  group('K-10 — کارتابل: پاک‌سازی فیلتر', () {
    testWidgets('در حالت خالی، دکمه پاک‌سازی همه را برمی‌گرداند',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('fa', 'IR'),
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child!,
        ),
        home: const Scaffold(body: BoardPage()),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await _waitLoaded(tester);
      // سفارش دیده می‌شود
      expect(find.textContaining('K۱۰'), findsWidgets);
      // جستجوی بی‌نتیجه
      await tester.enterText(
          find.byType(TextField).first, 'NOTHING-XYZ');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('سفارشی با این فیلترها نیست'), findsOneWidget);
      // دکمه پاک‌سازی (K-10) ظاهر شده
      final btn = find.text('پاک‌سازی فیلترها و نمایش همه');
      expect(btn, findsOneWidget);
      await tester.tap(btn);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('K۱۰'), findsWidgets,
          reason: 'بعد از پاک‌سازی، سفارش دوباره دیده می‌شود');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
    });
  });
}
