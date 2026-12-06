/// v0.15.1 — صفحه لوازم جانبی: شناسایی خودکار دوربین، اسکنر، پرینتر
/// (حرارتی/معمولی)، بارکدخوان و اثر انگشت + آزمایش هر وسیله
library;

import 'package:flutter/material.dart';

import 'dart:async';

import '../../core/services/device_service.dart';
import '../../core/services/mobile_link_service.dart';
import '../../core/services/app_session.dart';
import '../../core/repos.dart';
import '../attachments/desktop_camera_page.dart';
import '../../shared/widgets/perm.dart';

class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key});

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  Future<List<PrinterInfo>>? printers;
  Future<List<String>>? scanners;
  Future<List<String>>? cameras;
  Future<List<String>>? barcode;
  bool? helloOk;
  String receiptPrinter = '';
  bool loading = false;

  @override
  void initState() {
    super.initState();
    SettingsRepo.get('receipt_printer').then((v) {
      receiptPrinter = v;
    });
    _detect();
  }

  Future<void> _detect() async {
    setState(() => loading = true);
    printers = DeviceService.detectPrinters();
    scanners = DeviceService.detectScanners();
    cameras = DeviceService.detectCameras();
    barcode = DeviceService.detectBarcodeReaders();
    DeviceService.fingerprintAvailable().then((v) {
      if (!mounted) return;
      setState(() => helloOk = v);
    });
    await Future.wait([
      printers ?? Future.value(<PrinterInfo>[]),
      scanners ?? Future.value(<String>[]),
      cameras ?? Future.value(<String>[]),
      barcode ?? Future.value(<String>[]),
    ]);
    if (mounted) setState(() => loading = false);
  }

  void _snack(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? Colors.red : null,
    ));
  }

  Future<void> _testCamera() async {
    final path = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const DesktopCameraCapturePage()),
    );
    if (!mounted) return;
    if (path == null) return;
    _snack('عکس آزمایشی گرفته شد: ${p0(path)}');
  }

  static String p0(String path) {
    // فقط نام فایل — مسیر طولانی در پیام زشت می‌شود
    final parts = path.replaceAll('\\', '/').split('/');
    return parts.isEmpty ? path : parts.last;
  }

  /// نسخه ۳ — فاز ۴ (بند ۹): اسکن هوشمند — اول گوشی جفت‌شده باز می‌شود؛
  /// نتیجه اسکن به همین صفحه برمی‌گردد. اگر گوشی‌ای جفت نشده، WIA ویندوز.
  Future<void> _testScanner() async {
    final st = MobileLinkService.state.value;
    final serverReady = st.running && st.devices.isNotEmpty;
    if (serverReady) {
      _snack('درخواست اسکن به گوشی ارسال شد — اسکنر گوشی را باز کنید…');
      final got = await _requestPhoneScan('scan');
      if (got != null) {
        _snack('اسکن گوشی رسید: $got');
        return;
      }
      // گوشی جواب نداد — ادامه با WIA
      _snack('پاسخی از گوشی نرسید — اسکنر ویندوز (WIA) باز می‌شود…');
    } else {
      _snack('دیالوگ اسکنر ویندوز باز می‌شود… '
          '(برای اسکن هوشمند با گوشی، سرور اتصال موبایل را روشن و گوشی را جفت کنید)');
    }
    final (err, path) = await DeviceService.scanDocument();
    if (!mounted) return;
    if (err != null) {
      _snack(err, error: true);
      return;
    }
    if (path.isEmpty) return;
    _snack('اسکن موفق: ${p0(path)}');
  }

  /// ارسال درخواست اسکن به گوشی و انتظار نتیجه — حداکثر ۹۰ ثانیه
  Future<String?> _requestPhoneScan(String mode) async {
    final st = MobileLinkService.state.value;
    try {
      await MobileLinkService.postJson(
          '${st.lanIp}:${st.port}', '/api/scan_request', {'mode': mode});
    } catch (_) {
      return null;
    }
    final completer = Completer<String?>();
    late StreamSubscription sub;
    sub = MobileLinkService.scanEvents.stream.listen((v) {
      if (!completer.isCompleted) completer.complete(v);
    });
    final result = await completer.future.timeout(
        const Duration(seconds: 90), onTimeout: () => null);
    await sub.cancel();
    return result;
  }

  Future<void> _testHello() async {
    final ok = await DeviceService.authenticateFingerprint(
        'آزمایش اثر انگشت — انگشت خود را لمس کنید');
    if (!mounted) return;
    ok
        ? _snack('اثر انگشت تایید شد ✓')
        : _snack('اثر انگشت تایید نشد', error: true);
  }

  Future<void> _pickDefaultPrinter(String name) async {
    await SettingsRepo.set('receipt_printer', name);
    setState(() => receiptPrinter = name);
    _snack('پرینتر پیش‌فرض رسیدها: $name');
  }

  @override
  Widget build(BuildContext context) {
    // RBAC-003 (v3.6.1) — گارد عمق مسیر fail-closed: تنظیم سخت‌افزار/اتصال
    // دستگاه‌ها فقط برای دارنده دسترسی اتصال موبایل.
    return PermGuard.gate(
      user: AppSession.I.currentUser,
      pageKey: 'mobilelink',
      sectionLabel: 'لوازم جانبی و سخت‌افزار',
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('لوازم جانبی و سخت‌افزار'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'شناسایی دوباره',
              onPressed: loading ? null : _detect,
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Text(
              'وسایل وصل‌شده به رایانه به‌صورت خودکار شناسایی می‌شوند. '
              'برای هر وسیله می‌توانید آزمایش بگیرید تا مطمئن شوید درست کار می‌کند.',
              style: TextStyle(fontSize: 12.5, color: Colors.blueGrey.shade600),
            ),
            const SizedBox(height: 12),
            _section(
              title: 'دوربین',
              icon: Icons.camera_alt_outlined,
              future: cameras,
              emptyText: 'دوربینی شناسایی نشد',
              trailing: OutlinedButton.icon(
                icon: const Icon(Icons.camera_alt, size: 18),
                label: const Text('آزمایش عکس گرفتن'),
                onPressed: _testCamera,
              ),
            ),
            const SizedBox(height: 12),
            _section(
              title: 'اسکنر اسناد',
              icon: Icons.document_scanner_outlined,
              future: scanners,
              emptyText: 'اسکنری شناسایی نشد — دستگاه را وصل کنید',
              trailing: OutlinedButton.icon(
                icon: const Icon(Icons.document_scanner, size: 18),
                label: const Text('اسکن آزمایشی'),
                onPressed: _testScanner,
              ),
            ),
            const SizedBox(height: 12),
            _printersSection(),
            const SizedBox(height: 12),
            _section(
              title: 'بارکدخوان',
              icon: Icons.qr_code_scanner,
              future: barcode,
              emptyText: 'بارکدخوان اختصاصی شناسایی نشد — اما بارکدخوان‌های '
                  'معمولی مثل کیبورد هستند: کافی است در هر فیلد متنی برنامه '
                  '(پذیرش، مشتریان، جست‌وجو) کلیک کنید و بارکد را اسکن کنید؛ '
                  'کد به‌طور خودکار تایپ و Enter می‌شود.',
              hideWhenEmpty: false,
            ),
            const SizedBox(height: 12),
            _helloSection(),
            const SizedBox(height: 16),
            Text(
              'نکته: شناسایی لوازم جانبی روی ویندوز انجام می‌شود؛ روی گوشی، '
              'دوربین و اسکن بارکد از طریق خود گوشی (دکمه‌های موجود در سفارش) کار می‌کند.',
              style: TextStyle(fontSize: 11.5, color: Colors.blueGrey.shade400),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section({
    required String title,
    required IconData icon,
    required Future<List<String>>? future,
    required String emptyText,
    Widget? trailing,
    bool hideWhenEmpty = true,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, size: 20, color: Colors.blueGrey.shade600),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 14)),
              ),
              if (trailing != null) trailing,
            ]),
            const SizedBox(height: 8),
            FutureBuilder<List<String>>(
              future: future,
              builder: (_, snap) {
                final list = snap.data;
                if (list == null) {
                  return const Padding(
                    padding: EdgeInsets.all(6),
                    child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                  );
                }
                if (list.isEmpty) {
                  if (hideWhenEmpty && trailing == null) {
                    return Text(emptyText,
                        style: TextStyle(
                            fontSize: 12.5, color: Colors.blueGrey.shade400));
                  }
                  return Text(emptyText,
                      style: TextStyle(
                          fontSize: 12.5, color: Colors.blueGrey.shade400));
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final n in list)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(children: [
                          Icon(Icons.check_circle,
                              size: 15, color: Colors.green.shade600),
                          const SizedBox(width: 6),
                          Expanded(
                              child: Text(n,
                                  style: const TextStyle(fontSize: 12.5))),
                        ]),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _printersSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.print_outlined, size: 20, color: Colors.blueGrey.shade600),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('پرینترها (حرارتی و معمولی)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              ),
            ]),
            const SizedBox(height: 8),
            FutureBuilder<List<PrinterInfo>>(
              future: printers,
              builder: (_, snap) {
                final list = snap.data;
                if (list == null) {
                  return const Padding(
                    padding: EdgeInsets.all(6),
                    child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                  );
                }
                if (list.isEmpty) {
                  return Text('پرینتری شناسایی نشد',
                      style: TextStyle(
                          fontSize: 12.5, color: Colors.blueGrey.shade400));
                }
                return Column(
                  children: [
                    for (final pr in list)
                      ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          pr.isDefault || pr.name == receiptPrinter
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          size: 18,
                          color: pr.name == receiptPrinter
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                        title: Text(pr.name,
                            style: const TextStyle(fontSize: 12.5)),
                        subtitle: Text(
                          pr.isDefault
                              ? 'پرینتر پیش‌فرض ویندوز'
                              : 'وضعیت: ${pr.status}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        onTap: () => _pickDefaultPrinter(pr.name),
                      ),
                    Text(
                      'برای انتخاب پرینتر پیش‌فرض رسیدها، روی پرینتر کلیک کنید.',
                      style: TextStyle(
                          fontSize: 11, color: Colors.blueGrey.shade400),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _helloSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.fingerprint, size: 22, color: Colors.blueGrey.shade600),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('اثر انگشت (Windows Hello)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              ),
              if (helloOk == true)
                OutlinedButton.icon(
                  icon: const Icon(Icons.fingerprint, size: 18),
                  label: const Text('آزمایش'),
                  onPressed: _testHello,
                ),
            ]),
            const SizedBox(height: 6),
            Text(
              helloOk == null
                  ? 'بررسی…'
                  : helloOk == true
                      ? 'دستگاه اثر انگشت / Windows Hello دارد — در دروازه '
                          'سوپروایزر می‌توانید به‌جای رمز، با اثر انگشت تایید کنید.'
                      : 'این رایانه اثر انگشت ندارد — دروازه سوپروایزر با رمز کار می‌کند.',
              style: TextStyle(fontSize: 12.5, color: Colors.blueGrey.shade600),
            ),
          ],
        ),
      ),
    );
  }
}
