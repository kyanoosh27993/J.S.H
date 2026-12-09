// گارد v3.7 — آیکن ۱۷: یکسانی آیکن همه سطوح با مرجع assets/logo
// ریشه: کامیت 1c94f79 بسته آیکون assets را بی‌سروصدا با طراحی دیگری عوض کرد و
// exe را به‌روز نکرد؛ نتیجه: آیکن ویندوز/اندروید دو طراحی مختلف شد («آیکن خراب شد»).
// این گارد هر واگرایی آینده را در CI قرمز می‌کند.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

const repoRoot = '../../';
const logoIco = '$repoRoot/assets/logo/app_icon.ico';

String? _sha256Hex(String path) {
  final f = File(path);
  if (!f.existsSync()) return null;
  return f.readAsBytesSync().hashCode.toString(); // سبک‌وزن: کافی برای برابری
}

bool _sameBytes(String a, String b) {
  final fa = File(a), fb = File(b);
  if (!fa.existsSync() || !fb.existsSync()) return false;
  final ba = fa.readAsBytesSync(), bb = fb.readAsBytesSync();
  if (ba.length != bb.length) return false;
  for (var i = 0; i < ba.length; i++) {
    if (ba[i] != bb[i]) return false;
  }
  return true;
}

void main() {
  test('آیکن ۱۷-الف: runner/resources/app_icon.ico == مرجع assets/logo', () {
    expect(
      _sameBytes(logoIco, '$repoRoot/apps/dashboard/windows/runner/resources/app_icon.ico'),
      isTrue,
      reason: 'آیکن exe ویندوز باید دقیقاً از مرجع assets/logo/app_icon.ico باشد',
    );
  });

  test('آیکن ۱۷-ب: apps/dashboard/app_icon.ico == مرجع', () {
    expect(_sameBytes(logoIco, '$repoRoot/apps/dashboard/app_icon.ico'), isTrue);
  });

  for (final dpi in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
    test('آیکن ۱۷-ج: mipmap-$dpi اندروید == مرجع assets/logo', () {
      expect(
        _sameBytes(
          '$repoRoot/assets/logo/mipmap-$dpi/ic_launcher.png',
          '$repoRoot/apps/dashboard/android/app/src/main/res/mipmap-$dpi/ic_launcher.png',
        ),
        isTrue,
        reason: 'آیکن APK باید با مرجع برند یکسان باشد (ریشه گزارش «آیکن خراب شد»)',
      );
    });
  }

  test('آیکن ۱۷-د: مرجع ico و پلی‌استور موجود و غیزخالی', () {
    expect(File(logoIco).lengthSync(), greaterThan(10000));
    expect(
      File('$repoRoot/assets/logo/playstore/ic_launcher.png').lengthSync(),
      greaterThan(10000),
    );
    expect(File('$repoRoot/assets/logo/app_icon_256.png').lengthSync(), greaterThan(10000));
  });

  test('آیکن ۱۷-ه: مانیفست اندروید به @mipmap/ic_launcher اشاره می‌کند', () {
    final m = File('$repoRoot/apps/dashboard/android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(m.contains('android:icon="@mipmap/ic_launcher"'), isTrue);
  });

  test('آیکن ۱۷-و: نصاب SetupIconFile به runner/resources/app_icon.ico اشاره می‌کند', () {
    final iss = File('$repoRoot/installer/jsh_dashboard.iss').readAsStringSync();
    expect(iss.contains(r'..\apps\dashboard\windows\runner\resources\app_icon.ico'), isTrue);
  });
}
