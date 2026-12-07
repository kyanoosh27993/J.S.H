/// پرامپت 3.4 فاز C — ویجت‌های حرکت برنامه (سند MOTION_SYSTEM_34 §۴)
/// قرارداد طلایی: هر ویجت وقتی کلیدش خاموش است «return child» می‌کند —
/// نه MouseRegion، نه Listener، نه لایه اضافه (هزینه صفر واقعی).
/// همه حرکت‌ها event-محور و یک‌بار؛ هیچ انیمیشن بی‌پایانی اینجا نیست؛
/// هیچ BackdropFilter/ShaderMask جدیدی ساخته نمی‌شود (قاعده ۱۱).
library;

import 'package:flutter/material.dart';

import '../../core/theme/motion_tokens.dart';
import '../../core/theme/theme_config.dart';

/// توکن‌های حرکت از تم — با پیش‌فرض امن اگر تم تازه ساخته شده باشد
MotionTokens motionOf(BuildContext context) {
  final t = Theme.of(context).extension<MotionTokens>();
  if (t != null) return t;
  return MotionTokens.forConfig(AppThemeScope.of(context));
}

/// ═══ تأکید hover — سایدبار/تب/کارت/فیلد/نمودار ═══
/// افکت: مرز رنگ‌اصلی + نور BoxShadow تم‌آگاه (خارج از ناحیه متن —
/// کنتراست متن دست‌نخورده) + شیفت افقی ظریف ۲px (RTL-آگاه، paint-only).
class MotionHover extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final Duration duration;
  final BorderRadius? radius;

  const MotionHover({
    super.key,
    required this.child,
    required this.enabled,
    this.duration = const Duration(milliseconds: 150),
    this.radius,
  });

  @override
  State<MotionHover> createState() => _MotionHoverState();
}

class _MotionHoverState extends State<MotionHover> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final cfg = AppThemeScope.of(context);
    final tokens = motionOf(context);
    final p = cfg.palette;
    final ms = widget.duration.inMilliseconds;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final shift = tokens.hoverShiftDx * (rtl ? -1.0 : 1.0);
    final glowOn = cfg.lightingEnabled;
    final accent = p.primary;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: TweenAnimationBuilder<Offset>(
        // K-15 (v3.6.3) — شیفت پیکسلی واقعی. قبلاً AnimatedSlide بود که آفست
        // را «کسری» (ضربدر اندازه فرزند) تفسیر می‌کند؛ با hoverShiftDx=۲ کاشی
        // هاورشده ~۲ برابر عرض خودش (~۴۰۸px) به کنار می‌پرید — همان باگ صاحب
        // برنامه: «منو از زیر موس غیب می‌شود و زیر فرم‌ها محو می‌شود».
        // Transform.translate پیکسل است، paint-only و بدون تغییر layout.
        tween: Tween(end: _hovered ? Offset(shift, 0) : Offset.zero),
        duration: widget.duration,
        curve: tokens.hoverCurve,
        builder: (c, off, child) =>
            Transform.translate(offset: off, child: child),
        child: Stack(
          children: [
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedContainer(
                  duration: widget.duration,
                  curve: tokens.hoverCurve,
                  decoration: BoxDecoration(
                    borderRadius:
                        widget.radius ?? BorderRadius.circular(10),
                    border: Border.all(
                      color: accent.withValues(
                          alpha: _hovered ? 0.45 : 0),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: tokens.glowColor.withValues(
                            alpha: _hovered && glowOn
                                ? tokens.glowAlphaHover
                                : 0),
                        blurRadius: _hovered ? tokens.glowBlur : 0,
                        spreadRadius: _hovered ? tokens.glowSpread : 0,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// ═══ انیمه فشار دکمه ═══
/// scale 0.97 لحظه فشار (۶۰ms فرورفتن، ۱۲۰ms بازگشت) — استاندارد و ارزان؛
/// خاموش = رفتار GestureDetector سابق بدون هیچ لایه اضافه.
class MotionPress extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final VoidCallback? onTap;

  const MotionPress({
    super.key,
    required this.child,
    required this.enabled,
    this.onTap,
  });

  @override
  State<MotionPress> createState() => _MotionPressState();
}

class _MotionPressState extends State<MotionPress> {
  bool _pressed = false;

  void _down(_) => setState(() => _pressed = true);
  void _up(_) => setState(() => _pressed = false);

  @override
  Widget build(BuildContext context) {
    final body = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: widget.child,
    );
    if (!widget.enabled) return body;
    final tokens = motionOf(context);
    return Listener(
      onPointerDown: _down,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: AnimatedScale(
        scale: _pressed ? tokens.pressScale : 1.0,
        duration: Duration(
            milliseconds: _pressed ? tokens.pressInMs : tokens.pressOutMs),
        curve: tokens.pressCurve,
        child: body,
      ),
    );
  }
}

/// ═══ ورود پله‌ای اجزای جدید ═══
/// fade + شیفت از پایین ۱۲px؛ پله ۴۵ms؛ سقف ۶ پله (بعدی‌ها گروهی)؛
/// یک‌بار اجرا هنگام ساخته شدن عنصر — برای هر ورود جدید instance تازه بدهید.
class MotionEntrance extends StatelessWidget {
  final Widget child;
  final bool enabled;
  final int step;

  const MotionEntrance({
    super.key,
    required this.child,
    required this.enabled,
    this.step = 0,
  });

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final tokens = motionOf(context);
    final delay = (step < tokens.entranceMaxSteps
            ? step
            : tokens.entranceMaxSteps - 1) *
        tokens.staggerMs;
    final total = tokens.entranceMs + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(
          delay / total, 1.0, curve: tokens.hoverCurve),
      child: child,
      builder: (_, t, child) => FadeTransition(
        // یک‌بار و گذرا — هزینه ذخیره‌لایه فقط ۲۴۰ms اول (توجیه در سند §۵)
        opacity: AlwaysStoppedAnimation(t),
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 12),
          child: child,
        ),
      ),
    );
  }
}

/// ═══ fade محتوا هنگام تعویض بخش ═══
/// sectionKey را به‌ازای هر بخش تازه بدهید (ValueKey) تا انیمیشن از نو اجرا شود.
class MotionSectionFade extends StatelessWidget {
  final Widget child;
  final bool enabled;
  final Object sectionKey;

  const MotionSectionFade({
    super.key,
    required this.child,
    required this.enabled,
    required this.sectionKey,
  });

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final tokens = motionOf(context);
    return KeyedSubtree(
      key: ValueKey(sectionKey),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: tokens.sectionFadeMs),
        curve: tokens.hoverCurve,
        child: child,
        builder: (_, t, child) => FadeTransition(
          opacity: AlwaysStoppedAnimation(t),
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 8),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// ═══ گذار باز شدن صفحه ═══
/// fade ۲۲۰ms + لغزش ظریف ~۱۶px در جهت RTL-آگاه؛ خاموش = فوری (بدون هیچ
/// لایه انیمیشن). در AppTheme.build به pageTransitionsTheme ثبت می‌شود.
class MotionPageTransitionsBuilder extends PageTransitionsBuilder {
  const MotionPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final cfg = AppThemeScope.of(context);
    if (!cfg.transitionsEnabled) return child;
    final tokens = motionOf(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final frac = (tokens.pageShiftDx / 800).clamp(0.01, 0.04);
    return FadeTransition(
      opacity: CurvedAnimation(
          parent: animation,
          curve: const Interval(0, 0.6, curve: Curves.easeOut)),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset(rtl ? -frac : frac, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(
            parent: animation,
            curve: Interval(0, 0.7, curve: tokens.hoverCurve))),
        child: child,
      ),
    );
  }
}
