/// گارد هسته لایسنس نسخه ۲ — فاز ۲ Commercial 3.0
///   ۱) چرخه کامل: امضا → توکن → تأیید با کلید عمومی ثابت برنامه
///   ۲) توکن واقعی سازنده (فیکسچر امضاشده با کلید خصوصی خارج از مخزن)
///   ۳) دست‌کاری payload → امضا رد می‌شود
///   ۴) انقضا و اثر انگشت ناهم‌خوان رد می‌شود
///   ۵) JSON کانونی قطعی — امضا تکرارپذیر است
///   ۶) Feature Entitlement نسخه‌ها
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:test/test.dart';

import 'package:license_v2_core/license_v2_core.dart';

const String _creatorSeedHex =
    // فیکسچر تست — هرگز کلید واقعی سازنده در مخزن نیست؛
    // این seed فقط برای تست تولید شده و در مخزن عمومی است.
    '000102030405060708090a0b0c0d0e0f'
    '101112131415161718191a1b1c1d1e1f';

LicenseV2Payload _sample({
  String fp = 'DEVICE-FP-123',
  DateTime? expiry,
  String edition = 'professional',
}) =>
    LicenseV2Payload(
      licenseId: 'JSH-L-2026-0001',
      customerId: 'CUST-RAFSANJAN-07',
      productId: 'JSH',
      deviceFingerprint: fp,
      platform: 'windows',
      edition: edition,
      features: List.from(kEditionFeatures[edition] ?? const []),
      issuedAt: DateTime.utc(2026, 1, 1),
      expiry: expiry ?? DateTime.utc(2027, 1, 1),
      maxDevices: 3,
    );

Future<SimpleKeyPair> _testKP() async =>
    LicenseV2Signer.keyPairFromSeed(_hexDecode(_creatorSeedHex));

/// کلید عمومی جفتِ کلید آزمایشی — فقط در تست برای override استفاده می‌شود
Future<String> _testPubHex() async {
  final kp = await _testKP();
  final pub = await kp.extractPublicKey();
  return pub.bytes
      .map((e) => e.toRadixString(16).padLeft(2, '0'))
      .join();
}

/// توکن نمونه امضاشده با کلید خصوصی واقعی سازنده (خارج از مخزن) —
/// ثابت می‌کند کلید عمومی ثابت برنامه جفتِ همان کلید خصوصی است.
/// (۱۴۰۵/۰۹/۱۷ — بازامضا با کلید جدید چرخش‌شده؛ payload همان قبلی است)
const String kRealSampleToken =
    'JSHLIC2.eyJjdXN0IjoiQ1VTVC1TQU1QTEUiLCJlZGl0aW9uIjoicHJvZmVzc2lvbmFsIiwiZXhwIjoiMjAzMC0wMS0wMVQwMDowMDowMC4wMDBaIiwiZmVhdCI6WyJjb3JlIiwicG9zIiwiY3VzdG9tZXJzIiwiaW52ZW50b3J5IiwicmVwb3J0cyIsImFjY291bnRpbmciLCJ0aGVybWFsX3ByaW50IiwibWFuYWdlcl9zdGF0cyJdLCJmcCI6IlNBTVBMRS1GUCIsImlzcyI6IjIwMjYtMDEtMDFUMDA6MDA6MDAuMDAwWiIsImtleUlkIjoianNoLTIwMjYtMDEiLCJsaWQiOiJKU0gtTC1TQU1QTEUtMDAwMSIsIm1heERldiI6MywicGxhdCI6ImJvdGgiLCJwcm9kIjoiSlNIIiwidmVyIjoyfQ.3AiTloA_-yIEkk6H2KrP-LIQr3TI-5r7lConCnQlSGFSebwl2KLXRFVUkahzQCTYBo7QY9Q2CLckmG-w70c8Bg.jsh-2026-01';

Uint8List _hexDecode(String h) {
  final out = Uint8List(h.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(h.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

void main() {
  test('۱ — چرخه کامل امضا/تأیید با کلید عمومی ثابت برنامه', () async {
    final kp = await _testKP();
    final token = await LicenseV2Signer.signToken(_sample(), kp);
    expect(LicenseV2Verifier.looksLikeV2Token(token), isTrue);
    final (p, err) = await LicenseV2Verifier.verify(token,
        expectedFingerprint: 'DEVICE-FP-123',
        publicKeyHexOverride: await _testPubHex());
    expect(err, isEmpty, reason: 'خطا: $err');
    expect(p, isNotNull);
    expect(p!.licenseId, 'JSH-L-2026-0001');
    expect(p.edition, 'professional');
    expect(p.maxDevices, 3);
  });

  test('۲ — توکن امضاشده با کلید دیگر → رد', () async {
    // کلید «ناقل» — هر کلیدی غیر از جفتِ کلید عمومی ثابت برنامه
    final kp = await LicenseV2Signer.keyPairFromSeed(
        List.generate(32, (i) => (255 - i) & 0xFF));
    final token = await LicenseV2Signer.signToken(_sample(), kp);
    final (p, err) = await LicenseV2Verifier.verify(token);
    expect(p, isNull);
    expect(err, contains('امضا'));
  });

  test('۳ — دست‌کاری payload بدون امضای تازه → رد', () async {
    final kp = await _testKP();
    final token = await LicenseV2Signer.signToken(_sample(), kp);
    final parts = token.split('.');
    // بار را decode می‌کنیم، edition را به enterprise جعل می‌کنیم
    final raw = utf8.decode(base64Url.decode(parts[1].padRight(
        parts[1].length + ((4 - parts[1].length % 4) % 4), '=')));
    final forged = raw.replaceFirst('"edition":"professional"',
        '"edition":"enterprise"');
    final forgedB64 =
        base64Url.encode(utf8.encode(forged)).replaceAll('=', '');
    final (p, err) = await LicenseV2Verifier
        .verify('JSHLIC2.$forgedB64.${parts[2]}.${parts[3]}');
    expect(p, isNull);
    expect(err, contains('امضا'));
  });

  test('۴ — لایسنس منقضی → رد با پیام فارسی', () async {
    final kp = await _testKP();
    final expired = _sample(
        expiry: DateTime.utc(2025, 6, 1)); // گذشته
    final token = await LicenseV2Signer.signToken(expired, kp);
    final (p, err) = await LicenseV2Verifier.verify(token,
        publicKeyHexOverride: await _testPubHex());
    expect(p, isNull);
    expect(err, contains('منقضی'));
  });

  test('۵ — اثر انگشت ناهم‌خوان دستگاه → رد', () async {
    final kp = await _testKP();
    final token = await LicenseV2Signer.signToken(_sample(), kp);
    final (p, err) = await LicenseV2Verifier.verify(token,
        expectedFingerprint: 'OTHER-DEVICE',
        publicKeyHexOverride: await _testPubHex());
    expect(p, isNull);
    expect(err, contains('دستگاه'));
  });

  test('۶ — JSON کانونی قطعی و مرتب', () {
    final p1 = _sample();
    final p2 = _sample();
    expect(p1.canonicalJson(), p2.canonicalJson());
    expect(p1.canonicalJson().startsWith('{"'), isTrue);
    // کلیدها مرتب: cust قبل از edition قبل از exp ...
    final keys = RegExp(r'"([a-zA-Z]+)":')
        .allMatches(p1.canonicalJson())
        .map((m) => m.group(1)!)
        .toList();
    expect(keys, equals([...keys]..sort()));
  });

  test('۷ — Feature Entitlement نسخه‌ها', () {
    expect(const LicenseEntitlement('trial').has('accounting'), isFalse);
    expect(const LicenseEntitlement('professional').has('accounting'), isTrue);
    expect(const LicenseEntitlement('professional').has('multi_branch'),
        isFalse);
    expect(const LicenseEntitlement('enterprise').has('multi_branch'), isTrue);
    expect(const LicenseEntitlement('unknown').has('core'), isFalse);
  });

  test('۸ — keyId ناشناخته → رد', () async {
    final kp = await _testKP();
    final token = await LicenseV2Signer.signToken(_sample(), kp);
    final bad = token.substring(0, token.lastIndexOf('.') + 1) + 'evil-key';
    final (p, err) = await LicenseV2Verifier.verify(bad);
    expect(p, isNull);
    expect(err, contains('keyId'));
  });

  test('۱۰ — توکن واقعی سازنده با کلید عمومی ثابت برنامه تأیید می‌شود',
      () async {
    final (p, err) = await LicenseV2Verifier.verify(kRealSampleToken,
        expectedFingerprint: 'SAMPLE-FP');
    expect(err, isEmpty, reason: 'خطا: $err');
    expect(p, isNotNull);
    expect(p!.licenseId, 'JSH-L-SAMPLE-0001');
    expect(p.expiry.year, 2030);
  });

  test('۹ — پارامترهای نسخه‌های مجاز', () {
    expect(kLicenseV2Editions.length, 5);
    expect(kEditionFeatures.length, 5);
    // کلید عمومی ثابت: ۳۲ بایت hex
    expect(kJshLicensePublicKeyV2Hex.length, 64);
  });
}
