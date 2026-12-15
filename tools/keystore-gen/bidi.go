// bidi.go — نمایش بصری متن فارسی در کنسول‌های ویندوزی بدون پشتیبانی RTL
//
// مشکل: کنسول کلاسیک ویندوز (conhost) متن را در ترتیب منطقی و چپ‌به‌راست
// نمایش می‌دهد؛ حروف فارسی برعکس و ناچسب دیده می‌شوند. Windows Terminal
// خودش bidi و اتصال حروف را انجام می‌دهد.
//
// راه‌حل: وقتی خروجی در conhost است (WT_SESSION تنظیم نشده)، متن را
// «بصری» بازچینی می‌کنیم: توکن‌ها معکوس، زیررشته‌های فارسی شکل‌دهی‌شده
// (Presentation Forms) و معکوس، و نویسه‌های آینه‌پذیر آینه می‌شوند.
// نتیجه روی conhost با فونت دارای گلیف عربی (مثل Tahoma) درست خوانده می‌شود.
//
// پرچم --bidi=on|off|auto کنترل می‌کند (پیش‌فرض auto).
package main

import (
	"os"
	"strings"
	"unicode/utf8"
)

const zwnj = '\u200c' // نیم‌فاصله

// bidiTransformEnabled فقط یک‌بار در main تنظیم می‌شود
var bidiTransformEnabled = false

// setBidiMode — on / off / auto (auto: فقط وقتی Windows Terminal نیست)
func setBidiMode(mode string) {
	switch strings.ToLower(strings.TrimSpace(mode)) {
	case "on":
		bidiTransformEnabled = true
	case "off":
		bidiTransformEnabled = false
	default: // auto
		bidiTransformEnabled = os.Getenv("WT_SESSION") == ""
	}
}

// visualLine — تبدیل هر خط متن منطقی به ترتیب بصری (در صورت فعال بودن)
func visualLine(s string) string {
	if !bidiTransformEnabled || !strings.ContainsFunc(s, isRTLChar) {
		return s
	}
	lines := strings.Split(s, "\n")
	for i, l := range lines {
		lines[i] = visualBidi(l)
	}
	return strings.Join(lines, "\n")
}

// ─────────── طبقه‌بندی نویسه‌ها ───────────

// isRTLChar — حروف/نشانه‌گذاری عربی-فارسی (ارقام عربی و فارسی جزو RTL نیستند)
func isRTLChar(r rune) bool {
	if (r >= 0x0660 && r <= 0x0669) || (r >= 0x06F0 && r <= 0x06F9) {
		return false // ارقام — ترتیب چپ‌به‌راست حفظ می‌شود
	}
	if r == zwnj {
		return true
	}
	return (r >= 0x0600 && r <= 0x06FF) ||
		(r >= 0x0750 && r <= 0x077F) ||
		(r >= 0xFB50 && r <= 0xFDFF) ||
		(r >= 0xFE70 && r <= 0xFEFF)
}

// isLatinRune — حروف و ارقام لاتین (مسیرها، دستورها، Secretها)
func isLatinRune(r rune) bool {
	return (r >= 'A' && r <= 'Z') || (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9')
}

func isTranslucent(r rune) bool { // حرکات — در تصمیم اتصال شفاف‌اند
	return (r >= 0x064B && r <= 0x0655) || r == 0x0670
}

// mirrorMap — آینه‌کردن پرانتز/گیومه در متن RTL
var mirrorMap = map[rune]rune{
	'(': ')', ')': '(', '[': ']', ']': '[',
	'{': '}', '}': '{', '<': '>', '>': '<',
	'«': '»', '»': '«', '“': '”', '”': '“', '‘': '’', '’': '‘',
}

// ─────────── جدول شکل‌دهی — Arabic Presentation Forms ───────────
// rune → [isolated, final, initial, medial] (۰ = فرم وجود ندارد)

var arabShaping = map[rune][4]rune{
	0x0621: {0xFE80, 0xFE80, 0, 0},           // ء
	0x0622: {0xFE81, 0xFE82, 0, 0},           // آ
	0x0623: {0xFE83, 0xFE84, 0, 0},           // أ
	0x0624: {0xFE85, 0xFE86, 0, 0},           // ؤ
	0x0625: {0xFE87, 0xFE88, 0, 0},           // إ
	0x0626: {0xFE89, 0xFE8A, 0xFE8B, 0xFE8C}, // ئ
	0x0627: {0xFE8D, 0xFE8E, 0, 0},           // ا
	0x0628: {0xFE8F, 0xFE90, 0xFE91, 0xFE92}, // ب
	0x0629: {0xFE93, 0xFE94, 0, 0},           // ة
	0x062A: {0xFE95, 0xFE96, 0xFE97, 0xFE98}, // ت
	0x062B: {0xFE99, 0xFE9A, 0xFE9B, 0xFE9C}, // ث
	0x062C: {0xFE9D, 0xFE9E, 0xFE9F, 0xFEA0}, // ج
	0x062D: {0xFEA1, 0xFEA2, 0xFEA3, 0xFEA4}, // ح
	0x062E: {0xFEA5, 0xFEA6, 0xFEA7, 0xFEA8}, // خ
	0x062F: {0xFEA9, 0xFEAA, 0, 0},           // د
	0x0630: {0xFEAB, 0xFEAC, 0, 0},           // ذ
	0x0631: {0xFEAD, 0xFEAE, 0, 0},           // ر
	0x0632: {0xFEAF, 0xFEB0, 0, 0},           // ز
	0x0633: {0xFEB1, 0xFEB2, 0xFEB3, 0xFEB4}, // س
	0x0634: {0xFEB5, 0xFEB6, 0xFEB7, 0xFEB8}, // ش
	0x0635: {0xFEB9, 0xFEBA, 0xFEBB, 0xFEBC}, // ص
	0x0636: {0xFEBD, 0xFEBE, 0xFEBF, 0xFEC0}, // ض
	0x0637: {0xFEC1, 0xFEC2, 0xFEC3, 0xFEC4}, // ط
	0x0638: {0xFEC5, 0xFEC6, 0xFEC7, 0xFEC8}, // ظ
	0x0639: {0xFEC9, 0xFECA, 0xFECB, 0xFECC}, // ع
	0x063A: {0xFECD, 0xFECE, 0xFECF, 0xFED0}, // غ
	0x0640: {0x0640, 0x0640, 0x0640, 0x0640}, // ـ کشیده
	0x0641: {0xFED1, 0xFED2, 0xFED3, 0xFED4}, // ف
	0x0642: {0xFED5, 0xFED6, 0xFED7, 0xFED8}, // ق
	0x0643: {0xFED9, 0xFEDA, 0xFEDB, 0xFEDC}, // ك
	0x0644: {0xFEDD, 0xFEDE, 0xFEDF, 0xFEE0}, // ل
	0x0645: {0xFEE1, 0xFEE2, 0xFEE3, 0xFEE4}, // م
	0x0646: {0xFEE5, 0xFEE6, 0xFEE7, 0xFEE8}, // ن
	0x0647: {0xFEE9, 0xFEEA, 0xFEEB, 0xFEEC}, // ه
	0x0648: {0xFEED, 0xFEEE, 0, 0},           // و
	0x0649: {0xFEEF, 0xFEF0, 0, 0},           // ى
	0x064A: {0xFEF1, 0xFEF2, 0xFEF3, 0xFEF4}, // ي
	0x067E: {0xFB56, 0xFB57, 0xFB58, 0xFB59}, // پ
	0x0686: {0xFB7A, 0xFB7B, 0xFB7C, 0xFB7D}, // چ
	0x0698: {0xFB8A, 0xFB8B, 0, 0},           // ژ
	0x06A9: {0xFB8E, 0xFB8F, 0xFB90, 0xFB91}, // ک
	0x06AF: {0xFB92, 0xFB93, 0xFB94, 0xFB95}, // گ
	0x06CC: {0xFBFC, 0xFBFD, 0xFBFE, 0xFBFF}, // ی
	0x06C0: {0xFBA4, 0xFBA5, 0, 0},           // ۀ
	0x06D2: {0xFBAE, 0xFBAF, 0, 0},           // ے
}

// lamAlef — لیگاتور لام‌+‌الف: الف → [isolated, final]
var lamAlef = map[rune][2]rune{
	0x0627: {0xFEFB, 0xFEFC}, // لا
	0x0622: {0xFEF5, 0xFEF6}, // لآ
	0x0623: {0xFEF7, 0xFEF8}, // لأ
	0x0625: {0xFEF9, 0xFEFA}, // لإ
}

func isAlefVariant(r rune) bool { _, ok := lamAlef[r]; return ok }

// joinBefore — نویسهٔ قبل (پشت‌سرِ نویسهٔ فعلی) رو به جلو می‌چسبد؟
func joinBefore(rs []rune, i int) bool {
	for j := i - 1; j >= 0; j-- {
		if rs[j] == zwnj {
			return false
		}
		if isTranslucent(rs[j]) {
			continue
		}
		f, ok := arabShaping[rs[j]]
		return ok && f[3] != 0 // فقط دوجهته رو به جلو می‌چسبد
	}
	return false
}

// joinAfter — نویسهٔ بعد رو به عقب می‌چسبد؟ (هر نویسهٔ جدول قابل‌اتصال از قبل است)
func joinAfter(rs []rune, i int) bool {
	for j := i + 1; j < len(rs); j++ {
		if rs[j] == zwnj {
			return false
		}
		if isTranslucent(rs[j]) {
			continue
		}
		_, ok := arabShaping[rs[j]]
		return ok
	}
	return false
}

// shapeArabic — متن منطقی را با Presentation Forms شکل‌دهی می‌کند؛ ZWNJ حذف می‌شود
func shapeArabic(rs []rune) []rune {
	out := make([]rune, 0, len(rs))
	for i := 0; i < len(rs); i++ {
		r := rs[i]
		if r == zwnj {
			continue
		}
		if isTranslucent(r) {
			out = append(out, r)
			continue
		}
		prevJoin := joinBefore(rs, i)
		// لیگاتور لام‌+‌الف
		if r == 0x0644 && i+1 < len(rs) && isAlefVariant(rs[i+1]) {
			la := lamAlef[rs[i+1]]
			if prevJoin {
				out = append(out, la[1])
			} else {
				out = append(out, la[0])
			}
			i++
			continue
		}
		f, ok := arabShaping[r]
		if !ok {
			out = append(out, r)
			continue
		}
		nextJoin := joinAfter(rs, i)
		switch {
		case prevJoin && nextJoin && f[3] != 0:
			out = append(out, f[3]) // medial
		case prevJoin && f[1] != 0:
			out = append(out, f[1]) // final
		case nextJoin && f[2] != 0:
			out = append(out, f[2]) // initial
		default:
			out = append(out, f[0]) // isolated
		}
	}
	return out
}

// ─────────── بازچینی بصری ───────────

// splitKeepSpaces — توکن‌ها به تفکیک: کلمه‌ها و رشته‌های فاصله
func splitKeepSpaces(s string) []string {
	var toks []string
	start := 0
	for i := 0; i < len(s); {
		r, sz := utf8.DecodeRuneInString(s[i:])
		if r == ' ' || r == '\t' {
			if start < i {
				toks = append(toks, s[start:i])
			}
			j := i
			for j < len(s) {
				c, cs := utf8.DecodeRuneInString(s[j:])
				if c != ' ' && c != '\t' {
					break
				}
				j += cs
			}
			toks = append(toks, s[i:j])
			i = j
			start = i
		} else {
			i += sz
		}
	}
	if start < len(s) {
		toks = append(toks, s[start:])
	}
	return toks
}

func tokenHasRTL(t string) bool {
	for _, r := range t {
		if isRTLChar(r) {
			return true
		}
	}
	return false
}

func tokenHasLatin(t string) bool {
	for _, r := range t {
		if isLatinRune(r) {
			return true
		}
	}
	return false
}

// visualBidi — خط منطقی → ترتیب بصری برای کنسول چپ‌به‌راست
func visualBidi(s string) string {
	if s == "" || !tokenHasRTL(s) {
		return s
	}
	toks := splitKeepSpaces(s)
	var b strings.Builder
	for i := len(toks) - 1; i >= 0; i-- {
		b.WriteString(visualToken(toks[i]))
	}
	return b.String()
}

// visualToken — توکنِ درونِ متن RTL: زیراجراها معکوس، فارسی شکل‌دهی‌شده، آینه‌ها آینه
func visualToken(t string) string {
	if !tokenHasRTL(t) {
		// توکن خنثی/لاتین درون خط RTL — فقط آینه‌سازی پرانتزها (مسیرهای لاتین دست‌نخورده)
		if tokenHasLatin(t) {
			return t
		}
		var b strings.Builder
		for _, r := range t {
			if m, ok := mirrorMap[r]; ok {
				r = m
			}
			b.WriteRune(r)
		}
		return b.String()
	}

	// زیراجراها: ۱=RTL، ۲=لاتین/عدد، ۰=خنثی
	type run struct {
		k     int
		chars []rune
	}
	var runs []run
	for _, r := range t {
		k := 0
		if isRTLChar(r) {
			k = 1
		} else if isLatinRune(r) {
			k = 2
		}
		if len(runs) == 0 || runs[len(runs)-1].k != k {
			runs = append(runs, run{k: k})
		}
		runs[len(runs)-1].chars = append(runs[len(runs)-1].chars, r)
	}

	var b strings.Builder
	for i := len(runs) - 1; i >= 0; i-- {
		rr := runs[i]
		switch rr.k {
		case 1: // RTL — شکل‌دهی + معکوس + آینه
			shaped := shapeArabic(rr.chars)
			for j := len(shaped) - 1; j >= 0; j-- {
				r := shaped[j]
				if m, ok := mirrorMap[r]; ok {
					r = m
				}
				b.WriteRune(r)
			}
		case 0: // خنثی — فقط آینه
			for _, r := range rr.chars {
				if m, ok := mirrorMap[r]; ok {
					r = m
				}
				b.WriteRune(r)
			}
		default: // لاتین — دست‌نخورده
			b.WriteString(string(rr.chars))
		}
	}
	return b.String()
}
