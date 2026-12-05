/// پرامپت 3.3 فاز D — گاردهای اجباری تم‌های شیشه‌ای
/// WC1: کنتراست AA بدترین‌حالت (زمینه + حباب ۱۰٪ + فیل + لایه بازتاب)
///       برای هر ۳ تم × هر دو انتهای گرادیان × شدت ۰٫۷/۱٫۰/۱٫۳ × حالت مات
/// WC2: سواچ انتخاب تم دقیقاً از پالت همان تم (رفع هاردکد طلایی G-1)
/// WC3: کارت بدون BackdropFilter؛ بلور فقط با پرچم blur؛ off هیچ فیلتری
/// WC4: حباب‌های پس‌زمینه با کلید glassBackdrop
/// WC5: پایداری پارامترهای جدید شیشه در JSON + پیش‌فرض‌های JSON قدیمی
/// WC6: کلید glassOnDialogs در showGlassDialog
/// WC7: تزریق withIntensity در AppTheme.build
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jsh_service_dashboard/core/theme/theme_config.dart';
import 'package:jsh_service_dashboard/core/theme/glass_tokens.dart';
import 'package:jsh_service_dashboard/shared/widgets/glass_surface.dart';
import 'package:jsh_service_dashboard/shared/widgets/glass_card.dart';
import 'package:jsh_service_dashboard/shared/widgets/glass_backdrop.dart';
import 'package:jsh_service_dashboard/shared/widgets/glass_dialog.dart';
import 'package:jsh_service_dashboard/shared/widgets/theme_swatch_icon.dart';

const _glassPresets = [
  ThemePreset.darkGlass,
  ThemePreset.glassLight,
  ThemePreset.royalGlass,
];

/// انتهای گرادیان پس‌زمینه هر تم (GlassBackdrop) — برای بدترین‌حالت:
/// تم تیره روشن‌ترین انتهای گرادیان، تم روشن تاریک‌ترین انتهای گرادیان
Color _backdropExtreme(ThemePreset t, {required bool brightest}) {
  final isDark = kPalettes[t]!.brightness == Brightness.dark;
  const darkSide = [Color(0xFF080D18), Color(0xFF14223A), Color(0xFF0B1527)];
  const lightSide = [Color(0xFFEAF1FC), Color(0xFFDCE8F7), Color(0xFFF9FBFF)];
  const royalSide = [Color(0xFFFBF6E9), Color(0xFFFDFBF3), Color(0xFFFFFAF0)];
  final side = t == ThemePreset.royalGlass
      ? royalSide
      : isDark
          ? darkSide
          : lightSide;
  // روشنایی‌سنج: نسبت کنتراست با سیاه با L هم‌نرخ است (monotonic) —
  // بدون sort (لیست const تغییرناپذیر است)
  double lumProxy(Color c) =>
      ThemeConfig.contrastRatio(c, const Color(0xFF000000));
  return side.reduce((a, b) {
    final cmp = lumProxy(a).compareTo(lumProxy(b));
    return brightest ? (cmp >= 0 ? a : b) : (cmp <= 0 ? a : b);
  });
}

/// ترکیب بدترین‌حالت زیر متن: زمینه ← حباب ۱۰٪ ← فیل ← لایه بازتاب
/// (ترتیب واقعی رندر در GlassBackdrop + GlassSurface)
List<Color> _worstCaseSurfaces(ThemePreset t, GlassTokens tok) {
  final pal = kPalettes[t]!;
  final darkText = pal.brightness == Brightness.light;
  // حباب تاکیدی با آلفای ۰٫۱۰ (پرامپت 3.3 — بیشینه واقعی رندر)
  final base = Color.alphaBlend(
      tok.accentGlow.withValues(alpha: 0.10),
      _backdropExtreme(t, brightest: !darkText));
  return [
    Color.alphaBlend(tok.fillTop, base),
    Color.alphaBlend(tok.fillBottom, base),
    // لایه بازتاب روی فیل (بالای سطح — توکن‌محور مثل GlassSurface:
    // highlight×۰٫۴ و accentGlow×۰٫۳)
    Color.alphaBlend(
        tok.highlight.withValues(alpha: tok.highlight.a * 0.4),
        Color.alphaBlend(tok.fillTop, base)),
    Color.alphaBlend(
        tok.accentGlow.withValues(alpha: tok.accentGlow.a * 0.3),
        Color.alphaBlend(tok.fillBottom, base)),
  ];
}

void main() {
  // ═══ WC1 — کنتراست AA بدترین‌حالت ═══

  test('WC1-A — متن اصلی و ثانویه روی بدترین‌حالت شیشه در همه شدت‌ها ≥ ۴٫۵', () {
    for (final t in _glassPresets) {
      final pal = kPalettes[t]!;
      final base = GlassTokens.forPreset(t);
      for (final intensity in const [0.7, 1.0, 1.3]) {
        final tok = base.withIntensity(intensity);
        for (final surface in _worstCaseSurfaces(t, tok)) {
          final r1 = ThemeConfig.contrastRatio(pal.textPrimary, surface);
          expect(r1, greaterThanOrEqualTo(4.5),
              reason: '${t.key} شدت=$intensity متن اصلی روی $surface → $r1');
          final r2 = ThemeConfig.contrastRatio(pal.textSecondary, surface);
          expect(r2, greaterThanOrEqualTo(4.5),
              reason: '${t.key} شدت=$intensity متن ثانویه روی $surface → $r2');
        }
      }
    }
  });

  test('WC1-B — حالت مات (کیفیت خاموش: فیل +۰٫۲۶) هم AA', () {
    for (final t in _glassPresets) {
      final pal = kPalettes[t]!;
      final base = GlassTokens.forPreset(t);
      double boostAlpha(Color c) => (c.a + 0.26).clamp(0.0, 0.98);
      final matte = base.copyWith(
        fillTop: base.fillTop.withValues(alpha: boostAlpha(base.fillTop)),
        fillBottom: base.fillBottom.withValues(alpha: boostAlpha(base.fillBottom)),
      );
      for (final surface in _worstCaseSurfaces(t, matte)) {
        expect(ThemeConfig.contrastRatio(pal.textPrimary, surface),
            greaterThanOrEqualTo(4.5),
            reason: '${t.key} حالت مات روی $surface');
        expect(ThemeConfig.contrastRatio(pal.textSecondary, surface),
            greaterThanOrEqualTo(4.5),
            reason: '${t.key} حالت مات روی $surface');
      }
    }
  });

  test('WC1-C — باگ قدیمی: هاردکد Gold روی سواچ Glass Black دیگر ممکن نیست', () {
    // اگر آیکن طلایی 0xD4A437 برای Glass Black برگردد، رنگ دیسک سواچ
    // با پالت تم نمی‌خواند — گارد WC2 این را می‌شکند؛ این تست قرارداد را
    // مستند می‌کند: accent واقعی Glass Black فیروزه‌ای است نه طلایی
    expect(kPalettes[ThemePreset.darkGlass]!.accent, const Color(0xFF35D6C9));
    expect(
        kPalettes[ThemePreset.darkGlass]!.accent, isNot(const Color(0xFFD4A437)));
  });

  // ═══ WC2 — سواچ از پالت واقعی ═══

  testWidgets('WC2 — هر لایه سواچ دقیقاً رنگ پالت همان تم است', (tester) async {
    for (final t in ThemePreset.values) {
      final pal = kPalettes[t]!;
      final gt = GlassTokens.forPreset(t);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Center(child: ThemeSwatchIcon(t, size: 24))),
      ));
      await tester.pump();
      final boxes = tester
          .widgetList<Container>(find.byType(Container))
          .where((c) => c.decoration is BoxDecoration)
          .toList();
      final decos = boxes.map((c) => c.decoration! as BoxDecoration).toList();
      // دیسک میانی = primary و نقطه مرکزی = accent (بدون هیچ رنگ ثابت)
      expect(decos.any((d) => d.color == pal.primary), isTrue,
          reason: '${t.key}: دیسک سواچ باید primary تم باشد');
      expect(decos.any((d) => d.color == pal.accent), isTrue,
          reason: '${t.key}: نقطه سواچ باید accent تم باشد');
      // حلقه بیرونی: تم مات = رنگ زمینه؛ تم شیشه‌ای = گرادیان فیل روی زمینه
      if (gt.enabled) {
        expect(
            decos.any((d) =>
                d.gradient is LinearGradient &&
                (d.gradient! as LinearGradient).colors.length == 2),
            isTrue,
            reason: '${t.key}: سواچ شیشه‌ای باید گرادیان فیل داشته باشد');
      } else {
        expect(decos.any((d) => d.color == pal.background), isTrue,
            reason: '${t.key}: حلقه سواش باید زمینه تم باشد');
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  // ═══ WC3 — معماری بلور (پرامپت 3.3: سقف لایه‌ها) ═══

  Widget surfaceHost(ThemeConfig cfg, {required bool blur}) => MaterialApp(
        theme: AppTheme.build(cfg),
        home: Scaffold(
            body: Center(child: GlassSurface(blur: blur, child: const SizedBox()))),
      );

  testWidgets('WC3-A — کارت شیشه‌ای (blur:false) بدون BackdropFilter', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(ThemeConfig(preset: 'glassLight')),
      home: const Scaffold(body: Center(child: GlassCard(child: SizedBox()))),
    ));
    await tester.pump();
    expect(find.byType(BackdropFilter), findsNothing,
        reason: 'هر کارت نباید لایه بلور جدا داشته باشد (قاعده ۱۱)');
  });

  testWidgets('WC3-B — سطح با blur:true بلور واقعی دارد (سایدبار/دیالوگ)', (tester) async {
    await tester.pumpWidget(surfaceHost(ThemeConfig(preset: 'darkGlass'), blur: true));
    await tester.pump();
    expect(find.byType(BackdropFilter), findsOneWidget);
  });

  testWidgets('WC3-C — کیفیت off: هیچ BackdropFilter حتی با blur:true', (tester) async {
    await tester.pumpWidget(surfaceHost(
        ThemeConfig(preset: 'darkGlass', glassQuality: 'off'),
        blur: true));
    await tester.pump();
    expect(find.byType(BackdropFilter), findsNothing,
        reason: 'فیلتر identity هم هزینه دارد — ماتِ آگاهانه بدون فیلتر');
    expect(find.byType(DecoratedBox), findsWidgets);
  });

  // ═══ WC4 — حباب‌های پس‌زمینه ═══

  Widget backdropHost(ThemeConfig cfg) => MaterialApp(
        theme: AppTheme.build(cfg),
        home: AppThemeScope(
          notifier: ThemeConfig.notifier,
          child: Builder(builder: (ctx) => GlassBackdrop(
              child: Container(key: const Key('content')))),
        ),
      );

  testWidgets('WC4-A — تم شیشه‌ای: دو حباب با آلفای ≤ ۰٫۱۵', (tester) async {
    ThemeConfig.notifier.value = ThemeConfig(preset: 'darkGlass');
    await tester.pumpWidget(backdropHost(ThemeConfig(preset: 'darkGlass')));
    await tester.pump();
    final filters = tester.widgetList<ImageFiltered>(find.byType(ImageFiltered));
    expect(filters.length, 2, reason: 'دو حباب رنگی');
    final bubbleDecos = tester
        .widgetList<Container>(find.descendant(
            of: find.byType(ImageFiltered),
            matching: find.byType(Container)))
        .where((c) => c.decoration is BoxDecoration)
        .map((c) => c.decoration! as BoxDecoration)
        .toList();
    expect(bubbleDecos.length, greaterThanOrEqualTo(2));
    for (final d in bubbleDecos) {
      expect(d.color, isNotNull);
      expect(d.color!.a, lessThanOrEqualTo(0.15),
          reason: 'پرامپت 3.3 — آلفای حباب بیشینه ۰٫۱۰ تا متن درهم نریزد');
    }
  });

  testWidgets('WC4-B — glassBackdrop=false: بدون حباب ولی زمینه هست', (tester) async {
    ThemeConfig.notifier.value = ThemeConfig(
        preset: 'darkGlass', glassBackdrop: false);
    await tester.pumpWidget(backdropHost(
        ThemeConfig(preset: 'darkGlass', glassBackdrop: false)));
    await tester.pump();
    expect(find.byType(ImageFiltered), findsNothing,
        reason: 'کلید خاموش = هیچ حبابی رندر نمی‌شود');
    expect(find.byKey(const Key('content')), findsOneWidget);
  });

  // ═══ WC5 — پایداری پارامترهای شیشه ═══

  test('WC5 — JSON roundtrip پارامترهای جدید + پیش‌فرض JSON قدیمی', () {
    final c = ThemeConfig(
        preset: 'royalGlass',
        glassIntensity: 1.15,
        glassBackdrop: false,
        glassOnDialogs: false);
    final back = ThemeConfig.fromJson(c.toJson());
    expect(back.glassIntensity, 1.15);
    expect(back.glassBackdrop, isFalse);
    expect(back.glassOnDialogs, isFalse);
    // JSON قدیمی نسخه‌های قبل → پیش‌فرض‌های امن
    final legacy = ThemeConfig.fromJson({'preset': 'glassLight'});
    expect(legacy.glassIntensity, 1.0);
    expect(legacy.glassBackdrop, isTrue);
    expect(legacy.glassOnDialogs, isTrue);
  });

  // ═══ WC6 — کلید دیالوگ شیشه‌ای ═══

  Future<void> dialogHost(WidgetTester tester, ThemeConfig cfg) async {
    ThemeConfig.notifier.value = cfg;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(cfg),
      home: Builder(builder: (ctx) => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () => showGlassDialog(
                context: ctx,
                builder: (d) => const AlertDialog(title: Text('تأیید'))),
            child: const Text('باز کن'),
          ),
        ),
      )),
    ));
    await tester.tap(find.text('باز کن'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('WC6-A — glassOnDialogs=true: دیالوگ شیشه‌ای بلور دارد', (tester) async {
    await dialogHost(tester, ThemeConfig(preset: 'royalGlass'));
    expect(find.byType(BackdropFilter), findsWidgets);
    expect(find.text('تأیید'), findsOneWidget);
  });

  testWidgets('WC6-B — glassOnDialogs=false: دیالوگ مات استاندارد', (tester) async {
    await dialogHost(tester,
        ThemeConfig(preset: 'royalGlass', glassOnDialogs: false));
    expect(find.text('تأیید'), findsOneWidget);
    // پوسته شیشه‌ای فعال نیست: نه بلور و نه لبه شیشه
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(ClipRRect), findsNothing);
  });

  // ═══ WC7 — تزریق شدت در ThemeData ═══

  test('WC7 — AppTheme.build شدت شیشه را در توکن اعمال می‌کند', () {
    final base = GlassTokens.forPreset(ThemePreset.glassLight);
    final theme = AppTheme.build(
        ThemeConfig(preset: 'glassLight', glassIntensity: 0.7));
    final tok = theme.extension<GlassTokens>()!;
    expect(tok.fillTop.a, closeTo(base.fillTop.a * 0.7, 0.01));
    expect(tok.blurSigma, base.blurSigma,
        reason: 'شدت نباید سیگما را تغییر دهد');
    // سقف: شدت ۱٫۳ روی فیل ۸۰٪ → clamp در ۰٫۹۸
    final hi = AppTheme.build(
            ThemeConfig(preset: 'royalGlass', glassIntensity: 1.3))
        .extension<GlassTokens>()!;
    expect(hi.fillTop.a, lessThanOrEqualTo(0.99));
  });
}
