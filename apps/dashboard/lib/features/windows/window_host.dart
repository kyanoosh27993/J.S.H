/// v3.8 (فاز ۲) — قاب پنجره شناور داخل برنامه (بند ب: «مثل اکسپلورر
/// ویندوز ولی با تم‌های برنامه»)
///
/// هر پنجره: نوار عنوان (آیکن + عنوان + دکمه بستن) + بدنه (صفحه منو) +
/// دستگیره تغییر اندازه از گوشه پایین-چپ. جابجایی با درگ نوار عنوان؛
/// کلیک روی هرجای پنجره = فوکوس (جلو آمدن). بستن پنجره با فرم
/// ذخیره‌نشده → دیالوگ سه‌گزینه‌ای بند ب.
library;

import 'package:flutter/material.dart';

import '../../core/services/dirty_form_registry.dart';
import '../../core/theme/theme_config.dart';
import '../../shared/widgets/app_text.dart';
import 'window_service.dart';

/// دیالوگ سه‌گزینه‌ای بستن فرم ذخیره‌نشده (بند ب — عین متن گزارش):
/// «ذخیره‌سازی فرم فلان انجام نشده — بدون ذخیره می‌بندید؟ ذخیره می‌کنید؟
/// یا دستور بستن را لغو می‌کنید؟»
/// خروجی: closed | savedAndClosed | canceled
Future<WindowCloseDecision> showUnsavedCloseDialog(
    BuildContext context, String formTitle) async {
  final r = await showDialog<WindowCloseDecision>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded,
            color: Color(0xFFE6A100), size: 34),
        title: const Text('فرم ذخیره‌نشده', style: TextStyle(fontSize: 16)),
        content: Text(
          'ذخیره‌سازی فرم «$formTitle» انجام نشده است. چه کاری می‌خواهید انجام شود؟',
          style: const TextStyle(fontSize: 13, height: 1.9),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, WindowCloseDecision.canceled),
            child: const Text('لغو دستور بستن'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, WindowCloseDecision.closed),
            child: const Text('بدون ذخیره ببند'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.save, size: 16),
            onPressed: () =>
                Navigator.pop(ctx, WindowCloseDecision.savedAndClosed),
            label: const Text('ذخیره و بستن'),
          ),
        ],
      ),
    ),
  );
  return r ?? WindowCloseDecision.canceled;
}

/// بستن گارد‌دار پنجره — از WindowHost (دکمه بستن) و از شل (کلید F4
/// بند ۳ PKG-W4) استفاده می‌شود؛ فرم ذخیره‌نشده → دیالوگ سه‌گزینه‌ای.
Future<void> closeWindowGuarded(BuildContext context, String windowId) async {
  final w = WindowService.I.byId(windowId);
  if (w == null) return;
  if (DirtyFormRegistry.isDirty(w.id)) {
    final title = DirtyFormRegistry.dirtyTitle(w.id) ?? w.title;
    final decision = await showUnsavedCloseDialog(context, title);
    if (decision == WindowCloseDecision.canceled) return;
    if (decision == WindowCloseDecision.savedAndClosed) {
      final ok = await DirtyFormRegistry.save(w.id);
      if (!ok) {
        // ذخیره ناموفق (مثلاً فیلد اجباری خالی) — پنجره باز می‌ماند
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('ذخیره‌سازی فرم انجام نشد — پنجره باز ماند؛ '
                'خطاها را اصلاح و دوباره تلاش کنید'),
            backgroundColor: Colors.orange,
          ));
        }
        return;
      }
    }
  }
  WindowService.I.closeSilently(w.id);
}

/// یک پنجره شناور — [child] صفحه منو، [onClose] از سمت شل دیالوگ dirty را
/// هندل می‌کند و در صورت تایید WindowService را می‌بندد.
class WindowHost extends StatefulWidget {
  final AppWindow window;
  final Widget child;
  const WindowHost({super.key, required this.window, required this.child});
  @override
  State<WindowHost> createState() => _WindowHostState();
}

class _WindowHostState extends State<WindowHost> {
  late Offset _position;
  late Size _size;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _position = widget.window.position;
    _size = widget.window.size;
  }

  @override
  void didUpdateWidget(covariant WindowHost old) {
    super.didUpdateWidget(old);
    // هندسه فقط محلی تغییر می‌کند — سرویس منبع دیگر است؛ هم‌گامی یک‌طرفه
    if (old.window.id != widget.window.id) {
      _position = widget.window.position;
      _size = widget.window.size;
    }
  }

  void _onClose() async {
    await closeWindowGuarded(context, widget.window.id);
  }

  @override
  Widget build(BuildContext context) {
    final cfg = AppThemeScope.of(context);
    final p = cfg.palette;
    final active = WindowService.I.isActive(widget.window.id);

    return Positioned(
      left: _position.dx,
      top: _position.dy,
      width: _size.width,
      height: _size.height,
      child: Listener(
        // کلیک روی هرجای پنجره = فوکوس (pointer down، قبل از gestureها)
        onPointerDown: (_) {
          if (!active) WindowService.I.focus(widget.window.id);
        },
        child: Material(
          elevation: active ? 14 : 6,
          borderRadius: BorderRadius.circular(cfg.baseRadius * 1.1),
          color: p.surface,
          shadowColor: Colors.black.withValues(alpha: 0.45),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(cfg.baseRadius * 1.1),
            child: Column(
              children: [
                // ── نوار عنوان — درگ برای جابجایی ──
                GestureDetector(
                  onPanStart: (_) {
                    _dragging = true;
                    if (!active) WindowService.I.focus(widget.window.id);
                  },
                  onPanUpdate: (d) {
                    setState(() {
                      _position += d.delta;
                      _position = Offset(
                        _position.dx.clamp(-_size.width + 120,
                            MediaQuery.of(context).size.width - 60),
                        _position.dy
                            .clamp(0, MediaQuery.of(context).size.height - 80),
                      );
                    });
                    // R3-PERF-004 (4.0.1) — sync هر فریم حذف شد (notifyListeners
                    // سراسری در ۶۰fps)؛ هم‌گامی نهایی فقط در onPanEnd
                  },
                  onPanEnd: (_) {
                    _dragging = false;
                    WindowService.I.updateGeometry(widget.window.id,
                        position: _position, size: _size);
                  },
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: p.sidebarGradient),
                      border: Border(
                          bottom: BorderSide(
                              color: active
                                  ? p.primary.withValues(alpha: 0.85)
                                  : p.border,
                              width: active ? 2 : 1)),
                    ),
                    child: Row(children: [
                      Icon(widget.window.icon, size: 17, color: p.onPrimary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: AppText(widget.window.title,
                            style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                                color: p.onPrimary)),
                      ),
                      if (_dragging)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Icon(Icons.open_with,
                              size: 13, color: p.onPrimary),
                        ),
                      const SizedBox(width: 4),
                      // PKG-W4 (بند ۱) — مینی‌مایز واقعی: پنجره از لایه رندر
                      // حذف می‌شود و از مدیریت پنجره‌های باز برگردانده می‌شود
                      _titleBtn(Icons.remove, 'به‌حداقل رساندن پنجره', () {
                        WindowService.I.minimize(widget.window.id);
                      }),
                      const SizedBox(width: 2),
                      _titleBtn(Icons.close, 'بستن پنجره', _onClose,
                          hover: Colors.redAccent),
                    ]),
                  ),
                ),
                // ── بدنه — صفحه منو ──
                Expanded(child: widget.child),
                // ── دستگیره تغییر اندازه (گوشه پایین-چپ) ──
                Align(
                  alignment: Alignment.bottomLeft,
                  child: GestureDetector(
                    // PKG-W4 (بند ۴) — ریسایز پایین-چپ: قبلاً هر دو محور
                    // معکوس بودند (درگ پایین = کوتاه‌تر از بالا، درگ چپ =
                    // پهن‌تر به سمت راست). اکنون: درگ پایین = بلندتر به
                    // پایین؛ درگ چپ = پهن‌تر به سمت چپ با حرکت لبه چپ
                    // همراه دستگیره — دقیقاً مثل ویندوز.
                    onPanUpdate: (d) {
                      final oldW = _size.width;
                      final oldH = _size.height;
                      final newW = (oldW - d.delta.dx).clamp(420.0, 2400.0);
                      final newH = (oldH + d.delta.dy).clamp(280.0, 2000.0);
                      setState(() {
                        _size = Size(newW, newH);
                        _position = Offset(
                          (_position.dx - (newW - oldW)).clamp(
                              -_size.width + 120,
                              MediaQuery.of(context).size.width - 60),
                          _position.dy,
                        );
                      });
                    },
                    onPanEnd: (_) {
                      // R3-PERF-004 — هم‌گامی نهایی هندسه پس از ریسایز
                      WindowService.I.updateGeometry(widget.window.id,
                          position: _position, size: _size);
                    },
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: p.primary.withValues(alpha: 0.14),
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(8),
                        ),
                      ),
                      child: Icon(Icons.south_west_rounded,
                          size: 12, color: p.textSecondary),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _titleBtn(IconData i, String tip, VoidCallback onTap, {Color? hover}) {
    final p = AppThemeScope.of(context).palette;
    return Tooltip(
      message: tip,
      waitDuration: const Duration(milliseconds: 500),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        hoverColor: hover?.withValues(alpha: 0.25),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Icon(i, size: 15, color: p.onPrimary),
        ),
      ),
    );
  }
}
