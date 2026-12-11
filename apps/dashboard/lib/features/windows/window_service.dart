/// v3.8 (فاز ۲) — سرویس مدیریت پنجره‌های باز (سیستم چندپنجره، بند ب)
///
/// گزارش صاحب برنامه: «با کلیک روی هر منو، آن منو در یک پنجره مجزا مثل
/// اکسپلورر ویندوز ولی با تم‌های برنامه نمایش داده شود که بتوانم همزمان
/// چندین منو را باز نگه دارم و لیست پنجره‌های باز را از منوی "مدیریت
/// پنجره‌های باز" ببینم؛ با کلیک روی هرکدام آن پنجره نمایش داده شود یا
/// تک‌تک/همه با هم بسته شوند.»
///
/// طراحی (پنجره شناور داخل بوم برنامه — MDI):
///  • هر کلیک منو در ریل → [WindowService.open] با شناسه همان منو؛ اگر از
///    قبل باز است فقط فوکوس می‌شود (مثل ویندوز)، وگرنه پنجره جدید ساخته
///    می‌شود با عنوان و آیکن همان منو و تم جاری برنامه.
///  • پنجره‌ها قابل جابجایی (drag) با نوار عنوان خودشان، قابل تغییر اندازه
///    از گوشه، و z-order واقعی (کلیک = جلو آمدن) هستند.
///  • لیست/فوکوس/بستن تکی/بستن همه از منوی «مدیریت پنجره‌های باز».
///  • بستن پنجره با فرم ذخیره‌نشده → دیالوگ سه‌گزینه‌ای (DirtyFormRegistry).
///  • خانه (منوی ۰) همیشه «پس‌زمینه» است — پنجره‌ها روی آن باز می‌شوند؛
///    بستن همه پنجره‌ها = بازگشت به خانه.
///
/// این سرویس فقط «حالت» را نگه می‌دارد (ChangeNotifier) — رندر در
/// WindowHost انجام می‌شود؛ تست‌پذیری کامل بدون BuildContext.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/services/dirty_form_registry.dart';

/// یک پنجره باز — مدل داده
@immutable
class AppWindow {
  final String id; // یکتا: همان label منو (هر منو حداکثر یک پنجره)
  final String title; // عنوان فارسی (نوار عنوان پنجره)
  final IconData icon;
  final int menuIndex; // ایندکس منو در شل — برای باز کردن صفحه

  /// موقعیت/اندازه اولیه — کاربر بعداً drag/resize می‌کند؛ در حال نگه
  /// داشته می‌شود (فقط در همین نشست؛ ساده و بدون ذخیره دیسک)
  final Offset position;
  final Size size;

  const AppWindow({
    required this.id,
    required this.title,
    required this.icon,
    required this.menuIndex,
    this.position = const Offset(120, 90),
    this.size = const Size(860, 560),
  });

  AppWindow copyWith({Offset? position, Size? size}) => AppWindow(
        id: id,
        title: title,
        icon: icon,
        menuIndex: menuIndex,
        position: position ?? this.position,
        size: size ?? this.size,
      );
}

/// نتیجه بستن یک پنجره (دیالوگ سه‌گزینه‌ای)
enum WindowCloseDecision { closed, savedAndClosed, canceled }

class WindowService extends ChangeNotifier {
  WindowService._();
  static final WindowService I = WindowService._();

  final List<AppWindow> _windows = [];
  final Set<String> _focused = {}; // پنجره‌های فوکوس‌شده به ترتیب — آخرین = رو
  // PKG-W4 (۴ مورد UI ویندوز، بند ۱) — پنجره‌های حداقل‌شده: از لایه رندر
  // حذف می‌شوند ولی باز می‌مانند و از «مدیریت پنجره‌های باز» برگردانده
  // می‌شوند — قبلاً دکمه مینی‌مایز ساختگی بود (فقط فوکوس خانه می‌زد)
  final Set<String> _minimized = {};

  /// شناسه پنجره فعال (روی همه) — null = هیچ
  String? get activeId => _focused.isEmpty ? null : _focused.last;

  List<AppWindow> get windows => List.unmodifiable(_windows);

  bool get hasWindows => _windows.isNotEmpty;

  /// فراخوانی پس از تلاش برای فوکوس منو — شل صفحات را جابجا می‌کند
  /// (برای نگه داشتن هم‌گامی منوی فعلی شل با پنجره فعال)
  void Function(int menuIndex)? onMenuFocus;

  AppWindow? byId(String id) {
    for (final w in _windows) {
      if (w.id == id) return w;
    }
    return null;
  }

  int indexOf(String id) {
    for (var i = 0; i < _windows.length; i++) {
      if (_windows[i].id == id) return i;
    }
    return -1;
  }

  /// باز کردن (یا فوکوس کردن) منو در پنجره — بازگشت: پنجره (جدید یا موجود)
  AppWindow open({
    required String id,
    required String title,
    required IconData icon,
    required int menuIndex,
    Offset? position,
    Size? size,
  }) {
    final existing = byId(id);
    if (existing != null) {
      if (_minimized.contains(id)) {
        _minimized.remove(id); // PKG-W4 — کلیک دوباره منو = برگرداندن
      }
      focus(id);
      return existing;
    }
    // جایگاه اولیه پله‌ای — پنجره‌های روی هم مثل ویندوز
    final n = _windows.length;
    final pos =
        position ?? Offset(96.0 + (n % 6) * 36.0, 64.0 + (n % 6) * 30.0);
    final w = AppWindow(
      id: id,
      title: title,
      icon: icon,
      menuIndex: menuIndex,
      position: pos,
      size: size ?? const Size(880, 560),
    );
    _windows.add(w);
    _focused.remove(id);
    _focused.add(id);
    notifyListeners();
    return w;
  }

  /// فوکوس (جلو آوردن) پنجره — هم‌زمان منوی شل هم می‌رود روی همان صفحه
  void focus(String id) {
    if (byId(id) == null) return;
    _focused.remove(id);
    _focused.add(id);
    final w = byId(id);
    if (w != null && onMenuFocus != null) onMenuFocus!(w.menuIndex);
    notifyListeners();
  }

  /// جابجایی/اندازه — از drag ویجت پنجره صدا زده می‌شود
  void updateGeometry(String id, {Offset? position, Size? size}) {
    final i = indexOf(id);
    if (i < 0) return;
    _windows[i] = _windows[i].copyWith(position: position, size: size);
    notifyListeners();
  }

  /// بستن بدون پرسش (فرم تمیز) — true اگر بسته شد
  bool closeSilently(String id) {
    final i = indexOf(id);
    if (i < 0) return false;
    _windows.removeAt(i);
    _focused.remove(id);
    _minimized.remove(id);
    DirtyFormRegistry.markClean(id);
    if (_focused.isEmpty && _windows.isNotEmpty) {
      _focused.add(_windows.last.id);
    }
    notifyListeners();
    return true;
  }

  /// بستن همه بدون پرسش — فقط فرم‌های تمیز؛ خروجی: لیست عناوین dirty که
  /// بسته نشدند (فراخواننده باید برای هرکدام دیالوگ بپرسد)
  List<String> closeAllSilently() {
    final dirty = <String>[];
    final closed = <AppWindow>[];
    for (final w in _windows) {
      if (DirtyFormRegistry.isDirty(w.id)) {
        dirty.add(w.title);
      } else {
        closed.add(w);
      }
    }
    for (final w in closed) {
      _windows.remove(w);
      _focused.remove(w.id);
      _minimized.remove(w.id);
      DirtyFormRegistry.markClean(w.id);
    }
    if (_windows.isNotEmpty && _focused.isEmpty) {
      _focused.add(_windows.last.id);
    }
    notifyListeners();
    return dirty;
  }

  /// بستن فقط اگر فرم ذخیره‌شده/بدون تغییر است — true یعنی بسته شد؛
  /// false یعنی dirty است و فراخواننده باید دیالوگ سه‌گزینه‌ای بپرسد
  bool closeIfClean(String id) {
    if (DirtyFormRegistry.isDirty(id)) return false;
    return closeSilently(id);
  }

  /// اجرای اکشن ذخیرهٔ فرم ذخیره‌نشده — برای دکمه «ذخیره و بستن» دیالوگ
  Future<bool> saveDirty(String id) => DirtyFormRegistry.save(id);

  /// آیا این پنجره روی همه است؟
  bool isActive(String id) => activeId == id;

  // ── PKG-W4 — مینی‌مایز واقعی ──
  bool isMinimized(String id) => _minimized.contains(id);

  /// حداقل‌سازی: از لایه رندر حذف می‌شود ولی در فهرست پنجره‌ها می‌ماند
  void minimize(String id) {
    if (byId(id) == null) return;
    _minimized.add(id);
    notifyListeners();
  }

  /// برگرداندن پنجره حداقل‌شده (از مدیریت پنجره‌های باز یا کلیک دوباره منو)
  void restore(String id) {
    if (byId(id) == null) return;
    _minimized.remove(id);
    focus(id);
  }

  @visibleForTesting
  void resetForTest() {
    _windows.clear();
    _focused.clear();
    _minimized.clear();
    DirtyFormRegistry.reset();
    notifyListeners();
  }
}
