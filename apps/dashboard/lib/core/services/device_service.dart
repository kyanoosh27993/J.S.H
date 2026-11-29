/// سرویس شناسایی و استفاده از لوازم جانبی — v0.15.1
/// دوربین، اسکنر (WIA ویندوز)، پرینترها، بارکدخوان HID و اثر انگشت
/// (Windows Hello). همه شناسایی‌ها بدون درایور اضافه — با PowerShell/WIA
/// و پلاگین‌های رسمی Flutter انجام می‌شود؛ روی گویش هر وسیله پیام روشن.
library;

import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:local_auth/local_auth.dart';
import 'package:path/path.dart' as p;

class PrinterInfo {
  final String name;
  final String status;
  final bool isDefault;
  const PrinterInfo(this.name, this.status, this.isDefault);
}

class DeviceService {
  static bool get isWindows => !kIsWeb && Platform.isWindows;

  static final LocalAuthentication _bio = LocalAuthentication();

  // ───────────────────────────────────────────────────────────────────────────
  // پرینترها
  // ───────────────────────────────────────────────────────────────────────────
  /// پرینترهای نصب‌شده (حرارتی و معمولی هر دو در فهرست ویندوز هستند)
  static Future<List<PrinterInfo>> detectPrinters() async {
    if (!isWindows) return [];
    const script = r'''
$ErrorActionPreference='SilentlyContinue'
Get-Printer | ForEach-Object {
  $def = if ($_.IsDefault) { 'default' } else { '-' }
  "$($_.Name)`t$($_.PrinterStatus)`t$def"
}
''';
    try {
      final r = await Process.run('powershell', const [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        script,
      ], runInShell: false);
      if (r.exitCode != 0) return [];
      final out = (r.stdout as String).trim();
      if (out.isEmpty) return [];
      final list = <PrinterInfo>[];
      for (final line in out.split('\n')) {
        final parts = line.trim().split('\t');
        if (parts.isEmpty || parts[0].isEmpty) continue;
        list.add(PrinterInfo(
          parts[0],
          parts.length > 1 ? parts[1] : '-',
          parts.length > 2 && parts[2] == 'default',
        ));
      }
      return list;
    } catch (_) {
      return [];
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // اسکنرها و دوربین‌ها — WIA (Windows Image Acquisition)
  // ───────────────────────────────────────────────────────────────────────────
  /// اسکنرهای شناسایی‌شده توسط ویندوز (WIA)
  static Future<List<String>> detectScanners() async {
    if (!isWindows) return [];
    const script = r'''
$ErrorActionPreference='SilentlyContinue'
$m = New-Object -ComObject WIA.DeviceManager
for ($i=1; $i -le $m.DeviceInfos.Count; $i++) {
  $d = $m.DeviceInfos.Item($i)
  $t = "$($d.Type)"
  if ($t -match '1|Scanner') {
    $n = $d.DeviceID
    try { $n = $d.Properties.Item('Name').Value } catch {}
    "$n`tscanner"
  }
}
''';
    return _psNameList(script);
  }

  /// دوربین‌ها (وب‌کم USB / دوربین داخلی) — WIA + PnP
  static Future<List<String>> detectCameras() async {
    if (!isWindows) return [];
    const script = r'''
$ErrorActionPreference='SilentlyContinue'
$m = New-Object -ComObject WIA.DeviceManager
for ($i=1; $i -le $m.DeviceInfos.Count; $i++) {
  $d = $m.DeviceInfos.Item($i)
  $t = "$($d.Type)"
  if ($t -match '2|Camera') {
    $n = $d.DeviceID
    try { $n = $d.Properties.Item('Name').Value } catch {}
    Write-Output "$n`tcamera"
  }
}
Get-PnpDevice -PresentOnly |
  Where-Object { $_.Class -in @('Camera','Image') } |
  ForEach-Object { Write-Output "$($_.FriendlyName)`tcamera" }
''';
    final rows = await _psNameList(script);
    // حذف تکراری و نام‌های خالی — همان وسیله ممکن است در WIA و PnP بیاید
    final seen = <String>{};
    final out = <String>[];
    for (final r in rows) {
      final key = r.toLowerCase();
      if (key.isEmpty || seen.contains(key)) continue;
      seen.add(key);
      out.add(r);
    }
    return out;
  }

  /// بارکدخوان‌ها — معمولاً HID (مثل کیبورد) هستند؛ شناسایی کلمات کلیدی در
  /// نام دستگاه PnP. اگر چیزی پیدا نشد، بارکدخوان وصل‌شده باز هم مثل
  /// کیبورد در فیلدهای برنامه تایپ می‌کند (راهنما در صفحه لوازم جانبی).
  static Future<List<String>> detectBarcodeReaders() async {
    if (!isWindows) return [];
    const script = r'''
$ErrorActionPreference='SilentlyContinue'
Get-PnpDevice -PresentOnly |
  Where-Object { $_.FriendlyName -match 'barcode|2D|QR|POS|zebra|honeywell|datalogic|symbol|newland' } |
  ForEach-Object { Write-Output $_.FriendlyName }
''';
    return _psNameList(script);
  }

  static Future<List<String>> _psNameList(String script) async {
    if (!isWindows) return [];
    try {
      final r = await Process.run('powershell', const [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        script,
      ], runInShell: false);
      if (r.exitCode != 0) return [];
      final out = (r.stdout as String).trim();
      if (out.isEmpty) return [];
      return out
          .split('\n')
          .map((l) => l.trim().split('\t').first.trim())
          .where((n) => n.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // اسکن سند — WIA CommonDialog
  // ───────────────────────────────────────────────────────────────────────────
  String? lastScanError;

  /// اسکن با انتخاب دستگاه در دیالوگ خود ویندوز؛ خروجی: (خطا یا null، مسیر JPEG)
  static Future<(String?, String)> scanDocument() async {
    if (!isWindows) return ('اسکن فقط روی ویندوز موجود است', '');
    final tmp = Directory.systemTemp.path;
    final target =
        p.join(tmp, 'jsh_scan_${DateTime.now().millisecondsSinceEpoch}.jpg');
    // PowerShell در رشته تک‌کوتیشن بک‌اسلش را escape نمی‌کند — مسیر خام
    final psTarget = target;
    final script = '''
\$ErrorActionPreference='Stop'
try {
  \$dlg = New-Object -ComObject WIA.CommonDialog
  \$dev = \$dlg.ShowSelectDevice()
  \$item = \$dlg.ShowSelectItem(\$dev)
  \$img = \$dlg.ShowTransfer(\$item, '{B96B3CAE-0728-11D3-9D7B-0000F81EF32E}', \$false)
  \$img.SaveFile('$psTarget')
  Write-Output 'OK'
} catch {
  Write-Output ('ERR:' + \$_.Exception.Message)
}
''';
    try {
      final r = await Process.run('powershell', [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-STA',
        '-Command',
        script,
      ], runInShell: false);
      final out = (r.stdout as String).trim();
      if (out == 'OK' && await File(target).exists()) {
        return (null, target);
      }
      final errLine = out.startsWith('ERR:')
          ? out.substring(4).trim()
          : 'اسکن انجام نشد';
      // پیام ویندوز را مستقیم نشان می‌دهیم (مثلاً «No WIA device ...»)
      return (errLine, '');
    } catch (e) {
      return ('خطا در اجرای اسکنر: $e', '');
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // اثر انگشت — Windows Hello
  // ───────────────────────────────────────────────────────────────────────────
  /// آیا رایانه اثر انگشت/Hello دارد؟
  static Future<bool> fingerprintAvailable() async {
    try {
      final can = await _bio.canCheckBiometrics;
      final supported = await _bio.isDeviceSupported();
      return (can || supported) && !kIsWeb;
    } catch (_) {
      return false;
    }
  }

  /// درخواست اثر انگشت — true یعنی کاربر با موفقیت تایید شد
  static Future<bool> authenticateFingerprint(String reason) async {
    try {
      return await _bio.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: false,
        ),
      );
    } catch (_) {
      return false;
    }
  }
}
