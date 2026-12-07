/// نگهبان دسترسی (v0.15.1) — انکار عملیات با پیام روشن
/// «شما حق دسترسی به این عملیات را ندارید» — برای ویرایش/ثبت و حذف در هر بخش
library;

import 'package:flutter/material.dart';

import '../../core/services/app_session.dart';
import '../../core/services/auth_service.dart' show AuthUser;
import '../../core/services/rbac_service.dart' show RbacPages;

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

  // ═══ v3.5 (فاز D) — RBAC چهارگانه per-فرم ═══
  /// اجازه ثبت/ایجاد در بخش؟ (کلید create.<page>)
  static bool create(BuildContext context, AppSession session, String pageKey,
      {String? sectionLabel}) {
    if (session.canCreate(pageKey)) return true;
    _deny(context, sectionLabel);
    return false;
  }

  /// اجازه مشاهده فرم؟ (کلید view.<page>) — برای گارد عمق مسیر
  static bool view(BuildContext context, AppSession session, String pageKey,
      {String? sectionLabel}) {
    if (session.canView(pageKey) || session.can('page.$pageKey')) return true;
    _deny(context, sectionLabel ?? 'مشاهده این بخش');
    return false;
  }

  /// صفحه انکار برای گارد عمق مسیر
  static Widget deniedPage({required String label}) =>
      DeniedAccessPage(label: label);

  /// ویجت گارد عمق مسیر — پوش مستقیم از میان‌برها هم همین‌جا می‌ایستد:
  /// بدون view → صفحه «حق دسترسی ندارید» با نام دقیق فرم و راهنما
  static Widget gate({
    required AuthUser? user,
    required String pageKey,
    String? sectionLabel,
    required Widget child,
  }) {
    final allowed = user != null &&
        (user.isAdmin ||
            user.canView(pageKey) ||
            user.can('page.$pageKey'));
    if (allowed) return child;
    return DeniedAccessPage(label: sectionLabel ?? RbacPages.labelOf(pageKey));
  }

  /// RBAC-003 (v3.6.1) — گارد عمق مسیر چندکلیدی: صفحه‌های مشترک (مثل
  /// جزئیات سند که از کارتابل/سفارشات/فاکتورها/تقویم/یادآوری/مشتری باز
  /// می‌شود) با «حداقل یکی» از کلیدهای مرجع باز می‌شوند؛ کاربر بدون هیچ
  /// دسترسیِ سندی، حتی از میان‌بر دستیار هم وارد نمی‌شود.
  static Widget gateAny({
    required AuthUser? user,
    required List<String> pageKeys,
    String? sectionLabel,
    required Widget child,
  }) {
    if (user == null) {
      return DeniedAccessPage(
          label: sectionLabel ?? RbacPages.labelOf(pageKeys.first));
    }
    if (user.isAdmin) return child;
    for (final k in pageKeys) {
      if (user.canView(k) || user.can('page.$k')) return child;
    }
    return DeniedAccessPage(
        label: sectionLabel ?? RbacPages.labelOf(pageKeys.first));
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


/// صفحه «حق دسترسی ندارید» برای ورود عمق مسیر (فاز D — بند K4 مالک):
/// نام دقیق فرم/منو + گروه کاربری + راهنمای تماس با مدیر
class DeniedAccessPage extends StatelessWidget {
  final String label;
  const DeniedAccessPage({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    final me = AppSession.I.currentUser;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        // v3.6.6 (آیتم ۲) — AppBar با دکمه برگشت: این صفحه هم گاهی با
        // MaterialPageRoute تمام‌صفحه باز می‌شود (مثل گروه‌ها) — بدون نوار
        // بالایی کاربر در صفحه گیر می‌کرد و مجبور به بستن برنامه بود.
        appBar: AppBar(
          title: const Text('دسترسی غیرمجاز',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        ),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline_rounded,
                  size: 48, color: Colors.red.shade400),
              const SizedBox(height: 12),
              // v3.6.6 — عنوان در AppBar است؛ تکرار در بدنه حذف شد
              Text('شما حق دسترسی به فرم «$label» را ندارید.',
                  style: const TextStyle(fontSize: 14)),
              Text('گروه فعلی شما: ${me?.bestName ?? '—'}',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600)),
              const SizedBox(height: 6),
              Text('برای دریافت مجوز با مدیر سیستم تماس بگیرید.',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600)),
            ],
          ),
        ),
      ),
    );
  }
}