# AUDIT — خط مبنا J.S.H Commercial 3.0 (فاز صفر)

> تاریخ ثبت: ۱۴۰۵/۰۹/۱۲ — شاخه پایه: `main` (v2.5.1 + حسابرسی عمیق v2.5.2-prep)
> شاخه توسعه: `develop-v3` — بک‌آپ پایه: `/home/z/my-project/backup/jsh-3.0-base.bundle`
> هدف برنامه: ارتقای J.S.H 2.5.1 → J.S.H Commercial 3.0 و سپس 3.1.0 مطابق دو پرامپت اصلی صاحب پروژه

## ۱. مشخصات پایه

| مورد | مقدار واقعی |
|---|---|
| نسخه فعلی | 2.5.1 (همگام در pubspec.yaml / installer/jsh_dashboard.iss / lib/core/constants.dart — گارد version_sync) |
| Flutter (CI) | 3.35.0 — `.github/workflows/build.yml` خط ۱۴۵/۱۸۷ |
| Dart SDK constraint | `>=3.4.0 <4.0.0` |
| پلتفرم‌ها | Windows Desktop + Android (ویندوز اکتیو در CI؛ اندروید APK در Release) |
| تعداد فایل dart در lib | ۱۱۹ |
| تعداد فایل تست | ۶۳ (apps/dashboard/test) |
| سرویس‌ها | ۳۳ فایل service + ۱۰ ریپو/دیتادسترسی |
| صفحات | ۲۳ صفحه مستقل + شل اصلی |
| ماژول‌ها (features) | ۱۷ ماژول: accounting, activation, activity, assistant, attachments, board, calendar, cashbox, customers, dbmanager, home, intake, invoices, mobile_link, onboarding, orders, reminders, reports, settings, shell, support, tickets, users, warranty |
| جداول دیتابیس | ۳۸ جدول (SQLite — sqflite_common_ffi روی ویندوز، sqflite روی اندروید) |
| CI | هر پوش main → analyze+test؛ هر تگ v* → بیلد exe+APK+مولدها → Release |

## ۲. نتیجه اجرای خط مبنا

- `flutter pub get` — سبز
- `flutter analyze --no-fatal-infos` — نتیجه در TEST_BASELINE.md ثبت می‌شود
- `flutter test` (رگرسیون کامل) — نتیجه در TEST_BASELINE.md ثبت می‌شود
- بیلد ویندوز/اندروید واقعی فقط در CI ممکن است (سندباکس بدون SDK ویندوز/اندروید) — محدودیت ثبت‌شده، تلاش تکراری نمی‌شود؛ مرجع بیلد = CI گیت‌هاب

## ۳. یافته‌های پیش از اصلاح (ورودی فازهای بعد)

| # | یافته | محل | شدت | فاز رفع |
|---|---|---|---|---|
| F-0-1 | قفل ۵تلاش ورود فقط در حافظه است (`_lockedUntil` استاتیک) — ری‌استارت برنامه قفل را دور می‌زند | auth_service.dart:161-162 | بالا | فاز ۱ |
| F-0-2 | مقایسه هش PBKDF2 با `==` رشته‌ای است — مقایسه زمان‌ثابت ندارد | auth_service.dart:220 | متوسط | فاز ۱ |
| F-0-3 | ارتباط موبایل-ویندوز HTTP خام بدون TLS/انقضای توکن/Rate Limit | mobile_link_service.dart (bind anyIPv4:3000) | بالا | فاز ۳ |
| F-0-4 | سرور عکس پیوست HTTP خام روی ۸۸۹۹ | attach_service.dart:224 | متوسط | فاز ۳ |
| F-0-5 | لایسنس با HMAC-SHA256 و کلید مشتق‌شده در سورس مشتری — معیار پرامپت ۳.۰: امضای نامتقارن Ed25519 با کلید عمومی در مشتری | packages/activation_core/lib/activation_core.dart:57-142 | بالا (معماری) | فاز ۲ |
| F-0-6 | CI خط تحلیل را `|| true` می‌پوشاند — نقض معیار پرامپت ۳.۰ (بند CI) | build.yml:32,54 | متوسط | فاز ۹/۱۱ |
| F-0-7 | تم‌های فعلی: dark/light/creamGold/darkGlass — «Glass Light» و «Glass Black» استاندارد پرامپت کامل نیستند | theme_config.dart:13 | تخصیص‌محور | فاز ۶ |
| F-0-8 | دیتابیس بدون رمزنگاری (SQLite خام) — SQLCipher باید در فاز دیتابیس با بررسی سازگاری تصمیم‌گیری شود | db.dart | متوسط | فاز ۷ |
| F-0-9 | نسخه OpenDatabaseOptions=1 در حالی که مهاجرت‌ها با ALTER/بازسازی اجرا می‌شوند — نسخه‌بندی مهاجرت باید مستند و پایدار شود | db.dart:493 | متوسط | فاز ۷ |
| F-0-10 | `flutter analyze` در CI با `|| true` خروجی واقعی ندارد — خط مبنا باید محلی اندازه‌گیری شود | build.yml | اطلاع | فاز ۰ |

## ۴. محدودیت‌های سندباکس (شفاف و نهایی)

- اجرای GUI ویندوز/اندروید و بیلد بومی محلی: ممکن نیست — بیلد واقعی فقط CI گیت‌هاب.
- دستگاه واقعی (K-12/K-13/K-14): در اختیار صاحب پروژه است — تست‌های محلی = flutter test با دیتابیس واقعی sqlite ffi.
- گواهی امضای انتشار ویندوز: در اختیار صاحب پروژه — امضای دیجیتال ناشر فقط در صورت فراهم بودن گواهی (پرامپت بند ۱۵).
- هرگز اجرای آزمایش‌نشده ادعا نمی‌شود؛ وضعیت هر قابلیت: PASS / FAIL / PARTIAL / NOT TESTED.

## ۵. ترتیب فازها

نقشه ۱۵ فاز (۰ تا ۱۴) در پیام فازبندی صاحب پروژه ثبت و در STATE.md مخزن تثبیت شد؛ این سند خط مبناست و در پایان هر فاز با نتیجه واقعی به‌روز می‌شود.
