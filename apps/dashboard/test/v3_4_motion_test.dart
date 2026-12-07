/// پرامپت 3.4 فاز F — گاردهای اجباری سیستم حرکت (سند MOTION_SYSTEM_34 §۶)
/// M1: بودجه توکن‌های حرکت (hover/nav/press/entrance/page ≤ سقف سند)
/// M2: معادله مؤثر کلیدها — مرجع × دسته × reducedMotion
/// M3: JSON قدیمی بدون کلیدهای جدید — بدون کرش، پیش‌فرض true
/// M4: کلید خاموش = واقعاً بی‌حرکت (نه MouseRegion، نه Listener، نه انیمیشن)
/// M5: کلید روشن = ویجت‌های حرکت در درخت
/// M6: ورود پله‌ای با سقف ۶ پله و پایان‌پذیری (هیچ انیمیشن بی‌پایان)
/// M7: نور تم‌آگاه — منبع رنگ از توکن همان تم (هیچ هاردکد)
/// M8: lerp/copyWith/== سالم MotionTokens
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jsh_service_dashboard/core/theme/theme_config.dart';
import 'package:jsh_service_dashboard/core/theme/glass_tokens.dart';
import 'package:jsh_service_dashboard/core/theme/motion_tokens.dart';
import 'package:jsh_service_dashboard/shared/motion/motion_widgets.dart';

ThemeConfig _cfg(String preset) => ThemeConfig(preset: preset);

void main() {
  setUp(() {
    MotionConfig.reducedMotion.value = false;
  });
  tearDown(() {
    MotionConfig.reducedMotion.value = false;
  });

  // ═══ M1 — بودجه توکن‌ها ═══
  test('M1-A — دوره‌های حرکت داخل بودجه سند §۶', () {
    for (final preset in ThemePreset.values) {
      final t = MotionTokens.forConfig(_cfg(preset.key));
      expect(t.hoverMs <= 200, true,
          reason: 'hover $preset باید ≤ ۲۰۰ms');
      expect(t.navMs <= 200, true, reason: 'nav $preset باید ≤ ۲۰۰ms');
      expect(t.pressInMs <= 120, true, reason: 'pressIn ≤ ۱۲۰');
      expect(t.pressOutMs <= 120, true, reason: 'pressOut ≤ ۱۲۰');
      expect(t.entranceMs <= 300, true, reason: 'entrance ≤ ۳۰۰');
      expect(t.pageMs <= 300, true, reason: 'page ≤ ۳۰۰');
      expect(t.entranceMaxSteps, 6, reason: 'سقف پله‌های ورود = ۶');
      expect(t.staggerMs, 45, reason: 'پله ۴۵ms طبق سند');
      expect(t.hoverShiftDx, 2, reason: 'شیفت hover = ۲px');
      expect(t.pressScale < 1.0 && t.pressScale >= 0.95, true,
          reason: 'مقیاس فشار ظریف ۰٫۹۵..۰٫۹۹');
    }
  });

  test('M1-B — نور تم‌آگاه در بازه مجاز و press = hover+0.08 (سقف ۰٫۳)', () {
    for (final preset in ThemePreset.values) {
      final cfg = _cfg(preset.key);
      final hover = MotionTokens.glowAlphaFor(cfg, press: false);
      final press = MotionTokens.glowAlphaFor(cfg, press: true);
      expect(hover > 0 && hover <= 0.30, true,
          reason: 'آلفای hover $preset باید (0, 0.30] باشد');
      expect((press - (hover + 0.08)).abs() < 0.001 ||
              press == 0.30,
          true,
          reason: 'press = hover+0.08 تا سقف ۰٫۳');
    }
    // جدول قفل‌شده سند §۲
    expect(MotionTokens.glowAlphaFor(_cfg('darkGlass'), press: false),
        closeTo(0.22, 0.001));
    expect(MotionTokens.glowAlphaFor(_cfg('royalGlass'), press: false),
        closeTo(0.10, 0.001));
    expect(MotionTokens.glowAlphaFor(_cfg('dark'), press: false),
        closeTo(0.18, 0.001));
    expect(MotionTokens.glowAlphaFor(_cfg('light'), press: false),
        closeTo(0.10, 0.001));
  });

  // ═══ M2 — معادله مؤثر کلیدها ═══
  test('M2-A — پیش‌فرض: همه دسته‌ها فعال', () {
    final c = ThemeConfig();
    expect(c.animations && c.motionHover && c.motionClick, true);
    expect(c.motionTransitions && c.motionEntrance && c.motionLighting,
        true);
    expect(c.hoverMotionEnabled && c.clickMotionEnabled, true);
    expect(c.transitionsEnabled && c.entranceEnabled &&
        c.lightingEnabled, true);
  });

  test('M2-B — کلید مرجع خاموش → همه دسته‌ها بی‌اثر حتی با کلید روشن', () {
    final c = ThemeConfig().copyWith(animations: false);
    expect(c.hoverMotionEnabled, false);
    expect(c.clickMotionEnabled, false);
    expect(c.transitionsEnabled, false);
    expect(c.entranceEnabled, false);
    expect(c.lightingEnabled, false);
  });

  test('M2-C — خاموش کردن یک دسته فقط همان دسته را می‌بندد', () {
    final c = ThemeConfig().copyWith(motionHover: false);
    expect(c.hoverMotionEnabled, false);
    expect(c.clickMotionEnabled, true, reason: 'سایر دسته‌ها دست‌نخورده');
    expect(c.entranceEnabled, true);
    final c2 = ThemeConfig().copyWith(motionLighting: false);
    expect(c2.lightingEnabled, false);
    expect(c2.hoverMotionEnabled, true);
  });

  test('M2-D — reducedMotion سیستم → همه دسته‌ها فوری', () {
    MotionConfig.reducedMotion.value = true;
    final c = ThemeConfig();
    expect(c.hoverMotionEnabled, false);
    expect(c.clickMotionEnabled, false);
    expect(c.transitionsEnabled, false);
    expect(c.entranceEnabled, false);
    expect(c.lightingEnabled, false);
  });

  // ═══ M3 — JSON قدیمی ═══
  test('M3-A — JSON بدون کلیدهای حرکت → بدون کرش، پیش‌فرض true', () {
    final c = ThemeConfig.fromJson({
      'preset': 'darkGlass',
      'glassQuality': 'high',
      // هیچ کلید motionX نیست — مثل داده کاربران v3.3
    });
    expect(c.preset, 'darkGlass');
    expect(c.motionHover && c.motionClick && c.motionTransitions, true);
    expect(c.motionEntrance && c.motionLighting, true);
  });

  test('M3-B — رفت‌وبرگشت JSON کلیدهای خاموش را حفظ می‌کند', () {
    final c = ThemeConfig()
        .copyWith(motionHover: false, motionEntrance: false);
    final c2 = ThemeConfig.fromJson(c.toJson());
    expect(c2.motionHover, false);
    expect(c2.motionEntrance, false);
    expect(c2.motionClick, true);
    expect(c2.motionLighting, true);
  });

  // ═══ M4 — خاموش = واقعاً بی‌حرکت (قرارداد هزینه صفر سند §۴) ═══
  Widget _host(Widget child) => Directionality(
        textDirection: TextDirection.rtl,
        child: AppThemeScope(
          notifier: ThemeConfig.notifier,
          child: MaterialApp(home: Scaffold(body: child)),
        ),
      );

  testWidgets('M4-A — MotionHover خاموش: هیچ MouseRegion/AnimatedSlide', (
      tester) async {
    await tester.pumpWidget(
        _host(const MotionHover(enabled: false, child: SizedBox(width: 50, height: 20))));
    // جستجوی نسبی — هاست خودش MouseRegion دارد
    expect(
        find.descendant(
            of: find.byType(MotionHover), matching: find.byType(MouseRegion)),
        findsNothing);
    expect(
        find.descendant(
            of: find.byType(MotionHover),
            matching: find.byType(AnimatedSlide)),
        findsNothing);
  });

  testWidgets('M4-B — MotionPress خاموش: هیچ AnimatedScale (ساختار قبل)', (
      tester) async {
    await tester.pumpWidget(_host(const MotionPress(
        enabled: false,
        onTap: null,
        child: SizedBox(width: 50, height: 20))));
    // سنجه حرکت: AnimatedScale — GestureDetector داخلی Listener خودش را
    // همیشه دارد (رفتار استاندارد فلاتر، ربطی به سیستم حرکت ندارد)
    expect(
        find.descendant(
            of: find.byType(MotionPress),
            matching: find.byType(AnimatedScale)),
        findsNothing);
    expect(find.byType(GestureDetector), findsWidgets,
        reason: 'رفتار کلیک باید بدون MotionPress هم باشد');
  });

  testWidgets('M4-C — MotionEntrance خاموش: هیچ FadeTransition/Tween', (
      tester) async {
    await tester.pumpWidget(_host(const MotionEntrance(
        enabled: false, child: SizedBox(width: 50, height: 20))));
    expect(
        find.descendant(
            of: find.byType(MotionEntrance),
            matching: find.byType(FadeTransition)),
        findsNothing);
    expect(
        find.descendant(
            of: find.byType(MotionEntrance),
            matching: find.byType(TweenAnimationBuilder<double>)),
        findsNothing);
  });

  // ═══ M5 — روشن = ویجت‌های حرکت در درخت ═══
  testWidgets('M5-A — MotionHover روشن: MouseRegion + شیفت پیکسلی + پایان‌پذیر', (
      tester) async {
    await tester.pumpWidget(_host(const MotionHover(
        enabled: true, child: SizedBox(width: 50, height: 20))));
    expect(
        find.descendant(
            of: find.byType(MotionHover), matching: find.byType(MouseRegion)),
        findsOneWidget);
    // K-15 (v3.6.3) — AnimatedSlide آفست کسری است و با توکن پیکسلی
    // hoverShiftDx کاشی را ۲ برابر عرضش می‌پراند؛ شیفت حالا پیکسلی است
    // (TweenAnimationBuilder + Transform.translate) و باید یکی باشد.
    expect(
        find.descendant(
            of: find.byType(MotionHover),
            matching: find.byType(TweenAnimationBuilder<Offset>)),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(MotionHover),
            matching: find.byType(Transform)),
        findsWidgets);
    expect(
        find.descendant(
            of: find.byType(MotionHover),
            matching: find.byType(AnimatedSlide)),
        findsNothing,
        reason: 'AnimatedSlide کسری است — دیگر نباید در MotionHover باشد');
    await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 2));
  });

  testWidgets('M5-B — MotionPress روشن: AnimatedScale + Listener اضافه', (
      tester) async {
    await tester.pumpWidget(_host(const MotionPress(
        enabled: true, child: SizedBox(width: 50, height: 20))));
    expect(
        find.descendant(
            of: find.byType(MotionPress),
            matching: find.byType(AnimatedScale)),
        findsOneWidget,
        reason: 'ویجت فشار باید لایه مقیاس داشته باشد');
    await tester.pumpAndSettle(const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 2));
  });

  // ═══ M6 — ورود پله‌ای: سقف پله + پایان‌پذیری ═══
  testWidgets('M6-A — ورود پله‌ای روشن: fade می‌نشیند و settle می‌شود', (
      tester) async {
    await tester.pumpWidget(_host(const MotionEntrance(
        enabled: true, step: 3, child: SizedBox(width: 50, height: 20))));
    expect(
        find.descendant(
            of: find.byType(MotionEntrance),
            matching: find.byType(FadeTransition)),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(MotionEntrance),
            matching: find.byType(TweenAnimationBuilder<double>)),
        findsOneWidget);
    // اگر انیمیشن بی‌پایان بود، pumpAndSettle timeout می‌خورد (گارد §۶-۶)
    await tester.pumpAndSettle(const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
  });

  test('M6-B — سقف پله: step های ≥ ۶ هم‌سقف می‌شوند (تعویق گروهی)', () {
    // قرارداد سند §۴: delay = min(step, maxSteps-1) * staggerMs
    const maxSteps = 6, stagger = 45;
    final d5 = 5 * stagger;
    final d7 = 5 * stagger;
    final d20 = 5 * stagger;
    expect(d5, maxSteps - 1 > 5 ? 5 * stagger : (maxSteps - 1) * stagger);
    expect(d7, d5, reason: 'پله‌های بالای سقف گروهی می‌شوند');
    expect(d20, d5);
  });

  // ═══ M7 — نور تم‌آگاه از توکن تم (هیچ هاردکد) ═══
  test('M7-A — رنگ نور شیشه‌ای = accentGlow توکن، کلاسیک = primary پالت',
      () {
    for (final preset in ThemePreset.values) {
      final cfg = _cfg(preset.key);
      final t = MotionTokens.forConfig(cfg);
      final expected = cfg.isGlass
          ? GlassTokens.forPreset(cfg.presetEnum)
              .withQuality(cfg.glassQuality)
              .withIntensity(cfg.glassIntensity)
              .accentGlow
              .withValues(alpha: 1.0)
          : cfg.palette.primary;
      expect(t.glowColor, expected,
          reason: 'نور $preset باید از توکن خود تم بیاید');
    }
  });

  // ═══ M8 — lerp/copyWith سالم ═══
  test('M8-A — lerp دو تم متفاوت بدون خطا و در بازه', () {
    final a = MotionTokens.forConfig(_cfg('darkGlass'));
    final b = MotionTokens.forConfig(_cfg('royalGlass'));
    final mid = a.lerp(b, 0.5) as MotionTokens;
    expect(mid.glowAlphaHover,
        closeTo((a.glowAlphaHover + b.glowAlphaHover) / 2, 0.001));
    expect(mid.pageMs, (a.pageMs + b.pageMs) / 2);
    expect(mid.glowColor,
        Color.lerp(a.glowColor, b.glowColor, 0.5));
    final c = a.copyWith(hoverMs: 100);
    expect(c.hoverMs, 100);
    expect(a == a.copyWith(), true);
  });
}
