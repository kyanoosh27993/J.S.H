/// گارد K-11 (v3.6.3) — کد جفت‌سازی: TTL شفاف، یک‌بارمصرف، چرخش خودکار و
/// دکمه «کد تازه». رفع حلقه «جفت‌سازی نامعتبر» که صاحب برنامه گزارش کرد.
/// نکته: این فایل فقط test ساده است (بدون testWidgets) تا binding تست فعال
/// نشود و HttpClient واقعی روی localhost کار کند (مثل mobile_link_test.dart).
library;

import 'dart:convert';
import 'dart:io';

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

void main() {
  // ═══ بخش ۱ — OneTimePairing ═══
  group('K-11 — کد جفت‌سازی یک‌بارمصرف با TTL شفاف', () {
    test('کد تازه معتبر است و فقط یک‌بار مصرف می‌شود', () {
      final p = OneTimePairing();
      final code = p.issue();
      expect(code.length, 6);
      expect(int.tryParse(code), isNotNull, reason: 'کد ۶ رقمی عددی است');
      expect(p.valid, isTrue);
      expect(p.remainingSeconds, greaterThan(0));
      expect(p.remainingSeconds, lessThanOrEqualTo(300));
      expect(p.consume(code), isTrue);
      expect(p.consumed, isTrue);
      expect(p.valid, isFalse);
      expect(p.consume(code), isFalse, reason: 'کد یک‌بارمصرف است — مصرف دوم رد می‌شود');
    });

    test('کد منقضی (عبور از TTL) رد می‌شود', () async {
      final p = OneTimePairing(ttl: const Duration(milliseconds: 120));
      final code = p.issue();
      expect(p.valid, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(p.expired, isTrue);
      expect(p.valid, isFalse);
      expect(p.remainingSeconds, 0);
      expect(p.consume(code), isFalse, reason: 'کد منقضی قابل مصرف نیست');
    });

    test('صدور کد تازه، کد قبلی را بلافاصله باطل می‌کند', () {
      final p = OneTimePairing();
      final first = p.issue();
      final second = p.issue();
      expect(second, isNot(equals(first)));
      expect(p.consume(first), isFalse, reason: 'کد قبلی با صدور کد جدید باطل است');
      expect(p.consume(second), isTrue);
    });
  });

  // ═══ بخش ۲ — چرخش کد روی سرور + انتشار وضعیت در state ═══
  late Directory tempDir;
  late int port;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v363_pair');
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

  Future<int> postPair(String code) async {
    final hc = HttpClient();
    final req = await hc.post('127.0.0.1', port, '/api/pair');
    req.headers.contentType = ContentType.json;
    req.write('{"pcCode":"$code","deviceName":"تست v3.6.3"}');
    final res = await req.close();
    await res.drain();
    return res.statusCode;
  }

  group('K-11 — regeneratePairingCode روی سرور', () {
    test('کد تازه صادر می‌شود و وضعیت در state منتشر می‌شود', () {
      final st = MobileLinkService.state.value;
      expect(st.running, isTrue);
      expect(st.pairingCode, isNotEmpty);
      expect(st.codeValid, isTrue, reason: 'کد تازه‌صادرشده باید معتبر باشد');
      expect(st.codeRemainingSec, greaterThan(0));
      // دکمه «کد تازه» صفحه — چرخش دستی
      final fresh = MobileLinkService.regeneratePairingCode('تست گارد — کد تازه');
      final st2 = MobileLinkService.state.value;
      expect(fresh, isNot(equals(st.pairingCode)),
          reason: 'کد قبلی باید باطل و کد جدید متفاوت باشد');
      expect(st2.pairingCode, fresh);
      expect(st2.codeValid, isTrue);
    });

    test('کد قبلی از مسیر جفت‌سازی رد و کد تازه پذیرفته می‌شود', () async {
      final fresh = MobileLinkService.regeneratePairingCode('تست گارد — جفت‌سازی');
      expect(await postPair('000000'), 401,
          reason: 'کد اشتباه همیشه ۴۰۱ است');
      // کد تازه می‌تواند گوشی را جفت کند — رفع حلقه «جفت‌سازی نامعتبر»
      expect(await postPair(fresh), 200,
          reason: 'کد تازه باید جفت‌سازی موفق بدهد');
      final st = MobileLinkService.state.value;
      expect(st.devices, contains('تست v3.6.3'));
    });
  });
}
