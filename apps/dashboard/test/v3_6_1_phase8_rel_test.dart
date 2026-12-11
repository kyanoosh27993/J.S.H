/// v3.6.1 — فاز ۸: سخت‌سازی ریلیز (گارد فاز)
/// REL-003: همه اکشن‌های GitHub با SHA کامل پین شده‌اند (نه تگ متغیر).
/// REL-005: checksums sha256 + SBOM به هر ریلیز پیوست می‌شود.
/// REL-006: نسخه Flutter در همه jobها = 3.35.0 (هم‌نسخه CI/محلی).
/// REL-007: هسته لایسنس نسخه ۲ پیش‌نیاز بیلد ریلیز است.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _shaRe = RegExp(r'@[0-9a-f]{40}');

List<String> _workflowFiles() => [
      '../../.github/workflows/build.yml',
      '../../.github/workflows/status-sync.yml',
      '../../.github/workflows/license_gen_build.yml',
    ];

void main() {
  group('REL-003 — پین SHA اکشن‌ها', () {
    test('هیچ uses: با تگ متغیر باقی نمانده است', () async {
      for (final f in _workflowFiles()) {
        final src = await File(f).readAsString();
        final uses = RegExp(r'uses:\s*(\S+)').allMatches(src)
            .map((m) => m.group(1)!)
            .toList();
        expect(uses, isNotEmpty, reason: '$f بدون uses است');
        for (final u in uses) {
          expect(_shaRe.hasMatch(u), isTrue,
              reason: 'در $f اکشن «$u» با SHA پین نشده است');
        }
      }
    });

    test('هیچ اکشنی به شاخه متحرک (main/master) اشاره نمی‌کند', () async {
      for (final f in _workflowFiles()) {
        final src = await File(f).readAsString();
        expect(src.contains(RegExp(r'uses:\s*\S+@(main|master)\b')), isFalse,
            reason: 'پین به شاخه متحرک معادل بدون پین است');
      }
    });
  });

  group('REL-006 — پین نسخه Flutter', () {
    test('هر flutter-action پین نسخه دارد؛ ubuntu=3.35.0، ویندوز=3.50.2',
        () async {
      final src =
          await File('../../.github/workflows/build.yml').readAsString();
      final blocks = src
          .split('- uses: subosito/flutter-action')
          .skip(1)
          .toList();
      // v4.2.1 — Job تست منفی گارد امضا هم flutter-action دارد: ۵ بلوک
      expect(blocks.length, 5,
          reason: 'build.yml باید ۵ مرحله flutter-action داشته باشد');
      for (final b in blocks) {
        expect(RegExp(r'flutter-version:\s*\d+\.\d+\.\d+').hasMatch(b),
            isTrue,
            reason: 'هر flutter-action باید پین نسخه داشته باشد');
        expect(b.contains('channel:'), isFalse,
            reason: 'ترکیب channel+version روی runner ویندوز نامعتبر است');
      }
      // ubuntu (تست/اندروید/گارد امضا) = 3.35.0 — هم‌نسخه سندباکس و قید Gradle پروژه
      final ubuntuBlocks =
          blocks.where((b) => b.contains('flutter-version: 3.35.0'));
      expect(ubuntuBlocks.length, 4);
      // ویندوز = 3.50.2 — 3.35.x ژنراتور VS2019 می‌خواهد که در ایمیج فعلی
      // runner حذف شده؛ 3.50.2 همان نسخه موفق بیلدهای اخیر است (بدون Gradle)
      final winBlock = blocks.firstWhere((b) => b.contains('3.50.2'));
      expect(winBlock.contains('flutter-version: 3.50.2'), isTrue);
    });

    test('workflow مولد لایسنس هم پین است', () async {
      final src =
          await File('../../.github/workflows/license_gen_build.yml')
              .readAsString();
      expect(RegExp(r'flutter-version:\s*\d+\.\d+\.\d+').hasMatch(src),
          isTrue);
    });
  });

  group('REL-007 — زنجیره needs بیلد ریلیز', () {
    test('بیلد ویندوز و اندروید هر دو به license-v2-test وابسته‌اند', () async {
      final src = await File('../../.github/workflows/build.yml').readAsString();
      // v4.2.1 — اسکن Secret هم پیش‌نیاز بیلد شد (گیت زنجیره تأمین)؛
      // قرارداد به‌روز شد، قصد اصلی (پیش‌نیاز بودن هسته لایسنس v2) حفظ شد.
      expect(
          src.contains(
              'needs: [flutter-test, license-core-test, license-v2-test, secret-scan]'),
          isTrue,
          reason: 'هر دو job بیلد باید هسته لایسنس نسخه ۲ و اسکن Secret را پیش‌نیاز داشته باشند');
      final count = RegExp(
              r'needs: \[flutter-test, license-core-test, license-v2-test, secret-scan\]')
          .allMatches(src)
          .length;
      expect(count, 2, reason: 'build-windows و build-android');
    });
  });

  group('REL-008 — امضای ویندوز (v4.2.1 فاز ۵)', () {
    test('قلاب Authenticode شرطی هست؛ گواهی جعلی ممنوع', () async {
      final src = await File('../../.github/workflows/build.yml').readAsString();
      expect(src.contains('WINDOWS_SIGNING = NOT AVAILABLE'), isTrue,
          reason: 'وضعیت نبودِ گواهی باید صریح ثبت شود (NOT AVAILABLE)');
      expect(src.contains('signtool sign'), isTrue,
          reason: 'امضای Authenticode با signtool');
      expect(src.contains('/tr http://timestamp.digicert.com'), isTrue,
          reason: 'امضا باید Timestamp داشته باشد');
      expect(src.contains('signtool verify /pa'), isTrue,
          reason: 'پس از امضا، راستی‌آزمایی /pa انجام شود');
      expect(src.contains('New-SelfSignedCertificate'), isFalse,
          reason: 'گواهی جعلی/Self-Signed ممنوع است');
      // هر دو قلاب: exe برنامه + نصب‌کننده
      expect('WINDOWS_CODESIGN_BASE64'.allMatches(src).length, greaterThanOrEqualTo(2),
          reason: 'قلاب امضا هم برای exe برنامه و هم نصب‌کننده');
    });
  });

  group('REL-005 — checksums + SBOM (v4.2.1: ناشر واحد)', () {
    test('Job واحد publish-release با گیت Artifact/Signing/Checksum/SBOM و راستی‌آزمایی', () async {
      final src = await File('../../.github/workflows/build.yml').readAsString();
      expect(src.contains('publish-release:'), isTrue,
          reason: 'ناشر واحد انتشار');
      // فقط publish-release اجازه انتشار دارد — هیچ Job سازی مستقیم Release را تغییر نمی‌دهد
      final publishCount = 'softprops/action-gh-release'.allMatches(src).length;
      expect(publishCount, 1, reason: 'softprops باید دقیقاً یک‌بار در کل workflow باشد');
      final prePublish = src.split('  publish-release:')[0];
      expect(prePublish.contains('softprops/action-gh-release'), isFalse,
          reason: 'هیچ Job ساخت/ممیزی مستقیماً Release عمومی را تغییر نمی‌دهد');
      // ممیزی‌های مستقل v4.2.1
      expect(src.contains('android-signing-audit:'), isTrue,
          reason: 'ممیزی امضای APK انتشار');
      expect(src.contains('artifact-audit:'), isTrue,
          reason: 'ممیزی یکپارچگی Artifactها');
      expect(src.contains('release-readiness:'), isTrue,
          reason: 'گیت آمادگی انتشار');
      // گیت‌های داخل ناشر واحد
      expect(src.contains('sha256sum'), isTrue, reason: 'checksums همه دارایی‌ها');
      expect(src.contains('sha256sum -c'), isTrue,
          reason: 'راستی‌آزمایی checksum (All files verified)');
      expect(src.contains('gen_sbom.py'), isTrue, reason: 'ساخت SBOM');
      expect(src.contains('gh release view'), isTrue,
          reason: 'راستی‌آزمایی دارایی‌های منتشرشده پس از انتشار');
      // Artifact از بیلدها
      expect(src.contains('actions/upload-artifact@'), isTrue);
      expect(src.contains('actions/download-artifact@'), isTrue);
    });

    test('اسکریپت SBOM موجود و خروجی معتبر می‌سازد', () async {
      final script = await File('../../scripts/gen_sbom.py').readAsString();
      expect(script.contains('pubspec.lock'), isTrue);
      // اجرای واقعی
      final res = await Process.run('python3', [
        '../../scripts/gen_sbom.py',
        '--tag',
        'v-guard-test',
        '--out',
        '/tmp/jsh_guard_sbom.json',
      ]);
      expect(res.exitCode, 0, reason: '${res.stderr}');
      final json = await File('/tmp/jsh_guard_sbom.json').readAsString();
      expect(json.contains('"components"'), isTrue);
      expect(json.contains('"componentCount"'), isTrue);
      expect(json.contains('"releaseTag": "v-guard-test"'), isTrue);
      await File('/tmp/jsh_guard_sbom.json').delete();
    });
  });
}
