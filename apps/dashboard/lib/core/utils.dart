/// ابزارهای مشترک: اعداد فارسی، پول، تاریخ شمسی، اعتبارسنجی
library;

import 'package:shamsi_date/shamsi_date.dart' as j;

String toPersianDigits(String s) {
  const en = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
  const fa = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
  for (var i = 0; i < 10; i++) {
    s = s.replaceAll(en[i], fa[i]);
  }
  return s;
}

/// UX-107 (v3.6.1) — ارقام فارسی و عربی-هندی هر دو به انگلیسی می‌روند؛
/// قبلاً ارقام عربی (٠-٩) نادیده گرفته می‌شدند و پارس عدد روی آن‌ها می‌شکست.
String toEnglishDigits(String s) {
  const en = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
  const fa = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
  const ar = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
  for (var i = 0; i < 10; i++) {
    s = s.replaceAll(fa[i], en[i]).replaceAll(ar[i], en[i]);
  }
  return s;
}

/// مبلغ به تومان با جداکننده هزارگان و رقم فارسی
String money(num v) {
  final s = v.round().toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');
  return toPersianDigits(s);
}

String moneyToman(num v) => '${money(v)} تومان';

/// مبلغ به حروف فارسی (برای «جمع به حروف» فرم‌های چاپ — v0.14.3)
/// مثال: 2500000 → «دو میلیون و پانصد هزار»
String numberToPersianWords(int n) {
  if (n == 0) return 'صفر';
  if (n < 0) return 'منفی ${numberToPersianWords(-n)}';
  const ones = [
    '', 'یک', 'دو', 'سه', 'چهار', 'پنج', 'شش', 'هفت', 'هشت', 'نه',
  ];
  const teens = [
    'ده', 'یازده', 'دوازده', 'سیزده', 'چهارده', 'پانزده', 'شانزده',
    'هفده', 'هجده', 'نوزده',
  ];
  const tens = [
    '', '', 'بیست', 'سی', 'چهل', 'پنجاه', 'شصت', 'هفتاد', 'هشتاد', 'نود',
  ];
  const hundreds = [
    '', 'صد', 'دویست', 'سیصد', 'چهارصد', 'پانصد', 'ششصد', 'هفتصد',
    'هشتصد', 'نهصد',
  ];
  const scales = ['', ' هزار', ' میلیون', ' میلیارد'];

  String threeDigits(int v) {
    final parts = <String>[];
    final h = v ~/ 100;
    final rest = v % 100;
    if (h > 0) parts.add(hundreds[h]);
    if (rest >= 10 && rest < 20) {
      parts.add(teens[rest - 10]);
    } else {
      final t = rest ~/ 10;
      final o = rest % 10;
      if (t > 0) parts.add(tens[t]);
      if (o > 0) parts.add(ones[o]);
    }
    return parts.join(' و ');
  }

  final groups = <int>[];
  var v = n;
  while (v > 0) {
    groups.add(v % 1000);
    v ~/= 1000;
  }
  final words = <String>[];
  for (var i = groups.length - 1; i >= 0; i--) {
    final g = groups[i];
    if (g == 0) continue;
    // هزار تک‌خانگی: «یک هزار» نمی‌گوییم — «هزار» درست است
    if (i == 1 && g == 1) {
      words.add('هزار');
    } else {
      words.add('${threeDigits(g)}${scales[i]}');
    }
  }
  return words.join(' و ');
}

/// تاریخ شمسی از DateTime
String shamsiDate(DateTime dt) {
  final d = j.Jalali.fromDateTime(dt);
  return toPersianDigits('${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}');
}

/// تاریخ + ساعت شمسی
String shamsiDateTime(DateTime dt) {
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '${shamsiDate(dt)} — ${toPersianDigits('$hh:$mm')}';
}

/// پارس «۱۴۰۵/۰۹/۰۴» یا «1405/9/4» به DateTime میلادی (ساعت ۱۲ ظهر برای پایداری)
DateTime? parseShamsi(String input) {
  final s = toEnglishDigits(input.trim()).replaceAll(RegExp(r'[-٫]'), '/');
  final parts = s.split('/');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0].trim());
  final m = int.tryParse(parts[1].trim());
  final d = int.tryParse(parts[2].trim());
  if (y == null || m == null || d == null) return null;
  try {
    final jDate = j.Jalali(y, m, d);
    return jDate.toDateTime();
  } catch (_) {
    return null;
  }
}

bool isValidEmail(String email) {
  final re = RegExp(r'^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$');
  return re.hasMatch(email.trim());
}

bool isValidIranianMobile(String phone) {
  final s = toEnglishDigits(phone.trim()).replaceAll(RegExp(r'[\s-]'), '');
  return RegExp(r'^09\d{9}$').hasMatch(s) ||
      RegExp(r'^\+989\d{9}$').hasMatch(s);
}

/// بند ۱۰ — کد ملی ۱۰ رقم (فرد) یا شناسه ملی ۱۱ رقم (شرکت)
bool isValidNationalId(String v) {
  final s = toEnglishDigits(v.trim()).replaceAll(RegExp(r'[\s-]'), '');
  if (s.isEmpty) return true; // اختیاری
  return RegExp(r'^\d{10}$').hasMatch(s) || RegExp(r'^\d{11}$').hasMatch(s);
}

/// PROD-006 (v3.6.1) — تلفن اختیاری است؛ اما اگر وارد شود باید معتبر باشد
/// (پس از پاک‌سازی جداکننده‌ها: فقط رقم، ۷ تا ۱۵ رقم — موبایل/ثابت/بین‌المللی)
bool isValidPhone(String v) {
  final s = toEnglishDigits(v.trim()).replaceAll(RegExp(r'[\s\-()\u200c]'), '');
  if (s.isEmpty) return true; // اختیاری
  return RegExp(r'^\+?\d{7,15}$').hasMatch(s);
}

/// انتخاب پیش‌فرض: برچسب وضعیت
String statusLabel(String key) {
  const map = {
    'intake': 'پذیرش',
    'diagnosis': 'تشخیص',
    'waiting_part': 'انتظار قطعه',
    'repairing': 'تعمیر',
    'testing': 'تست',
    'ready': 'آماده تحویل',
    'delivered': 'تحویل شده',
    'cancelled': 'ابطال شده',
  };
  return map[key] ?? key;
}
