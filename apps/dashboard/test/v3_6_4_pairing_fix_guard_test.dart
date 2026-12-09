/// گارد K-16/K-17 (v3.6.4) — رفع دو باگ گزارش صاحب برنامه روی دستگاه واقعی:
/// ۱) K-16: جفت‌سازی امن (آدرس دستی و اسکن QR) موفق بود ولی verify همان لحظه
///    ۴۰۱ می‌داد — توکن handshake به _tokens اضافه نمی‌شد → حلقه بی‌پایان
///    «جفت‌سازی نامعتبر است — دوباره جفت‌سازی کنید».
/// ۲) K-17: شمارش معکوس کد جفت‌سازی هر ثانیه به ۵:۰۰ برمی‌گشت (چیپ شمارش
///    محلی + مقایسه با prop کهنهٔ بین دو emit).
/// مثل v3_6_3 — test ساده بدون testWidgets تا HttpClient واقعی روی localhost
/// کار کند (مثل mobile_link_test.dart و v3_6_3_pairing_guard_test.dart).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/mobile_link_service.dart';
import 'package:jsh_service_dashboard/core/services/secure_link.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

Uint8List? _unb64u(String s) {
  if (s.isEmpty) return null;
  final padded = s.padRight(s.length + ((4 - s.length % 4) % 4), '=');
  try {
    return base64Url.decode(padded);
  } catch (_) {
    return null;
  }
}

String _b64u(List<int> b) => base64Url.encode(b).replaceAll('=', '');

void main() {
  late Directory tempDir;
  late int port;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v364_pair');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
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

  // ═══ بخش ۱ — جریان واقعی گوشی: handshake امن → verify فوری ═══
  // (دقیقاً همان مسیر PairService.pair() با آدرس دستی؛ اسکن QR فقط کلید
  // عمومی را از QR می‌گیرد — بعد از handshake هر دو یکی می‌شوند)
  group('K-16 — توکن جفت‌سازی امن همان لحظه مجاز است', () {
    test('handshake موفق → /api/verify با همان توکن ۲۰۰ می‌دهد', () async {
      MobileLinkService.regeneratePairingCode('گارد v3.6.4 — کد تازه برای جریان کامل');
      final code = MobileLinkService.state.value.pairingCode;
      expect(code.length, 6);

      // کلاینت واقعی X25519 — همان مسیر PairService.pair()
      final keys = await SecureChannel.newEphemeralKeys();
      final hc = HttpClient();
      final req = await hc.post('127.0.0.1', port, '/api/handshake');
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'pcCode': code,
        'deviceName': 'گارد v3.6.4',
        'pub': _b64u(keys.publicKey.bytes),
      }));
      final res = await req.close();
      expect(res.statusCode, 200, reason: 'دست‌دادن امن باید موفق شود');
      final sealed =
          jsonDecode(await res.transform(utf8.decoder).join()) as Map;

      // کلید عمومی تازه سرور از /api/pubkey — همان ترتیب جدید PairService.pair()
      final pkReq = await hc.get('127.0.0.1', port, '/api/pubkey');
      final pkRes = await pkReq.close();
      final pkBody =
          jsonDecode(await pkRes.transform(utf8.decoder).join()) as Map;
      final serverPub = _unb64u('${pkBody['pub']}');
      expect(serverPub, isNotNull);
      expect(serverPub!.length, 32);

      final ch = SecureChannel(
          await SecureChannel.deriveSessionKey(keys, serverPub, code));
      final payload =
          (await ch.unseal(Map<String, Object?>.from(sealed)) as Map)
              .cast<String, Object?>();
      final token = '${payload['token']}';
      expect(token, isNotEmpty, reason: 'توکن باید در پاسخ رمزشده باشد');

      // ═══ هسته رگرسیون باگ صاحب برنامه — پیش از K-16 اینجا ۴۰۱ می‌آمد ═══
      final vReq = await hc.get('127.0.0.1', port, '/api/verify');
      vReq.headers.set('x-jsh-token', token);
      final vRes = await vReq.close();
      final vBody =
          jsonDecode(await vRes.transform(utf8.decoder).join()) as Map;
      expect(vRes.statusCode, 200,
          reason: 'K-16 — توکن جفت‌سازی امن باید همان لحظه مجاز باشد؛ '
              '۴۰۱ یعنی حلقه «جفت‌سازی نامعتبر» برگشته است');
      expect(vBody['ok'], isTrue);
      expect(vBody['version'], isNotEmpty);
      expect(vBody['licensed'], isA<bool>());
    });

    test('handshake دوم با کد تازهٔ پس از جفت‌سازی اول هم موفق است', () async {
      // K-11: پس از هر جفت‌سازی موفق کد تازه صادر می‌شود — گوشی دوم بی‌درنگ
      final fresh = MobileLinkService.state.value.pairingCode;
      final keys = await SecureChannel.newEphemeralKeys();
      final hc = HttpClient();
      final req = await hc.post('127.0.0.1', port, '/api/handshake');
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'pcCode': fresh,
        'deviceName': 'گارد v3.6.4 — گوشی دوم',
        'pub': _b64u(keys.publicKey.bytes),
      }));
      final res = await req.close();
      expect(res.statusCode, 200,
          reason: 'کد پس از جفت‌سازی قبلی باید تازه و معتبر باشد');
      await res.drain();
    });
  });

  // ═══ بخش ۲ — K-17: state از مرجع واقعی تازه می‌شود ═══
  group('K-17 — شمارش معکوس بدون ریست', () {
    test('tickSecond وضعیت را تازه می‌کند و remaining واقعاً کم می‌شود', () async {
      MobileLinkService.regeneratePairingCode('گارد K-17 — کد تازه');
      final before = MobileLinkService.state.value;
      expect(before.codeValid, isTrue);
      expect(before.codeRemainingSec, greaterThan(280));
      expect(before.codeRemainingSec, lessThanOrEqualTo(300));
      final r0 = before.codeRemainingSec;
      await Future<void>.delayed(const Duration(seconds: 1, milliseconds: 100));
      MobileLinkService.tickSecond();
      final after = MobileLinkService.state.value;
      expect(after.pairingCode, before.pairingCode,
          reason: 'کد در فاصله یک ثانیه عوض نمی‌شود — فقط شمارش جلو می‌رود');
      expect(after.codeRemainingSec, lessThan(r0),
          reason: 'K-17 — شمارش باید کم شود؛ هرگز به ۵:۰۰ برنگردد');
      expect(after.codeRemainingSec, greaterThan(0));
    });

    test('مسیر سازگاری /api/pair هم یک‌بارمصرف است و کد تازه صادر می‌کند',
        () async {
      MobileLinkService.regeneratePairingCode('گارد K-17 — مصرف');
      final code = MobileLinkService.state.value.pairingCode;
      final hc = HttpClient();

      Future<int> postPair(String c) async {
        final req = await hc.post('127.0.0.1', port, '/api/pair');
        req.headers.contentType = ContentType.json;
        req.write('{"pcCode":"$c","deviceName":"گارد K-17 مصرف"}');
        final res = await req.close();
        await res.drain();
        return res.statusCode;
      }

      expect(await postPair(code), 200, reason: 'کد تازه جفت می‌کند');
      expect(await postPair(code), 401,
          reason: 'K-16 — یک‌بارمصرف روی مسیر سازگاری هم اعمال می‌شود');

      MobileLinkService.tickSecond();
      final st = MobileLinkService.state.value;
      expect(st.pairingCode, isNot(equals(code)),
          reason: 'پس از جفت‌سازی موفق، کد تازه صادر شده (K-11)');
      expect(st.codeValid, isTrue);
      expect(st.codeRemainingSec, greaterThan(0));
      expect(await postPair('000000'), 401, reason: 'کد اشتباه رد می‌شود');
    });
  });

  // ═══ بخش ۳ — گارد سورسی: بازگشت این دو باگ مسدود شود ═══
  group('گارد سورسی K-16/K-17', () {
    final svc =
        File('lib/core/services/mobile_link_service.dart').readAsStringSync();
    final page =
        File('lib/features/mobile_link/mobile_link_page.dart').readAsStringSync();
    final pair = File('lib/core/services/pair_service.dart').readAsStringSync();

    test('handshake توکن را در _tokens ثبت می‌کند', () {
      final hs = svc.substring(svc.indexOf('static Future<void> _handshake'));
      expect(hs.contains('_tokens.add(token)'), isTrue,
          reason: 'بدون این، verify بلافاصله ۴۰۱ می‌دهد '
              '(حلقه «جفت‌سازی نامعتبر» با آدرس دستی و اسکن QR)');
    });

    test('چیپ کد جفت‌سازی شمارش محلی ندارد (منبع حقیقت یکتا)', () {
      final chip = page.substring(page.indexOf('class _PairCodeChip'));
      expect(chip.contains('Timer'), isFalse,
          reason: 'شمارش محلی + prop کهنه = ریست هر ثانیه به ۵:۰۰');
      expect(chip.contains('_left'), isFalse);
      expect(chip.contains('didUpdateWidget'), isFalse);
      expect(chip.contains('StatelessWidget'), isTrue);
    });

    test('تیک ثانیه‌ای صفحه state را از مرجع واقعی تازه می‌کند', () {
      expect(page.contains('MobileLinkService.tickSecond()'), isTrue,
          reason: 'تیک صفحه باید از سرویس تازه‌سازی کند');
      expect(svc.contains('static void tickSecond()'), isTrue);
    });

    test('مسیر دستی اول کلید تازه را از /api/pubkey می‌گیرد', () {
      final idxFetch = pair.indexOf("/api/pubkey");
      final idxSaved = pair.indexOf("get('mobile_link_server_pub'");
      expect(idxFetch, greaterThan(-1));
      expect(idxSaved, greaterThan(-1));
      expect(idxFetch, lessThan(idxSaved),
          reason: 'کلید ذخیره‌شده مال نشست قبلی PC است — فقط fallback');
    });
  });
}
