/// فاز ۵ پرامپت ممیزی 3.8.1 (PKG-P5) — گارد مدیریت آیکن/منابع ویندوز
/// مرجع: docs/v3/PROMPT_381_MASTER_FA.md «فاز پنج»
///
/// محدودیت هارنس (مستند طبق قانون ۴): اجرای Win32 API (RegisterClassEx/
/// WM_ACTIVATE/شمارش GDI objects) روی لینوکس ممکن نیست — بخش اجرایی به
/// «نیازمند آزمایش دستگاه واقعی ویندوز» علامت خورده و کامپایل واقعی runner
/// توسط Job ویندوز CI اثبات می‌شود. این گارد، شروط سورسیِ اصلاحات را
/// قفل می‌کند تا هر گونه پس‌روند در کامیت‌های بعدی شکست CI بیاورد.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String runnerDir = 'windows/runner';

void main() {
  test('PKG-P5 — نتیجه RegisterClassEx بررسی و شکست لاگ می‌شود', () {
    final src = File('$runnerDir/win32_window.cpp').readAsStringSync();
    expect(src, contains('const ATOM registered = RegisterClassEx'),
        reason: 'نتیجه ثبت کلاس باید گرفته شود');
    expect(src, contains('if (registered == 0)'),
        reason: 'شکست ثبت کلاس باید رد شود');
    expect(src, contains('GetLastError'),
        reason: 'خطای واقعی باید خوانده/لاگ شود');
    expect(src, contains('class_registered_ = false;'),
        reason: 'شکست = کلاس ثبت‌نشده (نه true)');
    expect(src, contains('window_class == nullptr'),
        reason: 'ساخت پنجره با کلاس ثبت‌نشده هرگز ادامه نمی‌یابد');
    expect(src, contains('return nullptr;'),
        reason: 'شکست ثبت = nullptr برمی‌گردد');
  });

  test('PKG-P5 — راهبرد مالکیت واحد آیکن: LR_SHARED بدون DestroyIcon', () {
    final src = File('$runnerDir/win32_window.cpp').readAsStringSync();
    // هر دو مسیر (Create و WM_ACTIVATE) از LR_SHARED استفاده می‌کنند
    final lrSharedCount =
        'LR_CREATEDIBSECTION | LR_SHARED'.allMatches(src).length;
    expect(lrSharedCount, greaterThanOrEqualTo(2),
        reason: 'مسیر Create و مسیر WM_ACTIVATE هر دو Handle مشترک می‌گیرند');
    expect(src, isNot(contains('DestroyIcon(')),
        reason: 'فراخوانی DestroyIcon ممنوع — Handle مشترک هرگز آزاد نمی‌شود');
    expect(src, contains('LR_DEFAULTSIZE'),
        reason: 'فالبک اندازه صفر حفظ شده است');
  });

  test('PKG-P5 — Version Information بدون نمونه com.example', () {
    final src = File('$runnerDir/Runner.rc').readAsStringSync();
    expect(src, isNot(contains('"com.example"')),
        reason: 'مقادیر نمونه پاک شده‌اند');
    expect(src, contains('VALUE "CompanyName", "J.S.H"'));
    expect(src, contains('VALUE "ProductName", "J.S.H Service Dashboard"'));
    expect(src, contains('VALUE "LegalCopyright", "Copyright (C) 2026 J.S.H'));
    expect(src, contains('VALUE "FileDescription", "J.S.H Service Dashboard"'));
    expect(src, contains('VALUE "InternalName", "jsh_service_dashboard"'));
  });

  test('PKG-P5 — نصب‌کننده: ICO واقعی + آیکن شورتکات + نسخه هم‌گام', () {
    final iss = File('../../installer/jsh_dashboard.iss').readAsStringSync();
    expect(iss, contains('SetupIconFile'), reason: 'ICO واقعی در نصب‌کننده');
    expect(iss, contains('app_icon.ico'), reason: 'فایل ICO پروژه');
    expect(iss, contains('UninstallDisplayIcon'));
    // نسخه نصب‌کننده با pubspec هم‌گام (قانون ۲۲ — گارد version_sync هم دارد)
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final ver =
        RegExp(r'version:\s*(\d+\.\d+\.\d+)').firstMatch(pubspec)!.group(1)!;
    expect(iss, contains('#define MyAppVersion "$ver"'),
        reason: 'نسخه نصب‌کننده == نسخه pubspec');
  });
}
