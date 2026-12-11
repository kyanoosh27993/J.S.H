/// v3.8 (فاز ۴) — صفحه «تعریف کلیدهای میانبر» (زیرمنوی منو ۹)
/// لیست همه منوها/زیرمنوها + تعریف ترکیب Ctrl/Shift/Alt + کلید انگلیسی/F
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyEvent;

import '../../core/services/menu_shortcuts_service.dart';
import '../../core/theme/theme_config.dart';
import '../../shared/widgets/app_text.dart';

class ShortcutsPage extends StatefulWidget {
  /// فراخوانی پس از هر تغییر — شل دیسپچر را تازه می‌کند
  final void Function()? onChanged;
  const ShortcutsPage({super.key, this.onChanged});
  @override
  State<ShortcutsPage> createState() => _ShortcutsPageState();
}

class _ShortcutsPageState extends State<ShortcutsPage> {
  List<MenuShortcut> shortcuts = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await MenuShortcutsService.migrate();
    final all = await MenuShortcutsService.all();
    if (!mounted) return;
    setState(() {
      shortcuts = all;
      loading = false;
    });
  }

  Future<void> _define(String menuLabel) async {
    final captured = await showDialog<MenuShortcut>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: _CaptureDialog(menuLabel: menuLabel),
      ),
    );
    if (captured == null) return;
    try {
      await MenuShortcutsService.save(captured);
      await _load();
      widget.onChanged?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text('میانبر «${captured.display}» برای «$menuLabel» ذخیره شد'),
          backgroundColor: Colors.green,
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('$e'),
          backgroundColor: Colors.red,
        ));
      }
    }
  }

  Future<void> _remove(String menuLabel) async {
    await MenuShortcutsService.remove(menuLabel);
    await _load();
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppThemeScope.of(context).palette;
    // همه منوها و زیرمنوها از رجیستری شل
    final entries = MenuShortcutsRegistry.entries;
    final byMenu = {for (final s in shortcuts) s.menuLabel: s};
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const AppText('تعریف کلیدهای میانبر',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        ),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : ListView.separated(
                padding: const EdgeInsets.all(14),
                itemCount: entries.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (ctx, i) {
                  final (group, label) = entries[i];
                  final sc = byMenu[label];
                  return Card(
                    color: p.surface,
                    child: ListTile(
                      dense: true,
                      leading: Text(group,
                          style: TextStyle(
                              fontSize: 10.5, color: p.textSecondary)),
                      title: AppText(label,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary)),
                      subtitle: sc == null
                          ? const Text('میانبری تعریف نشده',
                              style: TextStyle(fontSize: 10.5))
                          : Text('کلید فعلی: ${sc.display}',
                              style: TextStyle(
                                  fontSize: 10.5,
                                  color: p.primary,
                                  fontWeight: FontWeight.bold)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FilledButton.tonal(
                            onPressed: () => _define(label),
                            child: const Text('تعریف کلید',
                                style: TextStyle(fontSize: 11.5)),
                          ),
                          if (sc != null) ...[
                            const SizedBox(width: 6),
                            IconButton(
                              tooltip: 'حذف میانبر',
                              icon: Icon(Icons.delete_outline,
                                  size: 19, color: p.danger),
                              onPressed: () => _remove(label),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// دیالوگ ضبط کلید — کاربر ترکیب (Ctrl/Shift/Alt + یک کلید) را می‌فشارد
class _CaptureDialog extends StatefulWidget {
  final String menuLabel;
  const _CaptureDialog({required this.menuLabel});
  @override
  State<_CaptureDialog> createState() => _CaptureDialogState();
}

class _CaptureDialogState extends State<_CaptureDialog> {
  final FocusNode _node = FocusNode();
  bool ctrl = false, shift = false, alt = false;
  String? keyLabel;

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  // PKG-W4 (بند ۲) — رد ترکیب‌های رزروشدهٔ ویندوز با پیام شفاف:
  // کلید ویندوز (Meta) و Ctrl+Alt+Del هرگز به برنامه نمی‌رسند
  bool get _metaHeld =>
      HardwareKeyboard.instance.isMetaPressed ||
      keyLabel == 'META LEFT' ||
      keyLabel == 'META RIGHT';

  bool get _ctrlAltDel =>
      ctrl && alt && (keyLabel == 'DELETE' || keyLabel == 'DEL');

  bool get _valid =>
      !_metaHeld &&
      !_ctrlAltDel &&
      (ctrl || shift || alt) &&
      keyLabel != null &&
      _isAllowed(keyLabel!);

  String? get _reserveWarning {
    if (_metaHeld) {
      return 'ترکیب‌های با کلید ویندوز (Win) توسط خود ویندوز مصرف می‌شوند '
          '(مثل Win+R باز کردن «اجرا») و هرگز به برنامه نمی‌رسند — '
          'به‌جای آن از Alt یا Ctrl استفاده کنید.';
    }
    if (_ctrlAltDel) {
      return 'Ctrl+Alt+Del ترکیب امنیتی سطح سیستم‌عامل است و ویندوز همیشه '
          'خودش آن را مصرف می‌کند — برنامه هرگز آن را نمی‌بیند.';
    }
    if (alt && keyLabel == 'F4') {
      return 'Alt+F4: ویندوز پیش‌فرض پنجره فعال را می‌بندد؛ میانبر تعریف‌شده '
          'روی آن ممکن است هم‌زمان با بستن پنجره اجرا شود — برای بستن پنجره '
          'های برنامه F4 بدون Alt کار می‌کند.';
    }
    return null;
  }

  static bool _isAllowed(String k) =>
      RegExp(r'^F([1-9]|1[0-2])$').hasMatch(k) || // F1..F12
      RegExp(r'^[A-Z]$').hasMatch(k) || // حرف انگلیسی
      RegExp(r'^[0-9]$').hasMatch(k) || // رقم بالای حروف
      // PKG-W4 (بند ۲) — کلیدهای نام‌دار سیستم: جهت‌نما، ویرایش، ناوبری
      const [
        'DELETE',
        'INSERT',
        'HOME',
        'END',
        'PAGE UP',
        'PAGE DOWN',
        'SPACE',
        'ENTER',
        'TAB',
        'ESCAPE',
        'ARROW UP',
        'ARROW DOWN',
        'ARROW LEFT',
        'ARROW RIGHT',
      ].contains(k);

  @override
  Widget build(BuildContext context) {
    final p = AppThemeScope.of(context).palette;
    return AlertDialog(
      title: Text('کلید میانبر «${widget.menuLabel}»',
          style: const TextStyle(fontSize: 15)),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
              'کلید ترکیبی موردنظر را فشار دهید: یکی از Ctrl یا Shift یا Alt را '
              'نگه دارید و یک کلید انگلیسی (A تا Z)، رقم، F1 تا F12 یا یکی از '
              'کلیدهای نام‌دار (جهت‌نما، Delete، Home، Enter و…) را بزنید.',
              style: TextStyle(fontSize: 12.5, height: 1.9)),
          const SizedBox(height: 14),
          KeyboardListener(
            focusNode: _node,
            onKeyEvent: (e) {
              if (e is KeyDownEvent) {
                setState(() {
                  ctrl = HardwareKeyboard.instance.isControlPressed;
                  shift = HardwareKeyboard.instance.isShiftPressed;
                  alt = HardwareKeyboard.instance.isAltPressed;
                  final kl = e.logicalKey.keyLabel.toUpperCase();
                  if (kl.isNotEmpty &&
                      kl != 'CONTROL' &&
                      kl != 'SHIFT' &&
                      kl != 'ALT' &&
                      kl != 'CAPS LOCK') {
                    keyLabel = kl;
                  }
                });
              }
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 18),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.background,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: _valid ? p.primary : p.border,
                    width: _valid ? 2 : 1),
              ),
              child: Text(
                [
                  if (ctrl) 'Ctrl',
                  if (shift) 'Shift',
                  if (alt) 'Alt',
                  if (HardwareKeyboard.instance.isMetaPressed) 'Win',
                  if (keyLabel != null) keyLabel!,
                ].join(' + '),
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: _valid ? p.primary : p.textSecondary),
              ),
            ),
          ),
          // PKG-W4 (بند ۲) — هشدار شفاف ترکیب‌های رزروشدهٔ ویندوز
          if (_reserveWarning != null) ...[
            const SizedBox(height: 10),
            Text(_reserveWarning!,
                style: const TextStyle(
                    fontSize: 11.5, height: 1.8, color: Color(0xFFE6A100))),
          ],
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('انصراف')),
        FilledButton(
          onPressed: _valid && keyLabel != null
              ? () => Navigator.pop(
                  context,
                  MenuShortcut(
                      menuLabel: widget.menuLabel,
                      ctrl: ctrl,
                      shift: shift,
                      alt: alt,
                      key: keyLabel!))
              : null,
          child: const Text('ذخیره میانبر'),
        ),
      ],
    );
  }
}

/// رجیستری همه منوها و زیرمنوها برای فهرست — تک‌منبع از شل
class MenuShortcutsRegistry {
  /// (گروه، برچسب منو) — همه منوها و زیرمنوها
  static final List<(String, String)> entries = [
    ('۰ خانه', 'خانه'),
    ('۱ پنجره‌ها', 'مدیریت پنجره‌های باز'),
    ('۲ تعاریف پایه', 'مشتریان'),
    ('۲ تعاریف پایه', 'کاربران'),
    ('۲ تعاریف پایه', 'تنظیمات'),
    ('۲ تعاریف پایه', 'تم و ظاهر'),
    ('۲ تعاریف پایه', 'فرم‌ها و چاپ'),
    ('۲ تعاریف پایه', 'تعاریف پایه'),
    ('۳ ثبت و عملیات', 'پذیرش'),
    ('۳ ثبت و عملیات', 'سفارشات'),
    ('۳ ثبت و عملیات', 'کارتابل'),
    ('۳ ثبت و عملیات', 'فاکتورها'),
    ('۳ ثبت و عملیات', 'صندوق'),
    ('۳ ثبت و عملیات', 'گارانتی'),
    ('۳ ثبت و عملیات', 'فاکتور خرید'),
    ('۳ ثبت و عملیات', 'عملیات صندوق'),
    ('۴ انبار', 'کالاها'),
    ('۴ انبار', 'موجودی انبار'),
    ('۴ انبار', 'گزارشات انبار'),
    ('۵ گزارش‌ها و ابزارها', 'گزارش فعالیت‌ها'),
    ('۵ گزارش‌ها و ابزارها', 'دفتر حساب'),
    ('۵ گزارش‌ها و ابزارها', 'بدهکاران و بستانکاران'),
    ('۵ گزارش‌ها و ابزارها', 'سود و زیان'),
    ('۵ گزارش‌ها و ابزارها', 'گزارش‌ساز'),
    ('۵ گزارش‌ها و ابزارها', 'LOGFILE'),
    ('۵ گزارش‌ها و ابزارها', 'تقویم'),
    ('۵ گزارش‌ها و ابزارها', 'یادآوری‌ها'),
    ('۶ دستیار', 'دستیار'),
    ('۷ پشتیبان‌گیری', 'پشتیبان‌گیری و بازیابی'),
    ('۸ اتصال موبایل', 'اتصال موبایل'),
    ('۹ آموزش و میانبر', 'آموزش'),
    ('۹ آموزش و میانبر', 'تعریف کلیدهای میانبر'),
    ('۱۰ تماس با ما', 'اطلاعات شرکت سازنده'),
    ('۱۰ تماس با ما', 'پشتیبانی'),
  ];
}
