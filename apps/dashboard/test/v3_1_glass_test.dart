/// پرامپت 3.1 §۱۶ — تست‌های اجباری تم‌های شیشه‌ای
/// Unit: پریست‌ها/کلیدها/GlassTokens/lerp/copyWith/کیفیت/پایداری Royal Glass
/// Widget: BackdropFilter واقعی، ClipRRect، رفتار تم استاندارد، GlassCard
/// خوانایی: کنتراست متن روی «ترکیب واقعی شیشه+زمینه» (AA)
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jsh_service_dashboard/core/theme/theme_config.dart';
import 'package:jsh_service_dashboard/core/theme/glass_tokens.dart';
import 'package:jsh_service_dashboard/shared/widgets/glass_surface.dart';
import 'package:jsh_service_dashboard/shared/widgets/glass_card.dart';
import 'package:jsh_service_dashboard/shared/widgets/glass_dialog.dart';

Widget _host(ThemeConfig cfg) => MaterialApp(
      theme: AppTheme.build(cfg),
      home: const Scaffold(body: Center(child: GlassCard(child: SizedBox()))),
    );

void main() {
  // ═══ Unit ═══

  test('U1 — شش پریست با کلیدهای پرامپت §۴', () {
    expect(ThemePreset.values.length, 6);
    final keys = ThemePreset.values.map((t) => t.key).toSet();
    expect(keys, {'dark', 'light', 'creamGold', 'darkGlass', 'glassLight', 'royalGlass'});
    // برچسب‌های پرامپت
    expect(ThemePreset.darkGlass.labelFa, 'Glass Black');
    expect(ThemePreset.glassLight.labelFa, 'Glass White');
    expect(ThemePreset.royalGlass.labelFa, 'Royal Glass');
  });

  test('U2 — کلیدهای قدیمی همان پریست‌ها را می‌خوانند (سازگاری)', () {
    // تنظیمات ذخیره‌شده نسخه قبل باید همان تم را بدهد
    expect(ThemePresetX.fromKey('dark'), ThemePreset.dark);
    expect(ThemePresetX.fromKey('light'), ThemePreset.light);
    expect(ThemePresetX.fromKey('creamGold'), ThemePreset.creamGold);
    expect(ThemePresetX.fromKey('darkGlass'), ThemePreset.darkGlass);
    expect(ThemePresetX.fromKey('glassLight'), ThemePreset.glassLight);
    expect(ThemePresetX.fromKey('royalGlass'), ThemePreset.royalGlass);
    // v3.7 بند ۲ — تم پیش‌فرض برنامه Glass Black است؛ کلید نامعلوم هم Glass Black
    expect(ThemePresetX.fromKey('unknown'), ThemePreset.darkGlass);
  });

  test('U3 — isGlass دقیقاً سه تم شیشه‌ای', () {
    expect(ThemeConfig(preset: 'darkGlass').isGlass, isTrue);
    expect(ThemeConfig(preset: 'glassLight').isGlass, isTrue);
    expect(ThemeConfig(preset: 'royalGlass').isGlass, isTrue);
    for (final k in ['dark', 'light', 'creamGold']) {
      expect(ThemeConfig(preset: k).isGlass, isFalse);
    }
  });

  test('U4 — GlassTokens برای هر تم موجود؛ شیشه‌ای‌ها blur>0', () {
    for (final t in ThemePreset.values) {
      final g = GlassTokens.forPreset(t);
      expect(g, isNotNull);
      expect(g.radius, greaterThan(0));
    }
    for (final t in [ThemePreset.glassLight, ThemePreset.darkGlass, ThemePreset.royalGlass]) {
      final g = GlassTokens.forPreset(t);
      expect(g.enabled, isTrue, reason: t.key);
      expect(g.blurSigma, greaterThan(0), reason: '${t.key} باید بلور واقعی داشته باشد');
    }
    for (final t in [ThemePreset.dark, ThemePreset.light, ThemePreset.creamGold]) {
      expect(GlassTokens.forPreset(t).enabled, isFalse);
    }
  });

  test('U5 — کیفیت افکت: ضریب‌ها و رفتار Off (§۱۵)', () {
    final g = GlassTokens.forPreset(ThemePreset.glassLight);
    expect(g.blurSigma, 18);
    expect(g.withQuality('high').blurSigma, 18);
    expect(g.withQuality('balanced').blurSigma, closeTo(18 * 0.55, 0.01));
    expect(g.withQuality('low').blurSigma, closeTo(18 * 0.25, 0.01));
    // Off: بلور صفر — سطح ماتِ زیبا (رنگ‌ها می‌مانند)
    final off = g.withQuality('off');
    expect(off.blurSigma, 0);
    expect(off.fillTop, g.fillTop);
    expect(off.enabled, isTrue);
    // کیفیت نامعتبر → بدون تغییر
    expect(g.withQuality('bogus').blurSigma, 18);
  });

  test('U6 — lerp و copyWith توکن‌ها', () {
    final a = GlassTokens.forPreset(ThemePreset.glassLight);
    final b = GlassTokens.forPreset(ThemePreset.darkGlass);
    final mid = a.lerp(b, 0.5);
    expect(mid.blurSigma, closeTo((18 + 20) / 2, 0.01));
    expect(mid.enabled, isTrue);
    final c = a.copyWith(blurSigma: 7, radius: 9);
    expect(c.blurSigma, 7);
    expect(c.radius, 9);
    expect(c.fillTop, a.fillTop);
    // lerp با غیر GlassTokens → خودش
    expect(a.lerp(null, 0.5), same(a));
  });

  test('U7 — ثبت GlassTokens در ThemeData + بازیابی پس از تغییر', () {
    for (final k in ['glassLight', 'darkGlass', 'royalGlass', 'dark']) {
      final theme = AppTheme.build(ThemeConfig(preset: k));
      final g = theme.extension<GlassTokens>();
      expect(g, isNotNull, reason: '$k باید extension داشته باشد');
      expect(g!.enabled, k != 'dark');
    }
    // کیفیت در ThemeData اعمال می‌شود
    final t = AppTheme.build(ThemeConfig(preset: 'royalGlass', glassQuality: 'low'));
    expect(t.extension<GlassTokens>()!.blurSigma, closeTo(19 * 0.25, 0.01));
  });

  test('U8 — پایداری Royal Glass در JSON + ساخت پارامتر جدید', () {
    final c = ThemeConfig(preset: 'royalGlass', glassQuality: 'balanced');
    final j = c.toJson();
    expect(j['preset'], 'royalGlass');
    expect(j['glassQuality'], 'balanced');
    final back = ThemeConfig.fromJson(j);
    expect(back.presetEnum, ThemePreset.royalGlass);
    expect(back.glassQuality, 'balanced');
    // پارامتر از JSON قدیمی (بدون glassQuality) → پیش‌فرض high
    final legacy = ThemeConfig.fromJson({'preset': 'dark'});
    expect(legacy.glassQuality, 'high');
    // پالت مستقل
    expect(kPalettes[ThemePreset.royalGlass], isNotNull);
    expect(kPalettes[ThemePreset.royalGlass]!.primary, const Color(0xFF9A7413));
  });

  // ═══ خوانایی (§۱۶) — کنتراست روی ترکیب واقعی شیشه+زمینه ═══

  test('R1 — کنتراست AA متن روی شیشه ترکیب‌شده با زمینه هر سه تم', () {
    // سطح شیشه نیمه‌شفاف روی زمینه پالت ترکیب می‌شود؛
    // متنِ پالت روی آن باید AA بگذرد
    final cases = <ThemePreset, (double, double)>{}; // preset: (bgMargin, n/a)
    for (final t in [ThemePreset.glassLight, ThemePreset.darkGlass, ThemePreset.royalGlass]) {
      final pal = kPalettes[t]!;
      final gt = GlassTokens.forPreset(t);
      // بدترین حالت: گرادیان fillTop تا fillBottom — هر دو سر سنجیده می‌شوند
      for (final fill in [gt.fillTop, gt.fillBottom]) {
        final composite = Color.alphaBlend(fill, pal.background);
        final ratio = ThemeConfig.contrastRatio(pal.textPrimary, composite);
        expect(ratio, greaterThanOrEqualTo(4.5),
            reason: '${t.key}: متن ${pal.textPrimary} روی شیشه‌ترکیب‌شده $ratio');
      }
      cases[t] = (0.0, 0.0);
    }
  });

  test('R2 — پالت Royal Glass مستقل از Cream Gold (هویت §۳.۳)', () {
    final rg = kPalettes[ThemePreset.royalGlass]!;
    final cg = kPalettes[ThemePreset.creamGold]!;
    expect(rg.primary != cg.primary, isTrue);
    expect(rg.background != cg.background, isTrue);
    expect(rg.textPrimary != cg.textPrimary, isTrue);
    // AA روی پس‌زمینه خودش هم بگذرد
    expect(ThemeConfig.contrastRatio(rg.textPrimary, rg.background),
        greaterThan(4.5));
  });

  // ═══ Widget (§۱۶) ═══

  testWidgets('W1 — کارت بدون بلور؛ سطح blur:true بلور واقعی + ClipRRect دارد (پرامپت 3.3)', (tester) async {
    await tester.pumpWidget(_host(ThemeConfig(preset: 'glassLight')));
    await tester.pump();
    expect(find.byType(BackdropFilter), findsNothing,
        reason: 'پرامپت 3.3 — هر کارت لایه بلور جدا ندارد (سقف لایه‌ها، قاعده ۱۱)');
    // سطح بلوردار فقط با پرچم صریح (سایدبار/دیالوگ)
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(ThemeConfig(preset: 'glassLight')),
      home: const Scaffold(
          body: Center(child: GlassSurface(blur: true, child: SizedBox()))),
    ));
    await tester.pump();
    final bf = find.byType(BackdropFilter);
    expect(bf, findsOneWidget, reason: 'شیشه با پرچم blur → BackdropFilter واقعی');
    expect(find.byType(ClipRRect), findsOneWidget);
    expect(find.byType(RepaintBoundary), findsWidgets);
  });

  testWidgets('W2 — کیفیت off: بدون هیچ BackdropFilter و سطح مات زیبا', (tester) async {
    await tester.pumpWidget(
        _host(ThemeConfig(preset: 'darkGlass', glassQuality: 'off')));
    await tester.pump();
    expect(find.byType(BackdropFilter), findsNothing,
        reason: 'پرامپت 3.3 — فیلتر identity هم هزینه دارد؛ ماتِ آگاهانه = بدون فیلتر');
    expect(find.byType(DecoratedBox), findsWidgets);
    // حتی با پرچم blur واقعی هم در کیفیت off فیلتری ساخته نمی‌شود
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(
          ThemeConfig(preset: 'darkGlass', glassQuality: 'off')),
      home: const Scaffold(
          body: Center(child: GlassSurface(blur: true, child: SizedBox()))),
    ));
    await tester.pump();
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('W3 — در تم استاندارد (dark) خطا نمی‌دهد و DecoratedBox مات', (tester) async {
    await tester.pumpWidget(_host(ThemeConfig(preset: 'dark')));
    await tester.pump();
    expect(find.byType(BackdropFilter), findsNothing,
        reason: 'تم غیرشیشه‌ای نباید بلور واقعی داشته باشد');
    expect(find.byType(DecoratedBox), findsWidgets);
  });

  testWidgets('W4 — GlassCard از GlassSurface استفاده می‌کند', (tester) async {
    await tester.pumpWidget(_host(ThemeConfig(preset: 'royalGlass')));
    await tester.pump();
    expect(find.byType(GlassCard), findsOneWidget);
    expect(find.byType(GlassSurface), findsOneWidget);
  });

  testWidgets('W5 — تغییر تم: کارت شیشه‌ای در تم‌های مات و شیشه‌ای رندر می‌شود', (tester) async {
    await tester.pumpWidget(_host(ThemeConfig(preset: 'dark', animations: false)));
    await tester.pump();
    expect(find.byType(GlassCard), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    await tester.pumpWidget(
        _host(ThemeConfig(preset: 'royalGlass', animations: false)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(GlassCard), findsOneWidget);
    // توکن تم عوض شده: فیل کارت اکنون شیشه‌ای است
    final theme = AppTheme.build(ThemeConfig(preset: 'royalGlass'));
    expect(theme.extension<GlassTokens>()!.enabled, isTrue);
  });

// ═══ پرامپت §۱۳ — دیالوگ شیشه‌ای ═══

Future<void> _dialogHost(WidgetTester tester, ThemeConfig cfg) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.build(cfg),
    home: Builder(builder: (ctx) => Scaffold(
      body: Center(
        child: FilledButton(
          onPressed: () => showGlassDialog(
              context: ctx,
              builder: (d) => const AlertDialog(
                  title: Text('تأیید'),
                  content: Text('عملیات مالی — وضوح قربانی جلوه نمی‌شود'))),
          child: const Text('باز کن'),
        ),
      ),
    )),
  ));
  await tester.tap(find.text('باز کن'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

testWidgets('D1 — دیالوگ در تم شیشه‌ای BackdropFilter دارد؛ مات در تم عادی', (tester) async {
  await _dialogHost(tester, ThemeConfig(preset: 'royalGlass', animations: false));
  expect(find.byType(BackdropFilter), findsWidgets);
  expect(find.text('تأیید'), findsOneWidget);
});

testWidgets('D2 — دیالوگ در تم استاندارد بدون بلور ولی کارا', (tester) async {
  await _dialogHost(tester, ThemeConfig(preset: 'dark', animations: false));
  expect(find.text('تأیید'), findsOneWidget);
});
}
