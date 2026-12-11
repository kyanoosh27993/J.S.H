/// سرویس فونت چاپ — موج R10 / PRN-006 (فونت چندگانه چاپ PDF)
///
/// قاعده: موتور چاپ (pdf) برای شکل‌دهی فارسی، نویسه‌ها را به
/// «اشکال نمایشی» (Arabic Presentation Forms-B — محدوده U+FB50..U+FEFF)
/// جایگزین می‌کند؛ پس فونت چاپیِ کاربر علاوه بر حروف پایه باید گلیف
/// اشکال نمایشی را هم داشته باشد وگرنه خروجی چاپی مربع/حروف‌جدا می‌شود.
///
/// این سرویس فونت متن/اعداد منتخب کاربر (از تنظیمات تم) را برای چاپ
/// آماده می‌کند:
///  ۱) خواندن فایل TTF/OTF و ساخت pw.Font
///  ۲) پوشش‌سنجی گلیف (حروف فارسی + اشکال نمایشی + ارقام + ZWNJ)
///     با پارسر cmap کمینه — فونت بی‌پوشش هرگز به چاپ نمی‌رسد
///  ۳) یافتن فایل بولد هم‌خانواده (Foo-Bold.ttf کنار Foo-Regular.ttf)
///  ۴) fallback امن به وزیرمتن داخل برنامه + گزارش علت
///  ۵) کش با کلید مسیرها — تغییر تنظیمات = کلید تازه = تفکیک دوباره
///
/// خالص Dart و بدون I/O دیتابیس — در تست‌های fake-async قفل نمی‌شود.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

class PrintFontResolution {
  /// فونت متن (معمولی/بولد) — همیشه غیر-null: یا فونت کاربر یا وزیرمتن
  final pw.Font regular;
  final pw.Font bold;

  /// فونت اعداد/مبالغ — اگر کاربر فونت اعداد معتبر انتخاب نکرده باشد
  /// همان فونت متن است
  final pw.Font numberRegular;
  final pw.Font numberBold;

  /// منبع هر خانواده برای گزارش/تست — '' یعنی وزیرمتن داخلی برنامه
  final String textSource;
  final String boldSource;
  final String numberSource;
  final String numberBoldSource;

  /// علل fallback (خواندنی برای کاربر/لاگ) — خالی یعنی بدون fallback
  final List<String> fallbackReasons;

  const PrintFontResolution({
    required this.regular,
    required this.bold,
    required this.numberRegular,
    required this.numberBold,
    required this.textSource,
    required this.boldSource,
    required this.numberSource,
    required this.numberBoldSource,
    required this.fallbackReasons,
  });

  bool get textFromUser => textSource.isNotEmpty;
  bool get numberFromUser => numberSource.isNotEmpty;
}

class PrintFontService {
  PrintFontService._();

  /// نویسه‌های الزامی چاپ فارسی:
  ///  - حروف پایه (شامل حروف خاص فارسی: پ چ ژ گ ک و ی)
  ///  - نمونه اشکال نمایشی (موتور pdf برای شکل‌دهی این‌ها را لازم دارد)
  ///  - ارقام فارسی و لاتین و جداکننده هزارگان
  ///  - ZWNJ (نیم‌فاصله) — بدون گلیف آن، «می‌شود» مربع می‌شود
  static const List<int> requiredCodepoints = [
    0x0627, // ا
    0x0628, // ب
    0x0633, // س
    0x0644, // ل
    0x0645, // م
    0x0647, // ه
    0x0648, // و
    0x06CC, // ی
    0x067E, // پ
    0x0686, // چ
    0x0698, // ژ
    0x06A9, // ک
    0x06AF, // گ
    0xFE8E, // ا — شکل پایانی
    0xFEE4, // م — شکل میانی
    0xFE92, // ب — شکل میانی
    0xFEDF, // ل — شکل آغازین
    0xFBFC, // ی — منزوی/پایانی
    0x06F0, // ۰
    0x06F5, // ۵
    0x06F9, // ۹
    0x0030, // 0
    0x0039, // 9
    0x002C, // ,
    0x200C, // ZWNJ
  ];

  // ── کش ──
  static String _cacheKey = '';
  static PrintFontResolution? _cached;
  static final Map<String, bool> _coverageCache = <String, bool>{};

  /// باطل‌سازی کش — پس از تغییر فونت در تنظیمات تم فراخوانده می‌شود
  static void invalidate() {
    _cacheKey = '';
    _cached = null;
    _coverageCache.clear();
  }

  /// تفکیک فعلی — [textFontPath]/[numberFontPath] از تنظیمات تم؛
  /// [bundledRegular]/[bundledBold] وزیرمتن داخل برنامه (پایه fallback).
  static Future<PrintFontResolution> resolve({
    required String textFontPath,
    required String numberFontPath,
    required pw.Font bundledRegular,
    required pw.Font bundledBold,
  }) async {
    final key = '$textFontPath|$numberFontPath';
    if (_cached != null && _cacheKey == key) return _cached!;

    final reasons = <String>[];
    var regular = bundledRegular;
    var bold = bundledBold;
    var textSource = '';
    var boldSource = '';

    // ── فونت متن ──
    if (textFontPath.trim().isNotEmpty) {
      final loaded = await _tryLoad(textFontPath.trim(), 'متن', reasons);
      if (loaded != null) {
        regular = loaded;
        textSource = textFontPath.trim();
        // بولد: فایل هم‌خانواده -Bold؛ نبود → همان فونت (pdf بولد مصنوعی ندارد)
        final boldPath = findBoldSibling(textFontPath.trim());
        if (boldPath != null) {
          final b = await _tryLoad(boldPath, 'بولدِ متن', reasons,
              requireCoverage: false);
          if (b != null) {
            bold = b;
            boldSource = boldPath;
          } else {
            bold = loaded;
            boldSource = textSource;
          }
        } else {
          bold = loaded;
          boldSource = textSource;
        }
      }
    }

    // ── فونت اعداد ──
    var numberRegular = regular;
    var numberBold = bold;
    var numberSource = '';
    var numberBoldSource = '';
    if (numberFontPath.trim().isNotEmpty &&
        numberFontPath.trim() != textFontPath.trim()) {
      final loaded = await _tryLoad(numberFontPath.trim(), 'اعداد', reasons);
      if (loaded != null) {
        numberRegular = loaded;
        numberSource = numberFontPath.trim();
        final boldPath = findBoldSibling(numberFontPath.trim());
        if (boldPath != null) {
          final b = await _tryLoad(boldPath, 'بولدِ اعداد', reasons,
              requireCoverage: false);
          if (b != null) {
            numberBold = b;
            numberBoldSource = boldPath;
          } else {
            numberBold = loaded;
            numberBoldSource = numberSource;
          }
        } else {
          numberBold = loaded;
          numberBoldSource = numberSource;
        }
      }
    }

    final res = PrintFontResolution(
      regular: regular,
      bold: bold,
      numberRegular: numberRegular,
      numberBold: numberBold,
      textSource: textSource,
      boldSource: boldSource,
      numberSource: numberSource,
      numberBoldSource: numberBoldSource,
      fallbackReasons: List.unmodifiable(reasons),
    );
    _cacheKey = key;
    _cached = res;
    return res;
  }

  /// بارگذاری فایل فونت با پوشش‌سنجی — null یعنی fallback به وزیرمتن
  static Future<pw.Font?> _tryLoad(String path, String role,
      List<String> reasons,
      {bool requireCoverage = true}) async {
    try {
      final f = File(path);
      if (!await f.exists()) {
        reasons.add('فونت $role: فایل یافت نشد ($path) — وزیرمتن برنامه');
        return null;
      }
      final bytes = await f.readAsBytes();
      if (requireCoverage && !hasPrintCoverage(bytes)) {
        reasons.add(
            'فونت $role: پوشش گلیف فارسی چاپ ناقص است — وزیرمتن برنامه');
        return null;
      }
      return pw.Font.ttf(ByteData.view(bytes.buffer));
    } catch (_) {
      reasons.add('فونت $role: فایل خوانده/تجزیه نشد — وزیرمتن برنامه');
      return null;
    }
  }

  /// یافتن فایل بولد هم‌خانواده — Foo-Regular.ttf → Foo-Bold.ttf
  /// (همچنین FooBold.ttf / Foo Bold.ttf / همان نام با پسوند .otf)
  static String? findBoldSibling(String fontPath) {
    try {
      final f = File(fontPath);
      final dir = f.parent;
      final name = f.uri.pathSegments.last;
      final dot = name.lastIndexOf('.');
      if (dot <= 0) return null;
      final stem = name.substring(0, dot);
      final stripped = stem
          .replaceAll(RegExp(r'[-_ ]?(regular|normal|book)$', caseSensitive: false), '')
          .trim();
      final candidates = <String>[
        '$stripped-Bold.ttf',
        '$stripped-Bold.otf',
        '${stripped}Bold.ttf',
        '$stripped Bold.ttf',
        '$stripped-SemiBold.ttf',
        '$stripped-Medium.ttf',
      ];
      for (final c in candidates) {
        final p = '${dir.path}${Platform.pathSeparator}$c';
        if (File(p).existsSync()) return p;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // ═══════════ پارسر cmap کمینه (فقط خواندن، بدون وابستگی) ═══════════

  /// آیا فونت همه نویسه‌های الزامی چاپ فارسی را دارد؟
  /// خطای تجزیه = بدون پوشش (fallback امن) — هرگز کرش نمی‌کند.
  static bool hasPrintCoverage(Uint8List bytes) {
    final key = '${bytes.length}-${_fastHash(bytes)}';
    final cached = _coverageCache[key];
    if (cached != null) return cached;
    bool ok;
    try {
      final mapped = _cmapCodepoints(bytes);
      ok = mapped != null &&
          requiredCodepoints.every((cp) => mapped.contains(cp));
    } catch (_) {
      ok = false;
    }
    _coverageCache[key] = ok;
    return ok;
  }

  static int _fastHash(Uint8List bytes) {
    // هش غیررمزی فقط برای کلید کش — قطعیت کافی
    var h = bytes.length & 0x3FFFFFFF;
    final step = bytes.length > 4096 ? bytes.length ~/ 4096 : 1;
    for (var i = 0; i < bytes.length; i += step) {
      h = (h * 31 + bytes[i]) & 0x3FFFFFFF;
    }
    return h;
  }

  /// مجموعه کدپوینت‌های cmap — null یعنی فونت قابل تجزیه نبود.
  /// پشتیبانی: subtableهای فرمت ۴ و ۱۲ (استاندارد TTF/OTF ویندوز).
  static Set<int>? _cmapCodepoints(Uint8List b) {
    if (b.length < 12) return null;
    final d = ByteData.view(b.buffer, b.offsetInBytes, b.length);
    final numTables = d.getUint16(4);
    var cmapOff = -1;
    for (var i = 0; i < numTables; i++) {
      final off = 12 + i * 16;
      if (off + 16 > b.length) return null;
      final tag = String.fromCharCodes([d.getUint8(off), d.getUint8(off + 1),
        d.getUint8(off + 2), d.getUint8(off + 3)]);
      if (tag == 'cmap') {
        cmapOff = d.getUint32(off + 8);
        break;
      }
    }
    if (cmapOff < 0 || cmapOff + 4 > b.length) return null;
    final n = d.getUint16(cmapOff + 2);
    var best = -1; // بهترین subtable (فرمت ۱۲ مقدم بر ۴)
    var bestFmt = 0;
    for (var i = 0; i < n; i++) {
      final rec = cmapOff + 4 + i * 8;
      if (rec + 8 > b.length) break;
      // رکورد: platformID(+0) encodingID(+2) offset(+4 از ابتدای cmap)
      final subOff = d.getUint32(rec + 4);
      final sub = cmapOff + subOff;
      if (sub < 0 || sub + 2 > b.length) continue;
      final fmt = d.getUint16(sub);
      if (fmt != 4 && fmt != 12) continue;
      if (fmt == 12 && bestFmt != 12) {
        best = sub;
        bestFmt = 12;
      } else if (fmt == 4 && bestFmt == 0) {
        best = sub;
        bestFmt = 4;
      }
    }
    if (best < 0 || best >= b.length) return null;
    final out = <int>{};
    if (bestFmt == 4) {
      if (best + 14 > b.length) return null;
      final segCount = d.getUint16(best + 6) ~/ 2;
      final endBase = best + 14;
      final startBase = endBase + segCount * 2 + 2; // + skip reservedPad
      final deltaBase = startBase + segCount * 2;
      final rangeBase = deltaBase + segCount * 2;
      if (rangeBase + segCount * 2 > b.length) return null;
      for (var i = 0; i < segCount; i++) {
        final end = d.getUint16(endBase + i * 2);
        final start = d.getUint16(startBase + i * 2);
        if (start == 0xFFFF) continue;
        final delta = d.getUint16(deltaBase + i * 2);
        final rangeOff = d.getUint16(rangeBase + i * 2);
        if (rangeOff == 0) {
          for (var cp = start; cp <= end; cp++) {
            // گلیف صفر = notdef = نویسه نگاشت‌نشده
            if (((cp + delta) & 0xFFFF) != 0) out.add(cp);
          }
        } else {
          for (var cp = start; cp <= end; cp++) {
            final idx = rangeBase + i * 2 + rangeOff + (cp - start) * 2;
            if (idx + 2 > b.length) break;
            if (d.getUint16(idx) != 0) out.add(cp);
          }
        }
      }
    } else {
      if (best + 16 > b.length) return null;
      final groups = d.getUint32(best + 12);
      for (var g = 0; g < groups; g++) {
        final rec = best + 16 + g * 12;
        if (rec + 12 > b.length) break;
        final start = d.getUint32(rec);
        final end = d.getUint32(rec + 4);
        final startGlyph = d.getUint32(rec + 8);
        if (startGlyph == 0) continue; // گروهِ نگاشت‌نشده
        for (var cp = start; cp <= end; cp++) {
          out.add(cp);
        }
      }
    }
    return out;
  }
}
