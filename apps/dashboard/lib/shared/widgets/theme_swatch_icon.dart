/// پرامپت 3.3 فاز C — آیکن انتخاب تم از پالت واقعی همان تم (رفع ایراد G-1)
///
/// قبلاً در shell.dart نگاشت رنگ فقط ۳ حالت داشت و همه تم‌های دیگر از جمله
/// Glass Black به طلایی ثابت 0xD4A437 می‌افتند. این ویجت هیچ رنگ ثابتی
/// ندارد: هر سه لایه از `kPalettes[theme]` خوانده می‌شود —
/// حلقه بیرونی = زمینه تم (در تم‌های شیشه‌ای: گرادیان فیل توکن + حاشیه شیشه)،
/// دیسک میانی = primary، نقطه مرکزی = accent.
library;

import 'package:flutter/material.dart';

import '../../core/theme/glass_tokens.dart';
import '../../core/theme/theme_config.dart';

class ThemeSwatchIcon extends StatelessWidget {
  final ThemePreset preset;
  final double size;
  final bool active;

  const ThemeSwatchIcon(
    this.preset, {
    super.key,
    this.size = 16,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final pal = kPalettes[preset]!;
    final gt = GlassTokens.forPreset(preset);

    // حلقه بیرونی — در تم شیشه‌ای: گرادیان فیل واقعی روی زمینه + حاشیه توکن
    // تا سواچ شیشه‌ای از تم ماتِ هم‌خانواده جدا دیده شود
    final Decoration ring;
    if (gt.enabled) {
      ring = BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(gt.fillTop, pal.background),
            Color.alphaBlend(gt.fillBottom, pal.background),
          ],
        ),
        border: Border.all(color: gt.border, width: size * 0.08),
      );
    } else {
      ring = BoxDecoration(
        shape: BoxShape.circle,
        color: pal.background,
        border: Border.all(color: pal.border, width: size * 0.08),
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: ring,
      child: Center(
        child: Container(
          width: size * 0.62,
          height: size * 0.62,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: pal.primary,
          ),
          child: Center(
            child: Container(
              width: size * 0.26,
              height: size * 0.26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: pal.accent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
