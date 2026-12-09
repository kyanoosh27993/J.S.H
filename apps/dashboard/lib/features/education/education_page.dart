/// v3.8 (فاز ۳) — صفحه «آموزش» (زیرمنوی منوی ۹، بند گزارش صاحب برنامه)
///
/// فهرست همه بخش‌های برنامه دسته‌بندی‌شده + نمای آموزش صفرتاصد هر بخش:
/// مقدمه ساده، پیش‌نیازها، گام‌به‌گام، جدول کلیدها، شماتیک فرم (زنده با
/// تم برنامه) و نکته‌ها. سطح مخاطب: کاربر بدون هیچ پیش‌زمینه حسابداری
/// و رایانه.
library;

import 'package:flutter/material.dart';

import '../../core/theme/theme_config.dart';
import '../../shared/widgets/app_text.dart';
import 'education_content.dart';
import 'wireframe_gallery.dart';

class EducationPage extends StatefulWidget {
  const EducationPage({super.key});
  @override
  State<EducationPage> createState() => _EducationPageState();
}

class _EducationPageState extends State<EducationPage> {
  EduSection? open;

  @override
  Widget build(BuildContext context) {
    final cfg = AppThemeScope.of(context);
    final p = cfg.palette;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: AppText(open == null ? 'آموزش — فهرست بخش‌ها' : 'آموزش — ${open!.title}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          leading: open == null
              ? null
              : IconButton(
                  tooltip: 'بازگشت به فهرست',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => setState(() => open = null),
                ),
        ),
        body: open == null ? _listBody(p) : _sectionBody(open!, p, cfg),
      ),
    );
  }

  // ── فهرست بخش‌ها (دسته‌بندی‌شده) ──
  Widget _listBody(ThemePalette p) {
    // دسته‌ها به ترتیب معنایی کار
    final order = [
      'شروع کار',
      'کار روزانه',
      'طرف حساب‌ها',
      'حسابداری فروش',
      'حسابداری خرید',
      'صندوق و مالی',
      'انبار',
      'گزارش‌ها',
      'تنظیمات',
      'ابزارها',
    ];
    final groups = <String, List<EduSection>>{};
    for (final s in kEduSections) {
      groups.putIfAbsent(s.group, () => []).add(s);
    }
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.primary.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(children: [
            Icon(Icons.school_rounded, color: p.primary, size: 26),
            const SizedBox(width: 10),
            Expanded(
              child: AppText(
                'راهنمای کامل استفاده از برنامه — از صفر تا صد. روی هر بخش '
                'بزنید تا آموزش گام‌به‌گام، شرح همه کلیدها و نمای فرم را '
                'ببینید. مطالب به زبان ساده برای کاربر بدون پیش‌زمینه نوشته '
                'شده است.',
                style: TextStyle(fontSize: 12.5, height: 1.9, color: p.textPrimary),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        for (final g in order)
          if (groups.containsKey(g)) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 6),
              child: AppText(g,
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: p.primary)),
            ),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final s in groups[g]!)
                _sectionCard(s, p),
            ]),
          ],
      ],
    );
  }

  Widget _sectionCard(EduSection s, ThemePalette p) {
    return SizedBox(
      width: 210,
      child: Material(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => open = s),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(_iconOf(s.icon), size: 19, color: p.primary),
                  const SizedBox(width: 7),
                  Expanded(
                    child: AppText(s.title,
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: p.textPrimary)),
                  ),
                ]),
                const SizedBox(height: 6),
                AppText(
                  '${toFa('${s.steps.length}')} گام آموزشی • ${toFa('${s.keys.length}')} کلید',
                  style: TextStyle(fontSize: 10.5, color: p.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── نمای آموزش یک بخش ──
  Widget _sectionBody(EduSection s, ThemePalette p, ThemeConfig cfg) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // مقدمه
        Row(children: [
          Icon(_iconOf(s.icon), size: 24, color: p.primary),
          const SizedBox(width: 8),
          AppText(s.title,
              style: TextStyle(
                  fontSize: 17, fontWeight: FontWeight.bold, color: p.textPrimary)),
        ]),
        const SizedBox(height: 10),
        AppText(s.intro,
            style: TextStyle(fontSize: 13.5, height: 2.0, color: p.textPrimary)),
        const SizedBox(height: 14),

        // شماتیک فرم (بالا تا کاربر تصویر را اول ببیند)
        WireframeGallery(wireframeId: s.wireframe),
        const SizedBox(height: 14),

        // پیش‌نیازها
        if (s.prerequisites.isNotEmpty) ...[
          _blockHeader(p, Icons.checklist_rounded, 'پیش‌نیازها'),
          for (final pr in s.prerequisites)
            _bullet(p, pr),
          const SizedBox(height: 12),
        ],

        // گام‌به‌گام
        if (s.steps.isNotEmpty) ...[
          _blockHeader(p, Icons.format_list_numbered_rounded,
              'آموزش گام‌به‌گام (از صفر تا صد)'),
          for (var i = 0; i < s.steps.length; i++)
            _step(p, i + 1, s.steps[i].$1, s.steps[i].$2),
          const SizedBox(height: 12),
        ],

        // جدول کلیدها
        if (s.keys.isNotEmpty) ...[
          _blockHeader(p, Icons.touch_app_rounded,
              'کلیدها و دکمه‌های این بخش — هرکدام چه‌کاری می‌کند؟'),
          Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: p.primary.withValues(alpha: 0.08),
                    borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(10)),
                  ),
                  child: Row(children: [
                    const Expanded(flex: 2, child: Text('کلید / دکمه', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold))),
                    const Expanded(flex: 2, child: Text('کارکرد', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold))),
                    const Expanded(flex: 3, child: Text('توضیح', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold))),
                  ]),
                ),
                for (var i = 0; i < s.keys.length; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: i.isEven
                          ? Colors.transparent
                          : p.primary.withValues(alpha: 0.03),
                      border: Border(
                          top: BorderSide(color: p.border, width: 0.5)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 2,
                          child: AppText(s.keys[i].$1,
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: p.primary)),
                        ),
                        Expanded(
                          flex: 2,
                          child: AppText(s.keys[i].$2,
                              style: TextStyle(
                                  fontSize: 11, color: p.textPrimary)),
                        ),
                        Expanded(
                          flex: 3,
                          child: AppText(s.keys[i].$3,
                              style: TextStyle(
                                  fontSize: 11,
                                  height: 1.8,
                                  color: p.textSecondary)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // نکته‌ها
        if (s.tips.isNotEmpty) ...[
          _blockHeader(p, Icons.lightbulb_rounded, 'نکته‌ها و خطاهای رایج'),
          for (final t in s.tips)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.warning.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: p.warning.withValues(alpha: 0.35)),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.tips_and_updates_outlined,
                    size: 17, color: p.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: AppText(t,
                      style: TextStyle(
                          fontSize: 12, height: 1.9, color: p.textPrimary)),
                ),
              ]),
            ),
        ],
        const SizedBox(height: 20),
        Center(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.arrow_back, size: 16),
            label: const Text('بازگشت به فهرست بخش‌ها'),
            onPressed: () => setState(() => open = null),
          ),
        ),
      ],
    );
  }

  Widget _blockHeader(ThemePalette p, IconData i, String t) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        Icon(i, size: 17, color: p.primary),
        const SizedBox(width: 6),
        AppText(t,
            style: TextStyle(
                fontSize: 13.5, fontWeight: FontWeight.bold, color: p.textPrimary)),
      ]),
    );
  }

  Widget _bullet(ThemePalette p, String t) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5, right: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.check_circle_outline, size: 15, color: p.primary),
        const SizedBox(width: 7),
        Expanded(
          child: AppText(t,
              style: TextStyle(fontSize: 12.5, height: 1.8, color: p.textPrimary)),
        ),
      ]),
    );
  }

  Widget _step(ThemePalette p, int n, String title, String body) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration:
              BoxDecoration(color: p.primary, shape: BoxShape.circle),
          child: Text(toFa('$n'),
              style: const TextStyle(
                  fontSize: 12.5,
                  color: Colors.white,
                  fontWeight: FontWeight.bold)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AppText(title,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: p.textPrimary)),
            const SizedBox(height: 4),
            AppText(body,
                style: TextStyle(
                    fontSize: 12.5, height: 2.0, color: p.textSecondary)),
          ]),
        ),
      ]),
    );
  }
}

String toFa(String s) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  return s.replaceAllMapped(RegExp(r'[0-9]'), (m) => fa[int.parse(m.group(0)!)]);
}

IconData _iconOf(String name) => switch (name) {
      'dashboard' => Icons.dashboard_rounded,
      'add_box' => Icons.add_box_rounded,
      'reorder' => Icons.reorder_rounded,
      'view_kanban' => Icons.view_kanban_rounded,
      'people' => Icons.people_alt_rounded,
      'receipt_long' => Icons.receipt_long_rounded,
      'shopping_cart' => Icons.shopping_cart_rounded,
      'account_balance_wallet' => Icons.account_balance_wallet_rounded,
      'calendar_month' => Icons.calendar_month_rounded,
      'alarm' => Icons.alarm_rounded,
      'auto_awesome' => Icons.auto_awesome_rounded,
      'verified_user' => Icons.verified_user_rounded,
      'inventory' => Icons.inventory_rounded,
      'warehouse' => Icons.warehouse_rounded,
      'inventory_2' => Icons.inventory_2_rounded,
      'category' => Icons.category_rounded,
      'menu_book' => Icons.menu_book_rounded,
      'swap_vert' => Icons.swap_vert_rounded,
      'trending_up' => Icons.trending_up_rounded,
      'query_stats' => Icons.query_stats_rounded,
      'fact_check' => Icons.fact_check_rounded,
      'history' => Icons.history,
      'settings_backup_restore' => Icons.settings_backup_restore_rounded,
      'manage_accounts' => Icons.manage_accounts_rounded,
      'settings' => Icons.settings_rounded,
      'palette' => Icons.palette_rounded,
      'design_services' => Icons.design_services_rounded,
      'smartphone' => Icons.smartphone_rounded,
      'support_agent' => Icons.support_agent_rounded,
      'web_asset' => Icons.web_asset_rounded,
      'keyboard' => Icons.keyboard_rounded,
      _ => Icons.help_outline_rounded,
    };
