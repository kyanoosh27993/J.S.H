/// موتور تم مدرن — سه پیش‌فرض (تیره، روشن، کرمی‌طلایی) + شخصی‌سازی ریز کاربر
/// پایدارسازی در جدول settings (کلید theme_config) — بازطراحی کامل نسخه ۰.۳
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'glass_tokens.dart';
import 'motion_tokens.dart';
import '../repos.dart';
import '../../shared/motion/motion_widgets.dart';

/// پیش‌فرض‌های تم — فاز ۱۲: + شیشه‌ای تاریک (Glassmorphism)
enum ThemePreset {
  dark,
  light,
  creamGold,
  darkGlass,
  glassLight,
  royalGlass,
}

extension ThemePresetX on ThemePreset {
  String get key => switch (this) {
        ThemePreset.dark => 'dark',
        ThemePreset.light => 'light',
        ThemePreset.creamGold => 'creamGold',
        ThemePreset.darkGlass => 'darkGlass',
        ThemePreset.glassLight => 'glassLight',
        ThemePreset.royalGlass => 'royalGlass',
      };
  String get labelFa => switch (this) {
        ThemePreset.dark => 'تیره مدرن',
        ThemePreset.light => 'روشن کلاسیک',
        ThemePreset.creamGold => 'کرمی طلایی',
        ThemePreset.darkGlass => 'Glass Black',
        ThemePreset.glassLight => 'Glass White',
        ThemePreset.royalGlass => 'Royal Glass',
      };
  static ThemePreset fromKey(String k) => switch (k) {
        // v3.7 بند ۲ — کلید 'dark' باید صریح نگه داشته شود؛ پیش‌تر فقط
        // fallback بود و تغییر پیش‌فرض، تم ذخیره‌شده تیره را شیشه‌ای می‌کرد
        'dark' => ThemePreset.dark,
        'light' => ThemePreset.light,
        'creamGold' => ThemePreset.creamGold,
        'darkGlass' => ThemePreset.darkGlass,
        'glassLight' => ThemePreset.glassLight,
        'royalGlass' => ThemePreset.royalGlass,
        // تم پیش‌فرض برنامه Glass Black است (حتی برای کلید نامعلوم)
        _ => ThemePreset.darkGlass,
      };
}

/// فاز ۱۲ (K-7) — حالت کاهش حرکت (هم‌ارز prefers-reduced-motion)
/// از MediaQuery.disableAnimations در ریشه برنامه به‌روزرسانی می‌شود؛
/// هر انیمیشن با `cfg.animsEnabled` کنترل می‌شود.
class MotionConfig {
  static final ValueNotifier<bool> reducedMotion = ValueNotifier<bool>(false);
}

/// پالت هر پیش‌فرض — همه رنگ‌های پوسته از اینجا می‌آیند تا شخصی‌سازی کامل باشد
class ThemePalette {
  final Color background;
  final Color surface;
  final Color surfaceAlt;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color primary;
  final Color onPrimary;
  final Color accent;
  final Color success;
  final Color warning;
  final Color danger;
  final List<Color> chartColors;
  final List<Color> sidebarGradient;
  final Brightness brightness;

  const ThemePalette({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.primary,
    required this.onPrimary,
    required this.accent,
    required this.success,
    required this.warning,
    required this.danger,
    required this.chartColors,
    required this.sidebarGradient,
    required this.brightness,
  });
}

const kPalettes = <ThemePreset, ThemePalette>{
  ThemePreset.dark: ThemePalette(
    background: Color(0xFF0B1020),
    surface: Color(0xFF121A2B),
    surfaceAlt: Color(0xFF18233B),
    border: Color(0xFF223049),
    textPrimary: Color(0xFFE8EEF9),
    textSecondary: Color(0xFF93A3BC),
    primary: Color(0xFF4F8CFF),
    onPrimary: Color(0xFFFFFFFF),
    accent: Color(0xFF22D3EE),
    success: Color(0xFF34D399),
    warning: Color(0xFFFBBF24),
    danger: Color(0xFFF87171),
    chartColors: [
      Color(0xFF4F8CFF), Color(0xFF22D3EE), Color(0xFFA78BFA),
      Color(0xFF34D399), Color(0xFFFBBF24), Color(0xFFF87171),
      Color(0xFFF472B6),
    ],
    sidebarGradient: [Color(0xFF0B1020), Color(0xFF101A31)],
    brightness: Brightness.dark,
  ),
  ThemePreset.light: ThemePalette(
    background: Color(0xFFF3F6FB),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF8FAFF),
    border: Color(0xFFE1E8F2),
    textPrimary: Color(0xFF1B2A41),
    textSecondary: Color(0xFF5A6B85),
    primary: Color(0xFF2563EB),
    onPrimary: Color(0xFFFFFFFF),
    accent: Color(0xFF0EA5E9),
    success: Color(0xFF10B981),
    warning: Color(0xFFF59E0B),
    danger: Color(0xFFEF4444),
    chartColors: [
      Color(0xFF2563EB), Color(0xFF0EA5E9), Color(0xFF8B5CF6),
      Color(0xFF10B981), Color(0xFFF59E0B), Color(0xFFEF4444),
      Color(0xFFEC4899),
    ],
    sidebarGradient: [Color(0xFFFFFFFF), Color(0xFFF3F6FB)],
    brightness: Brightness.light,
  ),
  ThemePreset.creamGold: ThemePalette(
    background: Color(0xFFF6EFE0),
    surface: Color(0xFFFFFAF0),
    surfaceAlt: Color(0xFFFBF4E4),
    border: Color(0xFFE8DBC0),
    textPrimary: Color(0xFF3E2F1C),
    textSecondary: Color(0xFF8A7455),
    primary: Color(0xFFA8761F),
    onPrimary: Color(0xFFFFF8E7),
    accent: Color(0xFFD4A437),
    success: Color(0xFF6B8E23),
    warning: Color(0xFFC77B3F),
    danger: Color(0xFFB22222),
    chartColors: [
      Color(0xFFA8761F), Color(0xFFD4A437), Color(0xFF6B8E23),
      Color(0xFF8B4513), Color(0xFFC77B3F), Color(0xFF5F7A61),
      Color(0xFFB22222),
    ],
    sidebarGradient: [Color(0xFFFFFAF0), Color(0xFFF6EFE0)],
    brightness: Brightness.light,
  ),
  // فاز ۱۲ (K-7) — شیشه‌ای تاریک: توکن‌ها با نسبت کنتراست AA (≥۴٫۵:۱)
  // نسبت‌ها با ThemeConfig.contrastRatio در تست phase12 سنجیده می‌شوند
  ThemePreset.darkGlass: ThemePalette(
    background: Color(0xFF070B14),
    surface: Color(0xFF111827),
    surfaceAlt: Color(0xFF172033),
    border: Color(0xFF324466),
    textPrimary: Color(0xFFF5F8FF),
    textSecondary: Color(0xFFAFC0DC),
    primary: Color(0xFF2F6BE0),
    onPrimary: Color(0xFFFFFFFF),
    accent: Color(0xFF35D6C9),
    success: Color(0xFF3FCC8C),
    warning: Color(0xFFE8B33C),
    danger: Color(0xFFF0716E),
    chartColors: [
      Color(0xFF2F6BE0), Color(0xFF35D6C9), Color(0xFF9D8CFF),
      Color(0xFF3FCC8C), Color(0xFFE8B33C), Color(0xFFF0716E),
      Color(0xFFE77FB3),
    ],
    sidebarGradient: [Color(0xFF070B14), Color(0xFF0C1428)],
    brightness: Brightness.dark,
  ),
  // فاز ۶ Commercial 3.0 — شیشه‌ای روشن: هم‌ارز Glass Light پرامپت —
  // سطوح نیمه‌شفاف روشن + متن تیره؛ کنتراست AA در تست قفل می‌شود
  ThemePreset.glassLight: ThemePalette(
    background: Color(0xFFE8EEF6),
    surface: Color(0xFFF7FAFF),
    surfaceAlt: Color(0xFFEDF3FB),
    border: Color(0xFFB9C8DD),
    textPrimary: Color(0xFF16233A),
    // پرامپت 3.3 — تیره‌تر از 0xFF546480: وضوح کامل متن ثانویه روی شیشه
    // حتی در شدت ۰٫۷ (بدترین‌حالت ۵٫۳۵× — گارد v3_3)
    textSecondary: Color(0xFF4B5A76),
    primary: Color(0xFF2C63D6),
    onPrimary: Color(0xFFFFFFFF),
    accent: Color(0xFF0FA5A0),
    success: Color(0xFF158A5C),
    warning: Color(0xFFB87817),
    danger: Color(0xFFC93B36),
    chartColors: [
      Color(0xFF2C63D6), Color(0xFF0FA5A0), Color(0xFF7C5CD6),
      Color(0xFF158A5C), Color(0xFFB87817), Color(0xFFC93B36),
      Color(0xFFC2499B),
    ],
    sidebarGradient: [Color(0xFFF3F7FD), Color(0xFFE8EEF6)],
    brightness: Brightness.light,
  ),
  // پرامپت 3.1 §۳.۳ — Royal Glass: هویت مستقل لوکس؛ ذغالی/قهوه‌ای روی کرم
  // کنتراست AA سنجیده و در تست v3_1_quality قفل می‌شود
  ThemePreset.royalGlass: ThemePalette(
    background: Color(0xFFF6EFDE),
    surface: Color(0xFFFDFBF2),
    surfaceAlt: Color(0xFFFCF7EA),
    border: Color(0xFFDCC287),
    textPrimary: Color(0xFF2E2418),
    // پرامپت 3.3 — تیره‌تر از 0xFF77684E: وضوح کامل متن ثانویه روی شیشه
    // حتی در شدت ۰٫۷ (بدترین‌حالت ۵٫۰۹× — گارد v3_3)
    textSecondary: Color(0xFF6D6047),
    primary: Color(0xFF9A7413),
    onPrimary: Color(0xFFFFF9E8),
    accent: Color(0xFFC9A231),
    success: Color(0xFF3F7A2E),
    warning: Color(0xFFB27B2E),
    danger: Color(0xFFA93832),
    chartColors: [
      Color(0xFF9A7413), Color(0xFFC9A231), Color(0xFF3F7A2E),
      Color(0xFF7B5A2B), Color(0xFFB27B2E), Color(0xFFA93832),
      Color(0xFF6D5A3F),
    ],
    sidebarGradient: [Color(0xFFFCF7EA), Color(0xFFF6EFDE)],
    brightness: Brightness.light,
  ),
};

/// پیکربندی شخصی‌سازی — هر جزء با ریز جزئیات قابل تغییر است
class ThemeConfig {
  String preset; // کلید پیش‌فرض
  String accentHex; // رنگ تاکیدی شخصی (خالی = پیش‌فرض تم)
  double radiusScale; // 0.6 .. 2.0 — گردی گوشه‌ها
  double fontScale; // 0.85 .. 1.35 — اندازه متن
  double density; // 0.85 .. 1.5 — ارتفاع سطرها و چگالی
  String textFontFamily; // '' = وزیرمتن پیش‌فرض برنامه
  String textFontPath; // مسیر فایل فونت انتخابی ویندوز
  String numberFontFamily; // فونت نمایش اعداد در کل برنامه
  String numberFontPath;
  // R10/PRN-006 — فونت‌های منتخب در چاپ‌های PDF هم اعمال شوند (با پوشش‌سنجی)
  bool printUsesThemeFonts;
  // v2.2 (مورد ۱۱) — رنگ‌های قابل تنظیم توسط کاربر (hex بدون #؛ خالی = پیش‌فرض تم)
  String textColorHex; // رنگ فونت نوشتار کل برنامه
  String numberColorHex; // رنگ اعداد (AppNumText/جدول‌ها/فیلدهای عددی)
  String dialogColorHex; // رنگ متن دیالوگ‌های برنامه
  String chartColorHex; // رنگ اصلی نمودارها
  String calendarColorHex; // رنگ متن تقویم شمسی
  bool shrinkToFit; // فرمان سراسری: همه متن‌ها داخل کادر بمانند
  bool animations; // انیمیشن‌های hover و ترنزیشن‌ها
  bool showChartsOnDashboard;
  // پرامپت 3.1 §۱۵ — کیفیت افکت شیشه‌ای: high/balanced/low/off
  String glassQuality;
  // پرامپت 3.3 فاز E — شخصی‌سازی کامل شیشه
  double glassIntensity; // 0.7..1.3 — شدت شیشه‌ای بودن (آلفای فیل/بازتاب)
  bool glassBackdrop; // حباب‌های رنگی پس‌زمینه
  bool glassOnDialogs; // دیالوگ‌های شیشه‌ای (خاموش = دیالوگ استاندارد)
  // پرامپت 3.4 فاز B — کلیدهای تفکیکی حرکت (سند MOTION_SYSTEM_34 §۳)
  // معادله مؤثر هر دسته: animations && motionX && !reducedMotion
  bool motionHover; // تأکید hover سایدبار/تب‌ها/کارت‌ها/نمودارها
  bool motionClick; // انیمه فشار دکمه + درخشش لحظه کلیک
  bool motionTransitions; // گذار باز شدن صفحه/محتوا
  bool motionEntrance; // ورود پله‌ای اجزای فرم/دیالوگ جدید
  bool motionLighting; // نورپردازی تم‌آگاه (لبه و درخشش BoxShadow)

  ThemeConfig({
    // v3.7 بند ۲ — تم پیش‌فرض ورود به برنامه Glass Black است نه تیره مدرن
    this.preset = 'darkGlass',
    this.accentHex = '',
    this.radiusScale = 1.0,
    this.fontScale = 1.0,
    this.density = 1.0,
    this.textFontFamily = '',
    this.textFontPath = '',
    this.numberFontFamily = '',
    this.numberFontPath = '',
    this.printUsesThemeFonts = true,
    this.textColorHex = '',
    this.numberColorHex = '',
    this.dialogColorHex = '',
    this.chartColorHex = '',
    this.calendarColorHex = '',
    this.shrinkToFit = true,
    this.animations = true,
    this.showChartsOnDashboard = true,
    this.glassQuality = 'high',
    this.glassIntensity = 1.0,
    this.glassBackdrop = true,
    this.glassOnDialogs = true,
    this.motionHover = true,
    this.motionClick = true,
    this.motionTransitions = true,
    this.motionEntrance = true,
    this.motionLighting = true,
  });

  ThemePreset get presetEnum => ThemePresetX.fromKey(preset);

  /// فاز ۱۲ — پیش‌فرض شیشه‌ای: سطوح نیمه‌شفاف + بلور پشت سایدبار
  bool get isGlass =>
      presetEnum == ThemePreset.darkGlass ||
      presetEnum == ThemePreset.glassLight ||
      presetEnum == ThemePreset.royalGlass;

  /// فاز ۱۲ — انیمیشن فقط وقتی هم تنظیم کاربر و هم سیستم reduced-motion نخواهد
  bool get animsEnabled => animations && !MotionConfig.reducedMotion.value;

  /// پرامپت 3.4 — معادله مؤثر هر دسته حرکت: مرجع × دسته × سیستم
  bool _motionOn(bool flag) =>
      animations && flag && !MotionConfig.reducedMotion.value;
  bool get hoverMotionEnabled => _motionOn(motionHover);
  bool get clickMotionEnabled => _motionOn(motionClick);
  bool get transitionsEnabled => _motionOn(motionTransitions);
  bool get entranceEnabled => _motionOn(motionEntrance);
  bool get lightingEnabled => _motionOn(motionLighting);

  /// نسبت کنتراست WCAG بین دو رنگ (برای تایید توکن‌های AA در تست)
  static double contrastRatio(Color a, Color b) {
    double lum(Color c) {
      double ch(double v) => v <= 0.03928
          ? v / 12.92
          : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
      final r = ch(c.r);
      final g = ch(c.g);
      final b = ch(c.b);
      return 0.2126 * r + 0.7152 * g + 0.0722 * b;
    }

    final la = lum(a);
    final lb = lum(b);
    final hi = la > lb ? la : lb;
    final lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  Color? _hexOrNull(String hex) {
    if (hex.length < 6) return null;
    final v = int.tryParse('FF$hex', radix: 16);
    return v == null ? null : Color(v);
  }

  Color? get textColorOverride => _hexOrNull(textColorHex);
  Color? get numberColorOverride => _hexOrNull(numberColorHex);
  Color? get dialogColorOverride => _hexOrNull(dialogColorHex);
  Color? get chartColorOverride => _hexOrNull(chartColorHex);
  Color? get calendarColorOverride => _hexOrNull(calendarColorHex);

  ThemePalette get palette {
    var p = kPalettes[presetEnum]!;
    final hex = accentHex;
    if (hex.isNotEmpty && hex.length >= 6) {
      final v = int.tryParse('FF$hex', radix: 16);
      if (v != null) {
        p = _withAccent(p, Color(v));
      }
    }
    // v2.2 — رنگ‌های شخصی کاربر روی توکن‌های اصلی
    final textOv = textColorOverride;
    final chartOv = chartColorOverride;
    if (textOv != null || chartOv != null) {
      p = _withOverrides(p,
          text: textOv, chart: chartOv);
    }
    return p;
  }

  ThemePalette _withOverrides(ThemePalette p,
      {Color? text, Color? chart}) {
    return ThemePalette(
      background: p.background,
      surface: p.surface,
      surfaceAlt: p.surfaceAlt,
      border: p.border,
      textPrimary: text ?? p.textPrimary,
      textSecondary: text != null
          ? Color.alphaBlend(text.withValues(alpha: 0.62), p.background)
          : p.textSecondary,
      primary: p.primary,
      onPrimary: p.onPrimary,
      accent: p.accent,
      success: p.success,
      warning: p.warning,
      danger: p.danger,
      chartColors:
          chart != null ? [chart, ...p.chartColors.take(6)] : p.chartColors,
      sidebarGradient: p.sidebarGradient,
      brightness: p.brightness,
    );
  }

  /// اعمال رنگ تاکیدی شخصی روی پالت
  ThemePalette _withAccent(ThemePalette p, Color accent) => ThemePalette(
        background: p.background,
        surface: p.surface,
        surfaceAlt: p.surfaceAlt,
        border: p.border,
        textPrimary: p.textPrimary,
        textSecondary: p.textSecondary,
        primary: accent,
        onPrimary: p.brightness == Brightness.dark
            ? Colors.white
            : Colors.white,
        accent: accent,
        success: p.success,
        warning: p.warning,
        danger: p.danger,
        chartColors: [accent, ...p.chartColors.take(6)],
        sidebarGradient: p.sidebarGradient,
        brightness: p.brightness,
      );

  double get baseRadius => 14 * radiusScale;

  String get effectiveTextFont =>
      textFontFamily.isEmpty ? 'Vazirmatn' : textFontFamily;
  String get effectiveNumberFont =>
      numberFontFamily.isEmpty ? effectiveTextFont : numberFontFamily;

  Map<String, dynamic> toJson() => {
        'preset': preset,
        'accentHex': accentHex,
        'radiusScale': radiusScale,
        'fontScale': fontScale,
        'density': density,
        'textFontFamily': textFontFamily,
        'textFontPath': textFontPath,
        'numberFontFamily': numberFontFamily,
        'numberFontPath': numberFontPath,
        'printUsesThemeFonts': printUsesThemeFonts,
        'textColorHex': textColorHex,
        'numberColorHex': numberColorHex,
        'dialogColorHex': dialogColorHex,
        'chartColorHex': chartColorHex,
        'calendarColorHex': calendarColorHex,
        'shrinkToFit': shrinkToFit,
        'animations': animations,
        'showChartsOnDashboard': showChartsOnDashboard,
        'glassQuality': glassQuality,
        'glassIntensity': glassIntensity,
        'glassBackdrop': glassBackdrop,
        'glassOnDialogs': glassOnDialogs,
        'motionHover': motionHover,
        'motionClick': motionClick,
        'motionTransitions': motionTransitions,
        'motionEntrance': motionEntrance,
        'motionLighting': motionLighting,
      };

  factory ThemeConfig.fromJson(Map<String, dynamic> j) => ThemeConfig(
        preset: (j['preset'] ?? 'dark') as String,
        accentHex: (j['accentHex'] ?? '') as String,
        radiusScale: (j['radiusScale'] ?? 1.0) as double,
        fontScale: (j['fontScale'] ?? 1.0) as double,
        density: (j['density'] ?? 1.0) as double,
        textFontFamily: (j['textFontFamily'] ?? '') as String,
        textFontPath: (j['textFontPath'] ?? '') as String,
        numberFontFamily: (j['numberFontFamily'] ?? '') as String,
        numberFontPath: (j['numberFontPath'] ?? '') as String,
        printUsesThemeFonts: (j['printUsesThemeFonts'] ?? true) as bool,
        textColorHex: (j['textColorHex'] ?? '') as String,
        numberColorHex: (j['numberColorHex'] ?? '') as String,
        dialogColorHex: (j['dialogColorHex'] ?? '') as String,
        chartColorHex: (j['chartColorHex'] ?? '') as String,
        calendarColorHex: (j['calendarColorHex'] ?? '') as String,
        shrinkToFit: (j['shrinkToFit'] ?? true) as bool,
        animations: (j['animations'] ?? true) as bool,
        showChartsOnDashboard: (j['showChartsOnDashboard'] ?? true) as bool,
        glassQuality: (j['glassQuality'] ?? 'high') as String,
        glassIntensity: (j['glassIntensity'] ?? 1.0) as double,
        glassBackdrop: (j['glassBackdrop'] ?? true) as bool,
        glassOnDialogs: (j['glassOnDialogs'] ?? true) as bool,
        motionHover: (j['motionHover'] ?? true) as bool,
        motionClick: (j['motionClick'] ?? true) as bool,
        motionTransitions: (j['motionTransitions'] ?? true) as bool,
        motionEntrance: (j['motionEntrance'] ?? true) as bool,
        motionLighting: (j['motionLighting'] ?? true) as bool,
      );

  ThemeConfig copyWith({
    String? preset,
    String? accentHex,
    double? radiusScale,
    double? fontScale,
    double? density,
    String? textFontFamily,
    String? textFontPath,
    String? numberFontFamily,
    String? numberFontPath,
    bool? printUsesThemeFonts,
    String? textColorHex,
    String? numberColorHex,
    String? dialogColorHex,
    String? chartColorHex,
    String? calendarColorHex,
    bool? shrinkToFit,
    bool? animations,
    bool? showChartsOnDashboard,
    String? glassQuality,
    double? glassIntensity,
    bool? glassBackdrop,
    bool? glassOnDialogs,
    bool? motionHover,
    bool? motionClick,
    bool? motionTransitions,
    bool? motionEntrance,
    bool? motionLighting,
  }) =>
      ThemeConfig(
        preset: preset ?? this.preset,
        accentHex: accentHex ?? this.accentHex,
        radiusScale: radiusScale ?? this.radiusScale,
        fontScale: fontScale ?? this.fontScale,
        density: density ?? this.density,
        textFontFamily: textFontFamily ?? this.textFontFamily,
        textFontPath: textFontPath ?? this.textFontPath,
        numberFontFamily: numberFontFamily ?? this.numberFontFamily,
        numberFontPath: numberFontPath ?? this.numberFontPath,
        printUsesThemeFonts: printUsesThemeFonts ?? this.printUsesThemeFonts,
        textColorHex: textColorHex ?? this.textColorHex,
        numberColorHex: numberColorHex ?? this.numberColorHex,
        dialogColorHex: dialogColorHex ?? this.dialogColorHex,
        chartColorHex: chartColorHex ?? this.chartColorHex,
        calendarColorHex: calendarColorHex ?? this.calendarColorHex,
        shrinkToFit: shrinkToFit ?? this.shrinkToFit,
        animations: animations ?? this.animations,
        showChartsOnDashboard:
            showChartsOnDashboard ?? this.showChartsOnDashboard,
        glassQuality: glassQuality ?? this.glassQuality,
        glassIntensity: glassIntensity ?? this.glassIntensity,
        glassBackdrop: glassBackdrop ?? this.glassBackdrop,
        glassOnDialogs: glassOnDialogs ?? this.glassOnDialogs,
        motionHover: motionHover ?? this.motionHover,
        motionClick: motionClick ?? this.motionClick,
        motionTransitions: motionTransitions ?? this.motionTransitions,
        motionEntrance: motionEntrance ?? this.motionEntrance,
        motionLighting: motionLighting ?? this.motionLighting,
      );

  // ── پایدارسازی ──
  static const _key = 'theme_config';
  static final ValueNotifier<ThemeConfig> notifier =
      ValueNotifier<ThemeConfig>(ThemeConfig());

  static Future<void> load() async {
    try {
      final raw = await SettingsRepo.get(_key);
      if (raw.isNotEmpty) {
        notifier.value = ThemeConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (_) {}
  }

  static Future<void> save(ThemeConfig c) async {
    notifier.value = c;
    try {
      await SettingsRepo.set(_key, jsonEncode(c.toJson()));
    } catch (_) {}
  }
}

/// دسترسی سراسری به پیکربندی تم داخل ویجت‌ها
class AppThemeScope extends InheritedNotifier<ValueNotifier<ThemeConfig>> {
  const AppThemeScope({super.key, required super.notifier, required super.child});

  static ThemeConfig of(BuildContext context) {
    final s =
        context.dependOnInheritedWidgetOfExactType<AppThemeScope>();
    return s?.notifier?.value ?? ThemeConfig.notifier.value;
  }
}

class AppTheme {
  /// ساخت ThemeData کامل از پیکربندی — مدرن، گرد، سایه‌دار
  static ThemeData build(ThemeConfig cfg) {
    final p = cfg.palette;
    final r = cfg.baseRadius;
    // پرامپت 3.1 §۹/§۱۵ + پرامپت 3.3 فاز B — توکن شیشه‌ای با کیفیت و شدت کاربر
    final glassBase = GlassTokens.forPreset(cfg.presetEnum);
    final glass = glassBase
        .withQuality(cfg.glassQuality)
        .withIntensity(cfg.glassIntensity);
    final scheme = ColorScheme(
      brightness: p.brightness,
      primary: p.primary,
      onPrimary: p.onPrimary,
      // ارزیابی E-4/E-5 (B2) — ظرف اولیهٔ هماهنگ پالت: حباب‌ها و انتخاب‌ها
      // با کنتراست AA؛ در تم‌های تاریک ظرف تیرهٔ آبی‌رنگ و متن روشن، در تم‌های
      // روشن ظرف کم‌رنگ رنگ اصلی و متن تیره (نسبت‌ها با تست eval قفل می‌شوند)
      primaryContainer: Color.alphaBlend(
          p.primary.withValues(
              alpha: p.brightness == Brightness.dark ? 0.35 : 0.14),
          p.surface),
      onPrimaryContainer: p.textPrimary,
      secondary: p.accent,
      onSecondary: p.brightness == Brightness.dark
          ? Colors.black
          : Colors.white,
      error: p.danger,
      onError: Colors.white,
      surface: p.surface,
      onSurface: p.textPrimary,
      surfaceContainerHighest: p.surfaceAlt,
      outline: p.border,
      outlineVariant: p.border,
    );

    final baseText = ThemeData(
      fontFamily: cfg.effectiveTextFont,
      colorScheme: scheme,
      useMaterial3: true,
    ).textTheme;

    // فاز ۱۲ — سطوح شیشه‌ای: نیمه‌شفاف با رنگ سطحِ واقعی برای کنتراست AA
    // پرامپت 3.3 — آلفای سطح کارت/فیلد با شدت شیشه کاربر مقیاس می‌شود تا
    // اسلایدر «شدت شیشه‌ای بودن» روی کارت‌های معمولی هم اثر واقعی بگذارد
    final glassFillScale = cfg.isGlass
        ? (0.62 * cfg.glassIntensity).clamp(0.40, 0.85)
        : 1.0;
    final glassAltScale = cfg.isGlass
        ? (0.72 * cfg.glassIntensity).clamp(0.50, 0.90)
        : 1.0;
    final surfaceColor =
        cfg.isGlass ? p.surface.withValues(alpha: glassFillScale) : p.surface;
    final surfaceAltColor =
        cfg.isGlass ? p.surfaceAlt.withValues(alpha: glassAltScale) : p.surfaceAlt;
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      extensions: <ThemeExtension<dynamic>>[
        glass,
        // پرامپت 3.4 فاز B — توکن‌های حرکت تم‌آگاه (سند MOTION_SYSTEM_34 §۲)
        MotionTokens.forConfig(cfg),
      ],
      // v3.6.6 (آیتم ۱) — در تم شیشه‌ای، Scaffold شفاف است تا backdrop
      // سراسری (app.dart) از پشت همه صفحه‌ها دیده شود؛ پیش‌تر Scaffoldهای
      // تو‌درتو صفحات، پس‌زمینه مات روی شیشه می‌کشیدند و درخشندگی فقط در
      // خانه/داشبورد حس می‌شد. Scaffoldهایی که پس‌زمینه اختصاصی لازم دارند
      // (مثل اسکنر/دوربین) رنگ صریح دارند و تحت‌تأثیر قرار نمی‌گیرند.
      scaffoldBackgroundColor:
          cfg.isGlass ? Colors.transparent : p.background,
      fontFamily: cfg.effectiveTextFont,
      textTheme: baseText.apply(
        fontSizeFactor: cfg.fontScale,
        fontFamily: cfg.effectiveTextFont,
        bodyColor: p.textPrimary,
        displayColor: p.textPrimary,
      ),
      cardTheme: CardThemeData(
        color: surfaceColor,
        elevation: 2,
        shadowColor: p.brightness == Brightness.dark
            ? Colors.black.withValues(alpha: 0.45)
            : Colors.black.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(r),
          side: BorderSide(color: p.border, width: 0.7),
        ),
        margin: EdgeInsets.zero,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.surface.withValues(alpha: 0.92),
        foregroundColor: p.textPrimary,
        elevation: 0,
        centerTitle: false,
        shape: Border(bottom: BorderSide(color: p.border, width: 0.7)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceAltColor,
        hintStyle: TextStyle(color: p.textSecondary.withValues(alpha: 0.8)),
        labelStyle: TextStyle(color: p.textSecondary),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(r * 0.8),
          borderSide: BorderSide(color: p.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(r * 0.8),
          borderSide: BorderSide(color: p.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(r * 0.8),
          borderSide: BorderSide(color: p.primary, width: 1.6),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(p.surface),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(r * 0.8))),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surface,
        surfaceTintColor: p.surface,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(r * 0.8),
          side: BorderSide(color: p.border, width: 0.7),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surfaceAltColor,
        side: BorderSide(color: p.border, width: 0.7),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(r)),
        // ارزیابی E-4 — فونت متن کاربر روی چیپ‌ها هم اعمال شود (قبلاً چیپ‌ها فونت پیش‌فرض می‌گرفتند)
        labelStyle: TextStyle(
            color: p.textPrimary,
            fontSize: 12,
            fontFamily: cfg.effectiveTextFont),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: p.onPrimary,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(r * 0.8)),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.primary,
          side: BorderSide(color: p.primary.withValues(alpha: 0.55)),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(r * 0.8)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: p.primary),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cfg.isGlass
            ? p.surface.withValues(alpha: 0.92)
            : p.surface,
        surfaceTintColor: p.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(r * 1.2)),
        // v2.2 (مورد ۱۱) — رنگ متن دیالوگ‌ها قابل تنظیم
        titleTextStyle: TextStyle(
            fontFamily: cfg.effectiveTextFont,
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: cfg.dialogColorOverride ?? p.textPrimary),
        contentTextStyle: TextStyle(
            fontFamily: cfg.effectiveTextFont,
            fontSize: 13.5,
            height: 1.6,
            color: cfg.dialogColorOverride ?? p.textPrimary),
      ),
      dividerTheme: DividerThemeData(color: p.border, thickness: 0.7, space: 1),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(p.primary.withValues(alpha: 0.45)),
        radius: const Radius.circular(8),
        thickness: WidgetStatePropertyAll(6.0),
      ),
      // پرامپت 3.4 فاز C — گذار باز شدن صفحه: fade ۲۲۰ms + لغزش ظریف
      // RTL-آگاه با کلید کاربر (motionTransitions — خاموش = فوری)
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.windows: MotionPageTransitionsBuilder(),
          TargetPlatform.android: MotionPageTransitionsBuilder(),
          TargetPlatform.linux: MotionPageTransitionsBuilder(),
          TargetPlatform.macOS: MotionPageTransitionsBuilder(),
        },
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surfaceAltColor,
        contentTextStyle: TextStyle(color: p.textPrimary, fontSize: 13),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(r * 0.8)),
        behavior: SnackBarBehavior.floating,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: p.textSecondary,
        titleTextStyle: TextStyle(
            color: p.textPrimary,
            fontSize: 13.5 * cfg.fontScale,
            fontWeight: FontWeight.w600),
        subtitleTextStyle: TextStyle(
            color: p.textSecondary, fontSize: 12 * cfg.fontScale),
      ),
      progressIndicatorTheme:
          ProgressIndicatorThemeData(color: p.primary, linearTrackColor: p.border),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? p.primary : null),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(4)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: p.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: p.border),
        ),
        textStyle: TextStyle(color: p.textPrimary, fontSize: 11.5),
      ),
    );
  }
}
