/// سرویس جفت‌سازی گوشی با برنامه ویندوز (v0.12.4)
/// ---------------------------------------------------------------------------
/// روند جدید فعال‌سازی اندروید: گوشی به‌جای کد فعال‌سازی مستقل، با آدرس شبکه
/// لوکال برنامه ویندوزِ فعال (پورت 3000) و کد جفت‌سازی ۶ رقمی به آن وصل می‌شود
/// و توکن می‌گیرد. در هر ورودِ بعدی، توکن با PC تأیید می‌شود؛ PC مرجع اعتبار
/// لایسنس است (بند ۴) و بدون PC فعالِ در همان شبکه، برنامه گوشی راه‌اندازی نمی‌شود.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../constants.dart';
import '../repos.dart';
import 'license_service.dart';
import 'secure_link.dart';

/// نتیجه اتصال به PC
class PairResult {
  final bool ok;
  final String error;
  final String version;
  final bool licensed;
  final int daysLeft;
  const PairResult(
      {required this.ok,
      this.error = '',
      this.version = '',
      this.licensed = false,
      this.daysLeft = 0});
}

class PairService {
  PairService._();

  static const String keyHost = 'mobile_pc_host'; // مثال: 192.168.1.5:3000

  /// v0.12.6 — نرمال‌سازی آدرس: با یا بدون http:// و اسلش انتهایی درست می‌شود.
  /// کاربر آدرس را از PC کپی می‌کند («http://192.168.133.5:3000»)؛ اگر scheme
  /// حذف نشود درخواست «http://http://…» ساخته می‌شود و lookup هاست «http» شکست
  /// می‌خورد (SocketException: Failed host lookup: 'http').
  static String normalizeHost(String raw) {
    var h = raw.trim();
    h = h.replaceAll(RegExp(r'^https?://', caseSensitive: false), '');
    h = h.split('/').first; // اسلش انتهایی یا مسیر اضافه را می‌بُرد
    return h.trim();
  }

  /// فاز ۳ (K-11) — رمزگشایی QR جفت‌سازی دسکتاپ
  /// قالب: JSH-PAIR:http://ip:port|کد۶رقمی|کلیدعمومی(b64url — فاز ۳)
  static (String host, String code, String pub)? parsePairingQr(String raw) {
    if (!raw.startsWith('JSH-PAIR:')) return null;
    final body = raw.substring('JSH-PAIR:'.length);
    final parts = body.split('|');
    final host = parts.isEmpty ? '' : normalizeHost(parts.first.trim());
    if (host.isEmpty) return null;
    final code = parts.length > 1 ? parts[1].trim() : '';
    final pub = parts.length > 2 ? parts[2].trim() : '';
    return (host, code, pub);
  }

  static Future<String?> host() async {
    final v = await SettingsRepo.get(keyHost, '');
    if (v.isEmpty) return null;
    return normalizeHost(v);
  }

  static Future<String?> token() async {
    final t = await SettingsRepo.get('mobile_pc_token', '');
    return t.isEmpty ? null : t;
  }

  static Future<void> save(String host, String token) async {
    await SettingsRepo.set(keyHost, normalizeHost(host));
    await SettingsRepo.set('mobile_pc_token', token.trim());
  }

  /// جفت‌سازی اولیه — آدرس + کد ۶ رقمی + کلید عمومی سرور (از QR یا fetch)
  static Future<PairResult> pair(String host, String pcCode,
      {String serverPubFromQr = ''}) async {
    try {
      // نسخه ۳ — فاز ۴ (بند ۲۵): اثر انگشت گوشی به PC فرستاده می‌شود تا
      // شمارش نصب «ویندوز + گوشی» یکجا و یکسان روی هر دو دستگاه باشد
      String fingerprint = '';
      try {
        fingerprint = await LicenseService.fingerprint();
      } catch (_) {}
      // فاز ۳ Commercial 3.0 — جفت‌سازی امن: کد یک‌بارمصرف + ECDH X25519
      // پاسخ (sid+token) فقط رمزشده با کلید نشست ECDH منتقل می‌شود
      final keys = await SecureChannel.newEphemeralKeys();
      final r = await _post('http://${normalizeHost(host)}/api/handshake', {
        'pcCode': pcCode.trim(),
        'deviceName':
            'اندروید ${Platform.operatingSystemVersion.split(' ').first}',
        'fingerprint': fingerprint,
        'pub': _b64u(keys.publicKey.bytes),
      });
      if (r['status'] != 200) {
        return PairResult(
            ok: false,
            error: (r['body']['error'] ?? 'کد جفت‌سازی اشتباه است').toString());
      }
      // کلید عمومی سرور: از QR (کانال بصری — امن) یا از /api/pubkey (مسیر دستی)
      // K-16 (v3.6.4) — مسیر دستی اول کلید «تازه» را از همین PC می‌گیرد؛
      // مقدار ذخیره‌شدهٔ scanner_page مال نشست قبلی PC است (کلید سرور با هر
      // شروع سرور نو می‌شود) و اگر اول خوانده می‌شد رمزگشایی پاسخ می‌سوخت و
      // جفت‌سازی دستی با خطای «PC در دسترس نیست» رد می‌شد. ذخیرهٔ قدیمی فقط
      // fallback است (وقتی fetch شبکه‌ای شکست بخورد).
      var serverPub = serverPubFromQr;
      if (serverPub.isEmpty) {
        try {
          final pk = await _get('http://${normalizeHost(host)}/api/pubkey');
          serverPub = '${pk['body']['pub'] ?? ''}';
        } catch (_) {}
      }
      if (serverPub.isEmpty) {
        serverPub = await SettingsRepo.get('mobile_link_server_pub', '');
      }
      if (serverPub.isEmpty) {
        return const PairResult(
            ok: false,
            error: 'کلید عمومی سرور دریافت نشد — کد را دوباره بگیرید');
      }
      final sealed = r['body'];
      // کلید نشست اولیه — ECDH(گوشی، سرور) با نمک کد یک‌بارمصرف
      final ch = SecureChannel(
          await SecureChannel.deriveSessionKey(
              keys, _unb64u(serverPub)!, pcCode.trim()));
      final payload = await ch.unseal(Map<String, Object?>.from(sealed));
      final map = (payload as Map).cast<String, Object?>();
      final token = '${map['token'] ?? ''}';
      final sid = '${map['sid'] ?? ''}';
      if (token.isEmpty || sid.isEmpty) {
        return const PairResult(ok: false, error: 'پاسخ ناقص از PC');
      }
      await save(host, token);
      await SettingsRepo.set('mobile_link_sid', sid);
      await SettingsRepo.set('mobile_link_ctr', '0');
      return PairResult(
          ok: true, version: '${map['version'] ?? ''}');
    } catch (e) {
      return PairResult(
          ok: false,
          error: 'PC در این آدرس در دسترس نیست.\n'
              'برنامه ویندوز باید روشن و در همان Wi-Fi باشد.\n($e)');
    }
  }

  /// تأیید توکن در هر ورود — مرجع اعتبار لایسنس، برنامه ویندوز است
  static Future<PairResult> verify() async {
    final h = await host();
    final t = await token();
    if (h == null || t == null) {
      return const PairResult(ok: false, error: 'گوشی هنوز جفت نشده است');
    }
    try {
      // SEC-002 (v3.6.1) — توکن از هدر x-jsh-token ارسال می‌شود، نه در URL
      final r = await _get('http://$h/api/verify',
          headers: {'x-jsh-token': t});
      if (r['status'] != 200) {
        return const PairResult(
            ok: false,
            error: 'جفت‌سازی نامعتبر است — دوباره جفت‌سازی کنید');
      }
      final licensed = r['body']['licensed'] == true;
      if (!licensed) {
        return const PairResult(
            ok: false,
            error: 'برنامه ویندوز فعال نیست یا اعتبارش تمام شده — '
                'اول ویندوز را فعال کنید');
      }
      // نسخه ۳ — فاز ۴ (بند ۲۵): شمارش نصب از مرجع ویندوز — هر دو دستگاه
      // عدد یکسان می‌بینند؛ مبنای مقایسه محلی حذف نمی‌شود (آفلاین‌محور)
      try {
        final ic = (r['body']['installCount'] ?? 0) as int;
        final mx = (r['body']['maxInstalls'] ?? AppInfo.maxInstalls) as int;
        if (ic > 0) {
          await SettingsRepo.set('install_count_mirror', '$ic');
          await SettingsRepo.set('license_max_reinstalls', '$mx');
        }
      } catch (_) {}
      return PairResult(
          ok: true,
          version: (r['body']['version'] ?? '').toString(),
          licensed: true,
          daysLeft: (r['body']['daysLeft'] ?? 0) as int);
    } catch (e) {
      return PairResult(
          ok: false,
          error: 'اتصال به PC برقرار نشد.\n'
              'برنامه ویندوز را روشن کنید و گوشی را به همان Wi-Fi وصل کنید.\n($e)');
    }
  }

  /// نسخه ۳ — فاز ۴ (بند ۱۱ و ۹): رمزگشایی QR سند —
  /// قالب JSH-DOC|RCP:کد|PRE:شماره|INV:شماره → لیست شماره‌ها برای جستجو
  static List<String> parseDocQr(String raw) {
    if (!raw.startsWith('JSH-DOC|')) return const [];
    return raw
        .split('|')
        .skip(1)
        .map((p) => p.split(':').last.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  /// نسخه ۳ — فاز ۴ (بند ۹) — فاز ۳ Commercial: درخواست اسکن از کانال امن
  static Future<Map<String, Object?>?> pendingScanRequest() async {
    final r = await secureOp('scan_pending');
    if (r['ok'] != true) return null;
    final req = r['request'];
    if (req == null) return null;
    return Map<String, Object?>.from(req as Map);
  }

  /// نسخه ۳ — فاز ۴ (بند ۹): ارسال نتیجه اسکن گوشی به رایانه — کانال امن
  static Future<bool> sendScanResult(String value) async {
    final r = await secureOp('scan_result', {'value': value});
    return r['ok'] == true;
  }

  /// اسکن بارکد/QR → جستجوی سفارش روی PC — کانال امن
  static Future<List<Map<String, Object?>>> scan(String q) async {
    final r = await secureOp('scan', {'q': q});
    if (r['ok'] != true) return const [];
    return ((r['results'] ?? []) as List)
        .map((e) => Map<String, Object?>.from(e as Map))
        .toList();
  }

  /// آپلود عکس/سند به‌عنوان اتچ سفارش روی PC — کانال امن (base64 در پاکت)
  static Future<bool> uploadAttachment(
      int ticketId, List<int> bytes, String filename,
      {String note = ''}) async {
    final r = await secureOp('attach', {
      'ticket': ticketId,
      'note': note,
      'filename': filename,
      'b64': base64.encode(bytes),
    });
    return r['ok'] == true;
  }

  // ═══ فاز ۳ — کلاینت کانال امن (گوشی) ═══

  static String _b64u(List<int> b) =>
      base64Url.encode(b).replaceAll('=', '');

  static Uint8List? _unb64u(String s) {
    if (s.isEmpty) return null;
    final padded = s.padRight(s.length + ((4 - s.length % 4) % 4), '=');
    try {
      return base64Url.decode(padded);
    } catch (_) {
      return null;
    }
  }

  /// یک عملیات رمزشده — کلید = HKDF(token، نمک sid)؛ شمارنده پایدار در تنظیمات
  /// خروجی: payload پاسخ یا خطا
  static Future<Map<String, dynamic>> secureOp(String op,
      [Map<String, Object?> extra = const {}]) async {
    var h = await host();
    final t = (await token()) ?? '';
    var sid = await SettingsRepo.get('mobile_link_sid', '');
    if (h == null || t.isEmpty) {
      return {'ok': false, 'error': 'گوشی جفت‌سازی نشده است'};
    }
    // فاز ۳ — خودراه‌اندازی: گوشیِ جفت‌شدهِ قدیمی sid خودش را می‌گیرد
    if (sid.isEmpty) {
      try {
        // SEC-002 (v3.6.1) — توکن از هدر، نه در URL
        final r = await _get('http://${normalizeHost(h)}/api/session',
            headers: {'x-jsh-token': t});
        sid = '${r['body']['sid'] ?? ''}';
        if (sid.isNotEmpty) {
          await SettingsRepo.set('mobile_link_sid', sid);
          await SettingsRepo.set('mobile_link_ctr', '0');
        }
      } catch (_) {}
    }
    final ctrRaw = await SettingsRepo.get('mobile_link_ctr', '0');
    if (sid.isEmpty) {
      return {'ok': false, 'error': 'گوشی جفت‌سازی امن نشده است'};
    }
    var ctr = int.tryParse(ctrRaw) ?? 0;
    final kdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    final keyBytes = await kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(t)),
      nonce: utf8.encode('JSH-V3-SEC|$sid'),
      info: utf8.encode('jsh-session-key'),
    );
    final ch = SecureChannel(
        Uint8List.fromList(await keyBytes.extractBytes()),
        startCounter: ctr);
    final sealed = await ch.seal({'op': op, ...extra});
    final r = await _postSecure('http://${normalizeHost(h)}/api/secure', sid, sealed);
    if (r['status'] == 409) {
      // ناهم‌خوانی شمارنده — نیاز به جفت‌سازی دوباره
      return {'ok': false, 'error': 'نشست امن ناهم‌خوان شد — جفت‌سازی کنید', 'resync': true};
    }
    if (r['status'] != 200) {
      return {'ok': false, 'error': (r['body']['error'] ?? 'خطای سرور').toString()};
    }
    try {
      final out = await ch.unseal(Map<String, Object?>.from(r['body'] as Map));
      await SettingsRepo.set('mobile_link_ctr', '${ch.counter}');
      return Map<String, dynamic>.from((out as Map).cast<String, Object?>());
    } catch (e) {
      return {'ok': false, 'error': '$e'};
    }
  }

  static Future<Map<String, dynamic>> _postSecure(
      String url, String sid, Map<String, Object?> data) async {
    try {
      final hc = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      final req = await hc.postUrl(Uri.parse(url));
      req.headers.set('x-jsh-sid', sid);
      req.headers.contentType = ContentType.json;
      final bytes = utf8.encode(jsonEncode(data));
      req.headers.contentLength = bytes.length;
      req.add(bytes);
      final res = await req.close();
      final body = jsonDecode(await res.transform(utf8.decoder).join());
      return {'status': res.statusCode, 'body': body};
    } catch (e) {
      return {'status': 0, 'body': {'error': '$e'}};
    }
  }

  // ── کلاینت HTTP کمکی ──
  static Future<Map<String, dynamic>> _get(String url,
      {Map<String, String> headers = const {}}) async {
    final hc = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    final req = await hc.getUrl(Uri.parse(url));
    headers.forEach((k, v) => req.headers.set(k, v));
    final res = await req.close();
    final body = jsonDecode(await res.transform(utf8.decoder).join());
    return {'status': res.statusCode, 'body': body};
  }

  static Future<Map<String, dynamic>> _post(
      String url, Map<String, Object?> data) async {
    final hc = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    final req = await hc.postUrl(Uri.parse(url));
    final payload = jsonEncode(data);
    req.headers.contentType = ContentType.json;
    // v0.12.6 — طول بر حسب بایت UTF-8؛ متن فارسی (مثل «اندروید ۱۵») بایت
    // بیشتری از کاراکتر دارد و contentLength=n.length باعث
    // «Content size exceeds specified contentLength» می‌شد.
    final bytes = utf8.encode(payload);
    req.headers.contentLength = bytes.length;
    req.add(bytes);
    final res = await req.close();
    final body = jsonDecode(await res.transform(utf8.decoder).join());
    return {'status': res.statusCode, 'body': body};
  }
}
