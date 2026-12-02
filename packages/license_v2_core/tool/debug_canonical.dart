import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:license_v2_core/license_v2_core.dart';

Future<void> main() async {
  final kp = await LicenseV2Signer.keyPairFromSeed(
      List.generate(32, (i) => i));
  final p = LicenseV2Payload(
    licenseId: 'JSH-L-2026-0001',
    customerId: 'CUST-RAFSANJAN-07',
    productId: 'JSH',
    deviceFingerprint: 'DEVICE-FP-123',
    platform: 'windows',
    edition: 'professional',
    features: List.from(kEditionFeatures['professional'] ?? const []),
    issuedAt: DateTime.utc(2026, 1, 1),
    expiry: DateTime.utc(2027, 1, 1),
    maxDevices: 3,
  );
  final c1 = p.canonicalJson();
  print('SIGNED  : $c1');
  // گردش توکن
  final token = await LicenseV2Signer.signToken(p, kp);
  final parts = token.split('.');
  final raw = utf8.decode(base64Url.decode(parts[1].padRight(
      parts[1].length + ((4 - parts[1].length % 4) % 4), '=')));
  print('TOKENPAY: $raw');
  final map = (jsonDecode(raw) as Map).cast<String, Object?>();
  final p2 = LicenseV2Payload.fromCanonicalJson(map);
  final c2 = p2.canonicalJson();
  print('REBUILD : $c2');
  print('EQUAL   : ${c1 == c2}');
  if (c1 != c2) {
    for (var i = 0; i < (c1.length > c2.length ? c1.length : c2.length); i++) {
      if (i >= c1.length || i >= c2.length || c1[i] != c2[i]) {
        print('DIFF at $i: ...${c1.substring((i - 20).clamp(0, c1.length), (i + 20).clamp(0, c1.length))}');
        print('         ...${c2.substring((i - 20).clamp(0, c2.length), (i + 20).clamp(0, c2.length))}');
        break;
      }
    }
  }
}
