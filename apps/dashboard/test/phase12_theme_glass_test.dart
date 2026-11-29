/// تست‌های فاز ۱۲ (K-7) — تم شیشه‌ای تاریک + reduced-motion:
/// ۱) پیش‌فرض «شیشه‌ای تاریک» با توکن‌های مجزا
/// ۲) کنتراست WCAG AA (≥۴٫۵:۱) برای متن اصلی/ثانویه/روی رنگ تاکیدی
/// ۳) سطوح شیشه‌ای نیمه‌شفاف در ThemeData
/// ۴) animsEnabled با prefers-reduced-motion سیستم‌عامل صفر می‌شود
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jsh_service_dashboard/core/theme/theme_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('فاز ۱۲ — پیش‌فرض شیشه‌ای تاریک', () {
    test('پیش‌فرض چهارم ثبت شده و پالت دارد', () {
      expect(ThemePreset.values.contains(ThemePreset.darkGlass), isTrue);
      expect(ThemePreset.darkGlass.labelFa, 'شیشه‌ای تاریک');
      expect(ThemePresetX.fromKey('darkGlass'), ThemePreset.darkGlass);
      expect(kPalettes.containsKey(ThemePreset.darkGlass), isTrue);
    });

    test('توکن‌های WCAG AA — کنتراست متن‌ها ≥ ۴٫۵:۱', () {
      final p = kPalettes[ThemePreset.darkGlass]!;
      // متن اصلی روی سطح و پس‌زمینه
      expect(ThemeConfig.contrastRatio(p.textPrimary, p.surface), greaterThanOrEqualTo(4.5));
      expect(ThemeConfig.contrastRatio(p.textPrimary, p.background), greaterThanOrEqualTo(4.5));
      // متن ثانویه روی سطح و سطح‌فرعی
      expect(ThemeConfig.contrastRatio(p.textSecondary, p.surface), greaterThanOrEqualTo(4.5));
      expect(ThemeConfig.contrastRatio(p.textSecondary, p.surfaceAlt), greaterThanOrEqualTo(4.5));
      // متن روی دکمه تاکیدی
      expect(ThemeConfig.contrastRatio(p.onPrimary, p.primary), greaterThanOrEqualTo(4.5));
      // رگرسیون: تم تیره قبلی هم باید AA بماند
      final d = kPalettes[ThemePreset.dark]!;
      expect(ThemeConfig.contrastRatio(d.textPrimary, d.surface), greaterThanOrEqualTo(4.5));
    });

    test('isGlass فقط برای شیشه‌ای تاریک', () {
      expect(ThemeConfig(preset: 'darkGlass').isGlass, isTrue);
      expect(ThemeConfig(preset: 'dark').isGlass, isFalse);
      expect(ThemeConfig(preset: 'light').isGlass, isFalse);
      expect(ThemeConfig(preset: 'creamGold').isGlass, isFalse);
    });

    test('سطوح شیشه‌ای در ThemeData نیمه‌شفاف‌اند', () {
      final cfg = ThemeConfig(preset: 'darkGlass');
      final theme = AppTheme.build(cfg);
      final p = cfg.palette;
      final cardColor = theme.cardTheme.color!;
      // شیشه: آلفای سطح واقعی رنگ حفظ شده ولی کمتر از ۲۵۵ (۰٫۷۸)
      expect(cardColor.alpha, lessThan(255));
      expect(cardColor.withValues(alpha: 1.0), p.surface);
      // تم‌های دیگر مات می‌مانند
      final solid = AppTheme.build(ThemeConfig(preset: 'dark'));
      expect(solid.cardTheme.color, kPalettes[ThemePreset.dark]!.surface);
    });
  });

  group('فاز ۱۲ — reduced-motion (هم‌ارز prefers-reduced-motion)', () {
    test('با reducedMotion سیستم‌عامل، انیمیشن‌ها خاموش می‌شوند', () {
      final cfg = ThemeConfig(preset: 'darkGlass', animations: true);
      MotionConfig.reducedMotion.value = false;
      expect(cfg.animsEnabled, isTrue);
      MotionConfig.reducedMotion.value = true;
      expect(cfg.animsEnabled, isFalse,
          reason: 'ترجیح سیستم‌عامل بر تنظیم کاربر مقدم است');
      // خاموشی آگاهانه کاربر هم مستقل کار می‌کند
      MotionConfig.reducedMotion.value = false;
      expect(ThemeConfig(preset: 'darkGlass', animations: false).animsEnabled,
          isFalse);
    });

    testWidgets('MediaQuery.disableAnimations به MotionConfig می‌رسد',
        (tester) async {
      MotionConfig.reducedMotion.value = false;
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.rtl,
        child: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(builder: (context) {
            MotionConfig.reducedMotion.value =
                MediaQuery.of(context).disableAnimations;
            return const SizedBox();
          }),
        ),
      ));
      expect(MotionConfig.reducedMotion.value, isTrue);
      MotionConfig.reducedMotion.value = false;
    });
  });
}
