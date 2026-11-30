/// نسخه ۳ — فاز ۱ (بند ۱ گزارش کاربر): تست ثبت idempotent کد فعال‌سازی
/// تولید دوباره همان کد (همان دستگاه + همان تاریخ) نباید خطای UNIQUE بدهد؛
/// باید همان رکورد قبلی برگردد و پیام «کد قبلاً ساخته شده» نمایش داده شود.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'dart:io';

import 'package:jsh_license_gen/main.dart';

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

  setUpAll(() async {
    final t = await Directory.systemTemp.createTemp('gen_idem_test');
    PathProviderPlatform.instance = _FakePathProvider(t.path);
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('ثبت دوباره همان کد تکراری نیست و خطا نمی‌دهد', () async {
    final row = <String, Object?>{
      'code': 'JSH-TEST-0001',
      'device_short': 'ABCDEF12',
      'buyer': '',
      'expiry': '۱۴۰۵/۱۰/۰۹',
      'max_reinstalls': 0,
      'note': '',
      'installs_reported': 0,
      'created_at': '2026-11-30T10:00:00.000',
    };
    final (id1, dup1) = await CodeDb.insertCodeIdempotent(row);
    expect(dup1, isFalse, reason: 'نخستین ثبت تازه است');
    final (id2, dup2) = await CodeDb.insertCodeIdempotent(row);
    expect(id2, id1, reason: 'کد تکراری باید همان رکورد را برگرداند');
    expect(dup2, isTrue, reason: 'دومین ثبت باید تکراری گزارش شود');

    // تکمیل اطلاعات خالی — خریدار جدید روی رکورد قدیمی می‌نشیند
    final (id3, _) = await CodeDb.insertCodeIdempotent({...row, 'buyer': 'موبایل رضایی'});
    expect(id3, id1);
    final rows = await CodeDb.all();
    final found = rows.firstWhere((r) => r['code'] == 'JSH-TEST-0001');
    expect(found['buyer'], 'موبایل رضایی');
    expect(rows.where((r) => r['code'] == 'JSH-TEST-0001').length, 1,
        reason: 'هیچ رکورد تکراری در بانک نباید ساخته شود');
  });

  test('کد یکسان با خریدار متفاوت پیش از ثبت، merge می‌شود نه duplicate', () async {
    final base = <String, Object?>{
      'code': 'JSH-TEST-0002',
      'device_short': '12345678',
      'expiry': '۱۴۰۶/۰۱/۰۱',
      'max_reinstalls': 3,
      'installs_reported': 0,
      'created_at': '2026-11-30T10:00:00.000',
    };
    final (id1, dup1) = await CodeDb.insertCodeIdempotent({...base, 'buyer': 'الف', 'note': ''});
    final (id2, dup2) = await CodeDb.insertCodeIdempotent({...base, 'buyer': '', 'note': 'یادداشت جدید'});
    expect(id2, id1);
    expect(dup1, isFalse);
    expect(dup2, isTrue);
    final rows = await CodeDb.all();
    final found = rows.firstWhere((r) => r['code'] == 'JSH-TEST-0002');
    expect(found['buyer'], 'الف', reason: 'خریدار قدیمی حفظ می‌شود');
    expect(found['note'], 'یادداشت جدید', reason: 'یادداشت خالی با جدید پر می‌شود');
  });
}
