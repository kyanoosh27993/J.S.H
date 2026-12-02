/// تولید جفت‌کلید لایسنس نسخه ۲ — فقط برای سازنده
/// خروجی JSON: seed_hex (خصوصی — خارج از مخزن نگه داشته شود) + public_hex
/// (در kJshLicensePublicKeyV2Hex قرار می‌گیرد)
/// اجرا: dart run tool/keygen.dart
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

Future<void> main() async {
  final algo = Ed25519();
  final seed =
      Uint8List.fromList(List.generate(32, (_) => Random.secure().nextInt(256)));
  final kp = await algo.newKeyPairFromSeed(seed);
  final pub = await kp.extractPublicKey();
  String hex(List<int> b) =>
      b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();
  print(jsonEncode({
    'seed_hex': hex(seed),
    'public_hex': hex(pub.bytes),
    'key_id': 'jsh-2026-01',
    'note': 'seed_hex = کلید خصوصی — هرگز در مخزن قرار نگیرد',
  }));
}
