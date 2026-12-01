/// نسخه ۴ — فاز ۵: دیالوگ انتخاب پرینتر حرارتی و ارسال —
/// سه اتصال: بلوتوث / USB-OTG (فقط اندروید) و شبکه TCP:9100 (هر پلتفرم).
/// آخرین دستگاه انتخابی به‌خاطر سپرده می‌شود (`thermal_last_device`).
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'thermal_send_service.dart';

class ThermalDeviceDialog extends StatefulWidget {
  const ThermalDeviceDialog({super.key, this.initialDevice});
  final ThermalDevice? initialDevice;

  static Future<ThermalDevice?> show(BuildContext context,
      {ThermalDevice? initial}) {
    return showDialog<ThermalDevice>(
      context: context,
      builder: (_) => ThermalDeviceDialog(initialDevice: initial),
    );
  }

  @override
  State<ThermalDeviceDialog> createState() => _ThermalDeviceDialogState();
}

class _ThermalDeviceDialogState extends State<ThermalDeviceDialog> {
  String _kind = 'tcp'; // bt | usb | tcp
  List<ThermalDevice> _devices = const [];
  bool _loading = false;
  String? _error;
  final _ipCtrl = TextEditingController();
  ThermalDevice? _selected;

  @override
  void initState() {
    super.initState();
    final last = widget.initialDevice;
    if (last != null) {
      _kind = last.kind;
      _selected = last;
      if (last.kind == 'tcp') _ipCtrl.text = last.address;
    }
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ThermalSendService.listDevices(_kind);
      if (!mounted) return;
      setState(() {
        _devices = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final btOk = ThermalSendService.supportsBluetooth();
    final usbOk = ThermalSendService.supportsUsb();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('پرینتر حرارتی — انتخاب دستگاه',
            style: TextStyle(fontSize: 15.5)),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SegmentedButton<String>(
                segments: [
                  if (btOk)
                    const ButtonSegment(value: 'bt', label: Text('بلوتوث')),
                  if (usbOk)
                    const ButtonSegment(value: 'usb', label: Text('USB')),
                  const ButtonSegment(value: 'tcp', label: Text('شبکه')),
                ],
                selected: {_kind},
                onSelectionChanged: (s) {
                  setState(() {
                    _kind = s.first;
                    _devices = const [];
                    _selected = null;
                  });
                  if (_kind != 'tcp') _load();
                },
              ),
              const SizedBox(height: 10),
              if (_kind == 'tcp') ...[
                TextField(
                  controller: _ipCtrl,
                  decoration: const InputDecoration(
                    labelText: 'آدرس IP پرینتر (پورت پیش‌فرض ۹۱۰۰)',
                    hintText: '192.168.1.100',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  keyboardType: TextInputType.url,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 4),
                Text(
                  'پرینترهای شبکه روی پورت ۹۱۰۰ (Raw 9100) باید فعال باشند.',
                  style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ] else ...[
                if (_loading)
                  const SizedBox(
                      height: 60,
                      child: Center(child: CircularProgressIndicator())),
                if (_error != null)
                  Text(_error!,
                      style: const TextStyle(
                          fontSize: 12, color: Colors.red)),
                if (!_loading && _error == null && _devices.isEmpty)
                  const Text('دستگاهی یافت نشد — جفت‌کردن را بررسی کنید',
                      style: TextStyle(fontSize: 12)),
                for (final d in _devices)
                  RadioListTile<ThermalDevice>(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    value: d,
                    groupValue: _selected,
                    onChanged: (v) => setState(() => _selected = v),
                    title: Text(d.name,
                        style: const TextStyle(fontSize: 12.5)),
                    subtitle: Text(d.address,
                        style: const TextStyle(fontSize: 11)),
                  ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('لغو'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.print_rounded, size: 18),
            label: const Text('ارسال'),
            onPressed: (_kind == 'tcp'
                    ? _ipCtrl.text.trim().isNotEmpty
                    : _selected != null)
                ? () async {
                    ThermalDevice dev;
                    if (_kind == 'tcp') {
                      dev = ThermalDevice(
                          kind: 'tcp',
                          name: 'پرینتر شبکه',
                          address: _ipCtrl.text.trim());
                    } else {
                      dev = _selected!;
                    }
                    Navigator.pop(context, dev);
                  }
                : null,
          ),
        ],
      ),
    );
  }
}

/// ارسال کامل بایت به پرینتر حرارتی با انتخاب دستگاه + پیام نتیجه
/// خروجی true اگر ارسال شد
Future<bool> sendThermalBytes(
  BuildContext context,
  List<int> bytes, {
  String docLabel = 'سند',
}) async {
  final mess = ScaffoldMessenger.of(context);
  try {
    final last = await ThermalSendService.lastDevice();
    final device = await ThermalDeviceDialog.show(context, initial: last);
    if (device == null || !context.mounted) return false;
    mess.showSnackBar(const SnackBar(
        content: Text('در حال ارسال به پرینتر…'), duration: Duration(seconds: 1)));
    await ThermalSendService.sendBytes(Uint8List.fromList(bytes), device);
    await ThermalSendService.rememberDevice(device);
    mess.showSnackBar(
        SnackBar(content: Text('فیش به «${device.name}» ارسال شد')));
    return true;
  } catch (e) {
    mess.showSnackBar(SnackBar(
      content: Text('خطا در ارسال به پرینتر حرارتی: $e'),
      backgroundColor: Colors.red,
    ));
    return false;
  }
}
