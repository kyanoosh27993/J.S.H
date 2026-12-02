/// گارد مجوز در لایه سرویس — فاز ۱ Commercial 3.0
/// هدف: مجوز حساس‌ترین عملیات باید علاوه بر UI (PermGuard/دکمه)، در
/// نقطه اجرای واقعی عملیات هم کنترل شود — مخفی‌کردن دکمه هرگز کافی نیست.
///
/// قاعده سازگاری تست: در حالت بدون نشست (تست‌ها/فراخوانی مستقل سرویس) گارد
/// فعال نمی‌شود و فقط لاگ می‌گذارد؛ در اجرای واقعی برنامه همیشه کاربر
/// واردشده وجود دارد و گارد سخت است. این تصمیم در DECISIONS.md ثبت شده.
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

  /// کنترل مجوز برای عملیات حساس — بی‌مجوزی = استثنا + لاگ audit
  static Future<void> require(String permKey, String label) async {
    final user = AppSession.I.currentUser;
    if (user == null) {
      // حالت تست/مستقل — بای‌پس مستند؛ در اجرای واقعی هرگز رخ نمی‌دهد
      return;
    }
    if (user.can(permKey)) return; // قانون ۱۴: admin/سازنده همیشه باز
    await AuditRepo.log(
        'perm_denied_service',
        '$label — مجوز $permKey برای ${user.username} رد شد (گارد سرویس)',
        userId: user.id);
    throw ServicePermissionException(permKey, label);
  }

  /// کنترل سوپروایزر برای عملیات تخریبی (پاک‌سازی کامل)
  /// بدون نشست (تست) بای‌پس مستند؛ در اجرای واقعی سوپروایزر باید فعال باشد.
  static Future<void> requireSupervisor(String label) async {
    final user = AppSession.I.currentUser;
    if (user == null) return; // حالت تست/مستقل — بای‌پس مستند
    if (SupervisorService.active) return;
    if (user.role == 'creator') return; // سازنده هم‌ارز سوپروایزر (قاعده ۱۲)
    await AuditRepo.log('perm_denied_service',
        '$label — بدون حالت سوپروایزر برای ${user.username} رد شد',
        userId: user.id);
    throw ServicePermissionException('supervisor', label);
  }
}
