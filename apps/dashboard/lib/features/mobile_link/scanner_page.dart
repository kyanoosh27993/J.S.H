/// صفحه «اسکن و دوربین» گوشی (v0.12.4) — دوربین آنلاین برای اسکن بارکد/QR،
/// عکس‌برداری و انتخاب اسناد جهت اتچ‌کردن در سفارشات روی PC.
/// فقط روی اندروید در منو ظاهر می‌شود.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/db/db.dart';
import '../../core/repos.dart';
import '../accounting/purchase_page.dart';
import '../tickets/ticket_detail.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/constants.dart';
import '../../core/services/pair_service.dart';

class ScannerPage extends StatefulWidget {
  const ScannerPage({super.key});

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> {
  final MobileScannerController _camera = MobileScannerController(
      formats: const <BarcodeFormat>[BarcodeFormat.qrCode, BarcodeFormat.code128]);
  List<Map<String, Object?>> _results = [];
  Map<String, Object?>? _selected;
  String _manual = '';
  bool _busy = false;
  String? _message;

  // نسخه ۳ — فاز ۴ (بند ۹): درخواست اسکن باز از رایانه + نظرسنجی هر ۲ ثانیه
  Timer? _poll;
  Map<String, Object?>? _pcRequest;
  bool _pcRequestSent = false;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _checkPcRequest());
  }

  Future<void> _checkPcRequest() async {
    final req = await PairService.pendingScanRequest();
    if (!mounted) return;
    setState(() => _pcRequest = req);
  }

  /// ارسال نتیجه اسکن به رایانه اگر رایانه در انتظار است (بند ۹)
  Future<void> _maybeSendToPc(String value) async {
    if (_pcRequest == null || _pcRequestSent) return;
    _pcRequestSent = true;
    await PairService.sendScanResult(value);
    if (!mounted) return;
    setState(() {
      _message = 'نتیجه اسکن به رایانه ارسال شد ✓';
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _camera.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture cap) async {
    final code = cap.barcodes.isEmpty ? null : cap.barcodes.first.rawValue;
    if (code == null || code.isEmpty || _busy) return;
    // فاز ۳ (K-11) — QR جفت‌سازی دسکتاپ: JSH-PAIR:http://ip:port|CODE
    if (await _tryPairingQr(code)) return;
    await _lookup(code);
    // نسخه ۳ — بند ۹: اگر رایانه منتظر اسکن است، نتیجه خودکار ارسال می‌شود
    await _maybeSendToPc(code);
    _pcRequestSent = false; // اجازه ارسال برای اسکن بعدی
  }

  /// خواندن QR جفت‌سازی از PC — ذخیره هاست + کلید عمومی سرور (فاز ۳)
  Future<bool> _tryPairingQr(String raw) async {
    final parsed = PairService.parsePairingQr(raw);
    if (parsed == null) return false;
    final (host, pairCode, pub) = parsed;
    await SettingsRepo.set(PairService.keyHost, host);
    if (pub.isNotEmpty) {
      // کلید عمومی سرور از کانال بصری QR — کانال معتبر برای جفت‌سازی امن
      await SettingsRepo.set('mobile_link_server_pub', pub);
    }
    if (!mounted) return true;
    setState(() {
      _busy = false;
      _message = 'اتصال به PC ذخیره شد: $host'
          '${pairCode.isEmpty ? '' : ' — کد جفت‌سازی: $pairCode'}';
    });
    return true;
  }

  // v0.15 فاز ۹ — هدایت مستقیم فاکتور: QR/بارکد فاکتور خرید یا فروش
  Map<String, Object?>? _purchaseHit;
  Map<String, Object?>? _saleHit;

  Future<void> _lookup(String q) async {
    setState(() {
      _busy = true;
      _message = 'در حال جستجوی «$q»…';
      _purchaseHit = null;
      _saleHit = null;
    });
    // نسخه ۳ — بند ۱۱: QR سند شامل شماره سفارش + پیش‌فاکتور/فاکتور است؛
    // همه توکن‌ها به‌ترتیب امتحان می‌شوند و اولین مورد یافت‌شده باز می‌شود
    final docTokens = PairService.parseDocQr(q);
    if (docTokens.isNotEmpty) {
      for (final tk in docTokens) {
        final res = await PairService.scan(tk);
        if (res.isNotEmpty) {
          await _maybeSendToPc(q);
          if (!mounted) return;
          setState(() {
            _busy = false;
            _results = res;
            _selected = res.first;
            _message = 'سند «$tk» از QR باز شد';
          });
          return;
        }
      }
    }
    final db = await Db.instance();
    final pur = await db.query('purchase_invoices',
        where: 'number=?', whereArgs: [q], limit: 1);
    if (pur.isNotEmpty) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _purchaseHit = pur.first;
        _message = 'فاکتور خرید «$q» پیدا شد';
      });
      return;
    }
    final sale = await db.rawQuery('''
SELECT i.number, t.id tid, t.code tcode, c.name cname
FROM invoices i
JOIN tickets t ON t.id = i.ticket_id
JOIN customers c ON c.id = t.customer_id
WHERE i.number = ? LIMIT 1''', [q]);
    if (sale.isNotEmpty) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _saleHit = sale.first;
        _message = 'فاکتور «$q» مربوط به سفارش ${sale.first['tcode']} پیدا شد';
      });
      return;
    }
    final res = await PairService.scan(q);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _results = res;
      _selected = res.isNotEmpty ? res.first : null;
      _message = res.isEmpty ? 'سفارشی برای «$q» یافت نشد' : null;
    });
    if (res.isNotEmpty) await _maybeSendToPc(q);
  }

  /// اسکن QR/بارکد از عکس داخل گوشی (گالری)
  Future<void> _scanFromGallery() async {
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (f == null || !mounted) return;
      setState(() {
        _busy = true;
        _message = 'در حال خواندن تصویر…';
      });
      final cap = await MobileScannerController().analyzeImage(f.path);
      final code = cap?.barcodes.isNotEmpty == true
          ? cap!.barcodes.first.rawValue
          : null;
      if (!mounted) return;
      if (code == null || code.isEmpty) {
        setState(() {
          _busy = false;
          _message = 'در این تصویر QR/بارکد قابل خواندن پیدا نشد';
        });
        return;
      }
      // فاز ۳ (K-11) — QR جفت‌سازی از گالری هم پشتیبانی می‌شود
      if (await _tryPairingQr(code)) return;
      await _lookup(code);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = 'خطا در خواندن تصویر: $e';
      });
    }
  }

  Future<void> _openPurchaseHit() async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => const PurchasePage()));
    _lookup('${_purchaseHit?['number']}');
  }

  Future<void> _openSaleHit() async {
    final tid = _saleHit?['tid'] as int?;
    if (tid == null) return;
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => TicketDetailPage(ticketId: tid)));
  }

  Future<void> _pickAndUpload(bool fromCamera) async {
    final ticketId = _selected?['id'] as int?;
    if (ticketId == null) {
      setState(() => _message = 'اول سفارش را با اسکن یا جستجو انتخاب کنید');
      return;
    }
    final picker = ImagePicker();
    // v0.12.5 — بدون پارامتر کیفیت: فایل اصلی بدون فشرده‌سازی/افت کیفیت ارسال می‌شود
    final XFile? f = fromCamera
        ? await picker.pickImage(source: ImageSource.camera)
        : await picker.pickImage(source: ImageSource.gallery);
    if (f == null || !mounted) return;
    setState(() => _busy = true);
    final ok = await PairService.uploadAttachment(
        ticketId, await f.readAsBytes(), f.name,
        note: fromCamera ? 'عکس از دوربین موبایل' : 'سند انتخابی از موبایل');
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = ok
          ? 'عکس به سفارش ${_selected!['code']} اضافه شد ✓'
          : 'ارسال به PC ناموفق بود — اتصال شبکه را چک کنید';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('اسکن بارکد/QR و دوربین')),
        body: Column(
          children: [
            Expanded(
              flex: 4,
              child: Stack(children: [
                MobileScanner(controller: _camera, onDetect: _onDetect),
                Positioned(
                  bottom: 8,
                  left: 8,
                  right: 8,
                  child: Card(
                    color: Colors.black.withOpacity(0.7),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        _message ?? 'بارکد یا QR را داخل کادر بگیرید — نسخه ${AppInfo.version}',
                        style: const TextStyle(color: Colors.white, fontSize: 12.5),
                      ),
                    ),
                  ),
                ),
                // نسخه ۳ — بند ۹: بنر درخواست زنده رایانه
                if (_pcRequest != null)
                  Positioned(
                    top: 8,
                    left: 8,
                    right: 8,
                    child: Card(
                      color: Colors.amber.shade700,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Text(
                          'رایانه منتظر اسکن است — '
                          '${_pcRequest!['mode'] == 'barcode' ? 'بارکد' : 'QR یا بارکد'} '
                          'را داخل کادر بگیرید تا خودکار به رایانه ارسال شود',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12.5,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
            // v0.15 — بنر هدایت مستقیم به فاکتور پس از اسکن
            if (_purchaseHit != null)
              Card(
                color: Colors.teal.shade50,
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.shopping_cart_rounded,
                      color: Colors.teal),
                  title: Text('فاکتور خرید ${_purchaseHit!['number']}',
                      style: const TextStyle(fontSize: 13)),
                  subtitle: Text('${_purchaseHit!['vendor_name']}',
                      style: const TextStyle(fontSize: 11.5)),
                  trailing: FilledButton(
                      onPressed: _openPurchaseHit,
                      child: const Text('نمایش', style: TextStyle(fontSize: 12))),
                ),
              ),
            if (_saleHit != null)
              Card(
                color: Colors.blue.shade50,
                child: ListTile(
                  dense: true,
                  leading:
                      const Icon(Icons.receipt_long_rounded, color: Colors.blue),
                  title: Text(
                      'فاکتور ${_saleHit!['number']} — سفارش ${_saleHit!['tcode']}',
                      style: const TextStyle(fontSize: 13)),
                  subtitle: Text('${_saleHit!['cname']}',
                      style: const TextStyle(fontSize: 11.5)),
                  trailing: FilledButton(
                      onPressed: _openSaleHit,
                      child: const Text('نمایش', style: TextStyle(fontSize: 12))),
                ),
              ),
            Expanded(
              flex: 5,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Row(children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.image_search, size: 16),
                        label: const Text('اسکن از گالری',
                            style: TextStyle(fontSize: 12)),
                        onPressed: _busy ? null : _scanFromGallery,
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          decoration: const InputDecoration(
                              labelText: 'جستجوی دستی (کد رسید/سریال/نام)',
                              border: OutlineInputBorder(),
                              isDense: true),
                          onChanged: (v) => _manual = v,
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _busy || _manual.trim().isEmpty
                            ? null
                            : () => _lookup(_manual.trim()),
                        child: const Text('جستجو'),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    if (_results.isNotEmpty)
                      Expanded(
                        child: ListView.builder(
                          itemCount: _results.length,
                          itemBuilder: (c, i) {
                            final r = _results[i];
                            final sel = _selected?['id'] == r['id'];
                            return Card(
                              color: sel
                                  ? Theme.of(context).colorScheme.primaryContainer
                                  : null,
                              child: ListTile(
                                dense: true,
                                leading: Icon(sel
                                    ? Icons.check_circle
                                    : Icons.receipt_long),
                                title: Text('${r['code']} — ${r['customer']}'),
                                subtitle: Text(
                                    '${r['model']} — وضعیت: ${r['status']}'),
                                onTap: () =>
                                    setState(() => _selected = r),
                              ),
                            );
                          },
                        ),
                      )
                    else
                      const Expanded(
                        child: Center(
                          child: Text('سفارشی انتخاب نشده',
                              style: TextStyle(color: Colors.grey)),
                        ),
                      ),
                    Row(children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed:
                              _busy ? null : () => _pickAndUpload(true),
                          icon: const Icon(Icons.camera_alt),
                          label: const Text('عکس برای سفارش'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed:
                              _busy ? null : () => _pickAndUpload(false),
                          icon: const Icon(Icons.attach_file),
                          label: const Text('انتخاب سند'),
                        ),
                      ),
                    ]),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
