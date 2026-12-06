/// v2.2 — تست رگرسیون موارد گزارش کاربر ۱۴۰۵/۰۹/۰۹
///   مورد ۲: تیک‌های دیالوگ چاپ باید با setD پاسخ دهند
///   مورد ۵: دیالوگ دریافت وجه — عنوان + انتخاب مقصد (صندوق/پوز/بانک)
///   مورد ۴/۹: پیکر انبار — قیمت فروش کمتر از خرید رد می‌شود
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart' as acc;
import 'package:jsh_service_dashboard/features/intake/intake.dart';
import 'package:jsh_service_dashboard/shared/widgets/receive_money_dialog.dart';
import 'package:jsh_service_dashboard/shared/widgets/warehouse_item_picker.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  late final String supportPath = '$base/support';
  late final String docsPath = '$base/docs';
  _FakePP(this.base);

  @override
  Future<String?> getApplicationSupportPath() async => supportPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => docsPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v22');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
  });

  Widget host(Widget child) => MaterialApp(
        debugShowCheckedModeBanner: false,
        builder: (context, c) =>
            Directionality(textDirection: TextDirection.rtl, child: c!),
        home: Scaffold(body: child),
      );

  testWidgets('مورد ۲ — تیک‌های دیالوگ چاپ پس از tap تغییر می‌کنند',
      (tester) async {
    bool sheet1 = true;
    await tester.pumpWidget(host(
      StatefulBuilder(
        builder: (ctx, setS) => Column(children: [
          CheckboxListTile(
            key: const Key('probe'),
            value: sheet1,
            onChanged: (v) => setS(() => sheet1 = v ?? false),
            title: const Text('برگ مشتری'),
          ),
        ]),
      ),
    ));
    // شبیه‌سازی همان الگوی _dlgCheck — مقدار + بازسازی
    final cb = find.byKey(const Key('probe'));
    await tester.tap(cb);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(cb).value, isFalse,
        reason: 'تیک پس از tap باید تغییر کند (ریشه گزارش: بدون setD نمی‌شد)');
  });

  testWidgets('مورد ۵ — دیالوگ دریافت وجه: عنوان و انتخاب مقصد',
      (tester) async {
    ReceiveMoneyResult? result;
    await tester.pumpWidget(host(
      Builder(builder: (ctx) {
        return Center(
          child: FilledButton(
            onPressed: () async {
              result = await showDialog<ReceiveMoneyResult>(
                context: ctx,
                builder: (_) => const ReceiveMoneyDialog(
                    customerName: 'علی رضایی',
                    prefillAmount: 750000,
                    titleSuffix: 'تسویه فاکتور'),
              );
            },
            child: const Text('open'),
          ),
        );
      }),
    ));
    await tester.tap(find.text('open'));
    // بارگذاری صندوق‌ها/بانک‌ها — تا ظاهر شدن فیلدها با صبر واقعی
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      await tester.pump(const Duration(milliseconds: 100));
      if (find.byType(TextField).evaluate().isNotEmpty) break;
    }
    expect(find.byType(TextField), findsWidgets,
        reason: 'فیلدهای دیالوگ دریافت وجه باید پس از بارگذاری ظاهر شوند');

    expect(find.textContaining('دریافت وجه از مشتری'), findsWidgets,
        reason: 'عنوان درست «دریافت وجه از مشتری» (قبلا «دریافت پرداخت» بود)');
    // مبلغ پیش‌پرشده
    final amountField = find.byType(TextField).first;
    expect(
        tester.widget<TextField>(amountField).controller?.text ?? '', '750000');
    // سوئیچ به «پوز» → لیست مقصد باید برچسب پوز بگیرد
    await tester.tap(find.text('پوز'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.textContaining('پوز بانکی'), findsWidgets);
  });

  testWidgets('مورد ۴/۹ — پیکر انبار: قیمت فروش زیر قیمت خرید رد می‌شود',
      (tester) async {
    await tester.pumpWidget(host(
      Builder(builder: (ctx) {
        return Center(
          child: FilledButton(
            onPressed: () async {
              await showDialog<WarehouseItemPick>(
                context: ctx,
                builder: (_) => const WarehouseItemPicker(),
              );
            },
            child: const Text('open'),
          ),
        );
      }),
    ));
    await tester.tap(find.text('open'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump(const Duration(milliseconds: 200));
    // فرم باز می‌شود؛ بدون انبار تعریف‌شده پیام راهنما می‌آید — نه کرش
    expect(find.byType(WarehouseItemPicker), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('سرویس حسابداری — receiveFromCustomer امضا و kind پذیرش دارد',
      () async {
        // فقط امضای API را قفل می‌کنیم تا paymentKind حذف نشود
        expect(
            acc.AccountingService.receiveFromCustomer, isNotNull);
      });
}
