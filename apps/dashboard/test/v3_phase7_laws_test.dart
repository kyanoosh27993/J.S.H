/// تست‌های نسخه ۳ — فاز ۷ (بند ۱۴ و ۱۶ گزارش کاربر — دو قانون جدید):
/// ۱) قانون تقویم: هیچ فایل سورسی در lib/ تقویم میلادی (showDatePicker /
///    showDateRangePicker) ندارد — همه فیلدهای تاریخ فقط شمسی
/// ۲) قانون دسترسی: admin و سازنده همیشه همه کلیدهای دسترسی را دارند —
///    حتی کلیدهایی که آینده به برنامه اضافه می‌شوند
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:jsh_service_dashboard/core/services/auth_service.dart';

String get _libDir {
  // مسیر lib برنامه — از محل فایل تست
  return Directory.current.path.contains('/test')
      ? Directory.current.parent.path
      : Directory.current.path;
}

void main() {
  test('قانون تقویم — هیچ تقویم میلادی در سورس lib نیست (بند ۱۴)', () {
    final lib = Directory('${Directory.current.path}/lib');
    expect(lib.existsSync(), isTrue,
        reason: 'مسیر lib از محل اجرای تست در دسترس است');
    final offenders = <String>[];
    final files = lib.listSync(recursive: true).whereType<File>().toList();
    for (final f in files) {
      if (!f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      if (src.contains('showDatePicker') ||
          src.contains('showDateRangePicker')) {
        offenders.add(f.path.replaceAll(Directory.current.path, ''));
      }
    }
    expect(offenders, isEmpty,
        reason: 'قانون تقویم نسخه ۳: همه فیلدهای تاریخ فقط با ShamsiDateField '
            'و تقویم هجری شمسی — فایل\u200cهای متخلف: ${offenders.join(', ')}');
  });

  test('قانون دسترسی — admin و سازنده همه کلیدهای فعلی را دارند (بند ۱۶)', () {
    final keys = <String>[
      for (final p in PermPages.all) p['key']!,
      for (final o in PermOps.editOps) o['key']!,
      for (final o in PermOps.deleteOps) o['key']!,
      for (final a in PermActions.all) a['key']!,
      for (final t in PermTransitions.all) t['key']!,
    ];
    expect(keys, isNotEmpty);
    final admin = AuthUser(
        id: 1, username: 'a', displayName: 'a', role: kRoleAdmin, isActive: true);
    final creator = AuthUser(
        id: 2,
        username: 'c',
        displayName: 'c',
        role: kRoleCreator,
        isActive: true);
    for (final k in keys) {
      expect(admin.can(k), isTrue, reason: 'admin باید $k را داشته باشد');
      expect(creator.can(k), isTrue, reason: 'سازنده باید $k را داشته باشد');
      expect(admin.canEdit(k.startsWith('page.') ? k.substring(5) : k), isTrue);
      expect(admin.canDelete(k.startsWith('page.') ? k.substring(5) : k), isTrue);
    }
  });

  test('قانون دسترسی — کلیدهای «آینده» هم به‌صورت خودکار شامل admin/سازنده‌اند',
      () {
    // این الگوی کلید امروز در برنامه وجود ندارد — دقیقاً شبیه کلیدهای جدید آینده
    final futureKeys = ['page.brand_new_module', 'action.future_op'];
    final admin = AuthUser(
        id: 1, username: 'a', displayName: 'a', role: kRoleAdmin, isActive: true);
    final creator = AuthUser(
        id: 2,
        username: 'c',
        displayName: 'c',
        role: kRoleCreator,
        isActive: true);
    for (final k in futureKeys) {
      expect(admin.can(k), isTrue,
          reason: 'قانون بند ۱۶: کلید جدید آینده همیشه برای admin باز است');
      expect(creator.can(k), isTrue,
          reason: 'قانون بند ۱۶: کلید جدید آینده همیشه برای سازنده باز است');
    }
    // کاربر عادی همچنان بدون ثبت صریح، دسترسی ندارد
    final user = AuthUser(
        id: 3, username: 'u', displayName: 'u', role: kRoleUser, isActive: true);
    expect(user.can('page.brand_new_module'), isFalse);
  });
}
