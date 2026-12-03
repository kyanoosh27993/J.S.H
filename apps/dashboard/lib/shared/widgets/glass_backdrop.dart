/// فاز E (پرامپت 3.1 §۷) — پس‌زمینه انباشته برای دیده‌شدن Blur
/// حباب‌های رنگی محو زیر محتوا؛ فقط تم‌های شیشه‌ای فعال می‌شوند.
/// رنگ‌ها از توکن‌ها (accentGlow/highlight) + گرادیان زمینه هر روشنایی.
library;

import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme/glass_tokens.dart';
import '../../core/theme/theme_config.dart';

class GlassBackdrop extends StatelessWidget {
  final Widget child;

  const GlassBackdrop({
    super.key,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GlassTokens>();
    final cfg = AppThemeScope.of(context);

    if (tokens == null || !tokens.enabled) {
      return child;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    // پرامپت §۷: Glass White آبی/سفید؛ Glass Black سرمه‌ای/فیروزه‌ای؛
    // Royal Glass کرم/سفید/نور طلایی — رنگ از پالت تم واقعی
    final royal = cfg.presetEnum == ThemePreset.royalGlass;
    final colors = royal
        ? const [
            Color(0xFFFBF6E9),
            Color(0xFFFDFBF3),
            Color(0xFFFFFAF0),
          ]
        : isDark
            ? const [
                Color(0xFF080D18),
                Color(0xFF14223A),
                Color(0xFF0B1527),
              ]
            : const [
                Color(0xFFEAF1FC),
                Color(0xFFDCE8F7),
                Color(0xFFF9FBFF),
              ];

    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ),
          ),
        ),

        // حباب تاکیدی بالا — با بلور تصویری
        Positioned(
          top: -90,
          right: -70,
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(
              sigmaX: 48,
              sigmaY: 48,
            ),
            child: Container(
              width: 280,
              height: 280,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: royal ? tokens.accentGlow : tokens.accentGlow,
              ),
            ),
          ),
        ),

        // حباب نور پایین
        Positioned(
          bottom: -100,
          left: -70,
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(
              sigmaX: 55,
              sigmaY: 55,
            ),
            child: Container(
              width: 320,
              height: 320,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tokens.highlight.withValues(alpha: 0.18),
              ),
            ),
          ),
        ),

        child,
      ],
    );
  }
}
