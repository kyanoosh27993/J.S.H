/// صدور یک لایسنس نمونه با کلید خصوصی واقعی سازنده (فایل seed خارج از مخزن)
/// اجرا: dart run tool/issue_sample.dart <seed_hex>
/// خروجی: توکن برای فیکسچر تست — کلید خصوصی هرگز چاپ/ذخیره نمی‌شود.
library;

import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:license_v2_core/license_v2_core.dart';

Future<void> main(List<String> args) async {
  final seedHex = args.isNotEmpty ? args[0] : '';
  if (seedHex.length != 64) {
    stderr.writeln('استفاده: dart run tool/issue_sample.dart <seed_hex 64 کاراکتر>');
    exit(2);
  }
  final algo = Ed25519();
  final seed = List.generate(32, (i) =>
      int.parse(seedHex.substring(i * 2, i * 2 + 2), radix: 16));
  final kp = await algo.newKeyPairFromSeed(seed);
  final payload = LicenseV2Payload(
    licenseId: 'JSH-L-SAMPLE-0001',
    customerId: 'CUST-SAMPLE',
    productId: 'JSH',
    deviceFingerprint: 'SAMPLE-FP',
    platform: 'both',
    edition: 'professional',
    features: List.from(kEditionFeatures['professional'] ?? const []),
    issuedAt: DateTime.utc(2026, 1, 1),
    expiry: DateTime.utc(2030, 1, 1),
    maxDevices: 3,
  );
  print(await LicenseV2Signer.signToken(payload, kp));
}
