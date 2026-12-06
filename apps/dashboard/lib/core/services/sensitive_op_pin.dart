/// قابلیت تجاری — رمز دوم عملیات حساس (فاز ۸ Commercial 3.0)
/// فعال فقط با نسخه advanced/enterprise لایسنس نسخه ۲ (Feature Entitlement):
/// وقتی مدیر رمز دوم تعیین کند، حذف کامل اسناد مالی بدون ورود رمز دوم ممکن نیست.
/// رمز هرگز خام ذخیره نمی‌شود — فرمت PBKDF2 همان AuthService.
library;

import '../repos.dart';
import 'auth_service.dart' show AuthService;
import 'license_v2_service.dart';

class SensitiveOpPin {
  SensitiveOpPin._();

  static const String _hashKey = 'sensitive_op_pin_hash';
  static const String _saltKey = 'sensitive_op_pin_salt';

  /// آیا قابلیت در دسترس است؟ (لایسنس نسخه ۲ با entitlement — هسته نیست)
  static Future<bool> featureAvailable() =>
      LicenseV2Service.featureAllowed('sensitive_pin');

  /// آیا رمز دوم فعال است؟
  static Future<bool> isEnabled() async {
    if (!await featureAvailable()) return false;
    final h = await SettingsRepo.get(_hashKey);
    return h.isNotEmpty;
  }

  /// تعیین/تغییر رمز دوم — فقط وقتی قابلیت مجاز است
  static Future<String?> setPin(String pin) async {
    if (!await featureAvailable()) {
      return 'این قابلیت در نسخه محصول شما فعال نیست';
    }
    final p = pin.trim();
    if (p.length < 4) return 'رمز دوم حداقل ۴ رقم است';
    if (int.tryParse(p) == null) return 'رمز دوم فقط رقم است';
    final salt = AuthService.randomSalt();
    await SettingsRepo.set(_saltKey, salt);
    await SettingsRepo.set(_hashKey, AuthService.strongHash(salt, p));
    return null;
  }

  static Future<void> clear() async {
    await SettingsRepo.set(_hashKey, '');
    await SettingsRepo.set(_saltKey, '');
  }

  /// بررسی رمز دوم — زمان‌ثابت
  static Future<bool> verify(String pin) async {
    final h = await SettingsRepo.get(_hashKey);
    final salt = await SettingsRepo.get(_saltKey);
    if (h.isEmpty || salt.isEmpty) return true; // فعال نیست — بدون رمز
    return AuthService.verifyStrongHash(h, salt, pin.trim());
  }
}
