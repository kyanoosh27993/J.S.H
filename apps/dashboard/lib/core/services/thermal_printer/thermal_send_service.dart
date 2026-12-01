/// نسخه ۴ — فاز ۵: اتصال و ارسال بایت به پرینتر حرارتی در سه اتصال —
///   بلوتوث (اندروید، SPP) | USB-OTG (اندروید) | شبکه TCP پورت ۹۱۰۰
/// ویندوز مسیر درایوردار PDF را دارد (فاز ۱) و بلوتوث/USB ویندوزی پنهان می‌شود؛
/// TCP روی هر دو پلتفرم با dart:io کار می‌کند. کانال پلتفرم `jsh.thermal_printer`
/// در MainActivity.kt اندروید پیاده‌سازی شده است.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../../repos.dart';

/// یک پرینتر حرارتی شناخته‌شده
class ThermalDevice {
  const ThermalDevice({
    required this.kind,
    required this.name,
    required this.address,
    this.vendorId,
    this.productId,
  });

  /// 'bt' | 'usb' | 'tcp'
  final String kind;
  final String name;

  /// بلوتوث: MAC | USB: device id | TCP: ip:port
  final String address;
  final int? vendorId;
  final int? productId;

  Map<String, Object?> toJson() => {
        'kind': kind,
        'name': name,
        'address': address,
        if (vendorId != null) 'vendorId': vendorId,
        if (productId != null) 'productId': productId,
      };

  static ThermalDevice fromJson(Map<String, Object?> m) => ThermalDevice(
        kind: '${m['kind'] ?? 'bt'}',
        name: '${m['name'] ?? ''}',
        address: '${m['address'] ?? ''}',
        vendorId: m['vendorId'] as int?,
        productId: m['productId'] as int?,
      );
}

class ThermalSendService {
  ThermalSendService._();

  static const MethodChannel _ch = MethodChannel('jsh.thermal_printer');
  static const String _lastKey = 'thermal_last_device';

  /// بلوتوث/USB فقط روی اندروید — ویندوز مسیر درایور PDF دارد
  static bool supportsBluetooth() => Platform.isAndroid;
  static bool supportsUsb() => Platform.isAndroid;
  static bool supportsTcp() => true;

  /// فهرست دستگاه‌های موجود در یک اتصال
  static Future<List<ThermalDevice>> listDevices(String kind) async {
    if (!Platform.isAndroid) {
      if (kind == 'tcp') return const [];
      return const [];
    }
    try {
      final raw = await _ch.invokeMethod<List<dynamic>>('list', {'kind': kind});
      return [
        for (final r in (raw ?? const <dynamic>[]))
          ThermalDevice.fromJson((r as Map).cast<String, Object?>()),
      ];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      // دسترسی بلوتوث نداده شده یا سرویس در دسترس نیست
      return const [];
    }
  }

  /// ارسال بایت به دستگاه — TCP با سوکت مستقیم؛ بلوتوث/USB با کانال پلتفرم
  static Future<void> sendBytes(
    Uint8List bytes,
    ThermalDevice device, {
    int tcpPort = 9100,
  }) async {
    if (device.kind == 'tcp') {
      final host = device.address.split(':').first;
      final port = device.address.contains(':')
          ? int.tryParse(device.address.split(':')[1]) ?? tcpPort
          : tcpPort;
      final sock = await Socket.connect(host, port,
          timeout: const Duration(seconds: 6));
      try {
        sock.add(bytes);
        sock.flush();
        await sock.close(); // انتقال کامل بافر قبل از بستن
      } catch (_) {
        sock.destroy();
        rethrow;
      }
      return;
    }
    await _ch.invokeMethod('write', {
      'kind': device.kind,
      'address': device.address,
      if (device.vendorId != null) 'vendorId': device.vendorId,
      if (device.productId != null) 'productId': device.productId,
      'bytes': bytes,
    });
  }

  /// آخرین پرینتر انتخابی — برای پیش‌فرض دیالوگ
  static Future<ThermalDevice?> lastDevice() async {
    final raw = await SettingsRepo.get(_lastKey, '');
    if (raw.isEmpty) return null;
    try {
      return ThermalDevice.fromJson(
          (jsonDecode(raw) as Map).cast<String, Object?>());
    } catch (_) {
      return null;
    }
  }

  static Future<void> rememberDevice(ThermalDevice d) =>
      SettingsRepo.set(_lastKey, jsonEncode(d.toJson()));
}
