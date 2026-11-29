/// تست‌های رفع خطای SQLite کد ۱۴ (v0.14.2) — تصمیم هوشمند مسیر داده‌ها:
///   • پرتابل + پوشه قابل نوشتن → پوشه نصب (رفتار بند ۰ حفظ می‌شود)
///   • پرتابل + پوشه بدون دسترسی نوشتن + بدون بانک → fallback به AppData
///   • پرتابل + پوشه بدون دسترسی + بانک موجود → همان مسیر (حفظ داده‌ها)
/// سناریوی واقعی: نصب در Program Files توسط کاربر عادی → خطای ۱۴ قبلاً
/// برنامه را از باز شدن بازمی‌داشت؛ اکنون برنامه کار می‌کند.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/services/install_paths.dart';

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
  late String supportPath;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_install_paths_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    supportPath = '${tempDir.path}${Platform.pathSeparator}support';
  });

  tearDown(() async {
    InstallPaths.debugExeDir = null;
    InstallPaths.lastNote = '';
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  Future<Directory> _makeExeDir(String name, {bool writable = true}) async {
    final d = Directory(p.join(tempDir.path, name));
    await d.create(recursive: true);
    if (!writable) {
      // فقط روی POSIX (CI لینوکس) — حذف اجازه نوشتن از مالک
      final r = await Process.run('chmod', <String>['500', d.path]);
      expect(r.exitCode, 0, reason: 'chmod برای شبیه‌سازی پوشه قفل لازم است');
    }
    return d;
  }

  test('پرتابل + پوشه قابل نوشتن → همان پوشه نصب (رفتار بند ۰)', () async {
    final exeDir = await _makeExeDir('writable_install');
    await File(p.join(exeDir.path, InstallPaths.markerFileName))
        .writeAsString('JSH portable');
    InstallPaths.debugExeDir = exeDir.path;

    expect(await InstallPaths.isPortable(), isTrue);
    expect(await InstallPaths.isWritable(exeDir), isTrue);
    expect(await InstallPaths.resolveBaseDir(), exeDir.path);
    expect(InstallPaths.lastNote, contains(exeDir.path));
  });

  test('پرتابل + Program Files شبیه‌سازی‌شده + بدون بانک → fallback به AppData',
      skip: Platform.isWindows ? 'chmod روی ویندوز کاربرد ندارد' : null,
      () async {
    final exeDir = await _makeExeDir('locked_install', writable: true);
    // نشانگر را قبل از قفل کردن پوشه می‌نویسیم (نصاب هنگام نصب نوشته است)
    await File(p.join(exeDir.path, InstallPaths.markerFileName))
        .writeAsString('JSH portable');
    final r = await Process.run('chmod', <String>['500', exeDir.path]);
    expect(r.exitCode, 0);
    InstallPaths.debugExeDir = exeDir.path;

    expect(await InstallPaths.isPortable(), isTrue);
    expect(await InstallPaths.isWritable(exeDir), isFalse);
    // نکته کلیدی: بانکی وجود ندارد → می‌رویم به مسیر امن کاربر
    final resolved = await InstallPaths.resolveBaseDir();
    expect(resolved, supportPath);
    expect(resolved, isNot(exeDir.path));
    expect(InstallPaths.lastNote, contains('AppData'));
  });

  test('پرتابل + بدون دسترسی + بانک موجود → همان پوشه (داده‌ها ناپدید نشوند)',
      skip: Platform.isWindows ? 'chmod روی ویندوز کاربرد ندارد' : null,
      () async {
    final exeDir = await _makeExeDir('locked_with_db', writable: true);
    // نشانگر و بانک از نصب قبلی قابل نوشتن باقی مانده‌اند
    await File(p.join(exeDir.path, InstallPaths.markerFileName))
        .writeAsString('JSH portable');
    await File(p.join(exeDir.path, InstallPaths.dbFileName))
        .writeAsBytes([0x53, 0x51, 0x4C, 0x69, 0x74, 0x65]);
    // حالا پوشه قفل می‌شود (مثل Program Files برای کاربر عادی)
    final r = await Process.run('chmod', <String>['500', exeDir.path]);
    expect(r.exitCode, 0);
    InstallPaths.debugExeDir = exeDir.path;

    final resolved = await InstallPaths.resolveBaseDir();
    expect(resolved, exeDir.path);
    expect(InstallPaths.lastNote, contains('حفظ'));
  });

  test('بدون نشانگر → ApplicationSupport (رفتار قبلی)', () async {
    final exeDir = await _makeExeDir('plain');
    InstallPaths.debugExeDir = exeDir.path;
    expect(await InstallPaths.isPortable(), isFalse);
    expect(await InstallPaths.resolveBaseDir(), supportPath);
  });

  test('پروب نوشتن در پوشه معمولی موفق و پاک‌سازی کامل است', () async {
    final exeDir = await _makeExeDir('probe_cleanup');
    expect(await InstallPaths.isWritable(exeDir), isTrue);
    // هیچ فایل باقی‌مانده‌ای از پروب نباید بماند
    final leftovers =
        await exeDir.list().map((e) => p.basename(e.path)).toList();
    expect(
        leftovers.where((n) => n.startsWith('.jsh_write_probe')), isEmpty);
  });
}
