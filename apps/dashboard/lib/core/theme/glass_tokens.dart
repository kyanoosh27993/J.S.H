/// فاز E (پرامپت 3.1) — توکن‌های مرکزی Glassmorphism
/// منبع واحد رنگ/بلور/حاشیه/سایه/انعکاس سه تم شیشه‌ای؛
/// دسترسی سراسری: Theme.of(context).extension<GlassTokens>()
library;

import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'theme_config.dart';

@immutable
class GlassTokens extends ThemeExtension<GlassTokens> {
  final bool enabled;

  final Color fillTop;
  final Color fillBottom;
  final Color border;
  final Color highlight;
  final Color shadow;
  final Color accentGlow;

  final double blurSigma;
  final double radius;
  final double borderWidth;

  const GlassTokens({
    required this.enabled,
    required this.fillTop,
    required this.fillBottom,
    required this.border,
    required this.highlight,
    required this.shadow,
    required this.accentGlow,
    required this.blurSigma,
    required this.radius,
    required this.borderWidth,
  });

  /// پرامپت ۳.۱ §۳ — کیفیت افکت: High/Balanced/Low/Off
  /// ضریب بلور روی sigma اعمال می‌شود؛ Off سطح ماتِ زیبا می‌دهد
  static const qualityFactors = <String, double>{
    'high': 1.0,
    'balanced': 0.55,
    'low': 0.25,
    'off': 0.0,
  };

  factory GlassTokens.forPreset(ThemePreset preset) {
    switch (preset) {
      case ThemePreset.glassLight:
        return const GlassTokens(
          enabled: true,
          fillTop: Color(0xCFFFFFFF),
          fillBottom: Color(0xA8F5F9FF),
          border: Color(0xBFFFFFFF),
          highlight: Color(0xAFFFFFFF),
          shadow: Color(0x220D2748),
          accentGlow: Color(0x332C63D6),
          blurSigma: 18,
          radius: 22,
          borderWidth: 1.15,
        );

      case ThemePreset.darkGlass:
        return const GlassTokens(
          enabled: true,
          fillTop: Color(0xC51B2639),
          fillBottom: Color(0xA8121B2B),
          border: Color(0x667F9BC5),
          highlight: Color(0x55FFFFFF),
          shadow: Color(0x66000000),
          accentGlow: Color(0x3335D6C9),
          blurSigma: 20,
          radius: 22,
          borderWidth: 1.0,
        );

      case ThemePreset.royalGlass:
        return const GlassTokens(
          enabled: true,
          fillTop: Color(0xEFFFFFFF),
          fillBottom: Color(0xD9FFF9EC),
          border: Color(0x99D4AF62),
          highlight: Color(0xDFFFFFFF),
          shadow: Color(0x263E2F1C),
          accentGlow: Color(0x33D4A437),
          blurSigma: 19,
          radius: 24,
          borderWidth: 1.15,
        );

      case ThemePreset.dark:
      case ThemePreset.light:
      case ThemePreset.creamGold:
        return const GlassTokens(
          enabled: false,
          fillTop: Color(0xFFFFFFFF),
          fillBottom: Color(0xFFFFFFFF),
          border: Color(0xFFE1E8F2),
          highlight: Color(0x00FFFFFF),
          shadow: Color(0x00000000),
          accentGlow: Color(0x00000000),
          blurSigma: 0,
          radius: 16,
          borderWidth: 1,
        );
    }
  }

  /// اعمال کیفیت افکت (پرامپت §۱۵) — سطح Off مات می‌شود نه غیب
  GlassTokens withQuality(String q) {
    final f = qualityFactors[q] ?? 1.0;
    return copyWith(blurSigma: blurSigma * f);
  }

  /// ترکیب واقعی سطح شیشه با زمینه برای سنجش کنتراست متن (پرامپت §۱۶)
  Color compositedOn(Color background) =>
      Color.alphaBlend(fillTop, background);

  GlassTokens copyWith({
    bool? enabled,
    Color? fillTop,
    Color? fillBottom,
    Color? border,
    Color? highlight,
    Color? shadow,
    Color? accentGlow,
    double? blurSigma,
    double? radius,
    double? borderWidth,
  }) {
    return GlassTokens(
      enabled: enabled ?? this.enabled,
      fillTop: fillTop ?? this.fillTop,
      fillBottom: fillBottom ?? this.fillBottom,
      border: border ?? this.border,
      highlight: highlight ?? this.highlight,
      shadow: shadow ?? this.shadow,
      accentGlow: accentGlow ?? this.accentGlow,
      blurSigma: blurSigma ?? this.blurSigma,
      radius: radius ?? this.radius,
      borderWidth: borderWidth ?? this.borderWidth,
    );
  }

  @override
  GlassTokens lerp(
    covariant ThemeExtension<GlassTokens>? other,
    double t,
  ) {
    if (other is! GlassTokens) return this;

    return GlassTokens(
      enabled: t < 0.5 ? enabled : other.enabled,
      fillTop: Color.lerp(fillTop, other.fillTop, t)!,
      fillBottom: Color.lerp(fillBottom, other.fillBottom, t)!,
      border: Color.lerp(border, other.border, t)!,
      highlight: Color.lerp(highlight, other.highlight, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      accentGlow: Color.lerp(accentGlow, other.accentGlow, t)!,
      blurSigma: lerpDouble(blurSigma, other.blurSigma, t)!,
      radius: lerpDouble(radius, other.radius, t)!,
      borderWidth: lerpDouble(borderWidth, other.borderWidth, t)!,
    );
  }
}
