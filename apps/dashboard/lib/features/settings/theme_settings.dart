/// تم و ظاهر — شخصی‌سازی کامل با ریز جزئیات (قاعده بازطراحی)
/// سه تم پیش‌فرض + رنگ تاکیدی + گردی + فونت متن/اعداد ویندوز + اندازه و چگالی
/// + انیمیشن‌ها + فرمان سراسری shrink-to-fit + نمودارها در داشبورد
library;

import 'package:flutter/material.dart';

import '../../core/services/font_service.dart';
import '../../core/theme/theme_config.dart';
import '../../core/utils.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/glass_surface.dart';
import '../../core/theme/glass_tokens.dart';
import '../../shared/widgets/hover_tile.dart';
import '../../shared/motion/motion_widgets.dart';
import '../../shared/charts/modern_charts.dart';

class ThemeSettingsPage extends StatefulWidget {
  const ThemeSettingsPage({super.key});

  @override
  State<ThemeSettingsPage> createState() => _ThemeSettingsPageState();
}

class _ThemeSettingsPageState extends State<ThemeSettingsPage> {
  List<String> fonts = const ['Vazirmatn'];
  bool savingFont = false;

  @override
  void initState() {
    super.initState();
    _loadFonts();
  }

  Future<void> _loadFonts() async {
    try {
      final list = await FontService.listSystemFonts();
      if (mounted) setState(() => fonts = list);
    } catch (_) {}
  }

  Future<void> _pickFont({required bool forNumbers}) async {
    setState(() => savingFont = true);
    try {
      final cfg = ThemeConfig.notifier.value;
      final current =
          forNumbers ? cfg.numberFontFamily : cfg.textFontFamily;
      final picked = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(forNumbers ? 'فونت نمایش اعداد' : 'فونت متن برنامه'),
          content: SizedBox(
            width: 340,
            height: 380,
            child: StatefulBuilder(
              builder: (context, setLocal) {
                var shown = fonts;
                return Column(
                  children: [
                    TextField(
                      decoration:
                          const InputDecoration(hintText: 'جستجوی فونت...'),
                      onChanged: (q) => setLocal(() {
                        shown = fonts
                            .where((f) => f.toLowerCase().contains(q.toLowerCase()))
                            .toList();
                      }),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: shown.length,
                        itemBuilder: (_, i) => ListTile(
                          dense: true,
                          // پیش‌نمایش واقعی هر فونت اگر بارگذاری شده باشد
                          title: Text(shown[i],
                              style: TextStyle(
                                  fontSize: 13.5,
                                  fontFamily:
                                      shown[i] == 'Vazirmatn' ? 'Vazirmatn' : null)),
                          subtitle: Text(
                              shown[i] == 'Vazirmatn'
                                  ? 'فونت داخلی برنامه'
                                  : 'فونت سیستم',
                              style: const TextStyle(fontSize: 10.5)),
                          trailing: current == shown[i]
                              ? Icon(Icons.check,
                                  size: 17, color: Theme.of(context).colorScheme.primary)
                              : null,
                          onTap: () => Navigator.pop(ctx, shown[i]),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف')),
          ],
        ),
      );
      if (picked == null) return;
      final path = await FontService.findFontFile(picked);
      final ok = path == null || await FontService.loadDynamicFont(picked, path);
      if (!ok) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('بارگذاری فونت ناموفق بود — فونت دیگر را انتخاب کنید')));
        }
        return;
      }
      final c2 = forNumbers
          ? cfg.copyWith(numberFontFamily: picked, numberFontPath: path ?? '')
          : cfg.copyWith(textFontFamily: picked, textFontPath: path ?? '');
      await ThemeConfig.save(c2);
    } finally {
      if (mounted) setState(() => savingFont = false);
    }
  }

  Future<void> _update(ThemeConfig Function(ThemeConfig) edit) async {
    await ThemeConfig.save(edit(ThemeConfig.notifier.value));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cfg = ThemeConfig.notifier.value;
    final p = cfg.palette;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ListView(
          children: [
            AppText('تم و ظاهر — شخصی‌سازی کامل',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            // ── سه تم پیش‌فرض ──
            _section('تم پیش‌فرض', p),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final preset in ThemePreset.values)
                  _presetCard(preset, cfg.preset == preset.key),
              ],
            ),
            const SizedBox(height: 14),
            // ── پرامپت 3.3 فاز E — تنظیمات و شخصی‌سازی تم شیشه‌ای ──
            _section('تنظیمات تم شیشه‌ای — فقط در تم‌های شیشه‌ای فعال است', p),
            if (cfg.isGlass) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in const [
                    ('high', 'بالا'),
                    ('balanced', 'متعادل'),
                    ('low', 'پایین'),
                    ('off', 'خاموش (مات)'),
                  ])
                    ChoiceChip(
                      label: AppText(q.$2),
                      selected: cfg.glassQuality == q.$1,
                      onSelected: (_) => _update(
                          (c) => c.copyWith(glassQuality: q.$1)),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              _slider('شدت شیشه‌ای بودن (شفافیت فیل و بازتاب)',
                  cfg.glassIntensity, 0.7, 1.3,
                  (v) => _update((c) => c.copyWith(glassIntensity: v)),
                  display:
                      '${toPersianDigits('${(cfg.glassIntensity * 100).round()}')}٪'),
              _toggle(
                'حباب‌های رنگی پس‌زمینه',
                'دو حباب محو پشت محتوا تا شیشه دیده شود؛ خاموش = زمینه ساده‌تر و سرعت بیشتر.',
                cfg.glassBackdrop,
                (v) => _update((c) => c.copyWith(glassBackdrop: v)),
              ),
              _toggle(
                'دیالوگ‌های شیشه‌ای',
                'خاموش = همه دیالوگ‌ها با سطح مات استاندارد — بیشترین وضوح متن.',
                cfg.glassOnDialogs,
                (v) => _update((c) => c.copyWith(glassOnDialogs: v)),
              ),
              const SizedBox(height: 8),
              // پیش‌نمایش زنده سطح شیشه با تنظیمات جاری (توکن واقعی تم)
              GlassSurface(
                borderRadius: BorderRadius.circular(cfg.baseRadius),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText('پیش‌نمایش سطح شیشه با تنظیمات جاری',
                        style: TextStyle(
                            fontSize: 13.5 * cfg.fontScale,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 5),
                    AppText(
                        'متن نمونه روی شیشه — وضوح کامل در هر شدت و کیفیتی تضمین شده است.',
                        style: TextStyle(
                            fontSize: 12 * cfg.fontScale,
                            color: p.textSecondary)),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              AppText(
                  'کیفیت پایین/خاموش برای دستگاه‌های ضعیف؛ متن در همه حالت‌ها با گارد کنتراست AA محافظت می‌شود.',
                  style: TextStyle(fontSize: 11.5, color: p.textSecondary)),
            ] else
              AppText(
                  'برای دیدن تنظیمات شیشه، ابتدا یکی از تم‌های شیشه‌ای (Glass Black / Glass White / Royal Glass) را انتخاب کنید.',
                  style: TextStyle(fontSize: 11.5, color: p.textSecondary)),
            const SizedBox(height: 14),
            // ── پرامپت 3.4 فاز E — حرکت و انیمیشن (کلیدهای تفکیکی هر دسته) ──
            _section('حرکت و انیمیشن — هر قابلیت جداگانه روشن/خاموش', p),
            _toggle(
              'انیمیشن‌های کل برنامه (کلید مرجع)',
              'خاموش = همه حرکت‌ها فوری؛ حتی اگر کلیدهای زیر روشن باشند.',
              cfg.animations,
              (v) => _update((c) => c.copyWith(animations: v)),
            ),
            _toggle(
              'حرکت موس روی منوها، تب‌ها و کارت‌ها',
              'تأکید ظریف مرز و رنگ هنگام hover؛ خاموش = کاملاً ساکن.',
              cfg.motionHover,
              (v) => _update((c) => c.copyWith(motionHover: v)),
            ),
            _toggle(
              'انیمه کلیک دکمه‌ها',
              'فشرده‌شدن ظریف دکمه هنگام کلیک؛ خاموش = بازخورد استاندارد فلاتر.',
              cfg.motionClick,
              (v) => _update((c) => c.copyWith(motionClick: v)),
            ),
            _toggle(
              'گذار باز شدن صفحه و بخش‌ها',
              'fade + لغزش ظریف ۲۲۰ میلی‌ثانیه؛ خاموش = تعویض فوری.',
              cfg.motionTransitions,
              (v) => _update((c) => c.copyWith(motionTransitions: v)),
            ),
            _toggle(
              'ورود پله‌ای اجزای جدید',
              'نشستن پله‌ای کارت‌های داشبورد و بخش‌های تازه؛ خاموش = بدون حرکت ورود.',
              cfg.motionEntrance,
              (v) => _update((c) => c.copyWith(motionEntrance: v)),
            ),
            _toggle(
              'نورپردازی متناسب با تم',
              'درخشش رنگ تم روی لبه هنگام hover/کلیک — با BoxShadow سبک، بدون فیلتر سنگین.',
              cfg.motionLighting,
              (v) => _update((c) => c.copyWith(motionLighting: v)),
            ),
            const SizedBox(height: 8),
            // پیش‌نمایش زنده حرکت — hover کارت + فشار دکمه با تنظیمات جاری
            MotionHover(
              enabled: cfg.hoverMotionEnabled,
              radius: BorderRadius.circular(cfg.baseRadius),
              child: GlassSurface(
                borderRadius: BorderRadius.circular(cfg.baseRadius),
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppText('پیش‌نمایش حرکت — موس را روی این کارت ببرید',
                              style: TextStyle(
                                  fontSize: 13.5 * cfg.fontScale,
                                  fontWeight: FontWeight.bold)),
                          const SizedBox(height: 5),
                          AppText(
                              'مرز و نور تم با hover ظاهر می‌شود؛ دکمه سمت چپ را هم کلیک کنید.',
                              style: TextStyle(
                                  fontSize: 12 * cfg.fontScale,
                                  color: p.textSecondary)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    MotionPress(
                      enabled: cfg.clickMotionEnabled,
                      child: FilledButton(
                        onPressed: () {},
                        child: AppText('کلیک کنید'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            AppText(
                'همه حرکت‌ها event-محور و کوتاه‌اند (≤۳۰۰ms) — روی رم ۴ گیگ روان؛ ویندوز ضعیف: کافی است «انیمیشن‌های کل برنامه» را خاموش کنید.',
                style: TextStyle(fontSize: 11.5, color: p.textSecondary)),
            const SizedBox(height: 14),
            // ── رنگ تاکیدی ──
            _section('رنگ تاکیدی (روی همه اجزای تم اعمال می‌شود)', p),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final hex in const [
                  '', '2563EB', '4F8CFF', '0EA5E9', '10B981', 'F59E0B',
                  'EF4444', '8B5CF6', 'EC4899', 'A8761F', 'D4A437',
                ])
                  GestureDetector(
                    onTap: () => _update((c) => c.copyWith(accentHex: hex)),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: hex.isEmpty
                            ? kPalettes[cfg.presetEnum]!.primary
                            : Color(int.parse('FF$hex', radix: 16)),
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: cfg.accentHex == hex
                                ? p.textPrimary
                                : p.border,
                            width: cfg.accentHex == hex ? 2.4 : 1),
                      ),
                      child: hex.isEmpty
                          ? Icon(Icons.auto_awesome,
                              size: 15,
                              color: kPalettes[cfg.presetEnum]!.onPrimary)
                          : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            // ── فونت‌ها ──
            _section('فونت متن و فونت اعداد — از فونت‌های نصب‌شده ویندوز', p),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _fontCard(
                  'فونت متن برنامه',
                  cfg.effectiveTextFont,
                  Icons.text_fields,
                  onPick: () => _pickFont(forNumbers: false),
                ),
                _fontCard(
                  'فونت نمایش اعداد (در کل برنامه)',
                  cfg.effectiveNumberFont,
                  Icons.pin,
                  onPick: () => _pickFont(forNumbers: true),
                ),
                if (savingFont)
                  const SizedBox(
                      width: 40,
                      height: 40,
                      child: Padding(
                          padding: EdgeInsets.all(8),
                          child: CircularProgressIndicator(strokeWidth: 2))),
              ],
            ),
            // R10/PRN-006 — فونت‌های منتخب در چاپ‌های PDF هم اعمال می‌شوند
            _toggle(
              'اعمال فونت‌های بالا در چاپ (PDF)',
              'فونت متن و فونت اعداد در رسیدها، فاکتورها و فیش‌های چاپی هم به‌کار می‌رود؛ فونت بدون پوشش گلیف فارسی چاپ، خودکار به وزیرمتن برنامه برمی‌گردد',
              cfg.printUsesThemeFonts,
              (v) => _update((c) => c.copyWith(printUsesThemeFonts: v)),
            ),
            const SizedBox(height: 14),
            // ── اسلایدرها ──
            _section('گردی گوشه‌ها، اندازه متن، چگالی (ارتفاع سطرها)', p),
            _slider('گردی گوشه‌ها', cfg.radiusScale, 0.6, 2.0,
                (v) => _update((c) => c.copyWith(radiusScale: v)),
                display: '${toPersianDigits('${(cfg.radiusScale * 100).round()}')}٪'),
            _slider('اندازه متن', cfg.fontScale, 0.85, 1.35,
                (v) => _update((c) => c.copyWith(fontScale: v)),
                display: '${toPersianDigits('${(cfg.fontScale * 100).round()}')}٪'),
            _slider('چگالی و ارتفاع سطر جدول‌ها', cfg.density, 0.85, 1.5,
                (v) => _update((c) => c.copyWith(density: v)),
                display: '${toPersianDigits('${(cfg.density * 100).round()}')}٪'),
            const SizedBox(height: 14),
            // ── v2.2 (مورد ۱۱) — رنگ‌های قابل تنظیم ──
            _section('رنگ‌های برنامه — هر رنگ را خودتان انتخاب کنید', p),
            _colorRow('رنگ فونت نوشتار (کل برنامه)', cfg.textColorHex,
                (hex) => _update((c) => c.copyWith(textColorHex: hex))),
            _colorRow('رنگ فونت اعداد', cfg.numberColorHex,
                (hex) => _update((c) => c.copyWith(numberColorHex: hex))),
            _colorRow('رنگ فونت دیالوگ‌ها', cfg.dialogColorHex,
                (hex) => _update((c) => c.copyWith(dialogColorHex: hex))),
            _colorRow('رنگ نمودارها', cfg.chartColorHex,
                (hex) => _update((c) => c.copyWith(chartColorHex: hex))),
            _colorRow('رنگ فونت تقویم‌ها', cfg.calendarColorHex,
                (hex) => _update((c) => c.copyWith(calendarColorHex: hex))),
            const SizedBox(height: 14),
            // ── کلیدها ──
            _section('رفتار برنامه', p),
            _toggle(
              'فرمان shrink-to-fit سراسری — هیچ متن و عددی از کادر بیرون نمی‌زند',
              'با فعال بودن، حتی پس از تغییر فونت، همه متن‌ها در ویندوز و موبایل داخل کادر خود کوچک می‌شوند.',
              cfg.shrinkToFit,
              (v) => _update((c) => c.copyWith(shrinkToFit: v)),
            ),
            _toggle(
              'انیمیشن‌ها (حرکت موس، ترنزیشن صفحات، نمودارها)',
              'روی سیستم‌های بسیار ضعیف می‌توانید خاموش کنید.',
              cfg.animsEnabled,
              (v) => _update((c) => c.copyWith(animations: v)),
            ),
            _toggle(
              'نمایش نمودارها در داشبورد',
              'دایره‌ای وضعیت، خطی درآمد و پیش‌بینی، میله‌ای قابل وصول.',
              cfg.showChartsOnDashboard,
              (v) => _update((c) => c.copyWith(showChartsOnDashboard: v)),
            ),
            const SizedBox(height: 14),
            // ── پیش‌نمایش زنده ──
            _section('پیش‌نمایش زنده', p),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText('نمونه متن برنامه با فونت فعلی',
                        style: TextStyle(
                            fontSize: 15 * cfg.fontScale,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    AppText(
                        'رسید سپردن دستگاه — مشتری: علی رضایی — گوشی iPhone 13',
                        style: TextStyle(
                            fontSize: 13 * cfg.fontScale,
                            color: p.textSecondary)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        AppNumText(
                            'مبلغ فاکتور: ${money(1234567)} تومان',
                            style: TextStyle(
                                fontSize: 14 * cfg.fontScale,
                                fontWeight: FontWeight.bold,
                                color: p.primary)),
                        const SizedBox(width: 16),
                        AppNumText('تاریخ: ${shamsiDate(DateTime.now())}',
                            style: TextStyle(
                                fontSize: 13 * cfg.fontScale,
                                color: p.textSecondary)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // نمونه نمودار کوچک
                    SizedBox(
                      height: 90,
                      child: LineChart(
                        points: const [
                          ChartPoint('۱', 300),
                          ChartPoint('۲', 520),
                          ChartPoint('۳', 410),
                          ChartPoint('۴', 640),
                          ChartPoint('۵', 700),
                        ],
                        height: 90,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                MotionPress(
                  enabled: cfg.clickMotionEnabled,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final c = ThemeConfig();
                      // بارگذاری مجدد فونت‌های انتخابی پیش‌فرض
                      await ThemeConfig.save(c);
                    },
                    icon: const Icon(Icons.restart_alt, size: 18),
                    label: const Text('بازگشت به پیش‌فرض برنامه'),
                  ),
                ),
                const SizedBox(width: 10),
                AppText('تغییرات بلافاصله اعمال و ذخیره می‌شوند.',
                    style: TextStyle(
                        fontSize: 11.5, color: p.textSecondary)),
              ],
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, p) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppText(title,
          style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: p.textSecondary)),
    );
  }

  Widget _presetCard(ThemePreset preset, bool active) {
    final pal = kPalettes[preset]!;
    final cfg = ThemeConfig.notifier.value;
    return HoverTile(
      active: active,
      radius: cfg.baseRadius,
      hoverColor: pal.primary.withValues(alpha: 0.1),
      activeColor: pal.primary.withValues(alpha: 0.14),
      animate: cfg.animsEnabled,
      onTap: () => _update((c) => c.copyWith(
          preset: preset.key,
          accentHex: '')), // بازگشت رنگ تاکیدی به پیش‌فرض تم
      child: SizedBox(
        width: 190,
        child: Card(
          elevation: active ? 4 : 1,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AppText(preset.labelFa,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: pal.textPrimary)),
                    const Spacer(),
                    if (active)
                      Icon(Icons.check_circle,
                          size: 16, color: pal.primary),
                  ],
                ),
                const SizedBox(height: 8),
                // مینیاتور پیش‌نمایش تم — پرامپت 3.1 §۱۱:
                // تم‌های شیشه‌ای پیش‌نمایش شیشه‌ای واقعی می‌گیرند
                // (کارتِ خود تم با BackdropFilter + گرادیان + حاشیه توکن)
                Builder(builder: (_) {
                  final gt = GlassTokens.forPreset(preset);
                  if (!gt.enabled) {
                    return Container(
                      height: 64,
                      decoration: BoxDecoration(
                        color: pal.background,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: pal.border),
                      ),
                  child: Row(
                    children: [
                      Container(
                        width: 20,
                        margin: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                              colors: pal.sidebarGradient),
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Column(
                            children: [
                              Container(
                                height: 14,
                                decoration: BoxDecoration(
                                  color: pal.surface,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: pal.border),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Row(
                                children: [
                                  Expanded(
                                    child: Container(
                                      height: 26,
                                      decoration: BoxDecoration(
                                        color: pal.primary
                                            .withValues(alpha: 0.85),
                                        borderRadius:
                                            BorderRadius.circular(6),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Container(
                                      height: 26,
                                      decoration: BoxDecoration(
                                        color: pal.accent
                                            .withValues(alpha: 0.6),
                                        borderRadius:
                                            BorderRadius.circular(6),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  );
                }
                return _glassMiniature(pal, gt);
              }),
                ],
              ),
            ),
          ),
        ),
      );
    }

  /// پیش‌نمایش شیشه‌ای واقعی — سطح fillTop روی زمینه پالت + حاشیه/انعکاس توکن
  Widget _glassMiniature(ThemePalette pal, GlassTokens gt) {
    return Container(
      height: 64,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
                pal.sidebarGradient[0], pal.background),
            Color.alphaBlend(
                pal.sidebarGradient[1], pal.background),
          ],
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -14,
            right: -10,
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: gt.accentGlow,
              ),
            ),
          ),
          Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 10),
              height: 30,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [gt.fillTop, gt.fillBottom],
                ),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: gt.border, width: gt.borderWidth),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 6),
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: pal.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Container(
                      height: 7,
                      decoration: BoxDecoration(
                        color: pal.textPrimary.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _fontCard(String title, String value, IconData icon,
      {required VoidCallback onPick}) {
    final cfg = ThemeConfig.notifier.value;
    final p = cfg.palette;
    return SizedBox(
      width: 250,
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(cfg.baseRadius),
          onTap: onPick,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(icon, size: 20, color: p.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(title,
                          style: TextStyle(
                              fontSize: 11.5, color: p.textSecondary)),
                      const SizedBox(height: 3),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(value,
                            style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                                fontFamily: value == 'Vazirmatn'
                                    ? 'Vazirmatn'
                                    : null)),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_left, size: 18, color: p.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _slider(String label, double value, double min, double max,
      ValueChanged<double> onChanged,
      {required String display}) {
    final cfg = ThemeConfig.notifier.value;
    final p = cfg.palette;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: 210,
              child: AppText(label, style: const TextStyle(fontSize: 12.5)),
            ),
            Expanded(
              child: Slider(
                value: value.clamp(min, max).toDouble(),
                min: min,
                max: max,
                divisions: 20,
                activeColor: p.primary,
                onChanged: onChanged,
              ),
            ),
            SizedBox(
                width: 56,
                child: AppNumText(display,
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: p.primary),
                    textAlign: TextAlign.center)),
          ],
        ),
      ),
    );
  }

  // ═══ v2.2 (مورد ۱۱) — پیکر رنگ ساده و کاربردی ═══
  static const _presetSwatches = <String>[
    'F2F2F2', 'E8EEF9', 'FFD54F', 'E8B33C', 'D4A437', 'A8761F',
    '4F8CFF', '2563EB', '22D3EE', '35D6C9', '34D399', '3FCC8C',
    'FBBF24', 'F87171', 'F472B6', 'A78BFA', '93A3BC', '1B2A41',
  ];

  Widget _colorRow(String label, String currentHex, ValueChanged<String> onPick) {
    final cfg = ThemeConfig.notifier.value;
    final p = cfg.palette;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(children: [
          SizedBox(
            width: 260,
            child: AppText(label, style: const TextStyle(fontSize: 12.5)),
          ),
          const Spacer(),
          Container(
            width: 30,
            height: 22,
            decoration: BoxDecoration(
              color: currentHex.isEmpty
                  ? Colors.transparent
                  : Color(int.parse('FF$currentHex', radix: 16)),
              border: Border.all(
                  color: currentHex.isEmpty ? p.border : Colors.transparent,
                  width: 1.2),
              borderRadius: BorderRadius.circular(5),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: () async {
              final hex = await _pickColor(currentHex);
              if (hex != null) onPick(hex);
            },
            child: Text(currentHex.isEmpty ? 'انتخاب رنگ' : 'تغییر',
                style: const TextStyle(fontSize: 11.5)),
          ),
        ]),
      ),
    );
  }

  Future<String?> _pickColor(String current) async {
    final ctrl = TextEditingController(text: current);
    return showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            icon: const Icon(Icons.palette_outlined),
            title: const Text('انتخاب رنگ'),
            content: SizedBox(
              width: 330,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final sw in _presetSwatches)
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () {
                          ctrl.text = sw;
                          setD(() {});
                        },
                        child: Container(
                          width: 34,
                          height: 26,
                          decoration: BoxDecoration(
                            color: Color(int.parse('FF$sw', radix: 16)),
                            border: ctrl.text.toUpperCase() == sw
                                ? Border.all(
                                    color: Colors.white, width: 2)
                                : null,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  decoration: const InputDecoration(
                    labelText: 'کد رنگ hex (مثل E8B33F)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setD(() {}),
                ),
              ]),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, ''),
                child: const Text('حذف رنگ (پیش‌فرض تم)'),
              ),
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('انصراف')),
              FilledButton(
                onPressed: () {
                  final v =
                      ctrl.text.trim().replaceAll('#', '').toUpperCase();
                  if (v.length >= 6) Navigator.pop(ctx, v.substring(0, 6));
                },
                child: const Text('تایید'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toggle(String title, String subtitle, bool value,
      ValueChanged<bool> onChanged) {
    final p = ThemeConfig.notifier.value.palette;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: SwitchListTile(
        value: value,
        onChanged: onChanged,
        title: AppText(title, style: const TextStyle(fontSize: 12.5)),
        subtitle: AppText(subtitle,
            style: TextStyle(fontSize: 11, color: p.textSecondary)),
      ),
    );
  }
}
