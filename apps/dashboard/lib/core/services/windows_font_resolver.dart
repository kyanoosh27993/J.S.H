import 'dart:io';

/// v3.7 بند ۴ — تشخیص هوشمند فونت قالب‌های وردی:
/// اگر در فایل وردِ قالب از فونتی استفاده شده باشد که در برنامه موجود نیست،
/// فایل فونت از پوشه فونت‌های ویندوز پیدا و بارگیری می‌شود تا موتور چاپ
/// دقیقاً با همان فونت رندر کند و خروجی با پیش‌نمایش Word یکسان بماند.
/// روی سایر پلتفرم‌ها (اندروید) همیشه null — فونت پیش‌فرض برنامه استفاده می‌شود.
class WindowsFontResolver {
  /// فونت‌های همراه برنامه — نیازی به بارگیری از ویندوز ندارند
  static const Set<String> bundledFonts = {'Vazirmatn'};

  static bool isBundled(String name) => bundledFonts.contains(name.trim());

  static String? _fontsDir() {
    if (!Platform.isWindows) return null;
    final windir = Platform.environment['WINDIR'] ?? r'C:\Windows';
    return '$windir\\Fonts';
  }

  /// یافتن فایل فونت با نام — تطبیق نام فایل (با حذف فاصله/نویسه‌های غیرحرفی)
  /// چون فایل‌های فونت ویندوز معمولاً نام بدون فاصله دارند (مثل BNazanin.ttf)
  static Future<String?> findFile(String name) async {
    final dirPath = _fontsDir();
    if (dirPath == null) return null;
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return null;
    String normalize(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]'), '');
    final norm = normalize(name);
    if (norm.isEmpty) return null;
    for (final f in dir.listSync()) {
      if (f is! File) continue;
      final lower = f.path.toLowerCase();
      if (!lower.endsWith('.ttf') && !lower.endsWith('.otf')) continue;
      final base = f.uri.pathSegments.last
          .toLowerCase()
          .replaceAll(RegExp(r'\.(ttf|otf)$'), '');
      if (normalize(base) == norm) return f.path;
    }
    return null;
  }

  static final Map<String, List<int>?> _cache = {};

  /// بایت‌های فونت یافت‌شده از ویندوز؛ null = یافت نشد (فونت پیش‌فرض)
  static Future<List<int>?> load(String name) async {
    if (isBundled(name)) return null;
    if (_cache.containsKey(name)) return _cache[name];
    List<int>? bytes;
    try {
      final path = await findFile(name);
      if (path != null) bytes = await File(path).readAsBytes();
    } catch (_) {
      bytes = null;
    }
    _cache[name] = bytes;
    return bytes;
  }

  /// پاک‌سازی کش (برای تست)
  static void clearCacheForTest() => _cache.clear();
}
