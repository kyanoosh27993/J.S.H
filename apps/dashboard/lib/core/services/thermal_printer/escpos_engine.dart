/// نسخه ۴ — فاز ۵: موتور ESC/POS خالص Dart برای پرینترهای حرارتی
///
/// بدون هیچ وابستگی Flutter — در ماشین مجازی Dart کاملاً تست‌پذیر است.
/// خروجی: جریان بایت معتبر ESC/POS با دستورات استاندارد Epson:
///   ESC @  (ریست) | ESC a n (چینش) | ESC E n (بولد) | GS ! n (اندازه)
///   ESC d n (پرش خط) | GS V 66 n (برش) | ESC p (کشوی صندوق)
///   GS ( k (QR)
///
/// فارسی/RTL:
///  - حالت UTF-8 (پیش‌فرض): متن با «شکل‌دهی» (Arabic Presentation Forms-B)
///    به صورت ترتیب منطقی فرستاده می‌شود؛ پرینترهای مدرن با پشتیبانی عربی/فارسی
///    همین گلیف‌ها را بدون تغییر رندر می‌کنند (رایج‌ترین راهکار فارسی در ایران).
///  - حالت CP1256 (سازگاری): حروف پایه به کدپیج ویندوز-۱۲۵۶ — که پ، چ، ژ، گ، ک
///    را هم دارد — به ترتیب دیداری (معکوس) فرستاده می‌شود؛ پرینترهای قدیمی‌تر
///    که خودشان شکل‌دهی می‌کنند.
library;

import 'dart:convert';
import 'dart:typed_data';

// ═══ جدول شکل‌دهی حروف فارسی/عربی ═══
// مقدارها از جدول استاندارد Unicode Arabic Presentation Forms-B
// (تطبیق‌شده با کتابخانه مرجع arabic-reshaper) —
// برای هر حرف: [منزوی، پایانی، آغازین، میانی]
class _F {
  final String iso, fin, ini, med;
  const _F(this.iso, this.fin, this.ini, this.med);
}

const Map<String, _F> _shapingTable = {
  'ء': _F('\uFE80', '\uFE80', '\uFE80', '\uFE80'),
  'آ': _F('\uFE81', '\uFE82', '\uFE81', '\uFE82'),
  'أ': _F('\uFE83', '\uFE84', '\uFE83', '\uFE84'),
  'إ': _F('\uFE87', '\uFE88', '\uFE87', '\uFE88'),
  'ؤ': _F('\uFE85', '\uFE86', '\uFE85', '\uFE86'),
  'ئ': _F('\uFE89', '\uFE8A', '\uFE8B', '\uFE8C'),
  'ا': _F('\uFE8D', '\uFE8E', '\uFE8D', '\uFE8E'),
  'ب': _F('\uFE8F', '\uFE90', '\uFE91', '\uFE92'),
  'پ': _F('\uFB56', '\uFB57', '\uFB58', '\uFB59'),
  'ت': _F('\uFE95', '\uFE96', '\uFE97', '\uFE98'),
  'ث': _F('\uFE99', '\uFE9A', '\uFE9B', '\uFE9C'),
  'ج': _F('\uFE9D', '\uFE9E', '\uFE9F', '\uFEA0'),
  'چ': _F('\uFB7A', '\uFB7B', '\uFB7C', '\uFB7D'),
  'ح': _F('\uFEA1', '\uFEA2', '\uFEA3', '\uFEA4'),
  'خ': _F('\uFEA5', '\uFEA6', '\uFEA7', '\uFEA8'),
  'د': _F('\uFEA9', '\uFEAA', '\uFEA9', '\uFEAA'),
  'ذ': _F('\uFEAB', '\uFEAC', '\uFEAB', '\uFEAC'),
  'ر': _F('\uFEAD', '\uFEAE', '\uFEAD', '\uFEAE'),
  'ز': _F('\uFEAF', '\uFEB0', '\uFEAF', '\uFEB0'),
  'ژ': _F('\uFB8A', '\uFB8B', '\uFB8A', '\uFB8B'),
  'س': _F('\uFEB1', '\uFEB2', '\uFEB3', '\uFEB4'),
  'ش': _F('\uFEB5', '\uFEB6', '\uFEB7', '\uFEB8'),
  'ص': _F('\uFEB9', '\uFEBA', '\uFEBB', '\uFEBC'),
  'ض': _F('\uFEBD', '\uFEBE', '\uFEBF', '\uFEC0'),
  'ط': _F('\uFEC1', '\uFEC2', '\uFEC3', '\uFEC4'),
  'ظ': _F('\uFEC5', '\uFEC6', '\uFEC7', '\uFEC8'),
  'ع': _F('\uFEC9', '\uFECA', '\uFECB', '\uFECC'),
  'غ': _F('\uFECD', '\uFECE', '\uFECF', '\uFED0'),
  'ف': _F('\uFED1', '\uFED2', '\uFED3', '\uFED4'),
  'ق': _F('\uFED5', '\uFED6', '\uFED7', '\uFED8'),
  'ك': _F('\uFED9', '\uFEDA', '\uFEDB', '\uFEDC'),
  'ک': _F('\uFB8E', '\uFB8F', '\uFB90', '\uFB91'),
  'گ': _F('\uFB92', '\uFB93', '\uFB94', '\uFB95'),
  'ل': _F('\uFEDD', '\uFEDE', '\uFEDF', '\uFEE0'),
  'م': _F('\uFEE1', '\uFEE2', '\uFEE3', '\uFEE4'),
  'ن': _F('\uFEE5', '\uFEE6', '\uFEE7', '\uFEE8'),
  'و': _F('\uFEED', '\uFEEE', '\uFEED', '\uFEEE'),
  'ه': _F('\uFEE9', '\uFEEA', '\uFEEB', '\uFEEC'),
  'ی': _F('\uFBFC', '\uFBFD', '\uFBFE', '\uFBFF'),
  'ي': _F('\uFEF1', '\uFEF2', '\uFEF3', '\uFEF4'),
  'ة': _F('\uFE93', '\uFE94', '\uFE93', '\uFE94'),
};

// حروفی که فقط از سمت راست می‌چسبند (شکل آغازین/میانی ندارند)
const Set<String> _rightJoinOnly = {
  'ا', 'آ', 'أ', 'إ', 'د', 'ذ', 'ر', 'ز', 'ژ', 'و', 'ؤ', 'ء', 'ة',
};

/// شکل‌دهی و کدگذاری فارسی برای ESC/POS
class EscPosPersian {
  /// تبدیل ارقام فارسی/عربی به ASCII
  static String asciiDigits(String s) {
    const fa = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
    const ar = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    for (var i = 0; i < 10; i++) {
      s = s.replaceAll(fa[i], '$i').replaceAll(ar[i], '$i');
    }
    return s;
  }

  /// تبدیل ارقام ASCII به فارسی (برای حالت UTF-8)
  static String persianDigits(String s) {
    const fa = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
    for (var i = 0; i < 10; i++) {
      s = s.replaceAll('$i', fa[i]);
    }
    return s;
  }

  /// شکل‌دهی متن فارسی/عربی به شکل‌های نمایشی Unicode — خروجی در ترتیب منطقی.
  /// «لا/لأ/لإ/لآ» به لیگاتور خودشان تبدیل می‌شوند؛ ZWNJ مانع اتصال است.
  static String shape(String input) {
    final runes = input.runes.toList();
    final out = StringBuffer();
    var prevJoinable = false; // حرف قبلی به سمت چپ می‌چسبد؟
    var prevWasZwnj = false;

    bool isLetter(int r) => _shapingTable.containsKey(String.fromCharCode(r));
    int peek(int idx) {
      var j = idx;
      while (j < runes.length &&
          (runes[j] == 0x200C || runes[j] == 0x200D)) {
        j++;
      }
      return j < runes.length ? runes[j] : -1;
    }

    for (var i = 0; i < runes.length; i++) {
      final r = runes[i];
      if (r == 0x200C || r == 0x200D) {
        prevWasZwnj = true;
        continue;
      }
      final ch = String.fromCharCode(r);
      final f = _shapingTable[ch];
      if (f == null) {
        out.write(ch);
        prevJoinable = false;
        prevWasZwnj = false;
        continue;
      }
      final next = peek(i + 1);
      final nextIsDualJoining = next >= 0 &&
          isLetter(next) &&
          !_rightJoinOnly.contains(String.fromCharCode(next));
      // اتصال به قبل: حرف قبلی دوجهته بود و بین آنها ZWNJ نبود
      final joinPrev = prevJoinable && !prevWasZwnj;
      final joinNext = nextIsDualJoining && !_rightJoinOnly.contains(ch);
      String form;
      if (joinPrev && joinNext) {
        form = f.med;
      } else if (joinPrev && !joinNext) {
        form = f.fin;
      } else if (!joinPrev && joinNext) {
        form = f.ini;
      } else {
        form = f.iso;
      }
      // لیگاتورهای لام + الف‌ها — فقط وقتی حرف بعدی «بلافاصله» الف است
      // (ZWNJ مانع اتصال است و نباید لیگاتور ساخته شود)
      if (ch == 'ل' && i + 1 < runes.length) {
        final rawNext = runes[i + 1];
        if (rawNext == 0x0627) {
          // ا — لیگاتور پایانی لا
          out.write('\uFEFB');
          prevJoinable = false;
          prevWasZwnj = false;
          continue;
        }
        if (rawNext == 0x0622) {
          out.write('\uFEF5');
          prevJoinable = false;
          prevWasZwnj = false;
          continue;
        }
        if (rawNext == 0x0623) {
          out.write('\uFEF7');
          prevJoinable = false;
          prevWasZwnj = false;
          continue;
        }
        if (rawNext == 0x0625) {
          out.write('\uFEF9');
          prevJoinable = false;
          prevWasZwnj = false;
          continue;
        }
      }
      out.write(form);
      // این حرف به حرف بعدی می‌چسبد؟ (حروف دوجهته فقط)
      prevJoinable = !_rightJoinOnly.contains(ch);
      prevWasZwnj = false;
    }
    return out.toString();
  }

  /// ترتیب دیداری — معکوس‌کردن خط برای پرینترهایی که ترتیب بایت را
  /// همان ترتیب رندر می‌گیرند (حالت کدپیج).
  static String visual(String logical) {
    return String.fromCharCodes(logical.runes.toList().reversed);
  }

  /// کدگذاری متن به بایت‌ها بر اساس حالت انتخابی
  static Uint8List encode(String s, EscCodepage cp) {
    switch (cp) {
      case EscCodepage.utf8:
        return Uint8List.fromList(utf8.encode(s));
      case EscCodepage.cp1256:
        return Uint8List.fromList(_cp1256Encode(s));
    }
  }

  static List<int> _cp1256Encode(String logical) {
    // حروف پایه + ارقام ASCII
    final base = asciiDigits(logical);
    // R5-PRN-005 (4.0.2) — ران‌بندی: فقط ران‌های عربی/فارسی معکوس می‌شوند؛
    // ران‌های ASCII (ارقام/لاتین/بیشترِ نقطه‌گذاری) به ترتیب منطقی می‌مانند
    // تا «2026» و «SN-7» برعکس چاپ نشوند
    final runs = <(bool, List<int>)>[]; // (ascii؟, کاراکترها)
    for (final r in base.runes) {
      final ascii = r >= 0x20 && r <= 0x7E;
      if (runs.isEmpty || runs.last.$1 != ascii) {
        runs.add((ascii, [r]));
      } else {
        runs.last.$2.add(r);
      }
    }
    final out = <int>[];
    for (final (ascii, chars) in runs.reversed) {
      final seq = ascii ? chars : chars.reversed.toList();
      for (final r in seq) {
        final ch = String.fromCharCode(r);
        int b;
        final mapped = _cp1256[ch];
        if (mapped != null) {
          b = mapped;
        } else if (ch == 'ی') {
          b = 0xED; // ي عربی
        } else if (r == 0x200C || r == 0x200D) {
          b = 0x20; // ZWNJ → فاصله
        } else if (r >= 0x20 && r <= 0x7E) {
          b = r;
        } else {
          b = 0x3F; // ?
        }
        out.add(b);
      }
    }
    return out;
  }

  /// باز کردن بایت‌های CP1256 به متن منطقی برای تست
  static String cp1256Decode(List<int> bytes) {
    // R5-PRN-005 — آینهٔ encoder ران‌بندی‌شده: بایت‌ها به ران تفکیک،
    // ران‌ها معکوس؛ داخل ران ASCII ترتیب حفظ، داخل ران عربی معکوس
    String chOf(int b) => _cp1256Rev[b] ??
        (b >= 0x20 && b <= 0x7E
            ? String.fromCharCode(b)
            : (b == 0xED ? 'ی' : String.fromCharCode(0x3F)));
    final runs = <(bool, List<String>)>[];
    for (final b in bytes) {
      final ascii = b >= 0x20 && b <= 0x7E;
      final ch = chOf(b);
      if (runs.isEmpty || runs.last.$1 != ascii) {
        runs.add((ascii, [ch]));
      } else {
        runs.last.$2.add(ch);
      }
    }
    final buf = StringBuffer();
    for (final (ascii, chars) in runs.reversed) {
      buf.write((ascii ? chars : chars.reversed.toList()).join());
    }
    return buf.toString();
  }

  @Deprecated('نسخه قدیمی — با ران‌بندی جدید جایگزین شد')
  static String cp1256DecodeOld(List<int> bytes) {
    final buf = StringBuffer();
    for (final b in bytes.reversed) {
      final ch = _cp1256Rev[b];
      if (ch != null) {
        buf.write(ch);
      } else if (b >= 0x20 && b <= 0x7E) {
        buf.writeCharCode(b);
      } else if (b == 0xED) {
        buf.write('ی');
      } else {
        buf.writeCharCode(0x3F);
      }
    }
    return buf.toString();
  }

  /// عرض نمایشی متن — هر حرف فارسی/لاتین یک ستون
  static int displayWidth(String s) {
    var w = 0;
    for (final r in s.runes) {
      w += (r >= 0x1100 && r <= 0x115F) || (r >= 0x2E80 && r <= 0xA4CF)
          ? 2
          : 1;
    }
    return w;
  }
}

enum EscCodepage { utf8, cp1256 }

enum EscAlign { left, center, right }

// ═══ سازنده جریان بایت ESC/POS ═══
class EscPosBuilder {
  EscPosBuilder({required this.cols, this.codepage = EscCodepage.utf8});
  final int cols;
  final EscCodepage codepage;
  final BytesBuilder _b = BytesBuilder();

  void raw(List<int> bytes) => _b.add(bytes);

  /// ESC @ — ریست کامل
  void reset() => raw([0x1B, 0x40]);

  /// ESC a n — چینش خط
  void align(EscAlign a) => raw([0x1B, 0x61, a.index]);

  /// ESC E n — بولد
  void bold([bool on = true]) => raw([0x1B, 0x45, on ? 1 : 0]);

  /// GS ! n — اندازه دوبرابر (بایت 0x11: عرض و ارتفاع ۲x)
  void size2x([bool on = true]) => raw([0x1D, 0x21, on ? 0x11 : 0x00]);

  /// ESC d n — پرش n خط
  void feed([int n = 1]) => raw([0x1B, 0x64, n]);

  /// GS V 66 n — برش نیمه با n نقطه خوراک
  void cut([int feed = 3]) => raw([0x1D, 0x56, 0x42, feed]);

  /// ESC p m t1 t2 — کشوی صندوق (پین ۲)
  void drawer() => raw([0x1B, 0x70, 0x00, 0x19, 0xFA]);

  /// ساخت QR — GS ( k استاندارد (مدل ۲، اندازه ۶، تصحیح M)
  void qr(String data) {
    final bytes = utf8.encode(data);
    final len = bytes.length + 3;
    // ذخیره داده: GS ( k pL pH cn fn m
    raw([0x1D, 0x28, 0x6B, len & 0xFF, (len >> 8) & 0xFF, 0x31, 0x50, 0x30]);
    raw(bytes);
    // اندازه ماژول: GS ( k pL pH cn fn n
    raw([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, 0x06]);
    // تصحیح خطا M
    raw([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x31]);
    // چاپ
    raw([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30]);
  }

  /// نوشتن یک خط متن با ترتیب دستورات: چینش/بولد/اندازه → متن → LF
  void line(
    String text, {
    EscAlign align = EscAlign.left,
    bool bold = false,
    bool big = false,
  }) {
    this.align(align);
    this.bold(bold);
    if (big) size2x();
    _writeText(text + '\n');
    if (big) size2x(false);
    if (bold) this.bold(false);
  }

  void _writeText(String text) {
    final s =
        codepage == EscCodepage.utf8 ? EscPosPersian.shape(text) : text;
    _b.add(EscPosPersian.encode(s, codepage));
  }

  /// شکستن متن به خطوط بر اساس عرض ستون‌ها (شکست کلمه‌ای، قطع کاراکتری برای کلمات بلند)
  List<String> wrap(String text, [int? width]) {
    final w = width ?? cols;
    final lines = <String>[];
    for (final para in text.split('\n')) {
      if (EscPosPersian.displayWidth(para) <= w) {
        lines.add(para);
        continue;
      }
      final words = para.split(RegExp(r'\s+'));
      var cur = '';
      for (final word in words) {
        final candidate = cur.isEmpty ? word : '$cur $word';
        if (EscPosPersian.displayWidth(candidate) <= w) {
          cur = candidate;
        } else {
          if (cur.isNotEmpty) lines.add(cur);
          if (EscPosPersian.displayWidth(word) > w) {
            var rest = word;
            while (EscPosPersian.displayWidth(rest) > w) {
              var chunk = '';
              for (final r in rest.runes) {
                final next = chunk + String.fromCharCode(r);
                if (EscPosPersian.displayWidth(next) > w) break;
                chunk = next;
              }
              lines.add(chunk);
              rest = rest.substring(chunk.length);
            }
            cur = rest;
          } else {
            cur = word;
          }
        }
      }
      if (cur.isNotEmpty) lines.add(cur);
    }
    return lines;
  }

  /// چند خط شکسته‌شده با چینش
  void paragraph(
    String text, {
    EscAlign align = EscAlign.right,
    bool bold = false,
  }) {
    for (final l in wrap(text)) {
      line(l, align: align, bold: bold);
    }
  }

  /// سطر دو ستونی RTL — برچسب سمت راست، مقدار سمت چپ
  void row2(String rightLabel, String leftValue) {
    final lw = EscPosPersian.displayWidth(leftValue);
    final rw = EscPosPersian.displayWidth(rightLabel);
    if (lw + rw >= cols) {
      line(rightLabel);
      line(leftValue, align: EscAlign.left);
      return;
    }
    final gap = cols - lw - rw;
    _writeText('$rightLabel${' ' * gap}$leftValue\n');
  }

  String _fit(String s, int w, {bool numeric = false}) {
    s = codepage == EscCodepage.utf8
        ? EscPosPersian.persianDigits(s)
        : EscPosPersian.asciiDigits(s);
    final dw = EscPosPersian.displayWidth(s);
    if (dw > w) return s.substring(0, w);
    if (numeric) return s.padLeft(w);
    return s.padRight(w);
  }

  /// جدول اقلام — [شرح، تعداد، قیمت واحد، جمع] با ستون‌بندی عددی
  /// رول ۵۸: ۳۲ ستون | ۸۰: ۴۸ ستون
  void itemsTable(
    List<List<String>> rows, {
    String? title,
    List<String> headers = const ['شرح', 'تعداد', 'قیمت', 'جمع'],
  }) {
    final qtyW = cols >= 48 ? 7 : 5;
    final priceW = cols >= 48 ? 13 : 9;
    final totalW = cols >= 48 ? 13 : 9;
    final descW = cols - qtyW - priceW - totalW;

    if (title != null && title.isNotEmpty) line(title, bold: true);
    line(
      '${_fit(headers[0], descW)}${_fit(headers[1], qtyW, numeric: true)}'
      '${_fit(headers[2], priceW, numeric: true)}'
      '${_fit(headers[3], totalW, numeric: true)}',
      bold: true,
    );
    line('-' * cols);
    for (final r in rows) {
      final desc = r.isNotEmpty ? r[0] : '';
      final qty = r.length > 1 ? r[1] : '1';
      final price = r.length > 2 ? r[2] : '0';
      final total = r.length > 3 ? r[3] : '0';
      // شرح بلند → چند خط؛ خط اول با اعداد، خطوط بعدی ادامه شرح
      final descLines = wrap(desc, descW);
      for (var i = 0; i < descLines.length; i++) {
        final rest = i == 0
            ? '${_fit(qty, qtyW, numeric: true)}'
                '${_fit(price, priceW, numeric: true)}'
                '${_fit(total, totalW, numeric: true)}'
            : ' ' * (qtyW + priceW + totalW);
        // ترتیب منطقی RTL: شرح در راست، اعداد در چپ
        _writeText('${_fit(descLines[i], descW)}$rest\n');
      }
    }
    line('-' * cols);
  }

  Uint8List build() => _b.toBytes();
}

// ═══ سند فیش کامل ═══
/// ساخت فیش حرارتی کامل یک سند از داده واقعی — همه ارقام فارسی، RTL.
/// [shop] نقشه اطلاعات فروشگاه (name/phone/mobile/address/ein) و
/// [fields]/[summary] جفت‌های برچسب-مقدار واقعی سند هستند.
class EscPosDoc {
  static const shopFooterDefault = 'با تشکر از اعتماد شما';

  static Uint8List build({
    required int widthMm, // 58 | 80
    required String title,
    required String number,
    required String date,
    required Map<String, String> shop,
    List<(String, String)> fields = const [],
    List<List<String>> items = const [],
    String? itemsTitle,
    List<(String, String)> summary = const [],
    String? footer,
    String? qrData,
    EscCodepage codepage = EscCodepage.utf8,
  }) {
    final b = EscPosBuilder(cols: widthMm <= 58 ? 32 : 48, codepage: codepage)
      ..reset()
      ..align(EscAlign.center);
    // سربرگ فروشگاه
    final shopName = shop['name'] ?? '';
    if (shopName.isNotEmpty) {
      b.line(shopName, align: EscAlign.center, bold: true, big: widthMm > 58);
    }
    final phone = (shop['phone'] ?? '').isNotEmpty
        ? shop['phone']!
        : shop['mobile'] ?? '';
    if (phone.isNotEmpty) {
      b.line('تلفن: $phone', align: EscAlign.center);
    }
    final mobile = (shop['mobile'] ?? '').isNotEmpty && phone != shop['mobile']
        ? shop['mobile']!
        : '';
    if (mobile.isNotEmpty) {
      b.line('همراه: $mobile', align: EscAlign.center);
    }
    final address = shop['address'] ?? '';
    if (address.isNotEmpty) {
      b.paragraph(address, align: EscAlign.center);
    }
    final ein = shop['ein'] ?? '';
    if (ein.isNotEmpty) {
      b.line('شناسه ملی: $ein', align: EscAlign.center);
    }
    b.line('=' * b.cols);

    // عنوان سند
    b.line(title, align: EscAlign.center, bold: true, big: true);
    b.row2('شماره: ', number);
    if (date.isNotEmpty) b.row2('تاریخ: ', date);
    b.line('-' * b.cols);

    // فیلدهای سند
    for (final (label, value) in fields) {
      if (value.trim().isEmpty || value == '—') continue;
      if (label.isEmpty) {
        b.paragraph(value, align: EscAlign.right);
      } else {
        b.row2('$label: ', value);
      }
    }

    // اقلام
    if (items.isNotEmpty) {
      b.line('');
      b.itemsTable(items, title: itemsTitle);
    }

    // جمع‌ها
    if (summary.isNotEmpty) {
      b.line('-' * b.cols);
      for (final (label, value) in summary) {
        if (value.trim().isEmpty) continue;
        b.row2('$label: ', value);
      }
    }

    // پانویس
    b.feed(2);
    final qr = qrData ?? 'JSH-DOC|$title|$number';
    b.qr(qr);
    b.line(footer ?? shopFooterDefault, align: EscAlign.center);
    b.feed(3);
    b.cut();
    return b.build();
  }
}

// ═══ کدپیج CP1256 — نقشه یونیکد به بایت (پارسی‌سازگار) ═══
const Map<String, int> _cp1256 = {
  '\u067E': 0x81, // پ
  '\u0686': 0x8D, // چ
  '\u0698': 0x8E, // ژ
  '\u06AF': 0x90, // گ
  '\u06A9': 0x98, // ک
  '\u060C': 0xA1, // ،
  '\u061B': 0xBA, // ؛
  '\u061F': 0xBF, // ؟
  '\u0621': 0xC1, '\u0622': 0xC2, '\u0623': 0xC3, '\u0624': 0xC4,
  '\u0625': 0xC5, '\u0626': 0xC6, '\u0627': 0xC7, '\u0628': 0xC8,
  '\u0629': 0xC9, '\u062A': 0xCA, '\u062B': 0xCB, '\u062C': 0xCC,
  '\u062D': 0xCD, '\u062E': 0xCE, '\u062F': 0xCF, '\u0630': 0xD0,
  '\u0631': 0xD1, '\u0632': 0xD2, '\u0633': 0xD3, '\u0634': 0xD4,
  '\u0635': 0xD5, '\u0636': 0xD6, '\u0637': 0xD8, '\u0638': 0xD9,
  '\u0639': 0xDA, '\u063A': 0xDB, '\u0640': 0xDC, '\u0641': 0xDD,
  '\u0642': 0xDE, '\u0643': 0xDF, '\u0644': 0xE1, '\u0645': 0xE3,
  '\u0646': 0xE4, '\u0647': 0xE5, '\u0648': 0xE6, '\u0649': 0xEC,
  '\u064A': 0xED,
};

final Map<int, String> _cp1256Rev = {
  for (final e in _cp1256.entries) e.value: e.key,
};
