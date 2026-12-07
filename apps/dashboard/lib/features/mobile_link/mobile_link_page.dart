/// صفحه «اتصال موبایل» (v0.12.4) — سرور لوکال پورت 3000، آدرس شبکه، کد جفت‌سازی
/// و فهرست گوشی‌های متصل. فقط روی دسکتاپ معنا دارد.
/// K-11/K-14 (v3.6.3) — وضعیت زنده کد جفت‌سازی (اعتبار ۵ دقیقه، یک‌بارمصرف،
/// چرخش خودکار) + دکمه «کد تازه» + دو QR مجزا: QR جفت‌سازی (اسکن داخل برنامه)
/// و QR آدرس (دوربین گوشی — صفحه آزمایش شبکه). رفع حلقه «جفت‌سازی نامعتبر».
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../../core/services/sync_service.dart';
import '../../core/utils.dart';

import '../../shared/widgets/qr_box.dart';

import '../../core/constants.dart';
import '../../core/services/mobile_link_service.dart';

class MobileLinkPage extends StatefulWidget {
  const MobileLinkPage({super.key});

  @override
  State<MobileLinkPage> createState() => _MobileLinkPageState();
}

class _MobileLinkPageState extends State<MobileLinkPage> {
  // نسخه ۳ — بند ۶: IP انتخابی برای QR — پیش‌فرض نخستین IP با احتمال درست
  String? selectedIp;
  String syncMsg = '';
  // K-11 (v3.6.3) — تیک هر ثانیه برای شمارش معکوس اعتبار کد جفت‌سازی
  Timer? _codeTick;

  @override
  void initState() {
    super.initState();
    MobileLinkService.state.addListener(_refresh);
    _codeTick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && MobileLinkService.state.value.running) {
        setState(() {});
      }
    });
    _refresh();
  }

  @override
  void dispose() {
    _codeTick?.cancel();
    MobileLinkService.state.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  // نسخه ۳ — بند ۲۶: سینک دستی از صفحه اتصال موبایل
  Future<void> _syncNow() async {
    setState(() => syncMsg = 'در حال سینک…');
    final msg = await SyncService.syncNow(manual: true);
    if (mounted) setState(() => syncMsg = msg);
  }

  Future<void> _toggle() async {
    final st = MobileLinkService.state.value;
    if (st.running) {
      await MobileLinkService.stop();
    } else {
      await MobileLinkService.start();
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final st = MobileLinkService.state.value;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(children: [
            Icon(st.running ? Icons.wifi_tethering : Icons.wifi_off,
                color: st.running ? Colors.green : Colors.grey),
            const SizedBox(width: 8),
            Text('اتصال موبایل — ${st.running ? 'فعال' : 'خاموش'}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const Spacer(),
            FilledButton.icon(
              onPressed: _toggle,
              icon: Icon(st.running ? Icons.stop : Icons.play_arrow),
              label: Text(st.running ? 'توقف سرور' : 'شروع سرور'),
            ),
          ]),
          const SizedBox(height: 12),
          const Text(
            'برنامه ویندوز فعال‌شده، یک شبکه لوکال روی پورت 3000 می‌سازد. '
            'گوشی را به همان Wi-Fi وصل کنید؛ در برنامه موبایل روی دکمه '
            '«اسکن QR جفت‌سازی» بزنید و QR زیر را اسکن کنید (یا آدرس و کد را '
            'دستی وارد کنید). از این پس ورود گوشی فقط با اتصال به این شبکه '
            'انجام می‌شود و دوربین گوشی برای اسکن بارکد/QR، عکس‌برداری و اتچ اسناد '
            'به‌صورت آنلاین در دسترس است.',
            style: TextStyle(fontSize: 12.5, height: 1.9),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('آدرس شبکه لوکال:',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  // نسخه ۳ — بند ۶: همه IPهای شبکه + کپی + انتخاب برای QR
                  for (final ip in st.ips)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: [
                        Expanded(
                          child: SelectableText('http://$ip:${st.port}',
                              style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: selectedIp == ip || st.ips.length == 1
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: selectedIp == ip || st.ips.length == 1
                                      ? null
                                      : Theme.of(context).hintColor)),
                        ),
                        IconButton(
                          tooltip: 'کپی آدرس',
                          icon: const Icon(Icons.copy, size: 17),
                          onPressed: () async {
                            await Clipboard.setData(
                                ClipboardData(text: 'http://$ip:${st.port}'));
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('کپی شد: http://$ip:${st.port}')));
                            }
                          },
                        ),
                        if (st.ips.length > 1)
                          Radio<String>(
                            value: ip,
                            groupValue: selectedIp ?? st.ips.firstOrNull,
                            onChanged: (v) => setState(() => selectedIp = v),
                          ),
                      ]),
                    ),
                  if (st.ips.isEmpty)
                    const SelectableText('http://<IP-سیستم>:3000 — شبکه‌ای پیدا نشد'),
                  if (st.ips.length > 1)
                    const Text('اگر گوشی به آدرس اول وصل نشد، IP دوم را انتخاب کنید '
                        '(مثلاً وقتی کارت شبکه مجازی/وات‌مارک فعال است).',
                        style: TextStyle(fontSize: 11.5, color: Colors.grey)),
                  const SizedBox(height: 6),
                  const Text('اگر آدرس در گوشی باز نشد: قانون فایروال هنگام شروع سرور '
                      'ثبت می‌شود؛ در نصب «همه کاربران» یک‌بار برنامه را با '
                      'اجازه مدیر اجرا کنید.',
                      style: TextStyle(fontSize: 11.5, color: Colors.grey)),
                  const SizedBox(height: 12),
                  // K-11 (v3.6.3) — کد جفت‌سازی با وضعیت زنده؛ متن قدیمی «هر بار
                  // شروع سرور نو می‌شود» نادرست بود — کد ۵ دقیقه اعتبار دارد،
                  // یک‌بارمصرف است و با این حال روی صفحه نو نمی‌شد
                  Row(children: [
                    const Text('کد جفت‌سازی:',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(width: 8),
                    if (st.running) _PairCodeChip(valid: st.codeValid, remainingSec: st.codeRemainingSec),
                    const Spacer(),
                    if (st.running)
                      OutlinedButton.icon(
                        onPressed: () =>
                            MobileLinkService.regeneratePairingCode('دکمه «کد تازه» — کد قبلی باطل شد'),
                        icon: const Icon(Icons.refresh, size: 17),
                        label: const Text('کد تازه', style: TextStyle(fontSize: 12.5)),
                      ),
                  ]),
                  SelectableText(
                    st.pairingCode.isEmpty ? '—' : st.pairingCode,
                    style: const TextStyle(
                        fontSize: 26,
                        letterSpacing: 6,
                        fontWeight: FontWeight.bold),
                  ),
                  // فاز ۳ (K-11) — QR جفت‌سازی روی دسکتاپ: گوشی با اسکن
                  // همین کد، آدرس PC و کد جفت‌سازی را یک‌جا می‌گیرد
                  if (st.running && st.pairingCode.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text('اسکن با گوشی — بدون تایپ:',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    // K-14 (v3.6.3) — دو QR مجزا با برچسب روشن؛ قبلاً یک QR با
                    // محتوای غیر-URL بود که با دوربین گوشی «آدرس اشتباه» می‌داد
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          QrBox(
                            // نسخه ۳ — بند ۶: QR با IP انتخاب‌شده (پیش‌فرض بهترین IP)
                            // فاز ۳ — بخش سوم: کلید عمومی سرور (جفت‌سازی امن)
                            data: 'JSH-PAIR:http://${selectedIp ?? st.lanIp}:${st.port}'
                                '|${st.pairingCode}|${st.pubB64}',
                            size: 130,
                          ),
                          const SizedBox(height: 4),
                          const Text(
                              'QR جفت‌سازی — فقط با دکمه «اسکن QR جفت‌سازی»\nداخل برنامه موبایل اسکن شود',
                              textAlign: TextAlign.start,
                              style: TextStyle(fontSize: 10.5, color: Colors.grey)),
                        ]),
                        const SizedBox(width: 20),
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          QrBox(
                            data: 'http://${selectedIp ?? st.lanIp}:${st.port}',
                            size: 110,
                          ),
                          const SizedBox(height: 4),
                          const Text(
                              'QR آدرس — با دوربین خود گوشی\n(باز شدن صفحه آزمایش شبکه در مرورگر)',
                              textAlign: TextAlign.start,
                              style: TextStyle(fontSize: 10.5, color: Colors.grey)),
                        ]),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // نسخه ۳ — بند ۲۶: سینک دستی از همین صفحه
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      OutlinedButton.icon(
                        onPressed: _syncNow,
                        icon: const Icon(Icons.sync, size: 17),
                        label: const Text('سینک با گوشی‌ها',
                            style: TextStyle(fontSize: 12.5)),
                      ),
                      const SizedBox(width: 8),
                      Flexible(child: Text(syncMsg,
                          style: const TextStyle(fontSize: 12))),
                    ]),
                    ValueListenableBuilder<SyncStatus>(
                      valueListenable: SyncService.status,
                      builder: (c, s, _) => Text(
                        'آخرین سینک: ${s.lastSync == null ? '—' : shamsiDateTime(s.lastSync!)}'
                        ' • در انتظار ارسال: ${toPersianDigits('${s.pendingCount}')}',
                        style: const TextStyle(fontSize: 11.5, color: Colors.grey),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('گوشی‌های جفت‌شده (${st.devices.length}):',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (st.devices.isEmpty)
                    const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('هنوز گوشی‌ای جفت نشده است',
                            style: TextStyle(color: Colors.grey))),
                  for (final d in st.devices)
                    ListTile(
                        dense: true,
                        leading: const Icon(Icons.smartphone),
                        title: Text(d)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text('رویدادها:', style: TextStyle(fontWeight: FontWeight.bold)),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (st.log.isEmpty)
                    const Text('—', style: TextStyle(color: Colors.grey)),
                  for (final l in st.log)
                    Text(l, style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ),
          Text('${AppInfo.appName} — نسخه ${AppInfo.version}',
              style: const TextStyle(color: Colors.grey, fontSize: 11)),
        ],
      ),
    );
  }
}

/// K-11 (v3.6.3) — چیپ وضعیت کد جفت‌سازی: شمارش معکوس اعتبار (۵ دقیقه) با
/// رنگ سبز/نارنجی؛ وقتی کد منقضی/مصرف‌شده است صریح می‌گوید «کد تازه بزنید»
/// تا کاربر دیگر در حلقه «جفت‌سازی نامعتبر» نماند.
class _PairCodeChip extends StatefulWidget {
  final bool valid;
  final int remainingSec;
  const _PairCodeChip({required this.valid, required this.remainingSec});

  @override
  State<_PairCodeChip> createState() => _PairCodeChipState();
}

class _PairCodeChipState extends State<_PairCodeChip> {
  late int _left = widget.remainingSec;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_left > 0) setState(() => _left--);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _PairCodeChip old) {
    super.didUpdateWidget(old);
    // کد نو صادر شد (چرخش خودکار/دکمه «کد تازه») — شمارش معکوس از نو
    if (widget.remainingSec > _left) _left = widget.remainingSec;
  }

  String get _mmss {
    final m = _left ~/ 60;
    final s = _left % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final ok = widget.valid && _left > 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: ok ? Colors.green.withValues(alpha: 0.12) : Colors.orange.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: ok ? Colors.green : Colors.orange, width: 0.8),
      ),
      child: Text(
        ok ? 'معتبر — $_mmss' : 'منقضی/مصرف‌شده — «کد تازه» را بزنید',
        style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.bold,
            color: ok ? Colors.green.shade700 : Colors.orange.shade800),
      ),
    );
  }
}
