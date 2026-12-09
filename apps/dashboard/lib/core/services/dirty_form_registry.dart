/// v3.8 (فاز ۲) — رجیستری فرم‌های ذخیره‌نشده (dirty) برای سیستم چندپنجره
///
/// گزارش صاحب برنامه (بند ب): «اگر هنگام بستن هر فرم، عملیات ثبت آن فرم به
/// اتمام نرسیده بود، پیغام دهد که ذخیره‌سازی فرم فلان انجام نشده؛ آیا بدون
/// ذخیره‌سازی می‌بندید، یا ذخیره می‌کنید، یا دستور بستن را لغو می‌کنید؟»
///
/// هر فرم ثبت (پذیرش، فاکتور خرید/فروش، برگشت‌ها، ...) هنگام ویرایش‌شدن
/// خودش را با یک کلید یکتا ثبت می‌کند و:
///  • [markDirty] — کاربر چیزی تغییر داده (دکمه ذخیره هنوز نزده شده)
///  • [markClean] — ذخیره انجام شد یا فرم خالی بود
///  • [isDirty] — دیالوگ بستن از این می‌پرسد
///  • اکشن ذخیره — هر فرم می‌تواند `onSave` خودش را بدهد تا دکمه «ذخیره و
///    بستن» دیالوگ همان اکشن را صدا بزند (اگر نبود، فقط بسته می‌شود)
///
/// ساده و بدون وابستگی به BuildContext — سرویس سراسری برنامه است.
library;

typedef DirtySaveAction = Future<bool> Function();

class DirtyFormRegistry {
  DirtyFormRegistry._();

  static final Map<String, _DirtyEntry> _entries = {};

  static String _normalize(String formKey) => formKey.trim();

  /// ثبت فرم به‌عنوان ذخیره‌نشده — [formKey] یکتا (مثلاً 'intake:12' یا
  /// 'purchase:new')، [title] عنوان فارسی برای پیام دیالوگ.
  static void markDirty(String formKey, String title, {DirtySaveAction? onSave}) {
    _entries[_normalize(formKey)] = _DirtyEntry(title, onSave);
  }

  /// فرم ذخیره شد یا بسته شد — از رجیستری پاک می‌شود
  static void markClean(String formKey) {
    _entries.remove(_normalize(formKey));
  }

  /// آیا این فرم ذخیره‌نشده است؟
  static bool isDirty(String formKey) =>
      _entries.containsKey(_normalize(formKey));

  /// عنوان فارسی فرم ذخیره‌نشده (برای پیام دیالوگ) — null اگر تمیز است
  static String? dirtyTitle(String formKey) {
    final e = _entries[_normalize(formKey)];
    return e?.title;
  }

  /// اجرای اکشن ذخیرهٔ همان فرم — true اگر ذخیره موفق بود.
  /// پس از ذخیره موفق، فرم از رجیستری «ذخیره‌نشده» پاک می‌شود
  /// (فرم بدون اکشن ذخیره = false؛ دیالوگ سراغ گزینه‌های دیگر می‌رود)
  static Future<bool> save(String formKey) async {
    final k = _normalize(formKey);
    final e = _entries[k];
    if (e?.onSave == null) return false;
    try {
      final ok = await e!.onSave!();
      if (ok) _entries.remove(k);
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// همه فرم‌های ذخیره‌نشده — برای «بستن همه» (دیالوگ برای هرکدام پرسیده
  /// می‌شود یا لیست عناوین برمی‌گردد)
  static List<String> get dirtyTitles =>
      [for (final e in _entries.values) e.title];

  /// تعداد فرم‌های ذخیره‌نشده (گارد تست)
  static int get count => _entries.length;

  /// پاک‌سازی کامل (تست/خروج برنامه)
  static void reset() => _entries.clear();
}

class _DirtyEntry {
  final String title;
  final DirtySaveAction? onSave;
  const _DirtyEntry(this.title, this.onSave);
}
