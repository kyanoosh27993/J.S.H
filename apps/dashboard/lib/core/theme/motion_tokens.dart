/// پرامپت 3.4 فاز B — توکن‌های مرکزی حرکت (MotionTokens)
/// سند طراحی: docs/v3/MOTION_SYSTEM_34.md — استخراج ۵ مشورت مستقل
/// قرارداد: هیچ انیمیشن بی‌پایان؛ همه دوره‌ها داخل بودجه گارد v3_4؛
/// نور فقط BoxShadow از توکن تم (هیچ BackdropFilter جدید — قاعده ۱۱).
library;

import 'package:flutter/material.dart';

import 'glass_tokens.dart';
import 'theme_config.dart';

@immutable
class MotionTokens extends ThemeExtension<MotionTokens> {
  /// تأکید hover کارت/فیلد/نمودار (سقف گارد: ۲۰۰)
  final int hoverMs;

  /// تأکید hover سایدبار/تب/منوی سریع (سقف گارد: ۲۰۰)
  final int navMs;

  /// فشار دکمه — فرورفتن و بازگشت (سقف گارد: ۱۲۰)
  final int pressInMs;
  final int pressOutMs;

  /// ورود پله‌ای اجزای جدید (سقف گارد: ۳۰۰) + تاخیر هر پله + سقف پله
  final int entranceMs;
  final int staggerMs;
  final int entranceMaxSteps;

  /// fade محتوای بخش هنگام تعویض سکشن
  final int sectionFadeMs;

  /// گذار باز شدن صفحه (سقف گارد: ۳۰۰) + لغزش ظریف RTL-آگاه
  final int pageMs;
  final double pageShiftDx;

  /// شیفت افقی hover (RTL-آگاه — جهت در ویجت تعیین می‌شود)
  final double hoverShiftDx;

  /// مقیاس فشار دکمه
  final double pressScale;

  /// نور تم‌آگاه — فقط BoxShadow؛ آلفا per-دسته تم (هیچ رنگ هاردکد)
  final double glowAlphaHover;
  final double glowAlphaPress;
  final double glowBlur;
  final double glowSpread;

  final Curve hoverCurve;
  final Curve pressCurve;

  /// رنگ پایه نور — از توکن همان تم (شیشه‌ای: accentGlow، کلاسیک: primary)
  final Color glowColor;

  const MotionTokens({
    required this.hoverMs,
    required this.navMs,
    required this.pressInMs,
    required this.pressOutMs,
    required this.entranceMs,
    required this.staggerMs,
    required this.entranceMaxSteps,
    required this.sectionFadeMs,
    required this.pageMs,
    required this.pageShiftDx,
    required this.hoverShiftDx,
    required this.pressScale,
    required this.glowAlphaHover,
    required this.glowAlphaPress,
    required this.glowBlur,
    required this.glowSpread,
    this.glowColor = const Color(0x00000000),
    this.hoverCurve = Curves.easeOutCubic,
    this.pressCurve = Curves.easeOut,
  });

  /// آلفای نور per-دسته تم — جدول قفل‌شده سند §۲ (۰ قفل‌شده با مشورت
  /// دسترس‌پذیری: Royal لوکس کم‌نور، تیره‌ها واضح‌تر، روشن‌ها کم تا چشم نزند)
  static double glowAlphaFor(ThemeConfig cfg, {required bool press}) {
    final hover = switch (cfg.presetEnum) {
      ThemePreset.dark => 0.18,
      ThemePreset.light => 0.10,
      ThemePreset.creamGold => 0.10,
      ThemePreset.darkGlass => 0.22,
      ThemePreset.glassLight => 0.12,
      ThemePreset.royalGlass => 0.10,
    };
    if (!press) return hover;
    return (hover + 0.08).clamp(0.0, 0.30);
  }

  /// ساخت از پیکربندی تم — نور از توکن‌های همان تم می‌آید
  /// (شیشه‌ای: GlassTokens.accentGlow — کلاسیک: palette.primary)
  factory MotionTokens.forConfig(ThemeConfig cfg) {
    final glass = cfg.isGlass
        ? GlassTokens.forPreset(cfg.presetEnum)
            .withQuality(cfg.glassQuality)
            .withIntensity(cfg.glassIntensity)
        : null;
    final glowBase =
        glass != null ? glass.accentGlow : cfg.palette.primary;
    final aHover = glowAlphaFor(cfg, press: false);
    final aPress = glowAlphaFor(cfg, press: true);
    return MotionTokens(
      hoverMs: 150,
      navMs: 180,
      pressInMs: 60,
      pressOutMs: 120,
      entranceMs: 240,
      staggerMs: 45,
      entranceMaxSteps: 6,
      sectionFadeMs: 160,
      pageMs: 220,
      pageShiftDx: 16,
      hoverShiftDx: 2,
      pressScale: 0.97,
      glowAlphaHover: aHover,
      glowAlphaPress: aPress,
      glowBlur: 14,
      glowSpread: 1,
      glowColor: glowBase.withValues(alpha: 1.0),
      hoverCurve: Curves.easeOutCubic,
      pressCurve: Curves.easeOut,
    );
  }

  @override
  MotionTokens copyWith({
    int? hoverMs,
    int? navMs,
    int? pressInMs,
    int? pressOutMs,
    int? entranceMs,
    int? staggerMs,
    int? entranceMaxSteps,
    int? sectionFadeMs,
    int? pageMs,
    double? pageShiftDx,
    double? hoverShiftDx,
    double? pressScale,
    double? glowAlphaHover,
    double? glowAlphaPress,
    double? glowBlur,
    double? glowSpread,
    Color? glowColor,
    Curve? hoverCurve,
    Curve? pressCurve,
  }) =>
      MotionTokens(
        hoverMs: hoverMs ?? this.hoverMs,
        navMs: navMs ?? this.navMs,
        pressInMs: pressInMs ?? this.pressInMs,
        pressOutMs: pressOutMs ?? this.pressOutMs,
        entranceMs: entranceMs ?? this.entranceMs,
        staggerMs: staggerMs ?? this.staggerMs,
        entranceMaxSteps: entranceMaxSteps ?? this.entranceMaxSteps,
        sectionFadeMs: sectionFadeMs ?? this.sectionFadeMs,
        pageMs: pageMs ?? this.pageMs,
        pageShiftDx: pageShiftDx ?? this.pageShiftDx,
        hoverShiftDx: hoverShiftDx ?? this.hoverShiftDx,
        pressScale: pressScale ?? this.pressScale,
        glowAlphaHover: glowAlphaHover ?? this.glowAlphaHover,
        glowAlphaPress: glowAlphaPress ?? this.glowAlphaPress,
        glowBlur: glowBlur ?? this.glowBlur,
        glowSpread: glowSpread ?? this.glowSpread,
        glowColor: glowColor ?? this.glowColor,
        hoverCurve: hoverCurve ?? this.hoverCurve,
        pressCurve: pressCurve ?? this.pressCurve,
      );

  MotionTokens withGlowColor(Color color) => copyWith(glowColor: color);

  @override
  MotionTokens lerp(covariant ThemeExtension<MotionTokens>? other, double t) {
    if (other is! MotionTokens) return this;
    return MotionTokens(
      hoverMs: lerpInt(hoverMs, other.hoverMs, t),
      navMs: lerpInt(navMs, other.navMs, t),
      pressInMs: lerpInt(pressInMs, other.pressInMs, t),
      pressOutMs: lerpInt(pressOutMs, other.pressOutMs, t),
      entranceMs: lerpInt(entranceMs, other.entranceMs, t),
      staggerMs: lerpInt(staggerMs, other.staggerMs, t),
      entranceMaxSteps: lerpInt(entranceMaxSteps, other.entranceMaxSteps, t),
      sectionFadeMs: lerpInt(sectionFadeMs, other.sectionFadeMs, t),
      pageMs: lerpInt(pageMs, other.pageMs, t),
      pageShiftDx: lerpDouble(pageShiftDx, other.pageShiftDx, t)!,
      hoverShiftDx: lerpDouble(hoverShiftDx, other.hoverShiftDx, t)!,
      pressScale: lerpDouble(pressScale, other.pressScale, t)!,
      glowAlphaHover: lerpDouble(glowAlphaHover, other.glowAlphaHover, t)!,
      glowAlphaPress: lerpDouble(glowAlphaPress, other.glowAlphaPress, t)!,
      glowBlur: lerpDouble(glowBlur, other.glowBlur, t)!,
      glowSpread: lerpDouble(glowSpread, other.glowSpread, t)!,
      glowColor: Color.lerp(glowColor, other.glowColor, t)!,
      hoverCurve: t < 0.5 ? hoverCurve : other.hoverCurve,
      pressCurve: t < 0.5 ? pressCurve : other.pressCurve,
    );
  }

  static int lerpInt(int a, int b, double t) =>
      (a + (b - a) * t).round();

  static double lerpDouble(double a, double b, double t) =>
      a + (b - a) * t;

  @override
  bool operator ==(Object other) =>
      other is MotionTokens &&
      other.hoverMs == hoverMs &&
      other.navMs == navMs &&
      other.pressInMs == pressInMs &&
      other.pressOutMs == pressOutMs &&
      other.entranceMs == entranceMs &&
      other.staggerMs == staggerMs &&
      other.entranceMaxSteps == entranceMaxSteps &&
      other.sectionFadeMs == sectionFadeMs &&
      other.pageMs == pageMs &&
      other.pageShiftDx == pageShiftDx &&
      other.hoverShiftDx == hoverShiftDx &&
      other.pressScale == pressScale &&
      other.glowAlphaHover == glowAlphaHover &&
      other.glowAlphaPress == glowAlphaPress &&
      other.glowBlur == glowBlur &&
      other.glowSpread == glowSpread &&
      other.glowColor == glowColor &&
      other.hoverCurve == hoverCurve &&
      other.pressCurve == pressCurve;

  @override
  int get hashCode => Object.hash(
      hoverMs, navMs, pressInMs, pressOutMs, entranceMs, staggerMs,
      entranceMaxSteps, sectionFadeMs, pageMs, pageShiftDx, hoverShiftDx,
      pressScale, glowAlphaHover, glowAlphaPress, glowBlur, glowSpread,
      glowColor, hoverCurve, pressCurve);

  @override
  String toString() =>
      'MotionTokens(hover: ${hoverMs}ms, nav: ${navMs}ms, '
      'press: ${pressInMs}/${pressOutMs}ms, entrance: ${entranceMs}ms+${staggerMs}ms, '
      'page: ${pageMs}ms, glow: ${(glowAlphaHover * 100).round()}%)';
}
