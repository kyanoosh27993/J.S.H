/// سرویس لایسنس تجاری (F-09) — اثر انگشت سخت‌افزار + شمارنده نصب
/// فقط روی یک رایانه؛ حداکثر ۳ بار نصب؛ بار چهارم پیام تماس با پشتیبانی.
library;

import 'dart:convert';
import 'dart:io';

import 'package:android_id/android_id.dart';
import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';

import '../constants.dart';
import '../repos.dart';
import '../utils.dart';

class LicenseLockedException implements Exception {
  final int installCount;
  LicenseLockedException(this.installCount);
  @override
  String toString() => 'LICENSE_LOCKED';
}

class LicenseService {
  /// اثر انگشت سخت‌افزار: ترکیب شناسه‌های ثابت سیستم + هش SHA-256
  /// ویندوز: MachineGuid + ProcessorId پردازنده + شماره سریال مادربورد (بند ۲)
  /// اندروید: ANDROID_ID + اثر انگشت بیلد دستگاه
  static Future<String> fingerprint() async {
    final parts = <String>[];
    if (Platform.isWindows) {
      parts.add(await _winReg(
          r'HKLM\SOFTWARE\Microsoft\Cryptography', 'MachineGuid'));
      parts.add(await _winCommand('wmic', ['cpu', 'get', 'ProcessorId']));
      parts.add(await _winCommand(
          'wmic', ['baseboard', 'get', 'SerialNumber']));
      parts.add(Platform.localHostname);
    } else if (Platform.isAndroid) {
      try {
        // ANDROID_ID — شناسه پایدار دستگاه (تغییر با factory reset — طبیعی است)
        final aid = await const AndroidId().getId();
        parts.add(aid ?? '');
        final info = await DeviceInfoPlugin().androidInfo;
        parts.add(info.fingerprint);
        parts.add(info.board);
      } catch (_) {}
      parts.add(Platform.operatingSystemVersion);
    } else {
      parts.add(await _readIfExists('/etc/machine-id'));
      parts.add(Platform.localHostname);
      parts.add(Platform.operatingSystemVersion);
    }
    final joined = parts.where((e) => e.trim().isNotEmpty).join('|');
    return sha256.convert(utf8.encode(joined)).toString().substring(0, 32);
  }

  static Future<String> _readIfExists(String path) async {
    try {
      final f = File(path);
      return await f.exists() ? (await f.readAsString()).trim() : '';
    } catch (_) {
      return '';
    }
  }

  static Future<String> _winReg(String key, String value) async {
    try {
      final r = await Process.run('reg', ['query', key, '/v', value]);
      if (r.exitCode != 0) return '';
      final m =
          RegExp(r'REG_SZ\s+(\S+)').firstMatch(r.stdout.toString());
      return m?.group(1) ?? '';
    } catch (_) {
      return '';
    }
  }

  static Future<String> _winCommand(String cmd, List<String> args) async {
    try {
      final r = await Process.run(cmd, args);
      if (r.exitCode != 0) return '';
      final lines = r.stdout
          .toString()
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty && !e.toLowerCase().startsWith(cmd))
          .toList();
      return lines.isNotEmpty ? lines.first : '';
    } catch (_) {
      return '';
    }
  }

  /// خواندن شمارنده نصب از چند مکان مستقل؛ بیشینه معتبر است (ضد کپی ساده)
  static Future<int> readInstallCount() async {
    var best = 0;
    for (final v in await _allCounters()) {
      if (v > best) best = v;
    }
    return best;
  }

  static Future<List<int>> _allCounters() async {
    final out = <int>[];
    // ۱) فایل پنهان در ProgramData (ویندوز) یا config (سایر)
    try {
      final f1 = File(await hiddenStorePath());
      if (await f1.exists()) {
        final j = jsonDecode(await f1.readAsString());
        out.add((j['install_count'] ?? 0) as int);
      }
    } catch (_) {}
    // ۲) رجیستری ویندوز
    if (Platform.isWindows) {
      try {
        final r = await Process.run(
            'reg', ['query', r'HKCU\Software\JSH\License', '/v', 'InstallCount']);
        if (r.exitCode == 0) {
          final m = RegExp(r'0x([0-9a-fA-F]+)')
              .allMatches(r.stdout.toString())
              .toList();
          if (m.isNotEmpty) {
            out.add(int.parse(m.last.group(1)!, radix: 16));
          }
        }
      } catch (_) {}
    }
    // ۳) رکورد پایگاه‌داده — توسط فراخواننده جداگانه خوانده می‌شود
    return out;
  }

  static Future<String> hiddenStorePath() async {
    if (Platform.isWindows) {
      final pd = Platform.environment['PROGRAMDATA'] ?? r'C:\ProgramData';
      return '$pd\\JSH\\.license_store';
    }
    final home = Platform.environment['HOME'] ?? '.';
    return '$home/.config/jsh/.license_store';
  }

  /// ثبت/افزایش شمارنده در همه مکان‌ها + برچسب پنهانی
  static Future<void> writeInstallCount(int count, String fingerprint) async {
    final path = await hiddenStorePath();
    final f = File(path);
    await f.parent.create(recursive: true);
    await f.writeAsString(jsonEncode({
      'install_count': count,
      'fingerprint': fingerprint,
      'updated_at': DateTime.now().toIso8601String(),
    }));
    if (Platform.isWindows) {
      try {
        await Process.run(
            'attrib', ['+h', path]);
      } catch (_) {}
      try {
        await Process.run('reg', [
          'add', r'HKCU\Software\JSH\License', '/v', 'InstallCount',
          '/t', 'REG_DWORD', '/d', count.toString(), '/f',
        ]);
      } catch (_) {}
    }
  }

  /// گام‌های شروع: اگر شمارنده از حد گذشته باشد، قفل کامل
  /// سقف نصب مؤثر — از پیلود کد فعال‌سازی (maxReinstalls)؛ صفر یعنی پیش‌فرض برنامه.
  /// v0.12.5: عدد تعیین‌شده در مولد لایسنس حالا واقعاً اعمال می‌شود.
  static Future<int> maxLimit() async {
    final v = int.tryParse(
        await SettingsRepo.get('license_max_reinstalls', ''));
    return (v != null && v > 0) ? v : AppInfo.maxInstalls;
  }

  // ── فاز ۱۴ (K-9) — شمارش نصب idempotent ═══
  // شمارش نصب = تعداد «دستگاه‌های یکتای فعال‌شده» (نه تعداد اجراها).
  // فعال‌سازی مجدد همان دستگاه شمارنده را افزایش نمی‌دهد (idempotent)؛
  // هر دستگاه یکتا یک‌بار می‌شمارد و پس از سقف (پیش‌فرض ۳)، گارد می‌قفلد.
  static const knownDevicesKey = 'license_known_devices';

  static Future<List<String>> knownDevices() async {
    final raw = await SettingsRepo.get(knownDevicesKey, '[]');
    try {
      return ((jsonDecode(raw) as List).cast<String>());
    } catch (_) {
      return <String>[];
    }
  }

  /// ثبت فعال‌سازی دستگاه — فقط دستگاه جدید می‌شمارد (idempotent برای تکرار)
  /// و نتیجه در هر سه مکان (پایگاه‌داده/آینه/فایل پنهان) نوشته می‌شود.
  /// مقدار برگشتی: شمارنده پس از ثبت.
  static Future<int> registerInstall(String fingerprint) async {
    final known = await knownDevices();
    if (!known.contains(fingerprint)) {
      known.add(fingerprint);
      await SettingsRepo.set(knownDevicesKey, jsonEncode(known));
    }
    final count = known.length;
    await SettingsRepo.set('install_count_mirror', '$count');
    await writeInstallCount(count, fingerprint);
    return count;
  }

  /// آیا این دستگاه قبلاً فعال شده؟ (idempotency بدون شمارش)
  static Future<bool> isKnownDevice(String fingerprint) async =>
      (await knownDevices()).contains(fingerprint);

  static Future<void> guard(int dbInstallCount) async {
    if (dbInstallCount > await maxLimit()) {
      throw LicenseLockedException(dbInstallCount);
    }
  }

  static Future<String> lockMessage(int installCount) async {
    final max = await maxLimit();
    final maxFa = toPersianDigits('$max');
    // v2.5.2 — حسابرسی: پیام درست‌شود — شمارنده تعداد دستگاه‌های یکتای
    // فعال‌شده است، نه «نصب روی این رایانه»
    return 'این نسخه از برنامه تاکنون روی ${toPersianDigits('$installCount')} دستگاه یکتا '
        'فعال‌سازی شده است و سهمیه فعال‌سازی ($maxFa دستگاه) به پایان رسیده است.\n'
        'برای نصب دوباره باید با پشتیبانی برنامه تماس بگیرید.\n'
        '${VendorInfo.companyName} — ${VendorInfo.phoneDisplay}\n'
        'ایمیل پشتیبانی: ${VendorInfo.email}\n'
        'سهمیه فعال‌سازی فعال‌شده است؛ فعال‌سازی دستگاه جدید نیازمند افزایش سهمیه از پشتیبانی است.';
  }
}
