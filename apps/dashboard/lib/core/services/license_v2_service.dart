/// سرویس لایسنس نسخه ۲ — J.S.H Commercial 3.0 (فاز ۲)
/// فعال‌سازی آفلاین با امضای دیجیتال Ed25519 — کلید عمومی ثابت در هسته.
/// مسیر قدیمی (کد HMAC JSH-…) دست‌نخورده می‌ماند؛ این سرویس مسیر توکن
/// JSHLIC2. را اضافه می‌کند و امکانات نسخه محصول را کنترل می‌کند.
library;

import '../db/db.dart';
import '../models.dart';
import '../repos.dart';
import 'activation_service.dart';
import 'supervisor_service.dart';
import 'package:license_v2_core/license_v2_core.dart' as l2;

class LicenseV2Service {
  LicenseV2Service._();

  /// آیا ورودی کاربر توکن نسخه ۲ است؟
  static bool looksLikeV2(String input) => l2.LicenseV2Verifier.looksLikeV2Token(input);

  /// فعال‌سازی با توکن نسخه ۲ — خروجی: پیام خطا یا null
  /// بررسی: امضا، keyId، انقضا، تطبیق اثر انگشت دستگاه با payload
  static Future<String?> activate(LicenseState state, String token) async {
    final (payload, err) = await l2.LicenseV2Verifier.verify(
      token,
      expectedFingerprint: state.fingerprint,
    );
    if (payload == null) return err;
    // ذخیره پایدار
    await SettingsRepo.set('license_v2_token', token.trim());
    await SettingsRepo.set('license_v2_lid', payload.licenseId);
    await SettingsRepo.set('license_v2_customer', payload.customerId);
    await SettingsRepo.set('license_v2_edition', payload.edition);
    await SettingsRepo.set('license_v2_features',
        l2.kEditionFeatures[payload.edition]?.join(',') ?? '');
    await SettingsRepo.set('license_v2_max_devices', '${payload.maxDevices}');
    await SettingsRepo.set('license_v2_key_id', payload.keyId);
    await SettingsRepo.set(
        'license_v2_expiry', payload.expiry.toIso8601String());
    // همگامی با میدان‌های مسیر قدیمی — دروازه/هشدار ۷ روز همان‌ها را می‌خوانند
    state.activationExpiry = payload.expiry.toIso8601String();
    state.activatedAt = DateTime.now().toIso8601String();
    state.lastSeenDate =
        DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day)
            .toIso8601String();
    await LicenseRepo.save(state);
    await LicenseIntegrity.write();
    _entitlementCache = null; // RT-007 — فعال‌سازی تازه بی‌درنگ اثر می‌کند
    await SettingsRepo.set('last_seen_mirror', state.lastSeenDate);
    await AuditRepo.log(
        'activation_v2_success',
        'لایسنس نسخه ۲ — ${payload.licenseId} / نسخه ${payload.edition} / '
        'انقضا ${state.activationExpiry}');
    return null;
  }

  /// وضعیت لایسنس نسخه ۲ — null یعنی لایسنس نسخه ۲ فعال نیست (مسیر قدیمی)
  static Future<Map<String, String>?> status() async {
    final lid = await SettingsRepo.get('license_v2_lid');
    if (lid.isEmpty) return null;
    final expiry = await SettingsRepo.get('license_v2_expiry');
    final state = await LicenseRepo.load();
    return {
      'lid': lid,
      'customer': await SettingsRepo.get('license_v2_customer'),
      'edition': await SettingsRepo.get('license_v2_edition'),
      'features': await SettingsRepo.get('license_v2_features'),
      'max_devices': await SettingsRepo.get('license_v2_max_devices'),
      'key_id': await SettingsRepo.get('license_v2_key_id'),
      'expiry': expiry.isNotEmpty ? expiry : state.activationExpiry,
      'activated_at': state.activatedAt,
    };
  }

  /// کنترل امکانات (Feature Entitlement) — هسته‌ها همیشه باز؛
  /// امکانات تجاری جدید فقط با نسخه مجاز باز می‌شوند.
  ///
  /// RT-007 (v3.6.1) — entitlement دیگر از settings خوانده نمی‌شود:
  /// توکن ذخیره‌شده هر بار (با کش ۳۰ ثانیه‌ای) از نظر امضای Ed25519،
  /// انقضا و اثر انگشت دستگاه راستی‌آزمایی می‌شود و نسخه از خود توکنِ
  /// امضاشده در می‌آید. ویرایش دستی ردیف‌های license_v2_* در بانک
  /// دیگر هیچ امکاناتی باز نمی‌کند.
  /// کش: (زمان بررسی، توکن، نسخهٔ تأییدشده)
  static (DateTime, String, String)? _entitlementCache;

  /// فقط تست — بازنویسی نسخه برای گیت امکانات (الگوی صریح بای‌پس تست‌ها —
  /// مثل ServiceGuard.testUnauthenticatedBypass). در برنامه واقعی هرگز
  /// ست نمی‌شود؛ entitlement فقط از توکن امضاشده می‌آید (RT-007).
  static String? testEntitlementOverride;

  static Future<bool> featureAllowed(String feature) async {
    // هسته برنامه — همیشه مجاز (قابلیت‌های موجود حفظ می‌شوند)
    const coreFeatures = {
      'core', 'pos', 'customers', 'inventory', 'reports',
      'accounting', 'thermal_print', 'manager_stats',
    };
    if (coreFeatures.contains(feature)) return true;

    // فقط تست — بازنویسی صریح نسخه
    final override = testEntitlementOverride;
    if (override != null && override.isNotEmpty) {
      return l2.LicenseEntitlement(override).has(feature);
    }

    final token = (await SettingsRepo.get('license_v2_token')).trim();
    final editionSetting = await SettingsRepo.get('license_v2_edition');
    if (token.isEmpty) {
      // مسیر قدیمی/حذف‌شده — امضایی برای راستی‌آزمایی نیست؛
      // نسخه ثبت‌شده بدون توکن = نشانه دستکاری → امکانات بسته (RT-007)
      if (editionSetting.isNotEmpty) {
        await AuditRepo.log(
            'license_v2_tamper_suspect',
            'نسخه لایسنس بدون توکن معتبر ثبت شده — امکانات بسته (RT-007)');
      }
      return false;
    }

    // کش ۳۰ ثانیه‌ای — امضای همین توکن تازه بررسی شده است
    final cached = _entitlementCache;
    if (cached != null &&
        cached.$2 == token &&
        DateTime.now().difference(cached.$1) < const Duration(seconds: 30)) {
      return l2.LicenseEntitlement(cached.$3).has(feature);
    }

    // راستی‌آزمایی کامل: امضا + انقضا + اثر انگشت دستگاه — مرجع = توکن
    final state = await LicenseRepo.load();
    final (payload, err) = await l2.LicenseV2Verifier.verify(
      token,
      expectedFingerprint: state.fingerprint,
    );
    if (payload == null) {
      _entitlementCache = null;
      await AuditRepo.log(
          'license_v2_recheck',
          'توکن نسخه ۲ معتبر نیست (${err.isEmpty ? "بدون جزئیات" : err}) '
          '— امکانات بسته (RT-007)');
      return false;
    }
    _entitlementCache = (DateTime.now(), token, payload.edition);
    return l2.LicenseEntitlement(payload.edition).has(feature);
  }

  /// ابطال محلی (برای پشتیبانی) — توکن پاک می‌شود و برنامه به مسیر قدیمی برمی‌گردد
  static Future<void> revokeLocal() async {
    _entitlementCache = null; // RT-007 — ابطال بی‌درنگ اثر می‌کند
    await SettingsRepo.set('license_v2_token', '');
    await SettingsRepo.set('license_v2_lid', '');
    await SettingsRepo.set('license_v2_edition', '');
    await SettingsRepo.set('license_v2_features', '');
    await AuditRepo.log('activation_v2_revoked',
        'لایسنس نسخه ۲ محلی ابطال شد (پشتیبانی)');
  }
}
