/// گارد v3.8 فاز ۴ — کلیدهای میانبر منوها (منو ۹)
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/menu_shortcuts_service.dart';
import 'package:jsh_service_dashboard/features/shortcuts/shortcuts_page.dart';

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

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v3_8_p4');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
  });

  setUp(() async {
    await MenuShortcutsService.migrate();
    final db = await Db.instance();
    await db.delete('menu_shortcuts');
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('میانبر ۴-الف: جدول ساخته می‌شود (idempotent)', () async {
    await MenuShortcutsService.migrate();
    await MenuShortcutsService.migrate();
    final db = await Db.instance();
    final t = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='menu_shortcuts'");
    expect(t, isNotEmpty);
  });

  test('میانبر ۴-ب: ثبت + خواندن + comboId + display', () async {
    const sc = MenuShortcut(
        menuLabel: 'فاکتور خرید', ctrl: true, shift: false, alt: false, key: 'F10');
    expect(sc.display, 'Ctrl+F10');
    expect(sc.comboId, '100+F10');
    await MenuShortcutsService.save(sc);
    final got = await MenuShortcutsService.of('فاکتور خرید');
    expect(got?.display, 'Ctrl+F10');
    // Ctrl+Alt+F10 مثال صاحب برنامه
    const sc2 = MenuShortcut(
        menuLabel: 'برگشت از خرید', ctrl: true, shift: false, alt: true, key: 'F10');
    await MenuShortcutsService.save(sc2);
    final m = await MenuShortcutsService.dispatchMap();
    expect(m['100+F10'], 'فاکتور خرید');
    expect(m['101+F10'], 'برگشت از خرید');
  });

  test('میانبر ۴-ج: تضاد ترکیب رد می‌شود + بازنویسی همان منو مجاز', () async {
    await MenuShortcutsService.save(const MenuShortcut(
        menuLabel: 'پذیرش', ctrl: true, shift: false, alt: false, key: 'N'));
    expect(
      () => MenuShortcutsService.save(const MenuShortcut(
          menuLabel: 'فاکتورها', ctrl: true, shift: false, alt: false, key: 'N')),
      throwsException,
      reason: 'ترکیب تکراری برای منوی دیگر نباید ثبت شود',
    );
    // همان منو با کلید جدید — مجاز
    await MenuShortcutsService.save(const MenuShortcut(
        menuLabel: 'پذیرش', ctrl: true, shift: false, alt: true, key: 'N'));
    expect((await MenuShortcutsService.of('پذیرش'))?.display, 'Ctrl+Alt+N');
    // حذف
    await MenuShortcutsService.remove('پذیرش');
    expect(await MenuShortcutsService.of('پذیرش'), isNull);
  });

  test('میانبر ۴-د: رجیستری همه منوها کامل است (پوشش ۱۱ گروه)', () {
    final e = MenuShortcutsRegistry.entries;
    expect(e, hasLength(34), reason: 'همه منوها و زیرمنوها در فهرست هستند');
    for (final required in [
      'خانه', 'مدیریت پنجره‌های باز', 'تعاریف پایه', 'پذیرش', 'کالاها',
      'موجودی انبار', 'گزارش فعالیت‌ها', 'دستیار', 'پشتیبان‌گیری و بازیابی',
      'اتصال موبایل', 'آموزش', 'تعریف کلیدهای میانبر', 'پشتیبانی',
      'فاکتور خرید', 'اطلاعات شرکت سازنده',
    ]) {
      expect([for (final x in e) x.$2], contains(required),
          reason: 'منوی «$required» باید در فهرست تعریف میانبر باشد');
    }
    // بدون تکراری
    expect({for (final x in e) x.$2}, hasLength(e.length));
  });
}
