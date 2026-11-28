/// فاز ۸ — بند ۰: تعیین پوشه پایه ذخیره‌سازی داده‌ها
///
/// پیش‌فرض: `getApplicationSupportDirectory()` (رفتار قبلی برنامه).
/// حالت پرتابل (نصب‌کننده بند ۰): اگر فایل خالی `portable.marker` کنار فایل
/// اجرایی برنامه وجود داشته باشد، نصب‌کننده Inno Setup آن را در پوشه نصب
/// می‌نویسد و در نتیجه پایگاه‌داده (`jsh_dashboard.db` و فایل‌های -wal/-shm)
/// در همان پوشه نصبِ انتخاب‌شده توسط کاربر ساخته می‌شود — نه در AppData.
///
/// v0.14.2 — رفع خطای SQLite کد ۱۴ (SQLITE_CANTOPEN):
/// اگر کاربر برنامه را داخل «Program Files» (یا هر پوشه بدون مجوز نوشتن)
/// نصب کند، SQLite نمی‌تواند فایل بانک را بسازد و برنامه با خطای ۱۴
/// باز نمی‌شد. اکنون قبل از اعتماد به نشانگر پرتابل، یک «پروب نوشتن»
/// واقعی در پوشه نصب انجام می‌شود:
///   • پوشه قابل نوشتن → بانک کنار برنامه (رفتار پرتابل قبل حفظ می‌شود)
///   • پوشه بدون دسترسی نوشتن + بانک موجود → همان مسیر حفظ می‌شود تا داده‌ها
///     هرگز «ناپدید» به نظر نرسند (خطای روشن با راهنما در صفحه راه‌اندازی)
///   • پوشه بدون دسترسی نوشتن + بدون بانک → fallback خودکار به
///     ApplicationSupport کاربر و ادامه کار بدون خطا
///
/// نکته امنیتی: این فقط «محل ذخیره» را تغییر می‌دهد؛ HMAC رکورد لایسنس و
/// نگهبان تاریخ همچنان روی اثر انگشت سخت‌افزار کار می‌کنند و کپی کردن پوشه
/// نصب روی رایانه دیگر برنامه را قفل می‌کند.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class InstallPaths {
  InstallPaths._();

  /// نام فایل نشانگر حالت پرتابل — نصب‌کننده آن را کنار exe می‌نویسد
  static const String markerFileName = 'portable.marker';

  /// نام فایل بانک — برای تشخیص «بانک موجود» در تصمیم fallback
  static const String dbFileName = 'jsh_dashboard.db';

  /// فقط برای تست — در اجرای واقعی null است.
  /// اگر غیر null باشد، به‌جای `Platform.resolvedExecutable` استفاده می‌شود
  /// تا منطق مسیر بدون نیاز به exe واقعی قابل تست باشد.
  static String? debugExeDir;

  /// آخرین تصمیم مسیر — برای لاگ و پیام خطای صفحه راه‌اندازی (v0.14.2)
  static String lastNote = '';

  /// پوشه کنار فایل اجرایی (مثلاً C:\...\JSHDashboard در نصب ویندوز)
  static Directory exeDirectory() {
    final override = debugExeDir;
    if (override != null && override.isNotEmpty) return Directory(override);
    return File(Platform.resolvedExecutable).parent;
  }

  /// آیا حالت پرتابل فعال است؟ (فایل نشانگر کنار exe موجود باشد)
  static Future<bool> isPortable() async {
    try {
      final marker = File('${exeDirectory().path}${Platform.pathSeparator}$markerFileName');
      return await marker.exists();
    } catch (_) {
      return false;
    }
  }

  /// آیا واقعاً می‌شود در این پوشه فایل نوشت؟
  /// پروب واقعی: ساخت + حذف یک فایل نشانگر موقت (نه فقط وجود پوشه).
  /// روی ویندوز Program Files برای کاربر عادی این پروب شکست می‌خورد.
  static Future<bool> isWritable(Directory dir) async {
    try {
      final probe = File(p.join(dir.path,
          '.jsh_write_probe_${DateTime.now().microsecondsSinceEpoch}'));
      try {
        await probe.create(exclusive: true);
      } catch (_) {
        return false;
      }
      try {
        await probe.delete();
      } catch (_) {}
      return true;
    } catch (_) {
      return false;
    }
  }

  /// پوشه پایه داده‌ها:
  ///   پرتابل + پوشه قابل نوشتن → همان پوشه نصب (بند ۰: دیتابیس کنار برنامه)
  ///   پرتابل + بدون دسترسی + بانک موجود → پوشه نصب (حفظ داده‌ها؛ خطای روشن)
  ///   پرتابل + بدون دسترسی + بدون بانک → ApplicationSupport (رفع خطای ۱۴)
  ///   غیر پرتابل → ApplicationSupport (رفتار قبلی)
  static Future<String> resolveBaseDir() async {
    if (await isPortable()) {
      final exeDir = exeDirectory();
      if (await isWritable(exeDir)) {
        lastNote = 'حالت پرتابل — داده‌ها کنار برنامه در: ${exeDir.path}';
        return exeDir.path;
      }
      // پوشه نصب قابل نوشتن نیست (مثلاً Program Files بدون مجوز مدیر)
      final existingDb = File(p.join(exeDir.path, dbFileName));
      if (await existingDb.exists()) {
        lastNote = 'پوشه نصب دسترسی نوشتن ندارد و بانک داده‌ها همین‌جاست؛ '
            'مسیر حفظ می‌شود: ${exeDir.path}';
        return exeDir.path;
      }
      final support = await getApplicationSupportDirectory();
      lastNote = 'پوشه نصب قابل نوشتن نیست؛ داده‌ها در مسیر امن کاربر '
          '(AppData) ذخیره می‌شود: ${support.path}';
      return support.path;
    }
    final support = await getApplicationSupportDirectory();
    lastNote = 'حالت عادی — داده‌ها در مسیر کاربر: ${support.path}';
    return support.path;
  }
}
