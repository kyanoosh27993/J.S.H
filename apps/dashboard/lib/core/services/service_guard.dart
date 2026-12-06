/// گارد مجوز در لایه سرویس — فاز ۱ Commercial 3.0
/// هدف: مجوز حساس‌ترین عملیات باید علاوه بر UI (PermGuard/دکمه)، در
/// نقطه اجرای واقعی عملیات هم کنترل شود — مخفی‌کردن دکمه هرگز کافی نیست.
///
/// RT-003 (v3.6.1 — بستن یافتهٔ رد تیم): بای‌پس بدون نشست دیگر **ضمنی نیست**.
/// پیش‌فرض fail-closed است: هر فراخوانی بدون نشست = رد + لاگ audit.
/// فقط تست‌ها با تنظیم صریح `ServiceGuard.testUnauthenticatedBypass = true`
/// از گارد عبور می‌کنند (آگاهانه و قابل ردیابی در فایل تست).
library;

import 'app_session.dart';
import 'supervisor_service.dart';

class ServicePermissionException implements Exception {
  final String permKey;
  final String label;
  ServicePermissionException(this.permKey, this.label);
  @override
  String toString() => 'اجازه انجام «$label» را ندارید (مجوز: $permKey)';
}

class ServiceGuard {
  ServiceGuard._();

  /// RT-003: تنها درِ عبور برای تست‌های بدون نشست — **صریح و پیش‌فرض خاموش**.
  /// در اجرای واقعی برنامه هرگز true نمی‌شود؛ هر مسیر بدون نشست رد می‌شود.
  static bool testUnauthenticatedBypass = false;

  /// کنترل مجوز برای عملیات حساس — بی‌مجوزی = استثنا + لاگ audit
  static Future<void> require(String permKey, String label) async {
    final user = AppSession.I.currentUser;
    if (user == null) {
      if (testUnauthenticatedBypass) return; // فقط تست صریح — RT-003
      try {
        await AuditRepo.log('perm_denied_service',
            '$label — بدون نشست رد شد (fail-closed — RT-003)');
      } catch (_) {
        // ثبت لاگ هرگز نباید مسیر رد را باز کند یا خودش کرش کند
      }
      throw ServicePermissionException(permKey, label);
    }
    // RT-008 — نشست باید زنده و فعال باشد؛ کاربر حذف‌شده/غیرفعال = بستن فوری
    if (!await AppSession.I.revalidateSession()) {
      try {
        await AuditRepo.log('perm_denied_service',
            '$label — نشست نامعتبر (کاربر غیرفعال/حذف‌شده) رد شد — RT-008');
      } catch (_) {}
      throw ServicePermissionException(permKey, label);
    }
    if (user.can(permKey)) return; // قانون ۱۴: admin/سازنده همیشه باز
    await AuditRepo.log(
        'perm_denied_service',
        '$label — مجوز $permKey برای ${user.username} رد شد (گارد سرویس)',
        userId: user.id);
    throw ServicePermissionException(permKey, label);
  }

  /// کنترل سوپروایزر برای عملیات تخریبی (پاک‌سازی کامل)
  /// RT-003: بدون نشست = fail-closed (پیش‌فرض) — فقط با فلگ صریح تست‌ها باز می‌شود.
  static Future<void> requireSupervisor(String label) async {
    final user = AppSession.I.currentUser;
    if (user == null) {
      if (testUnauthenticatedBypass) return; // فقط تست صریح — RT-003
      try {
        await AuditRepo.log('perm_denied_service',
            '$label — بدون نشست رد شد (fail-closed — RT-003)');
      } catch (_) {}
      throw ServicePermissionException('supervisor', label);
    }
    if (SupervisorService.active) return;
    if (user.role == 'creator') return; // سازنده هم‌ارز سوپروایزر (قاعده ۱۲)
    // RT-008 — نشست نامعتبر (غیرفعال/حذف‌شده) = رد فوری
    if (!await AppSession.I.revalidateSession()) {
      throw ServicePermissionException('supervisor', label);
    }
    await AuditRepo.log('perm_denied_service',
        '$label — بدون حالت سوپروایزر برای ${user.username} رد شد',
        userId: user.id);
    throw ServicePermissionException('supervisor', label);
  }
}
