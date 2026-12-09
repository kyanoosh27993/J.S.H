/// راستی‌آزمایی متقاطع: توکن‌ها و کدهای تولیدی هسته Go باید در هسته رسمی Dart
/// (همان هسته داخل برنامه مشتری) تأیید شوند.
/// اجرا: dart run bin/verify_go_tokens.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:activation_core/activation_core.dart';
import 'package:license_v2_core/license_v2_core.dart' as l2;

Future<void> main() async {
  final data =
      jsonDecode(File('/tmp/go_tokens.json').readAsStringSync())
          as Map<String, Object?>;
  final tokens = (data['tokens'] as List).cast<String>();
  final v1Code = data['v1_code'] as String;
  final v1Device = data['v1_device'] as String;
  final v1MaxRe = data['v1_maxRe'] as int;

  var failed = false;

  // ── توکن‌های v2 با کلید عمومی ثابت برنامه (کلید عمومی جدید چرخش‌شده) ──
  for (var i = 0; i < tokens.length; i++) {
    final (payload, err) = await l2.LicenseV2Verifier.verify(tokens[i]);
    if (payload == null) {
      stdout.writeln('✗ توکن $i در Dart رد شد: $err');
      failed = true;
    } else {
      stdout.writeln(
          '✓ توکن $i تأیید شد — ${payload.licenseId} / ${payload.edition} / انقضا ${payload.expiry}');
    }
  }

  // ── کد فعال‌سازی v1 ──
  final today = DateTime.utc(2026, 12, 7);
  final r = ActivationCodec.verify(
    code: v1Code,
    deviceId: v1Device,
    today: today,
  );
  if (!r.ok) {
    stdout.writeln('✗ کد v1 در Dart رد شد — check: ${r.check.index}');
    failed = true;
  } else {
    stdout.writeln(
        '✓ کد v1 تأیید شد — انقضا ${r.expiry} / سقف نصب ${r.maxReinstalls} (انتظار $v1MaxRe)');
    if (r.maxReinstalls != v1MaxRe) failed = true;
  }

  // ── سازگاری توکن با fingerprint اشتباه باید رد شود ──
  if (tokens.isNotEmpty) {
    final (p2, err2) = await l2.LicenseV2Verifier.verify(tokens[0],
        expectedFingerprint: 'SOME-OTHER-DEVICE');
    if (p2 != null) {
      stdout.writeln('✗ توکن با دستگاه اشتباه هم پذیرفته شد — گارد خراب است!');
      failed = true;
    } else {
      stdout.writeln('✓ گارد دستگاه: توکن با دستگاه اشتباه رد شد ($err2)');
    }
  }

  if (failed) {
    exitCode = 1;
    stdout.writeln('FAILED');
  } else {
    stdout.writeln('CROSS-VERIFY OK — هسته Go با هسته Dart بیت‌به‌بیت سازگار است');
  }
}
