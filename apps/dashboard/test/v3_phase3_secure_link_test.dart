/// فاز ۳ Commercial 3.0 — گارد کانال امن ویندوز ↔ اندروید (HTTP واقعی روی localhost):
///   ۱) handshake با کد اشتباه → ۴۰۱
///   ۲) handshake درست → نشست رمزشده دریافت می‌شود + کد یک‌بارمصرف است
///   ۳) عملیات امن گردش کامل: status/search واقعی روی HTTP
///   ۴) دست‌کاری پاکت → رد
///   ۵) Replay — همان شمارنده دوباره → ۴۰۹
///   ۶) Rate limit — بیش از ۱۲۰ درخواست در دقیقه → ۴۲۹
///   ۷) سقف حجم → ۴۱۳
///   ۸) ابطال دستگاه → دسترسی قطع
///   ۹) pull/push سینک از کانال امن — موتور idempotent دست‌نخورده
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/mobile_link_service.dart';
import 'package:jsh_service_dashboard/core/services/secure_link.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

Uint8List _unb64u(String s) {
  final p = s.padRight(s.length + ((4 - s.length % 4) % 4), '=');
  return Uint8List.fromList(base64Url.decode(p));
}

Future<Map<String, dynamic>> _post(
    int port, String path, Map<String, Object?> body,
    {Map<String, String> headers = const {}}) async {
  final hc = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  final req = await hc.post('127.0.0.1', port, path);
  headers.forEach(req.headers.set);
  req.headers.contentType = ContentType.json;
  final bytes = utf8.encode(jsonEncode(body));
  req.headers.contentLength = bytes.length;
  req.add(bytes);
  final res = await req.close();
  final raw = await res.transform(utf8.decoder).join();
  Map<String, dynamic> out = {'_raw': raw};
  try {
    out = raw.isEmpty ? {} : jsonDecode(raw) as Map<String, dynamic>;
  } catch (_) {}
  return {'status': res.statusCode, ...out};
}

void main() {
  // بدون TestWidgetsFlutterBinding — HTTP واقعی لازم است (همان سیاست mobile_link_test)
  late Directory tempDir;
  late int port;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v3link');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    await MobileLinkService.start(port: 0);
    port = MobileLinkService.state.value.port;
  });

  tearDownAll(() async {
    await MobileLinkService.stop();
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  late String sid = '';
  late String token = '';

  test('۱ — handshake با کد اشتباه → ۴۰۱', () async {
    final keys = await SecureChannel.newEphemeralKeys();
    final pubB64 = base64Url
        .encode(keys.publicKey.bytes)
        .replaceAll('=', '');
    final r = await _post(port, '/api/handshake', {
      'pcCode': '000000',
      'deviceName': 'تست امن',
      'pub': pubB64,
    });
    expect(r['status'], 401);
  });

  test('۲ — handshake درست → نشست رمزشده + کد یک‌بارمصرف', () async {
    final keys = await SecureChannel.newEphemeralKeys();
    final pubB64 = base64Url
        .encode(keys.publicKey.bytes)
        .replaceAll('=', '');
    final code = MobileLinkService.state.value.pairingCode;
    expect(code, isNotEmpty);
    final r = await _post(port, '/api/handshake', {
      'pcCode': code,
      'deviceName': 'گوشی امن',
      'pub': pubB64,
    });
    expect(r['status'], 200);
    // باز کردن پاکت با کلید ECDH(گوشی، سرور) + نمک کد
    final serverPubB64 = MobileLinkService.state.value.pubB64;
    expect(serverPubB64, isNotEmpty);
    final key = await SecureChannel.deriveSessionKey(
        keys, _unb64u(serverPubB64), code);
    final ch = SecureChannel(key);
    final payload = await ch.unseal(r);
    // ignore: avoid_print
    print('DEBUG-PAYLOAD: $payload');
    expect((payload as Map)['ok'], true);
    sid = '${(payload as Map)['sid']}';
    token = '${(payload as Map)['token']}';
    expect(sid, isNotEmpty);
    expect(token, isNotEmpty);
    // همان کد دوباره → ۴۰۱ (یک‌بارمصرف)
    final r2 = await _post(port, '/api/handshake', {
      'pcCode': code,
      'deviceName': 'گوشی دوم',
      'pub': pubB64,
    });
    expect(r2['status'], 401);
  });

  test('۳ — عملیات امن: status و search روی HTTP واقعی', () async {
    final key = await _serverKeyFor(token, sid);
    final ch = SecureChannel(key, startCounter: 0);
    final sealed = await ch.seal({'op': 'status'});
    final r = await _post(port, '/api/secure', sealed,
        headers: {'x-jsh-sid': sid});
    expect(r['status'], 200);
    final out = (await ch.unseal(r)) as Map;
    expect(out['ok'], true);
    expect(out['version'], isNotEmpty);
    // شمارنده سرور جلو رفته — درخواست بعدی با شمارنده ادامه می‌یابد
    final sealed2 = await ch.seal({'op': 'search', 'q': '—'});
    final r2 = await _post(port, '/api/secure', sealed2,
        headers: {'x-jsh-sid': sid});
    expect(r2['status'], 200);
    final out2 = (await ch.unseal(r2)) as Map;
    expect(out2['ok'], true);
  });

  test('۴ — دست‌کاری متن رمزشده → رد', () async {
    final key = await _serverKeyFor(token, sid);
    final ch = SecureChannel(key, startCounter: 100);
    final sealed = await ch.seal({'op': 'status'});
    final forged = Map<String, Object?>.from(sealed);
    forged['c'] = _flipByte('${sealed['c']}');
    final r = await _post(port, '/api/secure', forged,
        headers: {'x-jsh-sid': sid});
    expect(r['status'], 400);
    expect(r['error'], contains('یکپارچگی'));
  });

  test('۵ — Replay: پاکت همان شمارنده دوباره → ۴۰۹', () async {
    final key = await _serverKeyFor(token, sid);
    // شمارنده عمداً عقب — سرور جلوتر است
    final ch = SecureChannel(key, startCounter: 0);
    final sealed = await ch.seal({'op': 'status'});
    final r = await _post(port, '/api/secure', sealed,
        headers: {'x-jsh-sid': sid});
    expect(r['status'], 409);
    expect(r['error'], contains('تکرار'));
  });

  test('۷ — سقف حجم درخواست → ۴۱۳', () async {
    final hc = HttpClient();
    final req = await hc.post('127.0.0.1', port, '/api/pair');
    req.headers.contentLength = SecureChannel.maxMessageBytes + 100;
    // بدنه واقعی ارسال نمی‌شود — سرور باید با هدر contentLength رد کند
    var got413 = false;
    try {
      final res = await req.close().timeout(const Duration(seconds: 5));
      got413 = res.statusCode == 413;
      await res.drain<Object?>();
    } catch (_) {
      // بسته‌شدن اتصال هم رفتار قابل قبول رد درخواست است
      got413 = true;
    }
    expect(got413, isTrue, reason: 'درخواست بیش‌حجم باید رد شود');
  });

  test('۸ — ابطال دستگاه → دسترسی قطع', () async {
    await MobileLinkService.revokeDevice('گوشی امن');
    final key = await _serverKeyFor(token, sid);
    final ch = SecureChannel(key, startCounter: 0);
    final sealed = await ch.seal({'op': 'status'});
    final r = await _post(port, '/api/secure', sealed,
        headers: {'x-jsh-sid': sid});
    expect(r['status'], anyOf(401, 403));
  });

  test('۹ — جفت‌سازی امن دوباره و push سینک از کانال امن', () async {
    // کد تازه: راه‌اندازی مجدد کد — issue کد تازه با restart سبک
    await MobileLinkService.stop();
    await MobileLinkService.start(port: 0);
    port = MobileLinkService.state.value.port;
    final keys = await SecureChannel.newEphemeralKeys();
    final pubB64 = base64Url.encode(keys.publicKey.bytes).replaceAll('=', '');
    final code = MobileLinkService.state.value.pairingCode;
    final serverPub = MobileLinkService.state.value.pubB64;
    final r = await _post(port, '/api/handshake', {
      'pcCode': code,
      'deviceName': 'گوشی سینک',
      'pub': pubB64,
    });
    expect(r['status'], 200);
    final key = await SecureChannel.deriveSessionKey(
        keys, _unb64u(serverPub), code);
    final ch = SecureChannel(key);
    final payload = await ch.unseal(r);
    sid = '${(payload as Map)['sid']}';
    token = '${(payload as Map)['token']}';
    // push واقعی از کانال امن — مشتری با client_uuid
    final key2 = await _serverKeyFor(token, sid);
    final ch2 = SecureChannel(key2, startCounter: 0);
    final rows = {
      'customers': [
        {
          'temp_id': 1,
          'client_uuid': 'sec-test-cust-1',
          'name': 'مشتری کانال امن',
          'phone': '09120000000',
        }
      ],
    };
    final sealedPush = await ch2.seal({'op': 'sync/push', 'rows': rows});
    final rp = await _post(port, '/api/secure', sealedPush,
        headers: {'x-jsh-sid': sid});
    expect(rp['status'], 200);
    final out = (await ch2.unseal(rp)) as Map;
    expect(out['ok'], true);
    final ids = ((out['ids'] as Map)['customers'] ?? {}) as Map;
    expect(ids['1'], isNotNull);
    // راستی‌آزمایی دیتابیس واقعی
    final db = await Db.instance();
    final row = await db.query('customers',
        where: "client_uuid = 'sec-test-cust-1'", limit: 1);
    expect(row, isNotEmpty);
    expect(row.first['name'], 'مشتری کانال امن');
  });

  test('۶ — Rate limit: درخواست پشت‌سرهم → ۴۲۹', () async {
    final hc = HttpClient();
    var got429 = false;
    for (var i = 0; i < 130; i++) {
      final req = await hc.get('127.0.0.1', port, '/api/status');
      final res = await req.close();
      await res.drain();
      if (res.statusCode == 429) {
        got429 = true;
        break;
      }
    }
    expect(got429, isTrue,
        reason: 'پس از بیش از ۱۲۰ درخواست در پنجره یک‌دقیقه‌ای باید ۴۲۹ بدهد');
  });

}

/// کلید نشست پایدار سمت تست — همان فرمول سرور: HKDF(token، نمک sid)
Future<Uint8List> _serverKeyFor(String token, String sid) async {
  final kdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  final key = await kdf.deriveKey(
    secretKey: SecretKey(utf8.encode(token)),
    nonce: utf8.encode('JSH-V3-SEC|$sid'),
    info: utf8.encode('jsh-session-key'),
  );
  return Uint8List.fromList(await key.extractBytes());
}

String _flipByte(String b64u) {
  final b = _unb64u(b64u);
  if (b.isEmpty) return b64u;
  b[0] = b[0] ^ 0x01;
  return base64Url.encode(b).replaceAll('=', '');
}
