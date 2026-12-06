/// هسته لایسنس نسخه ۲ — J.S.H Commercial 3.0 (فاز ۲)
///
/// معماری:
/// • امضای دیجیتال نامتقارن Ed25519 — کلید خصوصی فقط نزد سازنده؛
///   کلید عمومی داخل برنامه مشتری (ثابت kJshLicensePublicKeyV2).
/// • مشتری فقط «اعتبار امضا» را بررسی می‌کند — هیچ HMAC کلید در سورس نیست.
/// • توکن: JSHLIC2.<b64url(payload JSON)>.<b64url(signature)>.<keyId>
/// • payload JSON کانونی: کلیدها مرتب، بدون فاصله — امضا روی بایت‌های utf8.
/// • همه نسخه‌ها: trial / basic / professional / advanced / enterprise با
///   کنترل Feature Entitlement.
/// • هیچ ادعای ضدکپی صددرصدی نیست؛ محدودیت‌های واقعی آفلاین در
///   docs/v3/LICENSE_ARCHITECTURE.md مستند می‌شود.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// نسخه فرمت لایسنس (در payload هم می‌آید)
const int kLicenseV2FormatVersion = 2;

/// شناسه کلید امضا — چرخش کلید در آینده با keyId مدیریت می‌شود
const String kJshLicenseKeyId = 'jsh-2026-01';

/// کلید عمومی Ed25519 برنامه مشتری (۳۲ بایت، hex)
/// این کلید جفتِ کلید خصوصی سازنده است که خارج از مخزن نگهداری می‌شود.
/// تولید: `dart run tool/keygen.dart` (خروجی خصوصی هرگز در مخزن نمی‌رود).
const String kJshLicensePublicKeyV2Hex =
    '6e2a76a8ecbd16ab05472e2412bf42fe0ae058952909ffa96edff77d69d010cc';

/// نسخه‌های محصول مجاز
const List<String> kLicenseV2Editions = [
  'trial',
  'basic',
  'professional',
  'advanced',
  'enterprise',
];

/// نقشه امکانات هر نسخه (Feature Entitlement)
const Map<String, List<String>> kEditionFeatures = {
  'trial': ['core', 'pos', 'customers', 'inventory'],
  'basic': ['core', 'pos', 'customers', 'inventory', 'reports'],
  'professional': [
    'core', 'pos', 'customers', 'inventory', 'reports',
    'accounting', 'thermal_print', 'manager_stats',
  ],
  'advanced': [
    'core', 'pos', 'customers', 'inventory', 'reports',
    'accounting', 'thermal_print', 'manager_stats',
    'assistant_pro', 'mobile_sync', 'sensitive_pin',
  ],
  'enterprise': [
    'core', 'pos', 'customers', 'inventory', 'reports',
    'accounting', 'thermal_print', 'manager_stats',
    'assistant_pro', 'mobile_sync', 'sensitive_pin',
    'multi_branch', 'api_access',
  ],
};

class LicenseV2Payload {
  final String licenseId;
  final String customerId;
  final String productId;
  final String deviceFingerprint;
  final String platform; // windows | android | both
  final String edition;
  final List<String> features;
  final DateTime issuedAt;
  final DateTime expiry;
  final int maxDevices;
  final int version;
  final String keyId;

  const LicenseV2Payload({
    required this.licenseId,
    required this.customerId,
    required this.productId,
    required this.deviceFingerprint,
    required this.platform,
    required this.edition,
    required this.features,
    required this.issuedAt,
    required this.expiry,
    required this.maxDevices,
    this.version = kLicenseV2FormatVersion,
    this.keyId = kJshLicenseKeyId,
  });

  Map<String, Object?> toMap() => {
        'cust': customerId,
        'edition': edition,
        'exp': expiry.toUtc().toIso8601String(),
        'feat': features,
        'fp': deviceFingerprint,
        'iss': issuedAt.toUtc().toIso8601String(),
        'lid': licenseId,
        'maxDev': maxDevices,
        'plat': platform,
        'prod': productId,
        'ver': version,
        'keyId': keyId,
      };

  /// JSON کانونی — کلیدها مرتب (چون Map literal با ترتیب درج می‌سازیم
  /// و ترتیب ثابت است)، بدون فاصله.
  String canonicalJson() {
    final m = toMap();
    final keys = m.keys.toList()..sort();
    final buf = StringBuffer('{');
    for (var i = 0; i < keys.length; i++) {
      final k = keys[i];
      buf.write('"$k":${_jsonValue(m[k])}');
      if (i < keys.length - 1) buf.write(',');
    }
    buf.write('}');
    return buf.toString();
  }

  static Object? _jsonValue(Object? v) {
    if (v == null) return 'null';
    if (v is String) return '"${v.replaceAll('"', r'\"')}"';
    if (v is int || v is double || v is bool) return '$v';
    if (v is List) {
      return '[${v.map(_jsonValue).join(',')}]';
    }
    return '"$v"';
  }

  static LicenseV2Payload fromCanonicalJson(Map<String, Object?> m) =>
      LicenseV2Payload(
        licenseId: (m['lid'] ?? '') as String,
        customerId: (m['cust'] ?? '') as String,
        productId: (m['prod'] ?? '') as String,
        deviceFingerprint: (m['fp'] ?? '') as String,
        platform: (m['plat'] ?? '') as String,
        edition: (m['edition'] ?? '') as String,
        features: ((m['feat'] ?? <Object?>[]) as List).cast<String>(),
        issuedAt: DateTime.parse((m['iss'] ?? '1970-01-01T00:00:00Z')
            as String),
        expiry: DateTime.parse(
            (m['exp'] ?? '1970-01-01T00:00:00Z') as String),
        maxDevices: (m['maxDev'] ?? 1) as int,
        version: (m['ver'] ?? 1) as int,
        keyId: (m['keyId'] ?? '') as String,
      );

  bool get isExpired => DateTime.now().toUtc().isAfter(expiry.toUtc());
}

/// امضا — فقط ابزار خصوصی سازنده از این کلاس استفاده می‌کند.
/// این کلاس در برنامه مشتری هرگز فراخوانی نمی‌شود (کلید خصوصی ندارد).
class LicenseV2Signer {
  LicenseV2Signer._();

  /// ساخت جفت‌کلید از seed ۳۲بایتی (تولید تکرارپذیر از seed)
  static Future<SimpleKeyPair> keyPairFromSeed(List<int> seed) async {
    final algo = Ed25519();
    return algo.newKeyPairFromSeed(Uint8List.fromList(seed));
  }

  /// امضای payload — خروجی توکن کامل مشتری
  static Future<String> signToken(
      LicenseV2Payload payload, SimpleKeyPair keyPair) async {
    final algo = Ed25519();
    final msg = utf8.encode(payload.canonicalJson());
    final sig = await algo.sign(msg, keyPair: keyPair);
    final b64u = base64Url.encode(sig.bytes).replaceAll('=', '');
    final b64payload =
        base64Url.encode(utf8.encode(payload.canonicalJson()))
            .replaceAll('=', '');
    return 'JSHLIC2.$b64payload.$b64u.${payload.keyId}';
  }
}

/// بررسی توکن — کلاس اصلی برنامه مشتری
class LicenseV2Verifier {
  LicenseV2Verifier._();

  static const String _prefix = 'JSHLIC2.';

  /// آیا رشته ورودی توکن نسخه ۲ است؟
  static bool looksLikeV2Token(String s) => s.trim().startsWith(_prefix);

  /// بررسی کامل توکن — خروجی: (payload یا null، پیام خطا فارسی)
  /// بررسی‌ها: ساختار، کلید عمومی ثابت برنامه، امضا، انقضا، نسخه فرمت
  /// [publicKeyHexOverride] فقط برای تست است — در کد برنامه هرگز پاس نشود.
  static Future<(LicenseV2Payload?, String)> verify(
      String token,
      {String? expectedFingerprint,
      String? publicKeyHexOverride}) async {
    final pubHex = publicKeyHexOverride ?? kJshLicensePublicKeyV2Hex;
    final t = token.trim();
    if (!t.startsWith(_prefix)) {
      return (null, 'فرمت توکن نسخه ۲ نیست');
    }
    final parts = t.substring(_prefix.length).split('.');
    if (parts.length != 3) {
      return (null, 'ساختار توکن نامعتبر است');
    }
    final payloadB64 = parts[0];
    final sigB64 = parts[1];
    final keyId = parts[2];
    if (keyId != kJshLicenseKeyId) {
      return (null, 'کلید امضای توکن شناخته‌شده نیست (keyId: $keyId)');
    }
    Map<String, Object?> map;
    try {
      final json = utf8.decode(base64Url.decode(_pad(payloadB64)));
      map = (jsonDecode(json) as Map).cast<String, Object?>();
    } catch (_) {
      return (null, 'بارِ توکن قابل خواندن نیست');
    }
    final payload = LicenseV2Payload.fromCanonicalJson(map);
    if (payload.version != kLicenseV2FormatVersion) {
      return (null, 'نسخه فرمت لایسنس پشتیبانی نمی‌شود');
    }
    if (!kLicenseV2Editions.contains(payload.edition)) {
      return (null, 'نسخه محصول نامعتبر است');
    }
    // امضا — با کلید عمومی ثابتِ برنامه
    try {
      final algo = Ed25519();
      final pub = SimplePublicKey(
          _hexDecode(pubHex),
          type: KeyPairType.ed25519);
      final ok = await algo.verify(
        utf8.encode(payload.canonicalJson()),
        signature: Signature(_padDecode(sigB64), publicKey: pub),
      );
      if (!ok) return (null, 'امضای لایسنس معتبر نیست');
    } catch (_) {
      return (null, 'بررسی امضا ناموفق بود');
    }
    if (payload.isExpired) {
      return (null, 'لایسنس منقضی شده است (${_dateFa(payload.expiry)})');
    }
    if (expectedFingerprint != null &&
        payload.deviceFingerprint != expectedFingerprint) {
      return (null, 'لایسنس برای این دستگاه صادر نشده است');
    }
    return (payload, '');
  }

  static String _pad(String s) => s.padRight(
      s.length + ((4 - (s.length % 4)) % 4), '=');
  static Uint8List _padDecode(String s) =>
      Uint8List.fromList(base64Url.decode(_pad(s)));
  static Uint8List _hexDecode(String hex) {
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  static String _dateFa(DateTime d) =>
      '${d.year}/${d.month}/${d.day}';
}

/// کنترل امکانات نسخه (Feature Entitlement) — ورودی: نسخه فعال
class LicenseEntitlement {
  final String edition;
  const LicenseEntitlement(this.edition);

  bool has(String feature) =>
      kEditionFeatures[edition]?.contains(feature) ?? false;
}
