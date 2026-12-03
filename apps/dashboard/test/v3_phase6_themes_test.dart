/// فاز ۶ Commercial 3.0 — گارد چهار تم استاندارد پرامپت:
/// Glass Black (شیشه‌ای تاریک) + Glass Light (شیشه‌ای روشن) + Dark/Light استاندارد
/// + انیمیشن با reduced-motion و توکن‌های کنتراست AA
library;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jsh_service_dashboard/core/theme/theme_config.dart';

void main() {
  test('۱ — شش پیش‌فرض تم ثبت‌شده (پرامپت 3.1 §۳)', () {
    expect(ThemePreset.values.length, 6);
    expect(kPalettes.length, 6);
    for (final t in ThemePreset.values) {
      expect(kPalettes.containsKey(t), isTrue, reason: '${t.key} بی‌پالت');
    }
  });

  test('۲ — شیشه‌ای‌ها: هر دو isGlass؛ استانداردها نه', () {
    expect(ThemeConfig(preset: 'darkGlass').isGlass, isTrue);
    expect(ThemeConfig(preset: 'glassLight').isGlass, isTrue);
    expect(ThemeConfig(preset: 'dark').isGlass, isFalse);
    expect(ThemeConfig(preset: 'light').isGlass, isFalse);
  });

  test('۳ — کنتراست AA متن اصلی روی پس‌زمینه همه تم‌ها (≥۴٫۵)', () {
    for (final t in ThemePreset.values) {
      final p = kPalettes[t]!;
      final r = ThemeConfig.contrastRatio(p.textPrimary, p.background);
      expect(r, greaterThanOrEqualTo(4.5), reason: '${t.key}: $r');
    }
  });

  test('۴ — رفت‌وبرگشت کلید تم و شخصی‌سازی', () {
    for (final t in ThemePreset.values) {
      expect(ThemePresetX.fromKey(t.key), t);
    }
    final cfg = ThemeConfig(preset: 'glassLight', accentHex: 'FF5500');
    expect(cfg.palette.primary, const Color(0xFFFF5500));
  });

  test('۵ — انیمیشن: reduced-motion خاموش می‌کند', () {
    final cfg = ThemeConfig();
    MotionConfig.reducedMotion.value = false;
    expect(cfg.animsEnabled, isTrue);
    MotionConfig.reducedMotion.value = true;
    expect(cfg.animsEnabled, isFalse, reason: 'قاعده Reduced Motion');
    MotionConfig.reducedMotion.value = false;
    expect(ThemeConfig(animations: false).animsEnabled, isFalse);
  });
}
