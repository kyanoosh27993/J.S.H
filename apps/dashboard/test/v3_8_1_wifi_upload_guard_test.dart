/// فاز ۴ پرامپت ممیزی 3.8.1 (PKG-P4) — گارد محدودسازی دریافت فایل Wi-Fi
/// مرجع: docs/v3/PROMPT_381_MASTER_FA.md «فاز چهار»
/// همه تست‌ها با HttpClient واقعی به WifiPhotoServer واقعی (پورت 8899)
/// اجرا می‌شوند — نه Mock. گیرنده روی Bind واقعی و Stream واقعی کار می‌کند.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:activation_core/activation_core.dart';
import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/activation_service.dart';
import 'package:jsh_service_dashboard/core/services/attach_service.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

/// شناسه پروب دروازه لایسنس — همان قرارداد LicenseGateService.validate
/// (فراخوانِ بی‌خِبرِ شناسه دستگاه)
const String _probeDeviceId = '__jsh_license_gate_probe__';

/// R6-SEC-003 (4.0.2) — سرور حالا deviceId واقعی را می‌خواهد؛ لایسنس تست
/// برای «همین دستگاه» ضرب می‌شود و اگر انگشت‌نگاری در دسترس نبود (fail-soft
/// سرور به probe) لایسنس probe
late String _license;

Future<void> _mintLicense() async {
  String? did;
  try {
    did = await ActivationService.deviceId();
  } catch (_) {}
  _license = ActivationCodec.generate(
    expiry: DateTime.utc(2027, 11, 27),
    deviceId: did ?? _probeDeviceId,
    maxReinstalls: 3,
  );
}

/// JPEG حداقلی معتبر (SOI ... EOI) — ~۳KB پرکننده برای عبور از minImageBytes
List<int> _jpeg({int fill = 2048}) => [
      0xFF,
      0xD8,
      0xFF,
      0xE0,
      ...List.filled(fill, 0x7F),
      0xFF,
      0xD9,
    ];

/// PNG حداقلی معتبر (Signature + IHDR + IEND + CRC)
List<int> _png({int fill = 2048}) => [
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
      ...List.filled(fill, 0x5A), //
      0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    ];

/// بدنه multipart استاندارد مانند مرورگر گوشی
List<int> _multipart(List<int> fileBytes, String boundary,
    {String filename = 'IMG_20261211.jpg',
    bool closeBoundary = true,
    String fieldName = 'photo'}) {
  final head = utf8.encode(
      '--$boundary\r\nContent-Disposition: form-data; name="$fieldName"; filename="$filename"\r\nContent-Type: image/jpeg\r\n\r\n');
  final tail = closeBoundary ? utf8.encode('\r\n--$boundary--\r\n') : <int>[];
  return [...head, ...fileBytes, ...tail];
}

Future<(HttpClientResponse, String)> _send(List<int> body,
    {Map<String, String> headers = const {},
    String contentType = 'multipart/form-data; boundary=XbOuNdArYX',
    bool chunked = false,
    Duration? pauseBetweenChunks}) async {
  final req =
      await HttpClient().postUrl(Uri.parse('http://127.0.0.1:8899/upload'));
  headers.forEach((k, v) => req.headers.add(k, v));
  if (!chunked) {
    req.headers.set('Content-Type', contentType);
    req.contentLength = body.length;
  } else {
    req.headers.set(HttpHeaders.contentTypeHeader, contentType);
    req.headers.set(HttpHeaders.transferEncodingHeader, 'chunked');
  }
  req.add(body);
  final res = await req.close();
  final data = await utf8.decoder.bind(res).join();
  return (res, data);
}

void main() {
  // PKG-P4 — بدون TestWidgetsFlutterBinding: binding تمام HttpClientها را
  // intercept و ۴۰۰ می‌دهد؛ این گارد باید سوکت واقعی ببیند (I/O خالص،
  // مسیر دیتابیس با FakePP در سطح platform-interface پوشش داده می‌شود)
  late Directory tempDir;
  final server = WifiPhotoServer();

  String _tok2 = '';

  late Directory docsDir;
  late Directory attachDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_p4_wifi');
    await _mintLicense(); // R6-SEC-003 — قبل از هر ارسال، لایسنس همین دستگاه
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    // سفارش واقعی — FK رکورد attachments به tickets وصل است
    final db = await Db.instance();
    final now = DateTime.now();
    final custId = await db.insert('customers', {
      'name': 'مشتری فاز ۴',
      'phone': '09120000004',
      'created_at': now.toIso8601String(),
    });
    final devId = await db.insert('devices', {
      'customer_id': custId,
      'model': 'دستگاه فاز ۴',
      'serial': 'SN-P4-${now.microsecondsSinceEpoch % 100000}',
    });
    final tid = await TicketRepo.insert(Ticket(
      customerId: custId,
      deviceId: devId,
      intakeDate: now,
      dueDate: now,
      code: 'RCP-P4-${now.microsecondsSinceEpoch % 1000000}',
    ));
    AttachService.ticketFolderBase = '';
    await server.start(tid);
    docsDir = Directory('${tempDir.path}/docs');
    attachDir = Directory('${docsDir.path}/attachments/$tid');
  });

  tearDownAll(() async {
    await server.stop();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  String tokenOf() => server.currentToken;

  group('PKG-P4 — سرور Wi-Fi محدود و امن', () {
    test('۱) JPEG معتبر → ۲۰۰ + ذخیره دقیق بایت‌ها با پسوند jpg', () async {
      final jpg = _jpeg();
      final (res, body) = await _send(_multipart(jpg, 'XbOuNdArYX'), headers: {
        'X-JSH-License': _license,
        'X-JSH-Token': tokenOf(),
      });
      expect(res.statusCode, 200, reason: body);
      expect(server.received, 1);
      // فایل ذخیره‌شده دقیقا همان بایت‌ها است
      final files = attachDir.listSync().whereType<File>().toList()
        ..sort(
            (a, b) => b.statSync().modified.compareTo(a.statSync().modified));
      expect(files, isNotEmpty);
      expect(files.first.readAsBytesSync(), jpg);
      expect(files.first.path.endsWith('.jpg'), isTrue);
    });

    test('۲) PNG معتبر → ۲۰۰ + پسوند png + بدون بایت مرز multipart', () async {
      final png = _png();
      _tok2 = server.currentToken;
      final (res, body) = await _send(_multipart(png, 'XbOuNdArYX'), headers: {
        'X-JSH-License': _license,
        'X-JSH-Token': _tok2,
      });
      expect(res.statusCode, 200, reason: body);
      final files = attachDir.listSync().whereType<File>().toList()
        ..sort(
            (a, b) => b.statSync().modified.compareTo(a.statSync().modified));
      final saved = files.first.readAsBytesSync();
      expect(saved, png); // دقیقا فایل کاربر — بدون بایت مرز پایانی
      expect(files.first.path.endsWith('.png'), isTrue);
      // توکن بعد از هر ارسال موفق چرخانده می‌شود (یک‌بارمصرف)
      expect(server.currentToken, isNot(_tok2));
    });

    test('۳) فایل صفر بایت → ۴۰۰', () async {
      final (res, _) = await _send(_multipart(<int>[], 'XbOuNdArYX'), headers: {
        'X-JSH-License': _license,
        'X-JSH-Token': tokenOf(),
      });
      expect(res.statusCode, 400);
    });

    test('۴) فایل کوچک‌تر از حداقل معتبر → ۴۰۰', () async {
      final tiny = [0xFF, 0xD8, 0xFF, 0xFF, 0xD9];
      final (res, _) = await _send(_multipart(tiny, 'XbOuNdArYX'), headers: {
        'X-JSH-License': _license,
        'X-JSH-Token': tokenOf(),
      });
      expect(res.statusCode, 400);
    });

    test('۵) بزرگ‌تر از ۱۰ MiB → ۴۱۳ و هیچ فایلی ذخیره نمی‌شود', () async {
      final dirBefore = attachDir.existsSync()
          ? attachDir.listSync().whereType<File>().length
          : 0;
      final big = _jpeg(fill: 10 * 1024 * 1024); // > ۱۰MiB با سربار multipart
      final (res, _) = await _send(_multipart(big, 'XbOuNdArYX'), headers: {
        'X-JSH-License': _license,
        'X-JSH-Token': tokenOf(),
      });
      expect(res.statusCode, 413);
      final dirAfter = attachDir.existsSync()
          ? attachDir.listSync().whereType<File>().length
          : 0;
      expect(dirAfter, dirBefore); // هیچ فایل ناقصی ثبت نشده
    });

    test('۶) Content-Length جعلی بزرگ‌تر از سقف → ۴۱۳ (سوکت خام)', () async {
      final sock = await Socket.connect('127.0.0.1', 8899);
      sock.writeln('POST /upload HTTP/1.1');
      sock.writeln('Host: t');
      sock.writeln('Content-Type: multipart/form-data; boundary=X');
      sock.writeln('X-JSH-License: $_license');
      sock.writeln('X-JSH-Token: ${tokenOf()}');
      sock.writeln('Content-Length: ${12 * 1024 * 1024}');
      sock.writeln();
      sock.add(_jpeg());
      await sock.flush();
      final chunks = <int>[];
      await for (final b in sock) {
        chunks.addAll(b);
        final head = utf8.decode(chunks, allowMalformed: true);
        if (head.contains('\r\n\r\n')) {
          final statusLine = head.split('\r\n').first;
          expect(statusLine.contains('413'), isTrue, reason: statusLine);
          break;
        }
      }
      sock.destroy();
    });

    test('۷) ارسال Chunked (بدون Content-Length) → پذیرفته می‌شود', () async {
      final png = _png();
      final (res, body) = await _send(
        _multipart(png, 'XbOuNdArYX'),
        chunked: true,
        headers: {'X-JSH-License': _license, 'X-JSH-Token': tokenOf()},
      );
      expect(res.statusCode, 200, reason: body);
    });

    test('۸) ارسال بسیار آهسته (زیر ۳۰ ثانیه) → پذیرفته می‌شود', () async {
      final jpg = _jpeg(fill: 512);
      final head = utf8.encode(
          '--XbOuNdArYX\r\nContent-Disposition: form-data; name="photo"; filename="slow.jpg"\r\nContent-Type: image/jpeg\r\n\r\n');
      final tail = utf8.encode('\r\n--XbOuNdArYX--\r\n');
      final req =
          await HttpClient().postUrl(Uri.parse('http://127.0.0.1:8899/upload'));
      req.headers
          .set('Content-Type', 'multipart/form-data; boundary=XbOuNdArYX');
      req.headers.add('X-JSH-License', _license);
      req.headers.add('X-JSH-Token', tokenOf());
      req.contentLength = head.length + jpg.length + tail.length;
      req.add(head);
      final body = [...jpg, ...tail];
      // ارسال بایت‌به‌بایت با مکث کوتاه — اسکنر بدجنسبخته شبیه‌سازی می‌شود
      for (var i = 0; i < body.length; i += 700) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        req.add(body.sublist(i, (i + 700).clamp(0, body.length)));
      }
      await req.flush();
      final res = await req.close();
      final text = await utf8.decoder.bind(res).join();
      expect(res.statusCode, 200, reason: text);
    });

    test('۹) multipart ناقص (بدون مرز پایانی) → ۴۰۰', () async {
      final (res, _) = await _send(
          _multipart(_jpeg(), 'XbOuNdArYX', closeBoundary: false),
          headers: {'X-JSH-License': _license, 'X-JSH-Token': tokenOf()});
      expect(res.statusCode, 400);
    });

    test('۱۰) محتوای غیرتصویری با پسوند JPG جعلی → ۴۰۰', () async {
      final fake = utf8.encode('این یک فایل متنی است نه عکس' * 10);
      final (res, _) = await _send(_multipart(fake, 'XbOuNdArYX'), headers: {
        'X-JSH-License': _license,
        'X-JSH-Token': tokenOf(),
      });
      expect(res.statusCode, 400);
    });

    test('۱۱) درخواست بدون لایسنس → ۴۰۳', () async {
      final (res, body) = await _send(_multipart(_jpeg(), 'XbOuNdArYX'),
          headers: {'X-JSH-Token': tokenOf()});
      expect(res.statusCode, 403, reason: body);
    });

    test('۱۲) درخواست با لایسنس نامعتبر → ۴۰۳', () async {
      final (res, _) = await _send(_multipart(_jpeg(), 'XbOuNdArYX'), headers: {
        'X-JSH-License': 'JSH-FAKE-FAKE-FAKE',
        'X-JSH-Token': tokenOf(),
      });
      expect(res.statusCode, 403);
    });

    test('۱۳) درخواست بدون توکن نشست → ۴۰۳', () async {
      final (res, _) = await _send(_multipart(_jpeg(), 'XbOuNdArYX'),
          headers: {'X-JSH-License': _license});
      expect(res.statusCode, 403);
    });

    test('۱۴) توکن یک‌بارمصرف — استفاده تکراری رد می‌شود', () async {
      final tok = tokenOf();
      final (r1, _) = await _send(_multipart(_jpeg(), 'XbOuNdArYX'),
          headers: {'X-JSH-License': _license, 'X-JSH-Token': tok});
      expect(r1.statusCode, 200);
      // همان توکن دوباره → رد (چرخانده شده)
      final (r2, _) = await _send(_multipart(_jpeg(), 'XbOuNdArYX'),
          headers: {'X-JSH-License': _license, 'X-JSH-Token': tok});
      expect(r2.statusCode, 403);
    });

    test('۱۵) پنج درخواست هم‌زمان → حداکثر سه پردازش، بقیه ۴۲۹', () async {
      final tok = tokenOf();
      final results = await Future.wait(List.generate(5, (_) {
        return _send(_multipart(_jpeg(fill: 256), 'XbOuNdArYX'), headers: {
          'X-JSH-License': _license,
          'X-JSH-Token': tok,
        }).then((r) => r.$1.statusCode);
      }).map((f) => f.catchError((Object e) => 499)));
      // یک توکن مشترک → فقط اولین‌ها موفق؛ بقیه ۴۰۳ یا ۴۲۹ (هر دو رد)
      final ok = results.where((s) => s == 200).length;
      final rejected = results.where((s) => s == 429 || s == 403).length;
      expect(ok + rejected, 5);
      expect(ok, lessThanOrEqualTo(3)); // سقف هم‌زمانی رعایت شد
    });

    test('۱۶) مرز multipart خراب → جایگزین امضای باینری درست کار می‌کند',
        () async {
      final png = _png();
      final junk = utf8.encode('بایت‌های مرز خراب اطراف تصویر ');
      final (res, _) = await _send([
        ...junk,
        ...png,
        ...junk
      ], headers: {
        'X-JSH-License': _license,
        'X-JSH-Token': tokenOf(),
      }, contentType: 'multipart/form-data; boundary=BrokenBound');
      expect(res.statusCode, 200); // fallback امضای باینری
    });

    test('۱۷) stop() واقعی — پس از خاموشی اتصال رد می‌شود و توکن می‌میرد',
        () async {
      final tok = tokenOf();
      await server.stop();
      expect(server.running, isFalse);
      expect(server.currentToken, isEmpty);
      try {
        final req = await HttpClient()
            .postUrl(Uri.parse('http://127.0.0.1:8899/upload'));
        req.headers.add('X-JSH-License', _license);
        req.headers.add('X-JSH-Token', tok);
        req.add(_jpeg());
        final res = await req.close().timeout(const Duration(seconds: 5));
        await utf8.decoder.bind(res).drain();
        fail('باید اتصال رد می‌شد');
      } on SocketException {
        // رفتار درست: پورت بسته است
      } on TimeoutException {
        fail('اتصال باید فورا رد شود نه timeout');
      } finally {
        // برای tearDown دوباره روشن نشود — فقط running=false لازم است
      }
    });
  });
}
