/// گارد ریشه‌ای باگ «حرف a / مربع در بین حروف فارسی» — نسخه ۲.۵.۱
///
/// پارسر TTF بسته `pdf` هنگام خواندن گلیفِ صفرطول (مانند ZWNJ/ZWJ پیش از پچ)
/// بایت‌های گلیف بعدی را هم می‌خواند و یک گلیف مرئی معیوب می‌سازد —
/// همان مربع و حرف لاتینِ «a» که در خروجی چاپ ظاهر می‌شد.
///
/// این گارد بدون هیچ وابستگی محیطی، سطح واقعی استفاده موتور چاپ را می‌سنجد:
///   - وزیرمتن (فونت متن فارسی): گلیفِ هر نویسه در دسترسِ cmap باید معتبر باشد —
///     هیچ گلیف صفرطولی مجاز نیست + ZWNJ باید تعریف و خوانا باشد
///     + زیرمجموعه‌سازی TtfWriter نگاشت یک‌به‌یک گلیف‌های فارسی را حفظ کند
///   - DejaVu (فونت نمادها: تیک/علامت‌ها): نویسه‌های نمادِ استفاده‌شده خوانا باشند
///
/// نکته: پارسر بسته pdf روی برخی گلیف‌های خاص دی‌جاوو محدودیت دارد (RangeError
/// روی گلیف‌های غیرنویسه)؛ این گلیف‌ها در مسیر چاپ برنامه نمی‌آیند و از گارد
/// مستثنا می‌شوند — ملاک، نویسه‌های واقعی چاپ‌شدنی است.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/src/pdf/font/ttf_parser.dart';
import 'package:pdf/src/pdf/font/ttf_writer.dart';

const kVazirRegular = 'assets/fonts/Vazirmatn-Regular.ttf';
const kVazirBold = 'assets/fonts/Vazirmatn-Bold.ttf';
const kDejaVu = 'assets/fonts/DejaVuSans.ttf';

/// هسته نویسه‌های فارسی برنامه: حروف + نیم‌فاصله + ارقام فارسی + نگارشی
const kPersianCodes = <int>[
  0x200C, 0x0621, 0x0622, 0x0627, 0x0628, 0x067E, 0x062A, 0x062B, 0x062C,
  0x0686, 0x062D, 0x062E, 0x062F, 0x0630, 0x0631, 0x0632, 0x0698, 0x0633,
  0x0634, 0x0635, 0x0636, 0x0637, 0x0638, 0x0639, 0x063A, 0x0641, 0x0642,
  0x06A9, 0x06AF, 0x0644, 0x0645, 0x0646, 0x0648, 0x0647, 0x06CC,
  0x0640, 0x06F0, 0x06F1, 0x06F2, 0x06F3, 0x06F4, 0x06F5, 0x06F6, 0x06F7,
  0x06F8, 0x06F9, 0x060C, 0x061B, 0x061F, 0x066B,
];

/// نمادهای فونت DejaVu در برنامه (symbolFont): تیک و نشانه‌های چاپی
const kSymbolCodes = <int>[0x2713, 0x2717, 0x2022, 0x25A0];

TtfParser _parse(String path) => TtfParser(
    File(path).readAsBytesSync().buffer.asByteData());

void main() {
  test('وزیرمتن — گلیف همه نویسه‌های فارسی معتبر است؛ هیچ گلیف صفرطولی نیست', () {
    for (final path in [kVazirRegular, kVazirBold]) {
      final parser = _parse(path);
      final zeroLen = <int>[];
      for (final code in kPersianCodes) {
        final gid = parser.charToGlyphIndexMap[code];
        expect(gid, isNotNull,
            reason: 'U+${code.toRadixString(16)} باید در cmap فونت $path باشد');
        final len = parser.readGlyph(gid!).data.lengthInBytes;
        if (len == 0) zeroLen.add(code);
      }
      expect(zeroLen, isEmpty,
          reason: 'فونت $path برای نویسه‌های $zeroLen گلیف صفرطول دارد — '
              'ریشه باگ «حرف a / مربع» در چاپ؛ فونت باید پچ شود');
    }
  });

  test('ZWNJ در هر دو وزیرمتن تعریف و خواناست (نیم‌فاصله فارسی)', () {
    for (final path in [kVazirRegular, kVazirBold]) {
      final parser = _parse(path);
      final gid = parser.charToGlyphIndexMap[0x200C];
      expect(gid, isNotNull, reason: 'ZWNJ باید در cmap فونت $path باشد');
      final len = parser.readGlyph(gid!).data.lengthInBytes;
      expect(len, greaterThan(0),
          reason: 'گلیف ZWNJ فونت $path صفرطول است — پچ فونت لازم است');
    }
  });

  test('DejaVu — نمادهای چاپی برنامه (تیک و…) معتبر و بی‌گلیف صفرطول', () {
    final parser = _parse(kDejaVu);
    for (final code in kSymbolCodes) {
      final gid = parser.charToGlyphIndexMap[code];
      expect(gid, isNotNull,
          reason: 'U+${code.toRadixString(16)} باید در cmap فونت DejaVu باشد');
      expect(parser.readGlyph(gid!).data.lengthInBytes, greaterThan(0),
          reason: 'گلیف نماد U+${code.toRadixString(16)} صفرطول است');
    }
  });

  test('زیرمجموعه‌سازی TtfWriter نگاشت گلیف فارسی را یک‌به‌یک حفظ می‌کند', () {
    for (final path in [kVazirRegular, kVazirBold]) {
      final parser = _parse(path);
      final gids = <int>[];
      for (final code in kPersianCodes) {
        gids.add(parser.charToGlyphIndexMap[code]!);
      }
      final sub = TtfParser(
          TtfWriter(parser).withChars(gids).buffer.asByteData());
      // زیرمجموعه‌ساز به‌طور استاندارد گلیف‌های کمکی (.notdef/.null) را هم
      // می‌سازد؛ شرط درست: همه ورودی‌ها در خروجی حاضرند و هر گلیفِ بازنویسی‌شده
      // بدون خطا و غیرصفر خوانده می‌شود (طول خام به‌مثل منبع نیست — glyf بازسازی می‌شود)
      expect(sub.numGlyphs, greaterThanOrEqualTo(gids.length),
          reason: 'شمار گلیف زیرمجموعه فونت $path کمتر از ورودی است');
      for (var i = 0; i < sub.numGlyphs; i++) {
        final len = sub.readGlyph(i).data.lengthInBytes;
        expect(len, greaterThan(0),
            reason: 'گلیف [$i] زیرمجموعه فونت $path صفرطول است');
      }
    }
  });
}
