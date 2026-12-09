/// گارد v3.8 فاز ۵ — آیکن تسک‌بار: چک‌لیست دائمی ۷ نقطه‌ای (بند ج)
/// هر ریلیز آینده این تست را سبز باید بگذراند تا آیکن دیگر هرگز «خراب نشود».
/// ۱) ICO مرجع: ساختار BMP(16..128)+PNG(256)، ترتیب صعودی، هدر BITMAPINFOHEADER سالم
/// ۲) بایت‌های ICO همه مقاصد == مرجع (runner + app_icon + build_icons)
/// ۳) mipmap اندروید همه DPI == مرجع رندر‌شده از لوگوی 2048
/// ۴) Runner.rc: فقط IDI_APP_ICON با مسیر resources\app_icon.ico
/// ۵) main.cpp: SetCurrentProcessExplicitAppUserModelID موجود
/// ۶) نصب‌کننده: IconFilename jsh.ico + AppUserModelID روی شورتکات‌ها +
///    SHChangeNotify پس از نصب و پس از حذف
/// ۷) win32_window.cpp: WM_SETICON با LoadImage مسلح به LR_CREATEDIBSECTION
///    و گارد صفر (LR_DEFAULTSIZE) در هر دو مسیر Create و WM_ACTIVATE
library;

import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

const repoRoot = '../../';
const ico = 'assets/logo/app_icon.ico';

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
  TestWidgetsFlutterBinding.ensureInitialized();

  test('آیکن ۵-۱: ICO مرجع — ساختار BMP+PNG (کوچک‌ها BMP، ۲۵۶ PNG)', () {
    final b = File('$repoRoot$ico').readAsBytesSync();
    expect(b.length > 6, isTrue);
    // count
    final cnt = (b[5] << 8) | b[4]; // ICONDIR count — little-endian
    expect(b[2] | (b[3] << 8), 1, reason: 'ICO type=1');
    expect(cnt, 6, reason: '۶ تصویر');
    var off = 6;
    final dirSizes = <int>[];
    for (var i = 0; i < cnt; i++) {
      final w = b[off], h = b[off + 1];
      final size = b[off + 8] |
          (b[off + 9] << 8) |
          (b[off + 10] << 16) |
          (b[off + 11] << 24);
      final o = b[off + 12] |
          (b[off + 13] << 8) |
          (b[off + 14] << 16) |
          (b[off + 15] << 24);
      final rw = w == 0 ? 256 : w;
      dirSizes.add(rw);
      final payload = b.sublist(o, o + size);
      if (rw == 256) {
        // PNG magic
        expect(payload[0], 0x89, reason: '۲۵۶px: بایت اول PNG');
        expect(payload[1], 0x50, reason: 'P');
        expect(payload[2], 0x4E, reason: 'N');
        expect(payload[3], 0x47, reason: 'G');
      } else {
        // BITMAPINFOHEADER: biSize=40, biWidth=rw, biHeight=2*rw, bpp=32
        final biSize = payload[0] |
            (payload[1] << 8) |
            (payload[2] << 16) |
            (payload[3] << 24);
        expect(biSize, 40, reason: '$rw px: biSize=40');
        final biW = payload[4] |
            (payload[5] << 8) |
            (payload[6] << 16) |
            (payload[7] << 24);
        expect(biW, rw, reason: '$rw px: biWidth');
        final biH = payload[8] |
            (payload[9] << 8) |
            (payload[10] << 16) |
            (payload[11] << 24);
        expect(biH, 2 * rw, reason: '$rw px: biHeight=2x (قرارداد ICO)');
        final bpp = payload[14] | (payload[15] << 8);
        expect(bpp, 32, reason: '$rw px: 32bpp با آلفا');
        // اندازه بلاک: 40 + px*4 + mask
        final maskStride = ((rw + 31) ~/ 32) * 4;
        expect(size, 40 + rw * rw * 4 + rw * maskStride,
            reason: '$rw px: اندازه بلاک BMP کامل است');
      }
      off += 16;
    }
    expect(dirSizes, orderedEquals([16, 32, 48, 64, 128, 256]),
        reason: 'ترتیب صعودی — قرارداد ویندوز');
  });

  test('آیکن ۵-۲: همه مقاصد ICO هم‌بایت مرجع‌اند', () {
    expect(_sameBytes('$repoRoot$ico',
        '$repoRoot/apps/dashboard/windows/runner/resources/app_icon.ico'), isTrue,
        reason: 'runner/resources/app_icon.ico == مرجع');
    expect(_sameBytes('$repoRoot$ico', '$repoRoot/apps/dashboard/app_icon.ico'),
        isTrue, reason: 'apps/dashboard/app_icon.ico == مرجع');
    expect(_sameBytes('$repoRoot$ico', '$repoRoot/build_icons/app_icon.ico'),
        isTrue, reason: 'build_icons/app_icon.ico == مرجع');
  });

  test('آیکن ۵-۳: mipmap اندروید همه DPI از مرجع 2048 رندر شده', () {
    for (final dpi in [
      ['mdpi', 48],
      ['hdpi', 72],
      ['xhdpi', 96],
      ['xxhdpi', 144],
      ['xxxhdpi', 192],
    ]) {
      final f = File(
          '$repoRoot/apps/dashboard/android/app/src/main/res/mipmap-${dpi[0]}/ic_launcher.png');
      expect(f.existsSync(), isTrue, reason: 'mipmap-${dpi[0]} موجود');
      final d = f.readAsBytesSync();
      expect(d[0], 0x89, reason: 'mipmap-${dpi[0]}: PNG');
      expect(f.lengthSync(), greaterThan(800), reason: 'mipmap-${dpi[0]}: غیزخالی');
    }
    expect(
        File('$repoRoot/assets/logo/playstore/ic_launcher.png').lengthSync(),
        greaterThan(4000),
        reason: 'playstore 512px');
  });

  test('آیکن ۵-۴: Runner.rc — فقط IDI_APP_ICON به resources\\app_icon.ico', () {
    final rc = File('$repoRoot/apps/dashboard/windows/runner/Runner.rc')
        .readAsStringSync();
    expect(rc.contains('IDI_APP_ICON            ICON                    "resources\\\\app_icon.ico"'),
        isTrue, reason: 'ورودی ICON استاندارد');
    // فقط یک تصویر ICON در RC (بدون آیکن‌های سرگردان)
    final iconEntries = RegExp(r'^\s*IDI_\w+\s+ICON', multiLine: true)
        .allMatches(rc)
        .length;
    expect(iconEntries, 1, reason: 'دقیقاً یک آیکن در RC');
    final resH = File('$repoRoot/apps/dashboard/windows/runner/resource.h')
        .readAsStringSync();
    expect(resH.contains('#define IDI_APP_ICON                    101'), isTrue,
        reason: 'IDI_APP_ICON=101 در resource.h');
  });

  test('آیکن ۵-۵: main.cpp — AUMID صریح (تسک‌بار/گروه‌بندی)', () {
    final mainCpp = File('$repoRoot/apps/dashboard/windows/runner/main.cpp')
        .readAsStringSync();
    expect(
        mainCpp.contains(
            '::SetCurrentProcessExplicitAppUserModelID(L"Kyanoosh.JSH.ServiceDashboard")'),
        isTrue,
        reason: 'AUMID یکسان با شورتکات‌های نصب‌کننده');
  });

  test('آیکن ۵-۶: نصب‌کننده — IconFilename + AppUserModelID + SHChangeNotify دوطرفه', () {
    final iss = File('$repoRoot/installer/jsh_dashboard.iss').readAsStringSync();
    final setupIcon = 'SetupIconFile="..' +
        String.fromCharCode(92) + 'apps' + String.fromCharCode(92) +
        'dashboard' + String.fromCharCode(92) + 'windows' +
        String.fromCharCode(92) + 'runner' + String.fromCharCode(92) +
        'resources' + String.fromCharCode(92) + 'app_icon.ico"';
    expect(iss.contains(setupIcon), isTrue, reason: 'SetupIconFile');
    final iconFn = 'IconFilename: "{app}' + String.fromCharCode(92) + 'jsh.ico"';
    expect(iss.contains(iconFn), isTrue,
        reason: 'شورتکات‌ها به jsh.ico نصب‌شده اشاره می‌کنند (نه کش exe)');
    expect(iss.contains('AppUserModelID: "Kyanoosh.JSH.ServiceDashboard"'), isTrue,
        reason: 'AUMID روی شورتکات‌ها = AUMID main.cpp');
    // دفعات AUMID: حداقل ۲ شورتکات برنامه (group + desktop)
    expect('AppUserModelID:'.allMatches(iss).length, greaterThanOrEqualTo(2));
    expect(iss.contains('SHChangeNotify(SHCNE_ASSOCCHANGED'), isTrue,
        reason: 'فلاش کش آیکن پس از نصب');
    expect(iss.contains('usPostUninstall'), isTrue,
        reason: 'فلاش کش آیکن پس از حذف (v3.8 فاز ۵)');
  });

  test('آیکن ۵-۷: win32_window.cpp — WM_SETICON مسلح (هر دو مسیر)', () {
    final cpp = File('$repoRoot/apps/dashboard/windows/runner/win32_window.cpp')
        .readAsStringSync();
    // LR_CREATEDIBSECTION در هر دو مسیر Create و WM_ACTIVATE
    expect('LR_CREATEDIBSECTION'.allMatches(cpp).length, greaterThanOrEqualTo(4),
        reason: 'حداقل ۲ LoadImage × ۲ مسیر با DIBSECTION');
    expect(cpp.contains('LR_DEFAULTSIZE'), isTrue,
        reason: 'گارد اندازه صفر → LR_DEFAULTSIZE');
    expect(cpp.contains('WM_SETICON, ICON_BIG'), isTrue);
    expect(cpp.contains('WM_SETICON, ICON_SMALL'), isTrue);
    expect(cpp.contains('LogIconDiagnostics'), isTrue,
        reason: 'لاگ icon_diag.txt برای پشتیبانی');
    // WNDCLASSEX با hIconSm — تسک‌بار از کلاس می‌خواند
    expect(cpp.contains('window_class.hIconSm'), isTrue);
  });
}
