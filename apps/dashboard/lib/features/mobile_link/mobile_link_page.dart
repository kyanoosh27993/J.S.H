/// صفحه «اتصال موبایل» (v0.12.4) — سرور لوکال پورت 3000، آدرس شبکه، کد جفت‌سازی
/// و فهرست گوشی‌های متصل. فقط روی دسکتاپ معنا دارد.
library;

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

  @override
  void initState() {
    super.initState();
    MobileLinkService.state.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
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
            'گوشی را به همان Wi-Fi وصل کنید، در برنامه موبایل این آدرس را وارد و '
            'کد جفت‌سازی را بزنید؛ از این پس ورود گوشی فقط با اتصال به این شبکه '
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
                  const Text('کد جفت‌سازی (هر بار شروع سرور نو می‌شود):',
                      style: TextStyle(fontWeight: FontWeight.bold)),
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
                    QrBox(
                      // نسخه ۳ — بند ۶: QR با IP انتخاب‌شده (پیش‌فرض بهترین IP)
                      // فاز ۳ — بخش سوم: کلید عمومی سرور (جفت‌سازی امن)
                      data: 'JSH-PAIR:http://${selectedIp ?? st.lanIp}:${st.port}'
                          '|${st.pairingCode}|${st.pubB64}',
                      size: 130,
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
