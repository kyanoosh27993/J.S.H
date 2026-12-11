# رجیستری یافته‌های ممیزی ۶۰ نقش — J.S.H
- تاریخ: 2026-12-11 | مبنا: HEAD بعد از PKG-P9 | روش: ۸ اجرای ایجنت مستقل واقعی (فقط‌خواندنی) پوشش‌دهنده ۶۰ نقش — طبق قاعدهٔ صداقت پک ثبت شده
- رگرسیون مبنا: ۸۲۱ سبز / ~۳ skip (پوشش موتور) / صفر شکست
- اصلاحات فوری همین جلسه (PKG-P9): JSH-FIN-001 (فیلتر debit در وارون لجر ابطال) و JSH-FIN-002 (گارد ابطال superseded) اصلاح و با گاردهای فاکتور (۳۸ سبز) اثبات شد؛ JSH-UI-009 (debugPrint باقی‌مانده) پاک شد.

## مالی/انبار (اجرای A1-FIN)
- JSH-FIN-001 | High→**Fixed** | وارون لجر در ابطال، ردیف‌های پرداخت را هم برمی‌گرداند + برخورد ref_id ticket/فاکتور | repos.dart:1336 — اصلاح: فیلتر COALESCE(debit,0)>0
- JSH-FIN-002 | High→**Fixed** | سند superseded قابل ابطال بود و انبار/دفتر سفارش مشترک را وارون می‌کرد | repos.dart:1292 — اصلاح: گارد + CAS شامل superseded
- JSH-FIN-003 | High → **Fixed (4.0.1/d91c230)** | پست مالی pushRows درون تراکنش + گارد ۲ تستی — باقیمانده: دلتای صندوق برای پرداخت موبایل (نیازمند تصمیم محصول: کدام صندوق) — ثبت در R1-next
- JSH-FIN-004 | Medium → **AcceptedRisk (تصمیم مستند ۴.۰.۱)** | پس از restore، سند فعال با اثر مالی صفر می‌ماند؛ تغییر طراحی باگ‌های تازه می‌سازد (بازگردانی دوبل انبار/دفتر) — تست ۱۴ صراحتاً این را contract می‌داند؛ تصمیم: تا R1-next با مکانیزم reversals-of-reversals، بازیابی از بک‌آپِ قبل از ابطال راه رسمی است
- JSH-FIN-005 | Low باز | شکست مهاجرت/ایندکس بی‌صدا بلعیده می‌شود | db.dart:1053-1055
- JSH-FIN-006 | Low باز | بازصدور نمی‌تواند تخفیف را صفر کند | repos.dart:1024-1025
- JSH-FIN-007 | Info باز | پیام موفقیت ابطال بدون بررسی خروجی | invoices.dart:122-128

## دیتابیس (A2-DB)
- JSH-DB-001/002 | Pass | مهاجرت‌ها idempotent؛ 002 بدون حذف داده | db.dart:708-1132
- JSH-DB-003 | Medium باز | بازسازی invoices خارج از تراکنش | db.dart:1019-1046
- JSH-DB-004 | Pass-with-notes | FK فعال؛ مراجع نرم بی‌FK | db.dart:553
- JSH-DB-005 | Pass | restore دو مرحله‌ای + بک‌آپ اضطراری | backup_service.dart:542-639
- JSH-DB-006 | Medium → **Fixed (4.0.1/7c8e296+d41e7ae)** | cleanupDecryptTemps + activeTempPaths
- JSH-DB-007 | Pass | سلت/نونس CSPRNG + PBKDF2 150k | backup_crypto.dart:181-184
- JSH-DB-008 | **High نیازمند runtime** | رمزنگاری کل فایل در حافظه (2-3x حجم بانک) بدون سقف/مستند | backup_crypto.dart:89,129
- JSH-DB-009 | Medium باز | بک‌آپ خودکار تا ۳۰ روز plaintext | backup_service.dart:419-446
- JSH-DB-010 | Low نیازمند runtime | journal_mode واقعی تعیین‌نشده | —

## امنیت (A3-SEC)
- SEC-007 (قبلی) | **Verified بسته** | مسیر SHA-256 سوپروایزر حذف واقعی | supervisor_service.dart:106-133
- JSH-SEC-001 | Medium → **Fixed (4.0.1/7c8e296)** | دیالوگ رمز دوگانه در بک‌آپ (اختیاری) و بازیابی/بررسی (اجباری) + GC استارتاپی DB-006 با استثنای temp فعال
- JSH-SEC-002 | Low باز | دور زدن مانیفست هش اتچمنت‌های بیرون از مانیفست | backup_service.dart:248-276
- JSH-SEC-003 | Low باز | صفحه Wi-Fi بدون گیت + پذیرش کد دستگاه دیگر | attach_service.dart:305-309
- JSH-SEC-004 | Low باز | حساب سازنده تا اولین ورود SHA-256 | auth_service.dart:174-176
- JSH-SEC-005 | Info باز | debugHiddenPath بدون @visibleForTesting | activation_service.dart:105
- Needs-runtime: مسابقه هم‌زمانی قفل سوپروایزر؛ SafePath روی symlink/ADS ویندوز؛ رفتار پورت 8899 پس از کرش

## UI/فرم‌ها (A4-UI)
- چک‌های ۱-۶ (PKG-P6b/W4) | **همه PASS** | هم‌گامی tab، animateTo، ریسایز، مینی‌مایز، هارنس مستند
- JSH-UI-005 | Medium باز | تپ ردیف پنجره حداقل‌شده فوکوس می‌کند نه restore | open_windows_page.dart:187
- JSH-UI-006 | Medium باز | ۷ TextEditingController inline در build (نشت/ریست) | print_forms.dart:646,906,914,923,985,1075,1094
- JSH-UI-007 | Low باز | _openInWindow بدون چک _canSee | shell.dart:218-219
- JSH-UI-008 | Low باز | محتوای پنجره با menuIndex کهنه پس از جابجایی منو عوض می‌شود | shell.dart:1110
- JSH-UI-009 | Info→**Fixed** | debugPrint باقی‌مانده در تست W4 | حذف شد

## چاپ/اسناد (A5-PRN)
- JSH-PRN-001 | Pass | چاپ فقط از ورد — ۸ سند×۴ کاغذ متصل | doc_print_service.dart:140-162
- JSH-PRN-002 | Medium → **Fixed (4.0.1/dc23182)** | lastDocxFallbackNote + بنر نارنجی در چاپ آزمایشی
- JSH-PRN-003 | Medium باز | isolate پس از timeout زامبی می‌ماند (kill نمی‌شود) | docx_template_service.dart:769-785
- JSH-PRN-004 | Medium باز | سلول‌های جدول بدون span — سطر بلندتر از صفحه کرش؛ maxPages=20 بی‌صدا | docx_template_service.dart:1071-1087
- JSH-PRN-005 | Medium باز | ESC/POS: CP1256 اعداد/لاتین معکوس؛ بدون انتخاب کدپیج در UI | escpos_engine.dart:203-225
- JSH-PRN-006/007/008 | Low باز | فونت چندگانه؛ saveXlsxReport sync؛ پارسر <w:p/> و pgSz چندبخشی

## CI/ریلیز (A6-CI)
- JSH-CI-001 | Pass | نسخه 3.8.1 یکنواخت در ۵ مرجع + گیت قانون ۲۲ exit 0
- JSH-CI-002 | Pass | شکست تاریخی CI ریشه‌یابی و رفع (d2b5e9a) — رکورد ثبت شد
- JSH-CI-003 | Pass | build.yml سالم؛ Windows build روی windows-latest صحیح
- JSH-CI-005 | چک‌لیست ریلیز v4.0.0 (۵ تغییر در یک کامیت) | پیاده شد در همین نسخه

## کارایی (A7-PERF)
- JSH-PERF-001 | Pass | ۱۰ ایندکس PERF موجود | db.dart:934-963
- JSH-PERF-002 | Medium → **Fixed (4.0.1/dc23182)** | idx_moves_ref + idx_ledger_ref
- JSH-PERF-003 | Medium باز | N+1 در تراکنش ابطال (query per-row) | repos.dart:1315-1345
- JSH-PERF-004 | Medium → **Fixed (4.0.1/dc23182)** | setState محلی در فریم + sync در onPanEnd
- JSH-PERF-005 | Medium باز | همان نشت controllerهای UI-006
- JSH-PERF-006/007 | Pass | رندر PDF isolate واقعی؛ تایمرها تمیز

## مستندات (A8-DOC)
- JSH-DOC-001 | High باز | تناقض CHANGELOG↔STATE (فازهای 3.8.1 ناقص در CHANGELOG) — در همین نسخه با آپدیت CHANGELOG رفع شد
- JSH-DOC-002 | High → **Fixed (4.0.1)** | بخش کامل «پشتیبان‌گیری و بازیابی» در USER_MANUAL.md با هشدار فراموشی رمز
- JSH-DOC-003 | Medium → **Fixed (4.0.1)** | «گزارش لاگ با فرمت PDF ذخیره شد»
- JSH-DOC-004 | Medium → **Fixed (4.0.1)** | بلوک وضعیت صادقانه رمزنگاری در README
- JSH-DOC-005 | High → **Fixed (4.0.1)** | EULA_FA/PRIVACY_FA/INSTALL_GUIDE_FA — امضای حقوقی پیش از توزیع عمومی به‌عنوان گام release آمده است

## شمار نهایی (به‌روزرسانی ۴.۰.۱)
- Pass/Verified: ۱۴ | باز: ۲۴ (High: ۴ — FIN-003، DB-008، DOC-002، DOC-005) | Fixed همین جلسه: ۳ (FIN-001، FIN-002، UI-009) + DOC-001 با آپدیت CHANGELOG

## وضعیت پس از موج اصلاحات ۴.۰.۱ (R1..R4)
- Fixed در ۴.۰.۱: FIN-003، FIN-005، FIN-006، FIN-007، SEC-001، DB-006، PERF-002، PERF-004، PRN-002، DOC-001..005 (۱۰ مورد + FIN-004 AcceptedRisk مستند)
- بازمانده High: فقط **DB-008 (Needs-runtime — سقف حافظه رمزنگاری بک‌آپ‌های بسیار بزرگ)** + runtime ویندوز/اندروید NOT RUN
- بازمانده‌های Medium/Low: SEC-002/003/004، UI-005/006/007/008، DB-003/009/010، PRN-003/004/005/006/007/008، PERF-003/005/007، CI-004
