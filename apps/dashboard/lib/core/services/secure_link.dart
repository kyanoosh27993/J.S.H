/// کانال امن ارتباط ویندوز ↔ اندروید — فاز ۳ Commercial 3.0
///
/// معماری کانال (جایگزین HTTP خام — مطابق پرامپت: سازوکار اعتماد مناسب):
///   ۱) جفت‌سازی یک‌بارمصرف: PC کد ۶رقمی یک‌بارمصرف + کلید عمومی X25519 می‌سازد؛
///      گوشی QR/کد را می‌گیرد و در /api/handshake کد + کلید عمومی خودش می‌فرستد.
///   ۲) کلید نشست: ECDH X25519 → HKDF-SHA256 (با نمک کد جفت‌سازی) → کلید ۳۲بایتی.
///   ۳) رمزنگاری درخواست/پاسخ: AES-256-GCM با nonce ۱۲بایتی تصادفی.
///   ۴) ضد Replay: شمارنده یکنواخت هر نشست — ترتیب {0,1,2,…}؛ تکرار/عقب‌گرد رد.
///   ۵) انقضای نشست: پیش‌فرض ۲ ساعت؛ ابطال دستگاه از صفحه دستگاه‌ها.
///   ۶) Rate Limit + سقف حجم + اعتبارسنجی schema در لایه سرور.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

class SecureChannelKeys {
  final SimplePublicKey publicKey;
  final SimpleKeyPair keyPair;
  const SecureChannelKeys(this.publicKey, this.keyPair);
}

/// کلاینت/سرور مشترک — طرفی که می‌خواهد پیام بفرستد و بخواند
class SecureChannel {
  final Uint8List sessionKey;
  int _counter;
  SecureChannel(this.sessionKey, {int startCounter = 0})
      : _counter = startCounter;

  /// شمارنده فعلی — سرور بعد از هر پاکت آن را ذخیره می‌کند (ضد replay پایدار)
  int get counter => _counter;

  static const int maxMessageBytes = 10 * 1024 * 1024; // ۱۰ مگابایت

  // ── جفت‌سازی ──
  /// ساخت جفت‌کلید اphemeral X25519
  static Future<SecureChannelKeys> newEphemeralKeys() async {
    final algo = X25519();
    final kp = await algo.newKeyPair();
    final pub = await kp.extractPublicKey();
    return SecureChannelKeys(pub, kp);
  }

  /// استخراج کلید نشست از ECDH + HKDF(نمک: کد جفت‌سازی + 'JSH-V3-SEC')
  static Future<Uint8List> deriveSessionKey(
      SecureChannelKeys mine, List<int> theirPublicKey, String pairingSalt) async {
    final algo = X25519();
    final shared = await algo.sharedSecretKey(
      keyPair: mine.keyPair,
      remotePublicKey: SimplePublicKey(theirPublicKey,
          type: KeyPairType.x25519),
    );
    final secretBytes = await shared.extractBytes();
    final kdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    final key = await kdf.deriveKey(
      secretKey: SecretKey(secretBytes),
      nonce: utf8.encode('JSH-V3-SEC|$pairingSalt'),
      info: utf8.encode('jsh-session-key'),
    );
    return Uint8List.fromList(await key.extractBytes());
  }

  // ── رمزنگاری نشست ──
  static final AesGcm _aes = AesGcm.with256bits();

  /// رمز کردن هر پیام — خروجی JSON امن: {n, c, ctr}
  Future<Map<String, Object?>> seal(Object? payload) async {
    final plain = utf8.encode(jsonEncode(payload ?? ''));
    if (plain.length > maxMessageBytes) {
      throw SecureChannelException('پیام بیش از حد مجاز است');
    }
    final nonce = _aes.newNonce(); // ۱۲بایتی تصادفی
    final box = await _aes.encrypt(
      plain,
      secretKey: SecretKey(sessionKey),
      nonce: nonce,
      aad: utf8.encode('jsh|v3|$_counter'),
    );
    final envelope = {
      'n': base64Url.encode(nonce).replaceAll('=', ''),
      'c': base64Url.encode(box.cipherText).replaceAll('=', ''),
      'm': base64Url.encode(box.mac.bytes).replaceAll('=', ''),
      'ctr': _counter++,
    };
    return envelope;
  }

  /// باز کردن پاکت امن — رد دست‌کاری (GCM) و عقب‌گرد شمارنده (replay)
  Future<Object?> unseal(Map<String, Object?> envelope) async {
    final ctr = envelope['ctr'];
    if (ctr is! int) {
      throw SecureChannelException('شمارنده نشست نامعتبر است');
    }
    if (ctr < _counter) {
      throw ReplayException('تکرار یا عقب‌گرد شمارنده — پیام رد شد');
    }
    Uint8List nb(List<int> b) => Uint8List.fromList(b);
    final n = _b64(envelope['n']);
    final c = _b64(envelope['c']);
    final m = _b64(envelope['m']);
    if (n == null || c == null || m == null) {
      throw SecureChannelException('پاکت ناقص است');
    }
    try {
      final box = await _aes.decrypt(
        SecretBox(nb(c), nonce: nb(n), mac: Mac(nb(m))),
        secretKey: SecretKey(sessionKey),
        aad: utf8.encode('jsh|v3|$ctr'),
      );
      _counter = ctr + 1; // پذیرش — شمارنده جلو می‌رود
      return jsonDecode(utf8.decode(box));
    } on SecretBoxAuthenticationError {
      throw SecureChannelException('یکپارچگی پیام نقض شده است (دست‌کاری؟)');
    }
  }

  static Uint8List? _b64(Object? s) {
    if (s is! String || s.isEmpty) return null;
    final padded = s.padRight(s.length + ((4 - s.length % 4) % 4), '=');
    try {
      return base64Url.decode(padded);
    } catch (_) {
      return null;
    }
  }
}

class SecureChannelException implements Exception {
  final String message;
  SecureChannelException(this.message);
  @override
  String toString() => message;
}

class ReplayException extends SecureChannelException {
  ReplayException(super.message);
}

/// نشست امن سمت سرور — با انقضا و ابطال
class SecureSession {
  final String sessionId;
  final Uint8List sessionKey;
  final String deviceName;
  final DateTime expiresAt;
  int lastCounter;
  bool revoked = false;
  SecureSession({
    required this.sessionId,
    required this.sessionKey,
    required this.deviceName,
    required this.expiresAt,
    this.lastCounter = 0,
  });
  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

/// رجیستری نشست‌های سرور — انقضا/ابطال/به‌خاطرسپاری
class SecureSessionRegistry {
  final Map<String, SecureSession> _sessions = {};
  final Set<String> _revokedDevices = {};

  String put(SecureSession s) {
    _sessions[s.sessionId] = s;
    return s.sessionId;
  }

  SecureSession? get(String id) {
    final s = _sessions[id];
    if (s == null) return null;
    if (s.revoked || _revokedDevices.contains(s.deviceName)) return null;
    if (s.isExpired) {
      _sessions.remove(id);
      return null;
    }
    return s;
  }

  /// انقضای منقضی‌ها — شمارش حذف‌شده‌ها
  int sweep() {
    final dead = _sessions.entries
        .where((e) => e.value.isExpired || e.value.revoked)
        .map((e) => e.key)
        .toList();
    for (final k in dead) {
      _sessions.remove(k);
    }
    return dead.length;
  }

  void revokeDevice(String deviceName) => _revokedDevices.add(deviceName);
  void allowDevice(String deviceName) => _revokedDevices.remove(deviceName);
  bool isRevoked(String deviceName) => _revokedDevices.contains(deviceName);
  int get count => _sessions.length;
}

/// محدودساز نرخ درخواست — پنجره لغزان هر IP
class RateLimiter {
  final int maxPerWindow;
  final Duration window;
  final Map<String, List<DateTime>> _hits = {};

  RateLimiter({this.maxPerWindow = 120, this.window = const Duration(minutes: 1)});

  /// true = مجاز؛ false = بیش از حد
  bool allow(String key, {DateTime? now}) {
    final t = now ?? DateTime.now();
    final list = _hits.putIfAbsent(key, () => <DateTime>[]);
    list.removeWhere((x) => t.difference(x) > window);
    if (list.length >= maxPerWindow) return false;
    list.add(t);
    if (_hits.length > 4096) {
      _hits.removeWhere((_, v) => v.every((x) => t.difference(x) > window));
    }
    return true;
  }
}

/// اعتبارسنجی schema سبک — فیلدهای الزامی با نوع
class SchemaValidator {
  /// خروجی: null یعنی معتبر؛ رشته = پیام خطا
  static String? check(Map<String, Object?> body,
      {required Map<String, String> requiredFields}) {
    for (final e in requiredFields.entries) {
      final v = body[e.key];
      switch (e.value) {
        case 'string':
          if (v is! String || v.trim().isEmpty) {
            return 'فیلد «${e.key}» الزامی است (رشته)';
          }
          break;
        case 'int':
          if (v is! int) return 'فیلد «${e.key}» باید عدد صحیح باشد';
          break;
        case 'object':
          if (v is! Map) return 'فیلد «${e.key}» باید آبجکت باشد';
          break;
        case 'list':
          if (v is! List) return 'فیلد «${e.key}» باید آرایه باشد';
          break;
      }
    }
    return null;
  }
}

/// کد جفت‌سازی یک‌بارمصرف — تولید و مصرف
/// K-11/v3.6.3 — TTL قابل تنظیم (تست) + وضعیت شفاف برای صفحه «اتصال موبایل»:
/// قبلاً کد ۵ دقیقه اعتبار داشت ولی صفحه PC همان کدِ منقضی/مصرف‌شده را بی‌پایان
/// نشان می‌داد و راهی برای «کد تازه» نبود → حلقه «جفت‌سازی نامعتبر» (باگ کاربر).
class OneTimePairing {
  OneTimePairing({this.ttl = defaultTtl});
  static const Duration defaultTtl = Duration(minutes: 5);
  final Duration ttl;
  String _code = '';
  DateTime _issuedAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _consumed = true;

  /// کد تازه — کد قبلی باطل می‌شود
  String issue() {
    final r = Random.secure();
    _code = (r.nextInt(900000) + 100000).toString();
    _issuedAt = DateTime.now();
    _consumed = false;
    return _code;
  }

  String get current => _code;

  /// کد قبلی مصرف شده است؟
  bool get consumed => _consumed;

  /// کد صادرشده از TTL عبور کرده است؟
  bool get expired => DateTime.now().difference(_issuedAt) > ttl;

  /// کد فعلی قابل استفاده است؟ (تازه صادرشده و هنوز مصرف/منقضی نشده)
  bool get valid => !_consumed && !expired;

  /// ثانیه باقی‌مانده تا انقضا — صفر اگر قابل استفاده نیست
  int get remainingSeconds {
    if (_consumed || expired) return 0;
    final left = ttl - DateTime.now().difference(_issuedAt);
    return left.inSeconds < 0 ? 0 : left.inSeconds;
  }

  /// مصرف — فقط یک‌بار و تا TTL (پیش‌فرض ۵ دقیقه) معتبر
  bool consume(String input) {
    if (_consumed) return false;
    if (expired) return false;
    if (input.trim() != _code) return false;
    _consumed = true;
    return true;
  }
}
