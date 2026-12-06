import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// گارد ممیزی v3.6 — رفع‌های DB-001/002/008 و DEV-001 و هم‌گامی نسخه
void main() {
  test('V36-01 | کلیدهای intCols تکراری ندارند (DB-001) و ستون‌های ادغام‌شده کامل‌اند', () {
    final s = File('lib/core/db/db.dart').readAsStringSync();
    final block = s.substring(s.indexOf('final intCols'), s.indexOf('};', s.indexOf('final intCols')));
    for (final k in ['payments', 'ticket_items', 'invoices']) {
      final n = "'$k':".allMatches(block).length;
      expect(n, 1, reason: 'کلید $k در intCols $n بار تکرار شده — آخرین کلید قبلی‌ها را می‌بلعد (DB-001)');
    }
    expect(block.contains("'dest_kind'"), isTrue, reason: 'payments باید dest_kind را هم داشته باشد');
    expect(block.contains("'cost'"), isTrue, reason: 'invoices باید cost را هم داشته باشد');
  });

  test('V36-02 | manifest اصلی اندروید مجوز INTERNET دارد (DEV-001)', () {
    final m = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(m.contains('android.permission.INTERNET'), isTrue,
        reason: 'بدون INTERNET، جفت‌سازی/سینک/چاپ TCP در بیلد release کار نمی‌کند');
  });

  test('V36-03 | نسخه سه‌نقطه هم‌گام است (v3.6.1+)', () {
    // v3.6.1 — گارد از «تساوی نسخه ثابت» به «هم‌گامی سه نقطه» ارتقا یافت تا
    // هر ریلیز بعدی این گارد را قرمز نکند؛ هم‌گامی خود نسخه‌ها گارد جدا دارد
    final pub = File('pubspec.yaml').readAsStringSync();
    final iss = File('../../installer/jsh_dashboard.iss').readAsStringSync();
    final c = File('lib/core/constants.dart').readAsStringSync();
    final m = RegExp(r'^version:\s*(\d+\.\d+\.\d+)\s*$', multiLine: true)
        .firstMatch(pub);
    expect(m, isNotNull, reason: 'نسخه در pubspec.yaml');
    final ver = m!.group(1)!;
    expect(ver.compareTo('3.6.1'), greaterThanOrEqualTo(0),
        reason: 'نسخه نباید عقب‌تر از 3.6.1 برگردد');
    expect(iss.contains('#define MyAppVersion "$ver"'), isTrue,
        reason: 'نصب‌کننده Inno باید هم‌گام pubspec باشد');
    expect(c.contains("String version = '$ver'"), isTrue,
        reason: 'AppInfo باید هم‌گام pubspec باشد');
  });
}
