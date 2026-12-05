/// فاز E (پرامپت 3.1 §۶) + پرامپت 3.3 فاز B — سطح شیشه‌ای واقعی
///
/// پرامپت 3.3 — معماری رندر بر پایه مشورت عملکردی (سقف ۳-۵ لایه بلور روی
/// رم ۴ گیگ — قاعده ۱۱):
/// - **کارت‌ها (`blur:false` پیش‌فرض):** گرادیان نیم‌شفاف + حاشیه + بازتاب
///   بدون BackdropFilter — شیشه از راه شفافیت روی پس‌زمینه زنده دیده می‌شود.
/// - **بلور واقعی فقط دو لایه:** سایدبار و دیالوگ با `blur:true`.
/// - **کیفیت خاموش = ماتِ آگاهانه:** هیچ BackdropFilter ای (حتی identity)
///   ساخته نمی‌شود؛ فیل تثبیت‌شده + حاشیه پررنگ‌تر + بازتاب نصف.
library;

import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme/glass_tokens.dart';

class GlassSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadiusGeometry? borderRadius;
  final double? blurSigma;
  final bool forceGlass;
  final double? radius;

  /// پرامپت 3.3 — بلور واقعی پشت سطح؛ فقط سایدبار و دیالوگ true می‌دهند.
  /// کارت‌های محتوا همیشه false (پیش‌فرض) تا تعداد لایه‌های BackdropFilter
  /// روی سخت‌افزار ضعیف منفجر نشود.
  final bool blur;

  const GlassSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius,
    this.blurSigma,
    this.forceGlass = false,
    this.radius,
    this.blur = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = theme.extension<GlassTokens>();

    if (tokens == null) {
      return Padding(
        padding: padding,
        child: child,
      );
    }

    final glassEnabled = tokens.enabled || forceGlass;

    final r = radius ?? tokens.radius;
    final shape = borderRadius ?? BorderRadius.circular(r);

    final sigma = (blurSigma ?? tokens.blurSigma).clamp(0.0, 24.0);

    // پرامپت 3.3 — حالت مات (کیفیت خاموش): فیل تثبیت‌شده + حاشیه پررنگ‌تر؛
    // بازتاب نصف — سطح عمداً مات به نظر می‌رسد نه نیمه‌شکسته
    final matte = glassEnabled && sigma <= 0;
    var effective = tokens;
    if (matte) {
      Color boostAlpha(Color c, double add) =>
          c.withValues(alpha: (c.a + add).clamp(0.0, 0.98));
      effective = tokens.copyWith(
        fillTop: boostAlpha(tokens.fillTop, 0.26),
        fillBottom: boostAlpha(tokens.fillBottom, 0.26),
        border: boostAlpha(tokens.border, 0.20),
      );
    }
    final overlayScale = matte ? 0.5 : 1.0;

    final decoration = BoxDecoration(
      borderRadius: shape,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          effective.fillTop,
          effective.fillBottom,
        ],
      ),
      border: Border.all(
        color: effective.border,
        width: effective.borderWidth,
      ),
      boxShadow: [
        if (glassEnabled)
          BoxShadow(
            color: effective.shadow,
            blurRadius: 24,
            spreadRadius: 0,
            offset: const Offset(0, 9),
          ),
      ],
    );

    // سطح بدون شیشه (تم‌های مات) یا ماتِ آگاهانه یا کارت بدون بلور:
    // هیچ BackdropFilter ای در درخت نیست
    if (!glassEnabled || !blur || sigma <= 0) {
      return DecoratedBox(
        decoration: decoration,
        child: Stack(
          children: [
            if (glassEnabled)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: shape,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        // پرامپت 3.3 — بازتاب توکن‌محور: آلفای لایه از خودِ
                        // توکن هر تم (نه ثابت) تا متن هیچ‌گاه درهم نریزد
                        colors: [
                          effective.highlight.withValues(
                              alpha: effective.highlight.a * 0.4 * overlayScale),
                          Colors.transparent,
                          effective.accentGlow.withValues(
                              alpha: effective.accentGlow.a * 0.3 * overlayScale),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: padding,
              child: child,
            ),
          ],
        ),
      );
    }

    // بلور واقعی — فقط سایدبار و دیالوگ به اینجا می‌رسند
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: sigma,
          ),
          blendMode: BlendMode.srcOver,
          child: DecoratedBox(
            decoration: decoration,
            child: Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: shape,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            effective.highlight.withValues(
                                alpha: effective.highlight.a * 0.4 * overlayScale),
                            Colors.transparent,
                            effective.accentGlow.withValues(
                                alpha: effective.accentGlow.a * 0.3 * overlayScale),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: padding,
                  child: child,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
