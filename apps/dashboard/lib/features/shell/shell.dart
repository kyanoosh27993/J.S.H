/// پوسته اصلی مدرن — نسخه ۰.۳
/// سایدبار شناور شیشه‌ای با انیمیشن hover و باز/جمع شدن خودکار (ویندوز)،
/// منوی کشویی در موبایل، منوی آبشاری بخش‌ها، سوییچر سریع تم و ترنزیشن صفحات.
library;

import 'dart:io';
import 'dart:ui' as ui show ImageFilter;

import '../../core/services/menu_order.dart';
import '../../core/services/sync_service.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/theme/theme_config.dart';
import '../../core/services/activation_service.dart';
import '../../core/services/license_service.dart';
import '../../core/services/app_session.dart';
import '../../core/services/backup_service.dart';
import '../../core/utils.dart';
import '../../shared/widgets/app_text.dart';
import '../../core/theme/glass_tokens.dart';
import '../../shared/widgets/glass_backdrop.dart';
import '../../shared/widgets/theme_swatch_icon.dart';
import '../../shared/widgets/hover_tile.dart';
import '../../shared/motion/motion_widgets.dart';
import '../assistant/assistant_page.dart';
import '../activity/activity_page.dart';
import '../mobile_link/mobile_link_page.dart';
import '../mobile_link/scanner_page.dart';
import '../board/board.dart';
import '../calendar/calendar_page.dart';
import '../cashbox/cashbox_page.dart';
import '../customers/customers.dart';
import '../dbmanager/db_manager_page.dart';
import '../home/dashboard.dart';
import '../invoices/invoices.dart';
import '../intake/intake.dart';
import '../orders/orders_page.dart';
import '../reminders/reminders.dart';
import '../settings/print_forms.dart';
import '../settings/settings.dart';
import '../accounting/definitions_page.dart';
import '../intake/intake_list.dart';
import '../accounting/cash_ops_page.dart';
import '../accounting/reports_page.dart';
import '../accounting/purchase_page.dart';
import '../accounting/warehouse_reports_page.dart';
import '../accounting/stock_page.dart'; // v3.6.5 — موجودی انبار (آیتم ۷)
import '../accounting/parts_page.dart';
import '../reports/report_builder_page.dart';
import '../reports/logfile_page.dart';
import '../accounting/pending_pages.dart';
import '../settings/theme_settings.dart';
import '../support/support.dart';
import '../users/users_page.dart';
import '../warranty/warranty_page.dart';
// v3.8 (فاز ۲) — سیستم چندپنجره (بند ب)
import '../windows/window_host.dart';
// v3.8 (فاز ۳) — آموزش صفرتاصد همه بخش‌ها (منو ۹)
import '../education/education_page.dart';
// v3.8 (فاز ۴) — تعریف کلیدهای میانبر (منو ۹) + دیسپچر سراسری
import '../shortcuts/shortcuts_page.dart';
import '../../core/services/menu_shortcuts_service.dart';
import 'package:flutter/services.dart' show HardwareKeyboard, KeyDownEvent;
import '../windows/window_service.dart';
import '../windows/open_windows_page.dart';
import '../windows/window_host.dart';

class _NavItem {
  final IconData icon;
  final String label;
  final String permKey;
  // v3.5 (فاز D) — کلید RBAC چهارگانه per-فرم (view/edit/delete/create.<rbacKey>)
  // خالی = از permKey مشتق می‌شود (page.X → X)
  final String rbacKey;
  final List<String> sections;
  const _NavItem(this.icon, this.label,
      {required this.permKey, this.rbacKey = '', this.sections = const []});
}

class MainShell extends StatefulWidget {
  final AppSession session;

  /// روزهای باقیمانده اعتبار کد فعال‌سازی — اگر بین ۱ تا ۷ باشد، هشدار هر ورود نمایش داده می‌شود (بند ۱۸)
  final int? expiryNoticeDays;

  /// فاز ۲ — خروج کاربر جاری به صفحه ورود
  final VoidCallback onLogout;
  const MainShell(
      {super.key,
      required this.session,
      this.expiryNoticeDays,
      required this.onLogout});

  /// RBAC-004 (v3.6.1) — اسنپ‌شات رجیستری منو برای گارد تست تک‌منبع:
  /// (label, permKey, rbacKey) همه آیتم‌های منوی شل؛ تست فاز ۳ این فهرست را
  /// با RbacPages.auditMenuConsistency ممیزی می‌کند تا دو رجیستری از هم
  /// جدا نشوند (کلید «page.logfile» قبلاً از رجیستری افتاده بود).
  static List<(String, String, String)> menuRegistrySnapshot() => [
        for (final it in [
          ..._MainShellState._defaultItems,
          ..._MainShellState._restItems,
        ])
          (it.label, it.permKey, it.rbacKey),
      ];

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int index = 0;
  // v2.1 — فرم ثبت پذیرش داخل شل رندر می‌شود تا سایدبار هرگز محو نشود
  bool _intakeFormOpen = false;
  bool railPinned = false;
  bool hoverOpen = false;
  // نسخه ۳ — بند ۷: فقط وقتی انیمیشن ریل کامل شد متن/چیورون رندر می‌شود
  // تا در طول انیمیشن، ردیف سرریز عرض نکند (نوار زرد)
  bool railFullyOpen = false;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  // v3.8 (فاز ۲) — سیستم چندپنجره: پنجره‌های باز روی صفحه اصلی
  final WindowService _wins = WindowService.I;
  // v3.8 (فاز ۴) — دیسپچر سراسری کلیدهای میانبر منوها
  Map<String, String> _shortcutMap = {};
  bool _shortcutDown = false;
  final _shortcutFocus = FocusNode(debugLabel: 'jsh-shortcut-dispatcher');

  @override
  void initState() {
    super.initState();
    // v2.3 (مورد ۱) — ترتیب شخصی منوها و زیرمنوها
    // نسخه ۳ — فاز ۴ (بند ۲۶): سینک خودکار اندروید با ویندوز —
    // هنگام ورود کل داده ویندوز روی گوشی می‌آید و هر ۳ دقیقه تجمیع می‌شود
    if (!kIsWeb && Platform.isAndroid) {
      SyncService.startLoop();
      SyncService.syncNow();
    }
    // v3.8 (فاز ۲) — فوکوس پنجره، منوی زیرین شل را هم می‌برد روی همان صفحه
    _wins.onMenuFocus = (menuIndex) {
      if (!mounted) return;
      if (menuIndex >= 0 && menuIndex < _items.length) {
        setState(() {
          index = menuIndex;
          _intakeFormOpen = false;
        });
      }
    };
    _wins.addListener(_onWindowsChanged);
    _loadShortcuts();
    MenuOrder.load().then((_) {
      if (!mounted) return;
      _rebuildItemsFromDefault();
      MenuOrder.applyTo(_items, (it) => it.label, (it) => it.sections);
      setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _shortcutFocus.requestFocus();
      _showExpiryNoticeIfAny();
    });
  }

  @override
  void dispose() {
    _wins.removeListener(_onWindowsChanged);
    _shortcutFocus.dispose();
    super.dispose();
  }

  /// v3.8 (فاز ۲) — تغییر لیست پنجره‌ها → بازسازی لایه پنجره‌ها
  void _onWindowsChanged() {
    if (mounted) setState(() {});
  }

  /// v3.8 (فاز ۴) — بارگذاری میانبرها (comboId → menuLabel)
  Future<void> _loadShortcuts() async {
    await MenuShortcutsService.migrate();
    _shortcutMap = await MenuShortcutsService.dispatchMap();
    if (mounted) setState(() {});
  }

  /// v3.8 (فاز ۴) — هر ترکیب، در هرجای برنامه → باز کردن همان منو
  bool _onShortcutKey(KeyEvent e) {
    if (e is! KeyDownEvent || _shortcutDown) return false;
    // PKG-W4 (۴ مورد UI ویندوز، بند ۳) — F4 بدون ترکیب: بستن پنجره فعال
    // با همان گارد فرم ذخیره‌نشده (دیالوگ سه‌گزینه‌ای بند ب)
    final kl0 = e.logicalKey.keyLabel.toUpperCase();
    final hk0 = HardwareKeyboard.instance;
    if (kl0 == 'F4' &&
        !hk0.isControlPressed &&
        !hk0.isAltPressed &&
        !hk0.isShiftPressed &&
        !hk0.isMetaPressed) {
      final aid = _wins.activeId;
      if (aid != null) {
        closeWindowGuarded(context, aid);
        return true;
      }
      return false;
    }
    final hk = HardwareKeyboard.instance;
    if (!(hk.isControlPressed || hk.isAltPressed || hk.isShiftPressed)) {
      return false;
    }
    final kl = e.logicalKey.keyLabel.toUpperCase();
    if (kl.isEmpty ||
        kl == 'CONTROL' ||
        kl == 'SHIFT' ||
        kl == 'ALT' ||
        kl == 'CAPS LOCK') {
      return false;
    }
    final combo =
        '${hk.isControlPressed ? 1 : 0}${hk.isShiftPressed ? 1 : 0}${hk.isAltPressed ? 1 : 0}+$kl';
    final menu = _shortcutMap[combo];
    if (menu == null) return false;
    _shortcutDown = true;
    final i = _items.indexWhere((it) => it.label == menu);
    if (i >= 0) _openInWindow(i);
    Future.delayed(
        const Duration(milliseconds: 300), () => _shortcutDown = false);
    return true;
  }

  /// v3.8 (فاز ۲) — باز کردن منو در پنجره مجزا (بند ب).
  /// «خانه» و «مدیریت پنجره‌های باز» پنجره نمی‌شوند (خودشان لنگر شل‌اند)؛
  /// بقیه منوها: اگر پنجره‌شان باز است فوکوس، وگرنه پنجره جدید.
  void _openInWindow(int i) {
    if (i < 0 || i >= _items.length) return;
    final it = _items[i];
    // R8-UI-007 (4.0.3) — میان‌بر صفحه‌کلید نمی‌تواند آیتمِ نامرئیِ نقش را
    // باز کند (گیت RBAC در خود بازکردن، نه فقط در نمایش منو)
    if (!_canSee(it)) return;
    if (it.label == 'خانه' || it.label == 'مدیریت پنجره‌های باز') {
      _navigate(i);
      return;
    }
    setState(() {
      index = i;
      _intakeFormOpen = false;
    });
    _wins.open(
      id: it.label,
      title: it.label,
      icon: it.icon,
      menuIndex: i,
    );
  }

  /// v2.3 (مورد ۱) — دیالوگ جابجایی منوها و زیرمنوها
  Future<void> _openMenuOrderDialog() async {
    final labels = [for (final it in _items) it.label];
    final secs = <String, List<String>>{
      for (final it in _items) it.label: List.of(it.sections),
    };
    // نسخه ۳ — فاز ۵ (بند ۷): ترتیب گروه‌های سایدبار هم قابل جابجایی است
    final groups = List.of(_orderedGroups());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            icon: const Icon(Icons.format_list_numbered),
            title: const Text('ترتیب منوها و زیرمنوها'),
            content: SizedBox(
              width: 430,
              height: 460,
              child: ListView(children: [
                // نسخه ۳ — بند ۷: ساختار درختی — اول گروه‌ها
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('ترتیب گروه‌های سایدبار',
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.bold)),
                ),
                ...groups
                    .asMap()
                    .entries
                    .map((e) => ReorderableListView.builder(
                          key: ValueKey('groups_${e.key}'),
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          buildDefaultDragHandles: true,
                          itemCount: groups.length,
                          onReorder: (oldI, newI) {
                            setD(() {
                              if (newI > oldI) newI -= 1;
                              final x = groups.removeAt(oldI);
                              groups.insert(newI, x);
                            });
                          },
                          itemBuilder: (ctx, i) => Card(
                            key: ValueKey('g_${groups[i]}'),
                            margin: const EdgeInsets.symmetric(vertical: 2),
                            child: ListTile(
                              dense: true,
                              leading: Icon(_groupIcons[groups[i]], size: 18),
                              title: Text(groups[i],
                                  style: const TextStyle(fontSize: 13)),
                              subtitle: Text(
                                  '${_groupLabels[groups[i]]?.length ?? 0} صفحه',
                                  style: const TextStyle(fontSize: 10.5)),
                            ),
                          ),
                        )),
                const Divider(height: 18),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('ترتیب صفحات (زیرمنوهای آبشاری)',
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.bold)),
                ),
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: true,
                  itemCount: labels.length,
                  onReorder: (oldI, newI) {
                    setD(() {
                      if (newI > oldI) newI -= 1;
                      final x = labels.removeAt(oldI);
                      labels.insert(newI, x);
                    });
                  },
                  itemBuilder: (ctx, i) {
                    final label = labels[i];
                    final sub = secs[label] ?? const <String>[];
                    return Card(
                      key: ValueKey(label),
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      child: ListTile(
                        dense: true,
                        leading: const Icon(Icons.drag_handle, size: 18),
                        title:
                            Text(label, style: const TextStyle(fontSize: 13)),
                        subtitle: sub.isEmpty
                            ? null
                            : Text(
                                'زیرمنوها: ${sub.join('، ')}',
                                style: const TextStyle(fontSize: 10.5),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                        trailing: sub.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.low_priority, size: 18),
                                tooltip: 'مرتب‌سازی زیرمنوها',
                                onPressed: () async {
                                  await _reorderSubmenuDialog(ctx, label,
                                      secs[label]!, () => setD(() {}));
                                },
                              ),
                      ),
                    );
                  },
                ),
              ]),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  await MenuOrder.save(const [], const {});
                  setD(() {
                    labels.clear();
                    labels.addAll([for (final it in _items) it.label]);
                    for (final it in _items) {
                      secs[it.label] = List.of(it.sections);
                    }
                    groups.clear();
                    groups.addAll(_groupLabels.keys);
                  });
                },
                child: const Text('بازگشت به پیش‌فرض'),
              ),
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('انصراف')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('ذخیره ترتیب')),
            ],
          ),
        ),
      ),
    );
    if (ok == true) {
      await MenuOrder.save(labels, secs, newGroupOrder: groups);
      _rebuildItemsFromDefault();
      MenuOrder.applyTo(_items, (it) => it.label, (it) => it.sections);
      if (mounted) setState(() {});
    }
  }

  Future<void> _reorderSubmenuDialog(BuildContext outerCtx, String menuLabel,
      List<String> subs, void Function() onDone) async {
    final list = List.of(subs);
    final ok = await showDialog<bool>(
      context: outerCtx,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: Text('ترتیب زیرمنوهای «$menuLabel»',
                style: const TextStyle(fontSize: 15)),
            content: SizedBox(
              width: 340,
              height: 300,
              child: ReorderableListView.builder(
                itemCount: list.length,
                onReorder: (oldI, newI) {
                  setD(() {
                    if (newI > oldI) newI -= 1;
                    final x = list.removeAt(oldI);
                    list.insert(newI, x);
                  });
                },
                itemBuilder: (ctx, i) => ListTile(
                  key: ValueKey('sub_$i${list[i]}'),
                  dense: true,
                  leading: const Icon(Icons.drag_handle, size: 17),
                  title: Text(list[i], style: const TextStyle(fontSize: 12.5)),
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('انصراف')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('ذخیره')),
            ],
          ),
        ),
      ),
    );
    if (ok == true) {
      subs
        ..clear()
        ..addAll(list);
      onDone();
    }
  }

  void _showExpiryNoticeIfAny() {
    final d = widget.expiryNoticeDays;
    if (d == null || !mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          icon: Icon(Icons.alarm_on_rounded,
              color: d <= 3 ? Colors.red : Colors.orange, size: 34),
          title: const Text('یادآوری اعتبار برنامه',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          content: Text(
            ActivationService.expiryWarningMessage(d),
            style: const TextStyle(fontSize: 13.5, height: 1.9),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('متوجه شدم'),
            ),
          ],
        ),
      ),
    );
  }

  // v0.12.4 — منوی «اتصال موبایل» دسکتاپ و «اسکن و دوربین» اندروید (فقط یکی)
  // v2.3 — منبع منو const است؛ نسخه پویا (تکثیرشده) برای ترتیب شناور کاربر
  // static final — شامل شرط پلتفرم است و const نمی‌تواند باشد
  static final List<_NavItem> _defaultItems = <_NavItem>[
    ...const <_NavItem>[
      // v3.8 (فاز ۱) — منوی ۰ «خانه»: مستقل از گروه‌ها، بدون زیرمنو و همیشه
      // صفحه ورود برنامه است (ترتیب ریل: v3_8 _railOrder).
      _NavItem(Icons.dashboard_rounded, 'خانه', permKey: 'page.home'),
      _NavItem(Icons.add_box_rounded, 'پذیرش',
          permKey: 'page.intake',
          sections: ['فرم رسید سپردن', 'چک‌لیست لوازم', 'پترن قفل']),
      _NavItem(Icons.reorder_rounded, 'سفارشات',
          permKey: 'page.orders',
          sections: ['لیست سفارشات', 'صدور پیش‌فاکتور/فاکتور', 'QR سند']),
      _NavItem(Icons.view_kanban_rounded, 'کارتابل',
          permKey: 'page.board',
          sections: ['همه مراحل', 'آماده تحویل', 'انتظار قطعه']),
      _NavItem(Icons.people_alt_rounded, 'مشتریان',
          permKey: 'page.customers', sections: ['لیست', 'تاریخچه', 'برچسب‌ها']),
      _NavItem(Icons.receipt_long_rounded, 'فاکتورها',
          permKey: 'page.invoices',
          sections: ['پیش‌فاکتورها', 'فاکتورها', 'ابطال‌شده‌ها']),
      _NavItem(Icons.account_balance_wallet_rounded, 'صندوق',
          permKey: 'page.cashbox',
          sections: ['تسویه‌نشده', 'تسویه‌شده', 'تخفیف']),
      _NavItem(Icons.calendar_month_rounded, 'تقویم',
          permKey: 'page.calendar',
          sections: ['ماه جاری', 'تعطیلات رسمی', 'خروجی Google Calendar']),
      _NavItem(Icons.alarm_rounded, 'یادآوری‌ها',
          permKey: 'page.reminders', sections: ['پنجره یادآوری', 'ثبت‌شده‌ها']),
      _NavItem(Icons.auto_awesome_rounded, 'دستیار',
          permKey: 'page.assistant',
          sections: ['کارهای روتین', 'گزارش‌های فوری']),
      _NavItem(Icons.verified_user_rounded, 'گارانتی',
          permKey: 'page.warranty', sections: ['فعال', 'نزدیک انقضا', 'منقضی']),
      // v3.8 (فاز ۱) — منوی ۷: نام جدید «پشتیبان‌گیری و بازیابی» (آیتم مستقل
      // ریل؛ قبلاً «دیتابیس» در گروه «پشتیبان‌گیری» بود)
      _NavItem(Icons.settings_backup_restore_rounded, 'پشتیبان‌گیری و بازیابی',
          permKey: 'page.dbmanager',
          sections: ['بک‌آپ دستی', 'بک‌آپ اتوماتیک', 'پوشه', 'منطقه خطر']),
      _NavItem(Icons.manage_accounts_rounded, 'کاربران',
          permKey: 'page.users',
          sections: ['فهرست کاربران', 'دسترسی‌ها', 'عملکرد کاربران']),
      _NavItem(Icons.settings_rounded, 'تنظیمات',
          permKey: 'page.settings',
          sections: [
            'فروشگاه',
            'یادآوری',
            'لوازم همراه',
            'تصاویر',
            'شماره‌گذاری سند'
          ]),
      _NavItem(Icons.palette_rounded, 'تم و ظاهر',
          permKey: 'page.theme',
          sections: ['سه تم پیش‌فرض', 'فونت متن و اعداد', 'شخصی‌سازی ریز']),
      _NavItem(Icons.support_agent_rounded, 'پشتیبانی',
          permKey: 'page.support', sections: ['اطلاعات سازنده', 'لایسنس']),
      // فاز ۹ — بند ۱۸ فایل ۲: گزارش فعالیت‌ها (گیت با page.home)
      _NavItem(Icons.history, 'گزارش فعالیت‌ها',
          permKey: 'page.home', sections: ['تاریخچه رویدادها', 'فیلتر عملکرد']),
      // v0.14.0 — طراح قالب چاپ (تنظیمات فرم‌ها و چاپ)
      _NavItem(Icons.design_services_rounded, 'فرم‌ها و چاپ',
          permKey: 'page.settings',
          sections: ['سربرگ و متن‌ها', 'بوم جانمایی', 'اقلام جدول‌ها']),
    ],
    // v0.12.4 — دسکتاپ: سرور لوکال پورت 3000 و جفت‌سازی گوشی
    if (!Platform.isAndroid)
      _NavItem(Icons.smartphone_rounded, 'اتصال موبایل',
          permKey: 'page.mobilelink',
          sections: ['شبکه لوکال پورت 3000', 'کد جفت‌سازی', 'گوشی‌های متصل']),
    // v0.12.4 — اندروید: دوربین آنلاین (اسکن بارکد/QR، عکس، اتچ اسناد)
    if (Platform.isAndroid)
      _NavItem(Icons.qr_code_scanner_rounded, 'اسکن و دوربین',
          permKey: 'page.mobilelink',
          sections: ['اسکن بارکد/QR', 'عکس برای سفارش', 'انتخاب سند']),
  ];

  /// نسخه پویا — ترتیب‌پذیر با ترجیح کاربر (مورد ۱)
  static List<_NavItem> _items = _buildItems();

  static List<_NavItem> _buildItems() {
    _rebuildItemsFromDefault();
    return _items;
  }

  @visibleForTesting
  static void _rebuildItemsFromDefault() {
    _items = [
      for (final it in [..._defaultItems, ..._restItems])
        _NavItem(it.icon, it.label,
            permKey: it.permKey, sections: List.of(it.sections)),
    ];
  }

  // ═══ نسخه ۰.۱۵ — حسابداری و انبارداری ═══
  static final List<_NavItem> _restItems = <_NavItem>[
    _NavItem(Icons.shopping_cart_rounded, 'فاکتور خرید',
        permKey: 'page.orders',
        rbacKey: 'purchase',
        sections: ['لیست فاکتورها', 'ثبت فاکتور جدید', 'هزینه سربار']),
    _NavItem(Icons.account_balance_wallet_rounded, 'عملیات صندوق',
        permKey: 'page.cashbox',
        rbacKey: 'cashops',
        sections: [
          'فاکتورهای باز خرید',
          'فاکتورهای باز فروش',
          'ثبت عملیات مالی'
        ]),
    _NavItem(Icons.category_rounded, 'تعاریف پایه',
        permKey: 'page.settings',
        rbacKey: 'definitions',
        sections: [
          'انبارها',
          'صندوق‌ها',
          'حساب‌های بانکی',
          'واحدها',
          'فروشندگان',
          'برچسب‌ها'
        ]),
    // ═══ v3.6.5 — آیتم ۷: بخش مستقل «انبار» با دسترسی یک‌کلیکی ═══
    // «لیست کالاها» و «تعریف کالا» و «موجودی انبار» و «گزارشات انبار»
    // هر کدام آیتم مستقل منو هستند (قبلاً کالاها در سایدبار ویندوز اصلاً دیده نمی‌شد)
    _NavItem(Icons.inventory_rounded, 'کالاها',
        permKey: 'page.orders',
        rbacKey: 'parts',
        sections: ['لیست کالاها', 'تعریف کالا', 'ویرایش/حذف', 'خروجی اکسل']),
    _NavItem(Icons.warehouse_rounded, 'موجودی انبار',
        permKey: 'page.orders',
        rbacKey: 'whreports',
        sections: ['موجودی به تفکیک انبار', 'موجودی ریالی', 'چاپ/اکسل']),
    _NavItem(Icons.inventory_2_rounded, 'گزارشات انبار',
        permKey: 'page.orders',
        rbacKey: 'whreports',
        sections: [
          'موجودی تعدادی/ریالی',
          'کارتکس کالا',
          'برچسب‌ها',
          'خرید بازه‌ای',
          'حواله پرسنل',
          'خرید فروشندگان',
          'گارانتی‌دارها',
          'نقطه سفارش',
        ]),
    _NavItem(Icons.query_stats_rounded, 'گزارش‌ساز',
        permKey: 'page.invoices',
        rbacKey: 'reportbuilder',
        sections: [
          '۱۲ منبع داده',
          'فیلد/فیلتر/گروه‌بندی',
          'قالب‌ها',
          'خروجی PDF/اکسل'
        ]),
    // v2.3 — گزارش LOGFILE با گیت مجوز (مورد ۵)
    _NavItem(Icons.fact_check_rounded, 'LOGFILE',
        permKey: 'page.logfile',
        sections: ['انتخاب کاربر', 'بازه شمسی', 'خروجی PDF/اکسل']),
    _NavItem(Icons.menu_book_rounded, 'دفتر حساب',
        permKey: 'page.invoices',
        rbacKey: 'ledger',
        sections: ['جستجوی شخص', 'ریز اقلام حساب', 'چاپ PDF', 'اکسل']),
    _NavItem(Icons.swap_vert_rounded, 'بدهکاران و بستانکاران',
        permKey: 'page.invoices',
        rbacKey: 'debtors',
        sections: ['بدهکاران', 'بستانکاران', 'مانده‌ها']),
    _NavItem(Icons.trending_up_rounded, 'سود و زیان',
        permKey: 'page.settings',
        rbacKey: 'pnl',
        sections: [
          'بازه‌های زمانی',
          'سهم کاربران',
          'مقایسه دوره‌ها',
          'نمودار'
        ]),
    // ═══ v3.8 (فاز ۱) — آیتم‌های منوی جدید طبق چیدمان ۰..۱۰ ═══
    // منوی ۱ — مدیریت پنجره‌های باز (سیستم چندپنجره فاز ۲؛ همه کاربران)
    _NavItem(Icons.web_asset_rounded, 'مدیریت پنجره‌های باز',
        permKey: 'page.home',
        sections: ['پنجره‌های باز', 'نمایش/فوکوس', 'بستن تکی/همه']),
    // منوی ۹ — زیرمنو آموزش (راهنمای صفرتاصد همه بخش‌ها — فاز ۳)
    _NavItem(Icons.school_rounded, 'آموزش',
        permKey: 'page.home',
        sections: ['همه بخش‌ها', 'راهنمای گام‌به‌گام', 'شرح کلیدها']),
    // منوی ۹ — زیرمنو تعریف کلیدهای میانبر (فاز ۴)
    _NavItem(Icons.keyboard_rounded, 'تعریف کلیدهای میانبر',
        permKey: 'page.home',
        sections: ['لیست منوها', 'ترکیب کلیدها', 'حذف میانبر']),
    // منوی ۱۰ — زیرمنوی اطلاعات شرکت سازنده (منتقل از تنظیمات/پشتیبانی)
    _NavItem(Icons.business_rounded, 'اطلاعات شرکت سازنده',
        permKey: 'page.support', sections: ['اطلاعات سازنده', 'لایسنس']),
  ];

  /// ═══ منوهای اصلی نسخه ۰.۱۵ — گروه‌های بازشو با زیرمنو ═══
  // v0.15.1 — گروه‌بندی با «برچسب» به‌جای ایندکس ثابت:
  // آیتم ۱۸ شرطی پلتفرم است (ویندوز: اتصال موبایل / اندروید: اسکن و دوربین)
  // پس شمارش آیتم‌ها روی ویندوز ۲۶ و روی اندروید ۲۷ است؛ ایندکس ثابت
  // روی ویندوز RangeError می‌داد و صفحه بعد از لاگین خاکستری می‌شد.
  //
  // ═══ v3.8 (فاز ۱) — انتقال‌های خواسته صاحب برنامه ═══
  // • «خانه» از «گزارش‌ها و ابزارها» بیرون آمد → آیتم مستقل ۰ ریل (بدون زیرمنو)
  // • «تقویم» و «یادآوری‌ها» از «دستیار» → «گزارش‌ها و ابزارها»
  // • «دستیار» مستقل شد (زیرمنو ندارد)
  // • «دیتابیس» → «پشتیبان‌گیری و بازیابی» مستقل (گروه قبلی حذف شد)
  // • «پشتیبانی» از «گزارش‌ها و ابزارها» → گروه جدید «تماس با ما»
  // • «اطلاعات شرکت سازنده» (قبلاً صفحه پشتیبانی) زیرمنوی اول «تماس با ما»
  // • گروه جدید «آموزش و تعریف کلیدهای میانبر»: زیرمنوهای آموزش + کلیدها
  static const Map<String, Set<String>> _groupLabels = {
    'ثبت و عملیات': {
      'پذیرش',
      'سفارشات',
      'کارتابل',
      'فاکتورها',
      'صندوق',
      'گارانتی',
      'فاکتور خرید',
      'عملیات صندوق',
    },
    // v3.6.5 — آیتم ۷: گروه مستقل انبار (کالاها قبلاً یتیم بود و در ریل ویندوز دیده نمی‌شد)
    'انبار': {'کالاها', 'موجودی انبار', 'گزارشات انبار'},
    'تعاریف پایه': {
      'مشتریان',
      'کاربران',
      'تنظیمات',
      'تم و ظاهر',
      'فرم‌ها و چاپ',
      'تعاریف پایه',
    },
    'گزارش‌ها و ابزارها': {
      'گزارش فعالیت‌ها',
      'دفتر حساب',
      'بدهکاران و بستانکاران',
      'سود و زیان',
      'گزارش‌ساز',
      'LOGFILE',
      'تقویم',
      'یادآوری‌ها',
    },
    // v3.8 (فاز ۱) — گروه جدید ۹: آموزش + تعریف کلیدهای میانبر
    'آموزش و تعریف کلیدهای میانبر': {'آموزش', 'تعریف کلیدهای میانبر'},
    // v3.8 (فاز ۱) — گروه جدید ۱۰: تماس با ما
    'تماس با ما': {'اطلاعات شرکت سازنده', 'پشتیبانی'},
  };

  /// ایندکس‌های مجاز یک گروه — همیشه از روی _items واقعی محاسبه می‌شود
  static List<int> _groupIdx(String name) {
    final labels = _groupLabels[name];
    if (labels == null) return const <int>[];
    final out = <int>[];
    for (var i = 0; i < _items.length; i++) {
      if (labels.contains(_items[i].label)) out.add(i);
    }
    return out;
  }

  static const Map<String, IconData> _groupIcons = {
    'ثبت و عملیات': Icons.receipt_long_rounded,
    'انبار': Icons.inventory_2_rounded,
    'تعاریف پایه': Icons.category_rounded,
    'گزارش‌ها و ابزارها': Icons.insert_chart_rounded,
    // v3.8 (فاز ۱) — گروه‌های جدید ۹ و ۱۰
    'آموزش و تعریف کلیدهای میانبر': Icons.school_rounded,
    'تماس با ما': Icons.contact_mail_rounded,
  };

  /// ═══ v3.8 (فاز ۱) — ترتیب منوهای سایدبار از بالا به پایین (۰..۱۰) ═══
  /// «I:» = آیتم مستقل (بدون زیرمنو) | «G:» = گروه با زیرمنوی آبشاری.
  /// ساختار گروهی نسخه ۳ حفظ شده؛ فقط چیدمان/ترتیب طبق گزارش صاحب برنامه:
  /// ۰ خانه، ۱ مدیریت پنجره‌های باز (فاز ۲)، ۲ تعاریف پایه، ۳ ثبت و عملیات،
  /// ۴ انبار، ۵ گزارش‌ها و ابزارها، ۶ دستیار، ۷ پشتیبان‌گیری و بازیابی،
  /// ۸ اتصال موبایل، ۹ آموزش و تعریف کلیدهای میانبر، ۱۰ تماس با ما.
  /// ترتیب شخصی کاربر (MenuOrder.groupOrder) جای گروه‌ها را «داخل جایگاه‌های
  /// G:» عوض می‌کند؛ مستقل‌ها همیشه سر جای ثابت خودشان هستند.
  static const List<String> _railOrder = [
    'I:خانه',
    'I:مدیریت پنجره‌های باز',
    'G:تعاریف پایه',
    'G:ثبت و عملیات',
    'G:انبار',
    'G:گزارش‌ها و ابزارها',
    'I:دستیار',
    'I:پشتیبان‌گیری و بازیابی',
    'I:اتصال موبایل',
    'G:آموزش و تعریف کلیدهای میانبر',
    'G:تماس با ما',
  ];

  /// برچسب واقعی آیتم مستقل روی این پلتفرم — «اتصال موبایل» دسکتاپ روی
  /// اندروید «اسکن و دوربین» است (v0.12.4)
  static String _railSingleLabel(String base) =>
      base == 'اتصال موبایل' && !kIsWeb && Platform.isAndroid
          ? 'اسکن و دوربین'
          : base;

  /// ایندکس آیتم مستقل در _items (با برچسب پلتفرمی) — -1 اگر نبود/مجاز نیست
  int _singleIdx(String label) {
    final target = _railSingleLabel(label);
    for (var i = 0; i < _items.length; i++) {
      if (_items[i].label == target && _canSee(_items[i])) return i;
    }
    return -1;
  }

  /// ترتیب نهایی رندر ریل: مستقل‌ها سر جای ثابتشان؛ گروه‌ها داخل جایگاه‌های
  /// خودشان با ترتیب شخصی کاربر (اگر ذخیره کرده باشد)
  static List<String> _orderedRailEntries() {
    final groups = <String>[
      for (final e in _railOrder)
        if (e.startsWith('G:')) e.substring(2),
    ];
    final saved = MenuOrder.groupOrder;
    if (saved.isNotEmpty) {
      groups.sort((a, b) =>
          MenuOrder.posOf(saved, a).compareTo(MenuOrder.posOf(saved, b)));
    }
    var gi = 0;
    return [
      for (final e in _railOrder) e.startsWith('G:') ? 'G:${groups[gi++]}' : e
    ];
  }

  /// عرض باریک (کشویی) — در build به‌روز می‌شود؛ برای بستن کشویی از گروه
  bool _narrow = false;

  /// نسخه ۳ — فاز ۵ (بند ۷): گروه بازِ منوی آبشاری داخل سایدبار —
  /// کلیک روی گروه، زیرمنو را به‌صورت آبشاری داخل همان ریل باز می‌کند
  String? _expandedGroup;

  /// ترتیب گروه‌ها با ترتیب شخصی کاربر (بند ۷ — جابجایی ساختار درختی)
  List<String> _orderedGroups() {
    final names = _groupLabels.keys.toList();
    final saved = MenuOrder.groupOrder;
    if (saved.isEmpty) return names;
    names.sort((a, b) =>
        MenuOrder.posOf(saved, a).compareTo(MenuOrder.posOf(saved, b)));
    return names;
  }

  // ═══ v3.5 (فاز D) — RBAC چهارگانه: view = نمایش در منو و مشاهده اطلاعات ═══
  /// سازگاری کامل با مجوزهای قدیمی page.X — دارنده page.X همچنان می‌بیند
  bool _canSee(_NavItem it) {
    final me = widget.session.currentUser;
    if (me == null) return false;
    if (me.isAdmin) return true;
    final rk =
        it.rbacKey.isEmpty ? it.permKey.replaceFirst('page.', '') : it.rbacKey;
    return me.canView(rk) || me.can(it.permKey);
  }

  /// ایندکس‌های نمایان گروه با ترتیب درختی ذخیره‌شده (صفحات داخل گروه)
  List<int> _groupVisibleIdx(String name) {
    final idx = [
      for (final i in _groupIdx(name))
        if (_canSee(_items[i])) i
    ];
    // ترتیب صفحات داخل گروه با ترتیب عمومی منوها هماهنگ است (applyTo)
    return idx;
  }

  /// فهرست نمایان برای کاربر جاری — فاز ۲ (دسترسی تفکیکی، بند ۸)
  List<int> get _visibleIndexes {
    final out = <int>[];
    for (var i = 0; i < _items.length; i++) {
      if (_canSee(_items[i])) out.add(i);
    }
    return out.isEmpty ? const [0] : out;
  }

  @override
  // ═══ نسخه ۳ — فاز ۱۱ (بند ۲۷): دیالوگ خروج + بک‌آپ دستی ═══
  /// «می‌خواهید خارج شوید؟» + گزینه بک‌آپ دستی پیش از خروج — خروجی بدون
  /// تایید این دیالوگ انجام نمی‌شود (دکمه خروج حساب)
  Future<void> _confirmExitDialog() async {
    var wantBackup = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (sctx, setD) => AlertDialog(
            icon: const Icon(Icons.logout_rounded),
            title: const Text('می‌خواهید خارج شوید؟'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('برای خروج از حساب خود مطمئن هستید؟',
                  style: TextStyle(fontSize: 12.5)),
              const SizedBox(height: 8),
              CheckboxListTile(
                value: wantBackup,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('بک‌آپ دستی قبل از خروج',
                    style: TextStyle(fontSize: 12.5)),
                subtitle: const Text(
                    'یک نسخه پشتیبان کامل (بانک + عکس‌ها و اسناد) ساخته می‌شود',
                    style: TextStyle(fontSize: 11)),
                onChanged: (v) => setD(() => wantBackup = v ?? false),
              ),
            ]),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(sctx, false),
                  child: const Text('انصراف')),
              FilledButton.icon(
                icon: const Icon(Icons.logout, size: 17),
                onPressed: () => Navigator.pop(sctx, true),
                label: const Text('خروج'),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    if (wantBackup) {
      try {
        final path = await BackupService.manualBackup();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('بک‌آپ دستی ساخته شد: $path'),
              backgroundColor: Colors.green));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('بک‌آپ ناموفق بود: $e — خروج ادامه پیدا می‌کند'),
              backgroundColor: Colors.orange));
        }
      }
    }
    await widget.session.logout();
    if (mounted) widget.onLogout();
  }

  Widget build(BuildContext context) {
    final cfg = AppThemeScope.of(context);
    final p = cfg.palette;
    // بند ۵ — سایدبار: روی اندروید (تبلت هم) همیشه نسخه کشویی با عرض حداکثر
    // ۳۰۰ پیکسل؛ kIsWeb اول چک می‌شود تا dart:io روی وب هرگز فراخوانی نشود.
    final isNarrow =
        kIsWeb || Platform.isAndroid || MediaQuery.of(context).size.width < 760;
    _narrow = isNarrow;
    // اگر صفحه جاری برای این کاربر مجاز نیست، به نخستین صفحه مجاز برمی‌گردیم
    final visible = _visibleIndexes;
    if (!visible.contains(index)) index = visible.first;
    final item = _items[index];
    final me = widget.session.currentUser;

    return Directionality(
      textDirection: TextDirection.rtl,
      // v3.8 (فاز ۴) — دیسپچر سراسری: کلید میانبر در هرجای برنامه
      child: KeyboardListener(
        focusNode: _shortcutFocus,
        onKeyEvent: _onShortcutKey,
        child: Scaffold(
          key: _scaffoldKey,
          appBar: AppBar(
            title: AppText('${AppInfo.appName} — ${item.label}',
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            centerTitle: false,
            actions: [
              // v2.3 (مورد ۱) — جابجایی منوها و زیرمنوها
              IconButton(
                tooltip: 'ترتیب منوها و زیرمنوها',
                icon: Icon(Icons.format_list_numbered,
                    size: 20, color: p.textSecondary),
                onPressed: _openMenuOrderDialog,
              ),
              if (item.sections.isNotEmpty)
                PopupMenuButton<String>(
                  tooltip: 'بخش‌های ${item.label}',
                  itemBuilder: (_) => [
                    for (final s in item.sections)
                      PopupMenuItem(
                          value: s,
                          child: AppText(s,
                              style: const TextStyle(fontSize: 12.5))),
                  ],
                  onSelected: _onSection,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    // v0.12.8 — در صفحه باریک فقط آیکن تا روی ☰ ناودان نشود
                    child: isNarrow
                        ? Icon(Icons.grid_view,
                            size: 19, color: p.textSecondary)
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppText('بخش‌ها',
                                  style: TextStyle(
                                      fontSize: 12.5, color: p.textSecondary)),
                              Icon(Icons.expand_more,
                                  size: 17, color: p.textSecondary),
                            ],
                          ),
                  ),
                ),
              // سوییچر سریع تم — سه پیش‌فرض
              PopupMenuButton<String>(
                tooltip: 'تغییر سریع تم',
                icon: Icon(Icons.palette_outlined,
                    size: 20, color: p.textSecondary),
                onSelected: (v) {
                  final c = ThemeConfig.notifier.value.copyWith(preset: v);
                  ThemeConfig.save(c);
                },
                itemBuilder: (_) => [
                  for (final preset in ThemePreset.values)
                    PopupMenuItem(
                      value: preset.key,
                      child: Row(
                        children: [
                          // پرامپت 3.3 فاز C — سواچ از پالت واقعی همان تم
                          ThemeSwatchIcon(preset, size: 15),
                          const SizedBox(width: 8),
                          AppText(preset.labelFa,
                              style: const TextStyle(fontSize: 12.5)),
                        ],
                      ),
                    ),
                ],
              ),
              // v0.12.8 — در صفحه باریک حذف تا منو جا باز کند
              if (!isNarrow)
                IconButton(
                  tooltip: 'شخصی‌سازی کامل ظاهر',
                  icon: Icon(Icons.tune, size: 20, color: p.textSecondary),
                  // v3.8 (فاز ۱) — پرش با برچسب (ایندکس ۱۴ با منوهای جدید جابجا شد)
                  onPressed: () => _navigate(
                      _items.indexWhere((it) => it.label == 'تم و ظاهر')),
                ),
              // فاز ۲ — کاربر جاری + خروج
              if (me != null && !isNarrow)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Tooltip(
                    message: '${me.username} — ${me.roleLabelFa}',
                    child: Chip(
                      visualDensity: VisualDensity.compact,
                      avatar: Icon(
                        me.isCreator
                            ? Icons.engineering
                            : me.isAdmin
                                ? Icons.admin_panel_settings
                                : Icons.person,
                        size: 15,
                        color: me.isCreator ? Colors.deepPurple : null,
                      ),
                      label: AppText(me.bestName,
                          style: const TextStyle(fontSize: 11.5)),
                    ),
                  ),
                ),
              IconButton(
                tooltip: 'خروج از حساب',
                icon: Icon(Icons.logout, size: 20, color: p.textSecondary),
                // فاز ۱۱ (بند ۲۷): خروج فقط با تایید دیالوگ + گزینه بک‌آپ دستی
                onPressed: _confirmExitDialog,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Center(
                  child: FutureBuilder<int>(
                    future: LicenseService.maxLimit(),
                    builder: (ctx, snap) => AppNumText(
                      'نصب ${toPersianDigits('${widget.session.license.installCount}')} از ${toPersianDigits('${snap.data ?? AppInfo.maxInstalls}')}',
                      style: TextStyle(fontSize: 12, color: p.textSecondary),
                    ),
                  ),
                ),
              ),
            ],
            leading: isNarrow
                ? IconButton(
                    icon: const Icon(Icons.menu),
                    onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                  )
                : null,
          ),
          drawer: isNarrow
              ? _mobileDrawer(cfg, MediaQuery.of(context).size.width)
              : null,
          // K-15 (v3.6.3) — ریل به‌صورت لایه روی محتوا (Stack) نقاشی می‌شود، نه
          // فرزند Row؛ باز/جمع شدن با موس دیگر محتوا را جابجا نمی‌کند و هیچ
          // منویی از زیر موس «فرار» نمی‌کند. نوار ثابت ۸۴px (ریل جمع‌شده + حاشیه)
          // همیشه برای ریل رزرو می‌ماند تا صفحات با بسته بودن ریل هم درست تراز باشند.
          body: Stack(
            children: [
              Positioned.fill(
                child: Row(
                  children: [
                    if (!isNarrow)
                      const SizedBox(key: Key('jsh-rail-strip'), width: 84),
                    Expanded(
                      child: AnimatedSwitcher(
                        // پرامپت 3.4 — گذار تعویض بخش زیر کلید motionTransitions کاربر
                        duration: Duration(
                            milliseconds: cfg.transitionsEnabled ? 220 : 0),
                        switchInCurve: Curves.easeOut,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.015),
                              end: Offset.zero,
                            ).animate(anim),
                            child: child,
                          ),
                        ),
                        child: KeyedSubtree(
                          key: ValueKey(index),
                          // v3.6.6 (آیتم ۱) — GlassBackdrop اکنون سراسری است (app.dart)
                          // و پشت همه روت‌ها نقاشی می‌شود؛ نصب تو‌درتو اینجا حذف شد تا
                          // گرادیان دوبرابر نشود و همه فرم‌ها یک‌دست شیشه‌ای ببینند.
                          child: _page(index),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // K-15 — ریل بعد از محتوا در Stack نقاشی می‌شود = همیشه روی محتوا؛
              // با بسته‌شدن دقیقاً روی نوار رزروشده ۸۴px می‌نشیند و هیچ چیزی را
              // نمی‌پوشاند؛ با باز شدن فقط به‌صورت موقت روی لبه محتوا می‌رود.
              if (!isNarrow)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: _floatingRail(cfg),
                ),
              // ═══ v3.8 (فاز ۲) — پنجره‌های باز روی همه‌چیز (بند ب) ═══
              // هر پنجره محتوای صفحه منوی خودش را دارد؛ ریل زیر پنجره‌ها
              // می‌ماند (پنجره‌ها فقط روی ناحیه محتوا باز می‌شوند)
              // PKG-W4 (بند ۱) — پنجره‌های حداقل‌شده از لایه رندر حذف می‌شوند
              for (final w in _wins.windows)
                if (!_wins.isMinimized(w.id))
                  WindowHost(
                    key: ValueKey('jsh-window-${w.id}'),
                    window: w,
                    child: KeyedSubtree(
                      key: ValueKey('jsh-window-body-${w.id}'),
                      // R8-UI-008 (4.0.3) — صفحه با برچسب پنجره حل می‌شود؛
                      // جابجایی منو دیگر محتوای پنجره‌های باز را عوض نمی‌کند
                      child: _page(_windowPageOf(w.title, w.menuIndex)),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  void _onSection(String s) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('$s — از داخل صفحه ${_items[index].label} استفاده کنید'),
      duration: const Duration(seconds: 2),
    ));
  }

  // ── سایدبار شناور — هاور باز، خروج موس جمع می‌کند (قاعده ۱۱ و طراحی مدرن) ──
  Widget _floatingRail(ThemeConfig cfg) {
    const collapsedWidth = 68.0;
    const expandedWidth = 218.0;
    final open = hoverOpen || railPinned;
    final p = cfg.palette;

    return _glassBlur(
        cfg,
        MouseRegion(
          onEnter: (_) => setState(() => hoverOpen = true),
          onExit: (_) => setState(() {
            hoverOpen = false;
            railPinned = false;
          }),
          child: AnimatedContainer(
            key: const Key('jsh-rail'),
            duration: Duration(milliseconds: cfg.animsEnabled ? 200 : 0),
            curve: Curves.easeOut,
            onEnd: () {
              // انیمیشن تمام شد — حالا رندر کامل متن امن است
              if (railFullyOpen != open) setState(() => railFullyOpen = open);
            },
            width: open ? expandedWidth : collapsedWidth,
            margin: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                // v2.2 — شیشه واقعی: آلفای ۰٫۴۵ تا بلور پشت لبه‌ها دیده شود
                colors: cfg.isGlass
                    ? [
                        for (final c in p.sidebarGradient)
                          c.withValues(alpha: 0.45)
                      ]
                    : p.sidebarGradient,
              ),
              borderRadius: BorderRadius.circular(cfg.baseRadius * 1.2),
              // v2.2 — هایلایت لبه شیشه (جمع یک‌پیکسل سفید کم‌رنگ)
              border: Border.all(
                  color: cfg.isGlass
                      ? Colors.white.withValues(alpha: 0.10)
                      : p.border,
                  width: 0.8),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                      alpha: p.brightness == Brightness.dark ? 0.35 : 0.06),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              children: [
                const SizedBox(height: 8),
                // برند
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [
                            p.primary,
                            p.accent,
                          ]),
                          borderRadius:
                              BorderRadius.circular(cfg.baseRadius * 0.65),
                        ),
                        child: const Icon(Icons.build_circle,
                            color: Colors.white, size: 22),
                      ),
                      if (open) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: AppText(AppInfo.appName,
                              style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                  color: p.textPrimary)),
                        ),
                      ],
                    ],
                  ),
                ),
                const Divider(height: 8),
                Expanded(
                  child: ListView(
                    padding:
                        const EdgeInsets.symmetric(vertical: 2, horizontal: 6),
                    children: [
                      // v3.8 (فاز ۱) — ترتیب تخت ۰..۱۰: مستقل‌ها و گروه‌ها درهم،
                      // دقیقاً طبق گزارش صاحب برنامه (ساختار گروهی حفظ شده)
                      for (final entry in _orderedRailEntries()) ...[
                        if (entry.startsWith('G:')) ...[
                          _groupItem(entry.substring(2), open, cfg),
                          if (open && _expandedGroup == entry.substring(2))
                            for (final i
                                in _groupVisibleIdx(entry.substring(2)))
                              _railSubItem(i, cfg),
                        ] else ...[
                          if (_singleIdx(entry.substring(2)) >= 0)
                            _railItem(
                                _singleIdx(entry.substring(2)), open, cfg),
                        ],
                      ],
                    ],
                  ),
                ),
                const Divider(height: 8),
                // سه تم پیش‌فرض پایین سایدبار
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  // K-15 (v3.6.3) — ارتفاع ثابت نوار نقاط تم؛ تعداد/اندازه نقطه‌ها
                  // بین باز/جمع فرق می‌کند ولی ارتفاع ردیف نباید تغییر کند تا
                  // فهرست منو به‌صورت عمودی جابجا نشود
                  child: SizedBox(
                    height: 30,
                    width: double.infinity,
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // v0.15.1 — در حالت جمع‌شده فقط نقطه تم فعال (رفع سرریز ۱۲px)
                            for (final preset in ThemePreset.values)
                              if (open || cfg.preset == preset.key)
                                _themeDot(preset, cfg, open),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ));
  }

  Widget _themeDot(ThemePreset preset, ThemeConfig cfg, bool open) {
    // پرامپت 3.3 فاز C — سواچ هر تم از پالت واقعی همان تم؛ رنگ ثابت ممنوع
    // (قبلاً همه تم‌های غیر dark/light به طلایی 0xD4A437 می‌افتند — ایراد G-1)
    final pal = kPalettes[preset]!;
    final active = cfg.preset == preset.key;
    return Tooltip(
      message: preset.labelFa,
      // پرامپت 3.4 — انیمه فشار نقطه تم زیر کلید motionClick
      child: MotionPress(
        enabled: cfg.clickMotionEnabled,
        onTap: () => ThemeConfig.save(
            ThemeConfig.notifier.value.copyWith(preset: preset.key)),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(horizontal: 4),
          width: active ? 24 : 16,
          height: active ? 24 : 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
                color: active ? cfg.palette.accent : Colors.transparent,
                width: 2),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              ThemeSwatchIcon(preset, size: active ? 17 : 15),
              if (active)
                // نشان انتخاب: تیک روی دیسک رنگ اصلی تم — همیشه خوانا
                Positioned(
                  bottom: -2,
                  left: -2,
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: pal.primary,
                      border: Border.all(color: pal.background, width: 1.2),
                    ),
                    child: Icon(Icons.check, size: 8, color: pal.onPrimary),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// نسخه ۰.۱۵ — باز کردن زیرمنوی یک گروه (یا پرش مستقیم اگر تک‌مورد)
  void _openGroup(String name) {
    final me = widget.session.currentUser;
    final visible = [
      for (final i in _groupIdx(name))
        if (_canSee(_items[i])) i
    ];
    if (visible.isEmpty) return;
    if (visible.length == 1) {
      _navigate(visible.first);
      if (_narrow) Navigator.of(context).pop();
      return;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SimpleDialog(
          title: Row(children: [
            Icon(_groupIcons[name], size: 20),
            const SizedBox(width: 8),
            Text(name, style: const TextStyle(fontSize: 15)),
          ]),
          children: [
            for (final i in visible)
              SimpleDialogOption(
                onPressed: () {
                  Navigator.pop(ctx);
                  _openInWindow(i); // v3.8 فاز ۲ — پنجره مجزا
                  if (_narrow) Navigator.of(context).pop();
                },
                child: Row(children: [
                  Icon(_items[i].icon,
                      size: 18, color: Theme.of(ctx).colorScheme.primary),
                  const SizedBox(width: 10),
                  Text(_items[i].label, style: const TextStyle(fontSize: 13.5)),
                  const Spacer(),
                  if (index == i)
                    const Icon(Icons.check_circle,
                        size: 16, color: Colors.green),
                ]),
              ),
          ],
        ),
      ),
    );
  }

  Widget _groupItem(String name, bool open, ThemeConfig cfg) {
    final me = widget.session.currentUser;
    final visible = [
      for (final i in _groupIdx(name))
        if (_canSee(_items[i])) i
    ];
    if (visible.isEmpty) return const SizedBox.shrink();
    final active = visible.contains(index);
    final color = active
        ? Theme.of(context).colorScheme.primary
        : cfg.palette.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      // پرامپت 3.4 — تأکید hover گروه‌ها زیر کلید motionHover (۱۸۰ms)
      child: MotionHover(
        enabled: cfg.hoverMotionEnabled,
        duration: const Duration(milliseconds: 180),
        radius: BorderRadius.circular(10),
        child: Material(
          color: active
              ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.10)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            // نسخه ۳ — بند ۷: کلیک گروه → زیرمنو آبشاری داخل خود ریل باز می‌شود
            onTap: () {
              if (!open) {
                // ریل جمع است — اول باز شود، بعد گروه باز شود
                setState(() => _expandedGroup = name);
                return;
              }
              setState(() {
                _expandedGroup = _expandedGroup == name ? null : name;
              });
            },
            onLongPress: () => _openGroup(name),
            // نسخه ۳ — بند ۷: ClipRect هنگام انیمیشن باز شدن ریل — سرریز گذرا
            // (آیکن ثابت در عرض کم) بی‌سر وصدا بریده می‌شود، نه نوار زرد
            child: ClipRect(
              child: Padding(
                // K-15 (v3.6.3) — ارتفاع آیتم گروه باید بین حالت باز/جمع ثابت باشد؛
                // تغییر پدینگ عمودی هنگام باز شدن ریل، همه گروه‌های زیر موس را یکو
                // پله پرت می‌کرد (باگ «منو از زیر موس غیب می‌شود»)
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                child: Row(children: [
                  Icon(_groupIcons[name], size: 21, color: color),
                  // نسخه ۳ — بند ۷: متن فقط بعد از پایان انیمیشن رندر می‌شود
                  if (open && railFullyOpen) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(name,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight:
                                  active ? FontWeight.bold : FontWeight.w600,
                              color: color)),
                    ),
                    AnimatedRotation(
                      turns: _expandedGroup == name ? 0.25 : 0,
                      duration: const Duration(milliseconds: 180),
                      child: Icon(Icons.expand_more, size: 16, color: color),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// نسخه ۳ — فاز ۵ (بند ۷): زیرمنوی آبشاری داخل ریل — یک‌پله تورفتگی
  Widget _railSubItem(int i, ThemeConfig cfg) {
    final active = index == i;
    final color = active
        ? Theme.of(context).colorScheme.primary
        : cfg.palette.textSecondary;
    return Padding(
      padding: const EdgeInsets.only(right: 22),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        // پرامپت 3.4 — تأکید hover زیرمنو زیر کلید motionHover
        child: MotionHover(
          enabled: cfg.hoverMotionEnabled,
          duration: const Duration(milliseconds: 150),
          radius: BorderRadius.circular(8),
          child: Material(
            color: active
                ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                _openInWindow(i); // v3.8 فاز ۲ — پنجره مجزا
                if (_narrow) Navigator.of(context).pop();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(children: [
                  Icon(_items[i].icon, size: 16, color: color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(_items[i].label,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight:
                                active ? FontWeight.bold : FontWeight.w500,
                            color: color)),
                  ),
                  if (active)
                    const Icon(Icons.chevron_left,
                        size: 14, color: Colors.green),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _railItem(int i, bool open, ThemeConfig cfg) {
    final item = _items[i];
    final active = index == i;
    final p = cfg.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      // نسخه ۳ — بند ۷: ClipRect هنگام انیمیشن ریل — سرریز گذرا بی‌صدا بریده می‌شود
      child: ClipRect(
        child: HoverTile(
          active: active,
          radius: cfg.baseRadius * 0.8,
          hoverColor: p.primary.withValues(alpha: 0.12),
          activeColor: p.primary.withValues(alpha: 0.18),
          animate: cfg.animsEnabled,
          // v3.8 (فاز ۲) — کلیک منوی مستقل → پنجره مجزا (بند ب)
          onTap: () => _openInWindow(i),
          child: SizedBox(
            height: 42,
            child: Row(
              children: [
                const SizedBox(width: 8),
                // نشانگر فعال
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 3.5,
                  height: active ? 26 : 0,
                  decoration: BoxDecoration(
                    color: p.primary,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(item.icon,
                    size: 21, color: active ? p.primary : p.textSecondary),
                if (open && railFullyOpen) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppText(
                      item.label,
                      style: TextStyle(
                          fontSize: 13,
                          color: active ? p.primary : p.textPrimary,
                          fontWeight:
                              active ? FontWeight.bold : FontWeight.w500),
                    ),
                  ),
                ],
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// فاز ۱۲ (K-7) — بلور شیشه‌ای پشت سایدبار در تم «شیشه‌ای تاریک»
  /// v2.2 (مورد ۱۱) — بلور واقعاً محسوس: سیگما بالاتر + هایلایت لبه سفید
  Widget _glassBlur(ThemeConfig cfg, Widget child) {
    if (!cfg.isGlass) return child;
    // پرامپت 3.1 §۵/§۱۵ — سیگما از GlassTokens با کیفیت کاربر، نه ثابت
    final gt =
        GlassTokens.forPreset(cfg.presetEnum).withQuality(cfg.glassQuality);
    final sigma = gt.blurSigma.clamp(0.0, 24.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(cfg.baseRadius * 1.2),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: child,
      ),
    );
  }

  /// سایدبار اندروید — بند ۵: همیشه مخفی؛ فقط با کلید سایدبار بالا-راست
  /// باز می‌شود و با همان کلید/دکمه بستن جمع می‌شود؛ هرگز کل صفحه را
  /// نمی‌گیرد (عرض محدود ۷۲٪ تا سقف ۳۰۰ پیکسل).
  Widget _mobileDrawer(ThemeConfig cfg, double screenWidth) {
    final p = cfg.palette;
    final drawerWidth = (screenWidth * 0.72).clamp(240.0, 300.0).toDouble();
    return Drawer(
      width: drawerWidth,
      backgroundColor: p.surface,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          DrawerHeader(
            decoration: BoxDecoration(
                gradient: LinearGradient(colors: p.sidebarGradient)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.build_circle, color: p.primary, size: 34),
                    const Spacer(),
                    // بند ۵ — دکمه بستن همان کلید سایدبار
                    IconButton(
                      tooltip: 'بستن سایدبار',
                      icon: Icon(Icons.close, color: p.textSecondary),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                AppText(AppInfo.appName,
                    style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.bold)),
              ],
            ),
          ),
          // v3.8 (فاز ۱) — همان ترتیب تخت ۰..۱۰ سایدبار در کشویی اندروید:
          // گروه‌ها ExpansionTile درختی + مستقل‌ها ListTile، هرکدام سر جای خودشان
          for (final entry in _orderedRailEntries()) ...[
            if (entry.startsWith('G:'))
              ...(() {
                final name = entry.substring(2);
                final idx = _groupVisibleIdx(name);
                if (idx.isEmpty) return <Widget>[];
                return <Widget>[
                  Theme(
                    data: Theme.of(context)
                        .copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                      childrenPadding: const EdgeInsets.only(right: 12),
                      leading: Icon(_groupIcons[name],
                          color: idx.contains(index)
                              ? p.primary
                              : p.textSecondary),
                      title: Text(name,
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: idx.contains(index)
                                  ? FontWeight.bold
                                  : FontWeight.w600,
                              color: idx.contains(index)
                                  ? p.primary
                                  : p.textPrimary)),
                      initiallyExpanded: idx.contains(index),
                      children: [
                        for (final i in idx)
                          ListTile(
                            dense: true,
                            leading: Icon(_items[i].icon,
                                size: 18,
                                color:
                                    index == i ? p.primary : p.textSecondary),
                            title: Text(_items[i].label,
                                style: TextStyle(
                                    fontSize: 12.5,
                                    color:
                                        index == i ? p.primary : p.textPrimary,
                                    fontWeight: index == i
                                        ? FontWeight.bold
                                        : FontWeight.w500)),
                            onTap: () {
                              _openInWindow(i); // v3.8 فاز ۲
                              Navigator.pop(context);
                            },
                          ),
                      ],
                    ),
                  ),
                ];
              })()
            else
              ...(() {
                final i = _singleIdx(entry.substring(2));
                if (i < 0) return <Widget>[];
                return <Widget>[
                  ListTile(
                    leading: Icon(_items[i].icon,
                        color: index == i ? p.primary : p.textSecondary),
                    title: AppText(_items[i].label,
                        style: TextStyle(
                            color: index == i ? p.primary : p.textPrimary,
                            fontWeight: index == i
                                ? FontWeight.bold
                                : FontWeight.w500)),
                    onTap: () {
                      _openInWindow(i); // v3.8 فاز ۲ — پنجره مجزا
                      Navigator.pop(context);
                    },
                  ),
                ];
              })(),
          ],
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('خروج از حساب'),
            // فاز ۱۱ (بند ۲۷): خروج کشویی اندروید هم از دیالوگ تایید می‌گذرد
            onTap: () {
              Navigator.pop(context);
              _confirmExitDialog();
            },
          ),
        ],
      ),
    );
  }

  void _navigate(int i) {
    setState(() {
      index = i;
      _intakeFormOpen = false; // کلیک روی هر منو، فرم پذیرش را می‌بندد
    });
  }

  /// R8-UI-008 — ایندکس آیتم از برچسب (پایدار در جابجایی منو)؛ ایندکس
  /// ذخیره‌شدهٔ پنجره فقط fallback است
  int _windowPageOf(String label, int fallback) {
    final i = _items.indexWhere((it) => it.label == label);
    return i >= 0 ? i : fallback;
  }

  Widget _page(int i) {
    if (_intakeFormOpen) {
      return IntakePage(onClose: () => setState(() => _intakeFormOpen = false));
    }
    // v0.15.1 — نگهبان منو: ارجاع از هر فرمی به بخشِ بدون اجازه → صفحه انکار
    // v3.5 (فاز D) — گارد عمق مسیر: ورود مستقیم به صفحه بدون view مجاز نیست
    if (i >= 0 && i < _items.length && !_canSee(_items[i])) {
      return const DeniedPage();
    }
    // v0.15.1 — سوییچ با «برچسب آیتم» به‌جای ایندکس: آیتم ۱۸ شرطی پلتفرم
    // است و روی ویندوز همه ایندکس‌های بعد از ۱۸ یکی جابجا بودند
    // (فاکتور خرید صفحه سفید می‌داد و حسابداری‌ها به هم می‌ریخت).
    switch (_items[i].label) {
      case 'خانه':
        return DashboardPage(session: widget.session, onGo: _goFromHome);
      case 'پذیرش':
        return IntakeListPage(
            onOpenForm: () => setState(() => _intakeFormOpen = true));
      case 'سفارشات':
        return const OrdersPage();
      case 'کارتابل':
        return const BoardPage();
      case 'مشتریان':
        return const CustomersPage();
      case 'فاکتورها':
        return const InvoicesPage();
      case 'صندوق':
        return const CashboxPage();
      case 'تقویم':
        return const CalendarPage();
      case 'یادآوری‌ها':
        return const RemindersPage();
      case 'دستیار':
        return const AssistantPage();
      case 'گارانتی':
        return const WarrantyPage();
      case 'دیتابیس':
      // v3.8 (فاز ۱) — منوی ۷: نام جدید «پشتیبان‌گیری و بازیابی»
      // (برچسب قدیمی «دیتابیس» برای سازگاری با MenuOrder ذخیره‌شده می‌ماند)
      case 'پشتیبان‌گیری و بازیابی':
        return const DbManagerPage();
      case 'کاربران':
        return const UsersPage();
      case 'تنظیمات':
        return const SettingsPage();
      case 'تم و ظاهر':
        return const ThemeSettingsPage();
      case 'پشتیبانی':
        return SupportPage(session: widget.session);
      // v3.8 (فاز ۱) — زیرمنوی «تماس با ما»: اطلاعات شرکت سازنده برنامه
      // (همان صفحه پشتیبانی — بخش اطلاعات سازنده و لایسنس)
      case 'اطلاعات شرکت سازنده':
        return SupportPage(session: widget.session);
      case 'گزارش فعالیت‌ها':
        return const ActivityPage();
      case 'فرم‌ها و چاپ':
        return const PrintFormsPage();
      // v0.12.4 — اتصال موبایل (دسکتاپ: سرور پورت 3000) / اسکن و دوربین (اندروید)
      case 'اتصال موبایل':
        return const MobileLinkPage();
      case 'اسکن و دوربین':
        return const ScannerPage();
      // ═══ نسخه ۰.۱۵ — حسابداری و انبارداری ═══
      case 'فاکتور خرید':
        return const PurchasePage();
      case 'عملیات صندوق':
        return const CashOpsPage();
      case 'گزارشات انبار': // v3.6.5 — قبلاً «عملیات انبار» در گروه ثبت و عملیات بود
        return const WarehouseReportsPage();
      case 'موجودی انبار': // v3.6.5 — آیتم ۷: دسترسی یک‌کلیکی موجودی
        return const StockPage();
      case 'تعاریف پایه':
        return const DefinitionsPage();
      case 'کالاها':
        return const PartsPage();
      case 'گزارش‌ساز':
        return const ReportBuilderPage();
      case 'LOGFILE':
        return const LogfilePage();
      case 'دفتر حساب':
        return const LedgerPage();
      case 'بدهکاران و بستانکاران':
        return const DebtorsPage();
      case 'سود و زیان':
        return const PnlPage();
      // ═══ v3.8 (فاز ۱/۲) — منوهای جدید چیدمان ۰..۱۰ ═══
      // منوی ۱ — مدیریت پنجره‌های باز (لیست/فوکوس/بستن تکی/بستن همه)
      case 'مدیریت پنجره‌های باز':
        return const OpenWindowsPage();
      // منوی ۹ — زیرمنو آموزش: راهنمای صفرتاصد همه بخش‌ها (فاز ۳)
      case 'آموزش':
        return const EducationPage();
      // منوی ۹ — زیرمنو تعریف کلیدهای میانبر (فاز ۴)
      case 'تعریف کلیدهای میانبر':
        return ShortcutsPage(onChanged: _loadShortcuts);
      default:
        return const SizedBox();
    }
  }

  /// پرش از صفحه خانه — با برچسب منو (مقاوم به جابجایی ترتیب؛ v3.8 فاز ۱)
  void _goFromHome(String label) {
    final i = _items.indexWhere((it) => it.label == label);
    if (i < 0) return;
    final visible = _visibleIndexes;
    _navigate(visible.contains(i) ? i : visible.first);
  }
}

/// v3.8 (فاز ۱) — صفحه جایگاه‌دار منوهای جدید تا زمانی که فاز مربوطه فعال شود
class _ComingSoonPage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String note;
  const _ComingSoonPage(
      {required this.icon, required this.title, required this.note});
  @override
  Widget build(BuildContext context) {
    final p = AppThemeScope.of(context).palette;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 56, color: p.primary),
          const SizedBox(height: 14),
          AppText(title,
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: p.textPrimary)),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: AppText(note,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 13, height: 1.9, color: p.textSecondary)),
          ),
        ],
      ),
    );
  }
}
