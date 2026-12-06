/// پرامپت 3.1 §۱۳ + پرامپت 3.3 فاز B — دیالوگ شیشه‌ای اختصاصی
/// ClipRRect + BackdropFilter + DecoratedBox از GlassTokens؛
/// در تم غیرشیشه‌ای یا با `glassOnDialogs` خاموش، دیالوگ ماتِ استاندارد.
///
/// پرامپت 3.3 — فیل دیالوگ حدود ۰٫۲۲ آلفای بیشتر می‌گیرد تا متن روی هر
/// پس‌زمینه‌ای تضمین‌شده خوانا بماند (دیالوگ = مهم‌ترین سطح تمرکز)؛
/// کیفیت خاموش = دیالوگ مات بدون هیچ BackdropFilter ای.
library;

import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme/glass_tokens.dart';
import '../../core/theme/theme_config.dart';

Future<T?> showGlassDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final tokens = Theme.of(context).extension<GlassTokens>();
  final cfg = AppThemeScope.of(context);
  final glassActive = tokens != null &&
      tokens.enabled &&
      cfg.glassOnDialogs; // پرامپت 3.3 — کلید کاربر
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      // هیچ تم سطحی‌ای قربانی نمی‌شود: در تم مات، DialogTheme پیش‌فرض
      child: _GlassDialogShell(glassActive: glassActive, child: builder(ctx)),
    ),
  );
}

class _GlassDialogShell extends StatelessWidget {
  final Widget child;
  final bool glassActive;
  const _GlassDialogShell({
    required this.child,
    required this.glassActive,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GlassTokens>();
    final glass = glassActive && tokens != null && tokens.enabled;

    if (!glassActive || tokens == null || !tokens.enabled) {
      // تم استاندارد یا کلید خاموش: دیالوگ با تم خود برنامه (DialogTheme)
      return Dialog(child: child);
    }
    assert(glass);

    final sigma = tokens.blurSigma.clamp(0.0, 20.0);
    if (sigma <= 0) {
      // کیفیت خاموش — ماتِ آگاهانه: بدون BackdropFilter، فیل تقریباً توپ
      return Dialog(
        backgroundColor: Color.alphaBlend(
            tokens.fillTop.withValues(
                alpha: (tokens.fillTop.a + 0.22).clamp(0.0, 0.98)),
            tokens.fillBottom),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.radius * 0.9)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: child,
        ),
      );
    }
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(tokens.radius * 0.9),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  tokens.fillTop
                      .withValues(alpha: (tokens.fillTop.a + 0.22).clamp(0.0, 0.98)),
                  tokens.fillBottom
                      .withValues(alpha: (tokens.fillBottom.a + 0.22).clamp(0.0, 0.98)),
                ],
              ),
              borderRadius:
                  BorderRadius.circular(tokens.radius * 0.9),
              border: Border.all(
                  color: tokens.border
                      .withValues(alpha: (tokens.border.a + 0.15).clamp(0.0, 1.0)),
                  width: tokens.borderWidth),
              boxShadow: [
                BoxShadow(
                  color: tokens.shadow,
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
