import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// گارد هم‌گامی نسخه — pubspec.yaml و نصب‌کننده Inno و AppInfo.version
/// باید همیشه یک شماره باشند تا فایل‌های خروجی ناهمگام نشوند (v0.12.3).
void main() {
  test('نسخه در pubspec، نصب‌کننده و AppInfo هم‌گام است', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final m1 = RegExp(r'^version:\s*(\d+\.\d+\.\d+)\s*$', multiLine: true)
        .firstMatch(pubspec);
    expect(m1, isNotNull, reason: 'نسخه در pubspec.yaml یافت نشد');
    final pub = m1!.group(1)!;

    // از apps/dashboard دو سطح تا ریشه مخزن بالا می‌رویم
    final iss =
        File('../../installer/jsh_dashboard.iss').readAsStringSync();
    final m2 = RegExp(r'#define MyAppVersion "(\d+\.\d+\.\d+)"').firstMatch(iss);
    expect(m2, isNotNull, reason: 'MyAppVersion در نصب‌کننده یافت نشد');
    final issVer = m2!.group(1)!;

    final constants =
        File('lib/core/constants.dart').readAsStringSync();
    final m3 = RegExp(r"String version = '(\d+\.\d+\.\d+)'")
        .firstMatch(constants);
    expect(m3, isNotNull, reason: 'AppInfo.version یافت نشد');
    final dartVer = m3!.group(1)!;

    expect(pub, issVer,
        reason: 'pubspec.yaml ($pub) و نصب‌کننده ($issVer) هم‌گام نیستند');
    expect(pub, dartVer,
        reason: 'pubspec.yaml ($pub) و AppInfo.version ($dartVer) هم‌گام نیستند');
  });

  test('مستندات ریلیز (CHANGELOG و STATE) هم‌گام نسخه است — قانون ۲۲', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final m1 = RegExp(r'^version:\s*(\d+\.\d+\.\d+)\s*$', multiLine: true)
        .firstMatch(pubspec);
    expect(m1, isNotNull, reason: 'نسخه در pubspec.yaml یافت نشد');
    final pub = m1!.group(1)!;

    // سرتیتر نخست CHANGELOG باید همان نسخه pubspec باشد (ورودی عنوان بلوک README)
    final changelog =
        File('../../docs/dashboard/CHANGELOG.md').readAsStringSync();
    final m2 = RegExp(r'^# \[(\d+\.\d+\.\d+)\]', multiLine: true)
        .firstMatch(changelog);
    expect(m2, isNotNull, reason: 'سرتیتر # [X.Y.Z] در صدر CHANGELOG.md یافت نشد');
    final chVer = m2!.group(1)!;
    expect(pub, chVer,
        reason: 'قانون ۲۲ — نسخه pubspec.yaml ($pub) با سرتیتر صدر '
            'CHANGELOG.md ([$chVer]) هم‌گام نیست؛ ورودی ریلیز را در همان کامیت اضافه کنید');

    // عبارت شمار رگرسیون در ورودی جدید باید باشد تا بلوک README عدد درست بگیرد
    final tm = RegExp(r'رگرسیون کامل[^\d۰-۹]*([\d۰-۹]+)[^\d۰-۹]*(?:سبز|تست)')
        .firstMatch(changelog);
    expect(tm, isNotNull,
        reason: 'قانون ۲۲ — ورودی صدر CHANGELOG.md عبارت «رگرسیون کامل … N … سبز» ندارد؛ شمار تست رگرسیون در بلوک README درست نشان داده نمی‌شود');

    // STATE.md باید «نسخه جاری: X.Y.Z» همین نسخه را داشته باشد (ورودی کارهای تکمیل‌شده README)
    final state =
        File('../../docs/dashboard/STATE.md').readAsStringSync();
    final hasCurrent = RegExp('نسخه جاری:\\s*$pub').hasMatch(state);
    expect(hasCurrent, isTrue,
        reason: 'قانون ۲۲ — STATE.md خط «نسخه جاری: $pub» را ندارد؛ '
            'بخش نسخه فعلی و کارهای تکمیل‌شده بلوک README از STATE.md تغذیه می‌شود');
  });
}
