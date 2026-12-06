/// نسخه ۴ — فاز ۱: زیرساخت چاپ چندفرمتی
/// هر سند (رسید پذیرش، رسید تعهد، فرم تحویل، پیش‌فاکتور/فاکتور فروش/خرید و
/// برگشت‌ها) در چهار فرمت آماده چاپ یا ذخیره می‌شود:
///   A4 — کاغذ معمولی | A5 — نصف A4 | فیش حرارتی ۵۸mm | فیش حرارتی ۸۰mm
/// آخرین انتخاب کاربر برای هر نوع سند در settings (کلید `print_last.<doc>`)
/// به‌خاطر سپرده می‌شود تا دفعه بعد همان فرمت پیش‌فرض شود.
library;

import 'package:pdf/pdf.dart' as pdf;

import '../repos.dart';

enum PrintFormat {
  a4('A4 — کاغذ معمولی', 'A4'),
  a5('A5 — نصف A4', 'A5'),
  t58('فیش حرارتی ۵۸mm', '58'),
  t80('فیش حرارتی ۸۰mm', '80');

  const PrintFormat(this.label, this.key);
  final String label;
  final String key;

  /// فرمت واقعی صفحه در موتور PDF — رول‌ها با ارتفاع بی‌نهایت هستند و
  /// موتور dart_pdf ارتفاع صفحه را بر اساس محتوا می‌بُرد (بدون فضای خالی).
  /// رول استاندارد بازار ۵۷mm است که با عنوان تجاری «فیش ۵۸» یک چیز است.
  pdf.PdfPageFormat get pageFormat {
    switch (this) {
      case PrintFormat.a4:
        return pdf.PdfPageFormat.a4;
      case PrintFormat.a5:
        return pdf.PdfPageFormat.a5;
      case PrintFormat.t58:
        return pdf.PdfPageFormat.roll57;
      case PrintFormat.t80:
        return pdf.PdfPageFormat.roll80;
    }
  }

  static PrintFormat? fromKey(String? key) {
    if (key == null) return null;
    for (final f in PrintFormat.values) {
      if (f.key == key) return f;
    }
    return null;
  }
}

class PrintTargets {
  /// آخرین فرمت انتخاب‌شده برای این نوع سند — اگر نبود null.
  static Future<PrintFormat?> last(String docKey) async {
    final v = await SettingsRepo.get('print_last.$docKey', '');
    return PrintFormat.fromKey(v.isEmpty ? null : v);
  }

  /// ذخیره انتخاب کاربر برای دفعه بعد.
  static Future<void> remember(String docKey, PrintFormat format) =>
      SettingsRepo.set('print_last.$docKey', format.key);
}
