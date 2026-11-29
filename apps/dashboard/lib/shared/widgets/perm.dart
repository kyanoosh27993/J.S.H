/// نگهبان دسترسی (v0.15.1) — انکار عملیات با پیام روشن
/// «شما حق دسترسی به این عملیات را ندارید» — برای ویرایش/ثبت و حذف در هر بخش
library;

import 'package:flutter/material.dart';

import '../../core/services/app_session.dart';

class PermGuard {
  /// اجازه ویرایش/ثبت در بخش؟ در صورت انکار، پیام نمایش داده می‌شود.
  static bool edit(BuildContext context, AppSession session, String pageKey,
      {String? sectionLabel}) {
    if (session.canEdit(pageKey)) return true;
    _deny(context, sectionLabel);
    return false;
  }

  /// اجازه حذف در بخش؟ در صورت انکار، پیام نمایش داده می‌شود.
  static bool delete(BuildContext context, AppSession session, String pageKey,
      {String? sectionLabel}) {
    if (session.canDelete(pageKey)) return true;
    _deny(context, sectionLabel);
    return false;
  }

  /// اجازه باز کردن یک منو/صفحه؟ در صورت انکار، پیام نمایش داده می‌شود.
  static bool menu(BuildContext context, AppSession session, String permKey) {
    if (session.can(permKey)) return true;
    _deny(context, null);
    return false;
  }

  static void _deny(BuildContext context, String? sectionLabel) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: Colors.red.shade700,
      duration: const Duration(seconds: 3),
      content: Text(
        sectionLabel == null
            ? 'شما حق دسترسی به این منو را ندارید'
            : 'شما حق دسترسی به $sectionLabel در این بخش را ندارید',
        style: const TextStyle(fontSize: 13),
      ),
    ));
  }
}
