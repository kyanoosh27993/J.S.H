/// گارد انتخابگر کدپیج فیش حرارتی — R9-PRN-005 (نسخه ۴.۱.۰)
/// تصمیم محصول ثبت‌شده: کدپیج یک تنظیم سراسری است (کلید
/// `thermal_codepage` با مقادیر utf8|cp1256 و پیش‌فرض utf8)؛ انتخابگر
/// UI در دیالوگ «قالب و مقصد چاپ» فقط وقتی مقصد حرارتی است نمایش
/// داده می‌شود و EscPosDocService هنگام ساخت فیش همان را اعمال می‌کند.
library;

import 'dart:convert';
import 'dart:io';

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/print_targets.dart';
import 'package:jsh_service_dashboard/core/services/thermal_printer/escpos_doc_service.dart';
import 'package:jsh_service_dashboard/core/services/thermal_printer/escpos_engine.dart';
import 'package:jsh_service_dashboard/shared/widgets/print_target_dialog.dart';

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
  late DirectoryBase dir;

  setUpAll(() async {
    final d = await Directory.systemTemp.createTemp('jsh_r9_prn005');
    dir = DirectoryBase(d.path);
    PathProviderPlatform.instance = _FakePP(d.path);
    await Db.instance();
  });

  tearDownAll(() async {
    await Db.reset();
    try {
      await dir.raw.delete(recursive: true);
    } catch (_) {}
  });

  Future<Uint8List> buildDoc() => EscPosDocService.build(
        docKey: 'intake_receipt',
        format: PrintFormat.t58,
        title: 'رسید پذیرش',
        number: '۱۲۳',
        date: '۱۴۰۵/۰۹/۲۰',
        fields: const [('نام مشتری', 'کاربر تست پارسی')],
        summary: const [('جمع', '۱۰۰٬۰۰۰')],
      );

  test('پیش‌فرض بدون تنظیم = UTF-8 شکل‌یافته', () async {
    await SettingsRepo.set('thermal_codepage', '');
    final b = await buildDoc();
    // متن فارسی شکل‌یافته = بایت‌های UTF-8 گلیف‌های Presentation Forms-B
    final shaped = utf8BytesOf('رسید');
    final hasUtf8 = _contains(b, shaped);
    expect(hasUtf8, isTrue,
        reason: 'پیش‌فرض باید UTF-8 شکل‌یافته باشد');
  });

  test('تنظیم cp1256 → بایت‌های کدپیج ویندوزی', () async {
    await SettingsRepo.set('thermal_codepage', 'cp1256');
    final b = await buildDoc();
    // «پ» در CP1256 = 0x81 و در UTF-8 شکل‌یافته هیچ‌وقت تک‌بایت نیست
    final hasCp = _contains(b, [0x81]);
    expect(hasCp, isTrue, reason: 'حرف پ باید بایت 0x81 کدپیج 1256 باشد');
    // و دیگر دنباله UTF-8 شکل‌یافته «رسید» در خروجی نیست
    expect(_contains(b, utf8BytesOf('رسید')), isFalse,
        reason: 'در حالت CP1256 متن با کدپیج ویندوزی فرستاده می‌شود');
  });

  test('بازگشت به utf8 پس از cp1256', () async {
    await SettingsRepo.set('thermal_codepage', 'cp1256');
    await SettingsRepo.set('thermal_codepage', 'utf8');
    final b = await buildDoc();
    expect(_contains(b, utf8BytesOf('رسید')), isTrue);
  });

  testWidgets('دیالوگ چاپ: انتخابگر کدپیج در مقصد حرارتی + ذخیره تنظیم',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => SettingsRepo.set('thermal_codepage', 'utf8'));
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: FilledButton(
                onPressed: () => PrintTargetDialog.show(
                  ctx,
                  docKey: 'intake_receipt',
                  docLabel: 'رسید پذیرش',
                  thermal: true,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'), warnIfMissed: true);
    await tester.pump(const Duration(milliseconds: 30));
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    // پیش از انتخاب مقصد حرارتی، انتخابگر کدپیج پنهان است
    expect(find.textContaining('کدپیج پرینتر حرارتی'), findsNothing);

    await tester.tap(find.text('ارسال به پرینتر حرارتی (ESC/POS)'));
    await tester.pump(const Duration(milliseconds: 200));
    // اکنون انتخابگر دیده می‌شود و utf8 فعال است
    expect(find.textContaining('کدپیج پرینتر حرارتی'), findsOneWidget);
    expect(find.text('CP1256 سازگار (پرینترهای قدیمی)'), findsOneWidget);

    await tester.tap(find.text('CP1256 سازگار (پرینترهای قدیمی)'));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.text('ادامه'));
    await tester.pump(const Duration(milliseconds: 300));

    // خواندن تنظیم در زون fake-async باید درون runAsync انجام شود؛
    // مکث کوتاه تا ذخیره پس‌زمینه (fire-and-forget) هم تکمیل شود
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      final saved = await SettingsRepo.get('thermal_codepage', 'utf8');
      expect(saved, 'cp1256',
          reason: 'انتخاب کاربر باید در تنظیمات ذخیره شود');
      // پاک‌سازی برای تست‌های بعدی
      await SettingsRepo.set('thermal_codepage', 'utf8');
    });
  });
}

/// پوشش ساده روی دایرکتوری تست
class DirectoryBase {
  final String path;
  DirectoryBase(this.path);
  Directory get raw => Directory(path);
}

List<int> utf8BytesOf(String s) {
  // خروجی حالت UTF-8 = رمزگذاری UTF-8 متنِ شکل‌دهی‌شده (Presentation Forms-B)
  return utf8.encode(EscPosPersian.shape(s));
}

bool _contains(List<int> hay, List<int> needle) {
  if (needle.isEmpty) return false;
  for (var i = 0; i + needle.length <= hay.length; i++) {
    var ok = true;
    for (var j = 0; j < needle.length; j++) {
      if (hay[i + j] != needle[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}
