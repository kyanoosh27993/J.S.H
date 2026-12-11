/// v3.8 (فاز ۲) — صفحه «مدیریت پنجره‌های باز» (منوی ۱ سایدبار، بند ب)
///
/// لیست پنجره‌های باز: کلیک = نمایش/فوکوس همان پنجره؛ بستن تکی؛
/// «بستن همه» یکجا — پنجره‌های ذخیره‌نشده قبل از بستن دیالوگ سه‌گزینه‌ای
/// می‌گیرند (بند ب).
library;

import 'package:flutter/material.dart';

import '../../core/theme/theme_config.dart';
import '../../shared/widgets/app_text.dart';
import 'window_host.dart';
import 'window_service.dart';

class OpenWindowsPage extends StatefulWidget {
  const OpenWindowsPage({super.key});
  @override
  State<OpenWindowsPage> createState() => _OpenWindowsPageState();
}

class _OpenWindowsPageState extends State<OpenWindowsPage> {
  @override
  void initState() {
    super.initState();
    WindowService.I.addListener(_onSvc);
  }

  @override
  void dispose() {
    WindowService.I.removeListener(_onSvc);
    super.dispose();
  }

  void _onSvc() {
    if (mounted) setState(() {});
  }

  Future<void> _closeWindow(String id) async {
    final svc = WindowService.I;
    final w = svc.byId(id);
    if (w == null) return;
    // دیالوگ dirty داخل _onClose قاب پنجره هم هست — اینجا همان منطق
    // (تست‌پذیر: مسیر یکسان showUnsavedCloseDialog)
    if (svc.byId(id) == null) return;
    if (!svc.closeIfClean(id)) {
      // فرم ذخیره‌نشده — دیالوگ سه‌گزینه‌ای
      final title = w.title;
      final decision = await showUnsavedCloseDialog(context, title);
      if (decision == WindowCloseDecision.canceled) return;
      if (decision == WindowCloseDecision.savedAndClosed) {
        final ok = await svc.saveDirty(id);
        if (!ok) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('ذخیره‌سازی فرم انجام نشد — پنجره باز ماند'),
              backgroundColor: Colors.orange,
            ));
          }
          return;
        }
      }
      svc.closeSilently(id);
    }
  }

  Future<void> _closeAll() async {
    final svc = WindowService.I;
    final dirty = svc.closeAllSilently();
    if (dirty.isEmpty) return;
    // پنجره‌های ذخیره‌نشده — از کاربر برای هرکدام تایید می‌گیریم؛ لغو =
    // توقف (بقیه باز می‌مانند)
    for (final w in svc.windows.toList()) {
      if (!svc.closeIfClean(w.id)) {
        final decision = await showUnsavedCloseDialog(context, w.title);
        if (decision == WindowCloseDecision.canceled) continue;
        if (decision == WindowCloseDecision.savedAndClosed) {
          final ok = await svc.saveDirty(w.id);
          if (!ok) continue; // ذخیره نشد — باز می‌ماند
        }
        svc.closeSilently(w.id);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = AppThemeScope.of(context);
    final p = cfg.palette;
    final svc = WindowService.I;
    final windows = svc.windows;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const AppText('مدیریت پنجره‌های باز',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          actions: [
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: FilledButton.tonalIcon(
                onPressed: windows.isEmpty ? null : _closeAll,
                icon: const Icon(Icons.close_fullscreen, size: 17),
                label: const Text('بستن همه پنجره‌ها'),
              ),
            ),
          ],
        ),
        body: windows.isEmpty
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.web_asset_off_rounded,
                        size: 54, color: p.textSecondary),
                    const SizedBox(height: 12),
                    AppText('هیچ پنجره‌ای باز نیست',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: p.textPrimary)),
                    const SizedBox(height: 6),
                    AppText(
                        'از منوی سایدبار هر بخش را باز کنید تا همزمان چند '
                        'پنجره کنار هم فعال باشند؛ لیستشان همین‌جا نمایش '
                        'داده می‌شود.',
                        style: TextStyle(
                            fontSize: 12.5,
                            height: 1.9,
                            color: p.textSecondary)),
                  ],
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.all(14),
                itemCount: windows.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (ctx, i) {
                  final w = windows[i];
                  final active = svc.isActive(w.id);
                  return Card(
                    elevation: active ? 4 : 1,
                    color:
                        active ? p.primary.withValues(alpha: 0.08) : p.surface,
                    child: ListTile(
                      leading: Icon(w.icon,
                          size: 24,
                          color: active ? p.primary : p.textSecondary),
                      title: AppText(w.title,
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight:
                                  active ? FontWeight.bold : FontWeight.w500,
                              color: p.textPrimary)),
                      subtitle: AppText(
                          active
                              ? 'پنجره فعال (روی بقیه)'
                              : svc.isMinimized(w.id)
                                  ? 'به‌حداقل رسیده — با «بازگرداندن» بالا می‌آید'
                                  : 'باز',
                          style:
                              TextStyle(fontSize: 11, color: p.textSecondary)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (svc.isMinimized(w.id))
                            FilledButton(
                              onPressed: () => svc.restore(w.id),
                              child: const Text('بازگرداندن',
                                  style: TextStyle(fontSize: 12)),
                            )
                          else
                            FilledButton.tonal(
                              onPressed: () => svc.focus(w.id),
                              child: const Text('نمایش',
                                  style: TextStyle(fontSize: 12)),
                            ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'بستن این پنجره',
                            icon: Icon(Icons.close, size: 19, color: p.danger),
                            onPressed: () => _closeWindow(w.id),
                          ),
                        ],
                      ),
                      // R6-UI-005 — restore: پنجره حداقل‌شده برمی‌گردد؛ فعال فوکوس می‌شود
                      onTap: () => svc.restore(w.id),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
