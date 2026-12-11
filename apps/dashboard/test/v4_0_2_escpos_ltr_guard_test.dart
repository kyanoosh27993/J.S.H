/// گارد ESC/POS ران‌بندی LTR — R5-PRN-005 (نسخه ۴.۰.۲)
/// قبلاً کل رشته معکوس می‌شد و «2026/12/11» روی فیش برعکس چاپ می‌شد —
/// اکنون فقط ران‌های فارسی/عربی معکوس‌اند و ارقام/لاتین ترتیب منطقی دارند.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:jsh_service_dashboard/core/services/thermal_printer/escpos_engine.dart';

void main() {
  test('R5-PRN-005 — رشتهٔ تمام-ASCII هرگز معکوس نمی‌شود', () {
    final bytes = EscPosPersian.encode('2026/12/11 SN-7', EscCodepage.cp1256);
    expect(EscPosPersian.cp1256Decode(bytes), '2026/12/11 SN-7',
        reason: 'ارقام و لاتین باید به همان ترتیب منطقی برگردند');
  });

  test('R5-PRN-005 — رشتهٔ تمام-فارسی مانند قبل رفتار می‌کند', () {
    final bytes = EscPosPersian.encode('سلام', EscCodepage.cp1256);
    expect(EscPosPersian.cp1256Decode(bytes), 'سلام',
        reason: 'چرخهٔ کامل ران خالص فارسی حفظ شده');
  });

  test('R5-PRN-005 — ترکیبی: رقم داخل فارسی ترتیب درست دارد', () {
    final bytes =
        EscPosPersian.encode('فاکتور 2026 پرداخت', EscCodepage.cp1256);
    final decoded = EscPosPersian.cp1256Decode(bytes);
    expect(decoded.contains('2026'), isTrue,
        reason: '«2026» باید دست‌نخورده بماند — نه «6202»');
    // چرخهٔ کامل: بازگذاری دوباره روی همان باید متن اصلی را بازسازد
    final again =
        EscPosPersian.cp1256Decode(EscPosPersian.encode(decoded, EscCodepage.cp1256));
    expect(again, decoded, reason: 'چرخهٔ دوگانه پایدار است');
  });
}
