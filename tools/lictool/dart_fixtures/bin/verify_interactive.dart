import 'dart:convert';
import 'dart:io';
import 'package:license_v2_core/license_v2_core.dart' as l2;

Future<void> main() async {
  final tok = File('/tmp/interactive_token.txt').readAsStringSync().trim();
  final (p, err) = await l2.LicenseV2Verifier.verify(tok, expectedFingerprint: 'WIN-TEST-FP-ABC-123');
  if (p == null) { stdout.writeln('REJECTED: $err'); exit(1); }
  stdout.writeln('OK — ${p.licenseId} / ${p.edition} / maxDev=${p.maxDevices} / exp=${p.expiry}');
}
