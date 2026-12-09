/// تولید fixture برای تست تطبیق پیاده‌سازی Go ابزار سازنده با هسته Dart
/// خروجی: /tmp/lic_fixtures.json
/// اجرا: dart run bin/gen_fixtures.dart
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:activation_core/activation_core.dart';
import 'package:license_v2_core/license_v2_core.dart' as l2;

Future<void> main() async {
  final out = <String, Object?>{};

  // ── fixtureهای کد فعال‌سازی v1 ──
  final v1Cases = <Map<String, Object?>>[
    {'deviceId': 'WIN-TEST-FP-ABC-123', 'g': '2027-03-20', 'maxRe': 0},
    {'deviceId': 'WIN-TEST-FP-ABC-123', 'g': '2027-03-20', 'maxRe': 3},
    {'deviceId': 'WIN-TEST-FP-ABC-123', 'g': '2027-03-20', 'maxRe': 255},
    {'deviceId': 'DEVICE-001', 'g': '2026-12-31', 'maxRe': 0},
    {'deviceId': 'DEVICE-001', 'g': '2029-07-15', 'maxRe': 7},
    {'deviceId': '', 'g': '2030-01-01', 'maxRe': 1},
    {'deviceId': 'LAPTOP-SHAHIN-2026-FOO-BAR-42', 'g': '2028-02-28', 'maxRe': 2},
  ];
  final v1 = <Map<String, Object?>>[];
  for (final c in v1Cases) {
    final parts = (c['g'] as String).split('-');
    final expiry =
        DateTime.utc(int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]), 12);
    final code = ActivationCodec.generate(
      expiry: expiry,
      deviceId: c['deviceId'] as String,
      maxReinstalls: c['maxRe'] as int,
    );
    v1.add({
      'deviceId': c['deviceId'],
      'gregorian': c['g'],
      'maxRe': c['maxRe'],
      'code': code,
      'short': ActivationCodec.shortDeviceId(c['deviceId'] as String),
    });
  }
  out['v1'] = v1;

  // ── fixtureهای توکن v2 — seed تست ثابت (هرگز کلید واقعی نه!) ──
  final testSeed =
      Uint8List.fromList(List.generate(32, (i) => i)); // 00..1f
  final kp = await l2.LicenseV2Signer.keyPairFromSeed(testSeed);
  final pub = await kp.extractPublicKey();
  final pubHex =
      pub.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  final payloadCases = <l2.LicenseV2Payload>[
    l2.LicenseV2Payload(
      licenseId: 'JSH-L-2-2026-1',
      customerId: 'تعمیرگاه شاهین',
      productId: 'JSH',
      deviceFingerprint: 'WIN-TEST-FP-ABC-123',
      platform: 'both',
      edition: 'professional',
      features: List.from(l2.kEditionFeatures['professional']!),
      issuedAt: DateTime.utc(2026, 12, 7, 10, 0, 0),
      expiry: DateTime.utc(2027, 3, 20, 23, 59, 59),
      maxDevices: 2,
    ),
    l2.LicenseV2Payload(
      licenseId: 'JSH-L-2-2026-2',
      customerId: 'CUST-007',
      productId: 'JSH',
      deviceFingerprint: 'ANY-DEVICE',
      platform: 'android',
      edition: 'advanced',
      features: List.from(l2.kEditionFeatures['advanced']!),
      issuedAt: DateTime.utc(2026, 6, 1, 8, 30, 0),
      expiry: DateTime.utc(2028, 6, 1, 23, 59, 59),
      maxDevices: 5,
    ),
    l2.LicenseV2Payload(
      licenseId: 'JSH-L-2-2026-3',
      customerId: 'کاربر آزمایشی',
      productId: 'JSH',
      deviceFingerprint: 'FP-X',
      platform: 'windows',
      edition: 'enterprise',
      features: List.from(l2.kEditionFeatures['enterprise']!),
      issuedAt: DateTime.utc(2026, 12, 7, 0, 0, 0),
      expiry: DateTime.utc(2027, 1, 1, 23, 59, 59),
      maxDevices: 1,
    ),
  ];

  final v2 = <Map<String, Object?>>[];
  for (final p in payloadCases) {
    final token = await l2.LicenseV2Signer.signToken(p, kp);
    v2.add({
      'canonical': p.canonicalJson(),
      'token': token,
      'pubHex': pubHex,
    });
  }
  out['v2'] = v2;

  final f = File('/tmp/lic_fixtures.json');
  await f.writeAsString(const JsonEncoder.withIndent('  ').convert(out));
  stdout.writeln('fixtures نوشته شد: ${f.path} — ${v1.length} کد v1 و ${v2.length} توکن v2');
}
