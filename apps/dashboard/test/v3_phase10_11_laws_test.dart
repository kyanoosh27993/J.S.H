/// تست‌های نسخه ۳ — فاز ۱۰ و ۱۱ (بند ۱۸، ۱۹، ۲۷، ۲۸ گزارش کاربر):
///   بند ۱۸ — غلط املایی «بای هر واحد» در کل سورس ریشه‌کن شده است
///   بند ۱۹ — قانون LOGFILE: صفحه لاگ‌فایل فقط با مجوز page.logfile
///            (عیناً در ویندوز و اندروید — گیت در خود صفحه)
///   بند ۲۷ — دیالوگ خروج «می‌خواهید خارج شوید؟» + گزینه بک‌آپ دستی
///            روی هر دو مسیر خروج (دکمه شل + کشویی اندروید) وصل است
///   بند ۲۸ — سربرگ دفتر گارانتی‌ها مطابق قانون لیست: جستجو + فیلتر +
///            کلیک ردیف (عملیات ردیف)
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _readLib(String rel) =>
    File('${Directory.current.path}/$rel').readAsStringSync();

void main() {
  test('بند ۱۸ — هیچ «بای هر واحد» در سورس باقی نیست (املای صحیح: بهای هر واحد)',
      () {
    final offenders = <String>[];
    final lib = Directory('${Directory.current.path}/lib');
    for (final f in lib.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      if (f.readAsStringSync().contains('بای هر واحد')) {
        offenders.add(f.path.replaceAll('${Directory.current.path}', ''));
      }
    }
    expect(offenders, isEmpty,
        reason: 'غلط املایی گزارش کاربر باید در همه فرم‌ها اصلاح شده باشد: '
            '${offenders.join(', ')}');
    expect(_readLib('lib/features/accounting/purchase_page.dart')
        .contains('بهای هر واحد'), isTrue);
  });

  test('بند ۱۹ — قانون LOGFILE: گیت مجوز page.logfile در خود صفحه است', () {
    final src = _readLib('lib/features/reports/logfile_page.dart');
    expect(src.contains("can('page.logfile')"), isTrue,
        reason: 'قانون ۱۹ (RULES.md): صفحه لاگ‌فایل فقط با مجوز page.logfile — '
            'این گیت باید در خود صفحه باشد تا در ویندوز و اندروید یکسان اعمال شود');
    // خروجی PDF و اکسل هم در اندروید از ExportSaver می‌گذرد (بدون کد اختصاصی ویندوز)
    expect(src.contains('ExportSaver'), isTrue);
  });

  test('بند ۲۷ — دیالوگ خروج با بک‌آپ دستی روی هر دو مسیر خروج وصل است', () {
    final src = _readLib('lib/features/shell/shell.dart');
    expect(src.contains('می‌خواهید خارج شوید؟'), isTrue,
        reason: 'متن دقیق دیالوگ خروج مطابق بند ۲۷');
    expect(src.contains('بک‌آپ دستی قبل از خروج'), isTrue);
    expect(src.contains('BackupService.manualBackup'), isTrue,
        reason: 'گزینه بک‌آپ دستی واقعاً بک‌آپ می‌سازد');
    // هر دو مسیر خروج باید از دیالوگ بگذرند — مستقیم logout بدون دیالوگ ممنوع
    final directLogouts = RegExp(r'await widget\.session\.logout\(\);')
        .allMatches(src)
        .length;
    expect(directLogouts, 1,
        reason: 'فقط یک مسیر مستقیم مجاز است: داخل خود _confirmExitDialog');
    final callers =
        RegExp(r'_confirmExitDialog\(\)').allMatches(src).length;
    expect(callers, greaterThanOrEqualTo(2),
        reason: 'دکمه خروج شل + خروج کشویی اندروید هر دو به دیالوگ وصل‌اند');
  });

  test('بند ۲۸ — سربرگ دفتر گارانتی‌ها مطابق قانون لیست است', () {
    final src = _readLib('lib/features/warranty/warranty_page.dart');
    // جستجو
    expect(src.contains('جستجوی سفارش/مشتری/قلم') ||
        src.contains('hintText: \'جستجو'), isTrue,
        reason: 'فیلد جستجو در سربرگ لیست گارانتی');
    // فیلتر لیست ما/فروشنده (فاز ۹ نسخه ۲ — SegmentedButton)
    expect(src.contains('SegmentedButton'), isTrue,
        reason: 'فیلتر دو لیست گارانتی (فروخته‌شده ما / خریداری‌شده از فروشنده)');
    // کلیک ردیف → عملیات
    expect(src.contains('_rowActions'), isTrue,
        reason: 'کلیک ردیف گارانتی → دیالوگ عملیات');
  });
}
