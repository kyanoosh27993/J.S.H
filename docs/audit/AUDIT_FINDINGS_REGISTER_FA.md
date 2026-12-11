# رجیستری یافته‌های ممیزی ۶۰ نقش — J.S.H
- تاریخ: 2026-12-11 | مبنا: HEAD بعد از PKG-P9 | روش: ۸ اجرای ایجنت مستقل واقعی (فقط‌خواندنی) پوشش‌دهنده ۶۰ نقش — طبق قاعدهٔ صداقت پک ثبت شده
- رگرسیون مبنا: ۸۲۱ سبز / ~۳ skip (پوشش موتور) / صفر شکست
- اصلاحات فوری همین جلسه (PKG-P9): JSH-FIN-001 (فیلتر debit در وارون لجر ابطال) و JSH-FIN-002 (گارد ابطال superseded) اصلاح و با گاردهای فاکتور (۳۸ سبز) اثبات شد؛ JSH-UI-009 (debugPrint باقی‌مانده) پاک شد.

## مالی/انبار (اجرای A1-FIN)
- JSH-FIN-001 | High→**Fixed** | وارون لجر در ابطال، ردیف‌های پرداخت را هم برمی‌گرداند + برخورد ref_id ticket/فاکتور | repos.dart:1336 — اصلاح: فیلتر COALESCE(debit,0)>0
- JSH-FIN-002 | High→**Fixed** | سند superseded قابل ابطال بود و انبار/دفتر سفارش مشترک را وارون می‌کرد | repos.dart:1292 — اصلاح: گارد + CAS شامل superseded
- JSH-FIN-003 | High → **Fixed (4.0.1/d91c230 + تکمیل 4.1.0)** | پست مالی pushRows درون تراکنش + گارد ۲ تستی؛ باقیمانده دلتای صندوق پرداخت موبایل → **Fixed در 4.1.0** با تصمیم محصول مستند (حساب پیش‌فرض همان نوع/dest گوشی) + گارد ۵ تستی
- JSH-FIN-004 | Medium → **AcceptedRisk (تصمیم مستند ۴.۰.۱)** | پس از restore، سند فعال با اثر مالی صفر می‌ماند؛ تغییر طراحی باگ‌های تازه می‌سازد (بازگردانی دوبل انبار/دفتر) — تست ۱۴ صراحتاً این را contract می‌داند؛ تصمیم: تا R1-next با مکانیزم reversals-of-reversals، بازیابی از بک‌آپِ قبل از ابطال راه رسمی است
- JSH-FIN-005 | Low → **Fixed (4.0.3/R8)** | شکست بازسازی legacy/ایندکس: trace + audit_log (الگوی R1)
- JSH-FIN-006 | Low → **AlreadyFixed (بازبینی R8)** | دیالوگ خالی→۰، updateFinancials با int اجباری و شاخهٔ به‌روزرسانی issue صفر صریح را می‌پذیرد — مسیر صفر شدن باز است
- JSH-FIN-007 | Info → **AlreadyFixed (بازبینی 4.1.0)** | رفع در 4.0.1 انجام شده بود — نتیجه ابطال بررسی و پیام شرطی (invoices.dart — R1-FIN-007)

## دیتابیس (A2-DB)
- JSH-DB-001/002 | Pass | مهاجرت‌ها idempotent؛ 002 بدون حذف داده | db.dart:708-1132
- JSH-DB-003 | Medium → **Fixed (4.0.2/be3d43a)** | بازسازی داخل db.transaction
- JSH-DB-004 | Pass-with-notes | FK فعال؛ مراجع نرم بی‌FK | db.dart:553
- JSH-DB-005 | Pass | restore دو مرحله‌ای + بک‌آپ اضطراری | backup_service.dart:542-639
- JSH-DB-006 | Medium → **Fixed (4.0.1/7c8e296+d41e7ae)** | cleanupDecryptTemps + activeTempPaths
- JSH-DB-007 | Pass | سلت/نونس CSPRNG + PBKDF2 150k | backup_crypto.dart:181-184
- JSH-DB-008 | **High → Fixed (4.1.0)** | رمزنگاری قطعه‌ای جریانی AEAD (JSHENC2/JSHMACH2) — حافظه ثابت O(قطعه)، نونس یکتا/قطعه، AAD سرآیند+شماره، بازبینی کامل خروجی + جایگزینی اتمیک + سازگاری قدیمی؛ گارد ۱۷ تستی؛ راستی‌آزمایی چند گیگابایت روی دستگاه واقعی = RT-B-1 (پروتکل آماده)
- JSH-DB-009 | Medium → **Fixed (4.0.2/be3d43a؛ قالب ماشینی از 4.1.0 قطعه‌ای JSHMACH2)** | کلید ماشینی (AES-256-GCM، chmod 600)؛ بازیابی/بررسی شفاف؛ توثیق صادقانه در README
- JSH-DB-010 | Low → **Needs-runtime (پروتکل آماده)** | دستورالعمل تست دستی + معیار قبولی: `docs/testing/RUNTIME_ACCEPTANCE_FA.md`

## امنیت (A3-SEC)
- SEC-007 (قبلی) | **Verified بسته** | مسیر SHA-256 سوپروایزر حذف واقعی | supervisor_service.dart:106-133
- JSH-SEC-001 | Medium → **Fixed (4.0.1/7c8e296)** | دیالوگ رمز دوگانه در بک‌آپ (اختیاری) و بازیابی/بررسی (اجباری) + GC استارتاپی DB-006 با استثنای temp فعال
- JSH-SEC-002 | Low → **Fixed (4.0.2/a5b13f2)** | فایل بیرون مانیفست هرگز بازیابی نمیشود + audit skip
- JSH-SEC-003 | Low → **Fixed (4.0.2/a5b13f2)** | deviceId واقعی در گیت لایسنس (fail-soft) + فرم فقط در نشت فعال
- JSH-SEC-004 | Low → **FalsePositive (کهنه)** | مهاجرت شفاف هش قدیمی→PBKDF2 پس از ورود موفق از v2.5.1 موجود است (auth_service.dart:617+)
- JSH-SEC-005 | Info → **Fixed (4.1.0)** | debugHiddenPath با @visibleForTesting
- Needs-runtime: مسابقه هم‌زمانی قفل سوپروایزر؛ SafePath روی symlink/ADS ویندوز؛ رفتار پورت 8899 پس از کرش

## UI/فرم‌ها (A4-UI)
- چک‌های ۱-۶ (PKG-P6b/W4) | **همه PASS** | هم‌گامی tab، animateTo، ریسایز، مینی‌مایز، هارنس مستند
- JSH-UI-005 | Medium → **Fixed (4.0.2/a5b13f2)** | تپ → restore واقعی (متد موجود سرویس)
- JSH-UI-006 | Medium → **Fixed (4.0.2/a5b13f2)** | کش _fieldCtrls با dispose و sync سالم
- JSH-UI-007 | Low → **Fixed (4.0.3/R8)** | گیت RBAC داخل خود بازکردن پنجره (میان‌بر هم دور نمی‌زند)
- JSH-UI-008 | Low → **Fixed (4.0.3/R8)** | حل صفحه با برچسب پنجره؛ ایندکس فقط fallback
- JSH-UI-009 | Info→**Fixed** | debugPrint باقی‌مانده در تست W4 | حذف شد

## چاپ/اسناد (A5-PRN)
- JSH-PRN-001 | Pass | چاپ فقط از ورد — ۸ سند×۴ کاغذ متصل | doc_print_service.dart:140-162
- JSH-PRN-002 | Medium → **Fixed (4.0.1/dc23182)** | lastDocxFallbackNote + بنر نارنجی در چاپ آزمایشی
- JSH-PRN-003 | Medium → **Fixed (4.0.2/705d457)** | spawn دستی + kill فوری در timeout (Isolate.run → ReceivePort)
- JSH-PRN-004 | Medium → **Fixed (4.0.2/705d457)** | fallback متن ساده برای جدول بلند + سرریز ۲۰ صفحه با پیام و lastPrintNotice
- JSH-PRN-005 | Medium → **Fixed (4.0.2/705d457)** | ران‌بندی LTR (فقط ران فارسی معکوس؛ ارقام/لاتین سالم) + گارد ۳ تستی؛ انتخابگر کدپیج UI به R-next
- JSH-PRN-007/008 | Low → **Fixed (4.0.3/R8)** | zip اکسل در isolate + پارسر: w:p خودبسته حفظ و آخرین pgSz (رفتار Word) — گارد ۳ تستی
- JSH-PRN-006 | Low باز (معوق) | فونت چندگانه = ویژگی جدید چند-ران؛ برای موج ویژگی، نه موج اصلاح

## CI/ریلیز (A6-CI)
- JSH-CI-001 | Pass | نسخه 3.8.1 یکنواخت در ۵ مرجع + گیت قانون ۲۲ exit 0
- JSH-CI-002 | Pass | شکست تاریخی CI ریشه‌یابی و رفع (d2b5e9a) — رکورد ثبت شد
- JSH-CI-003 | Pass | build.yml سالم؛ Windows build روی windows-latest صحیح
- JSH-CI-005 | چک‌لیست ریلیز v4.0.0 (۵ تغییر در یک کامیت) | پیاده شد در همین نسخه

## کارایی (A7-PERF)
- JSH-PERF-001 | Pass | ۱۰ ایندکس PERF موجود | db.dart:934-963
- JSH-PERF-002 | Medium → **Fixed (4.0.1/dc23182)** | idx_moves_ref + idx_ledger_ref
- JSH-PERF-003 | Medium → **Fixed (4.0.2/be3d43a)** | IN دسته‌ای ۵۰۰تایی برای کلیدهای وارون
- JSH-PERF-004 | Medium → **Fixed (4.0.1/dc23182)** | setState محلی در فریم + sync در onPanEnd
- JSH-PERF-005 | Medium → **Fixed (4.0.2/a5b13f2)** | همان رفع UI-006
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

## وضعیت پس از موج ۴.۰.۲ (R5..R7)
- Fixed در ۴.۰.۲: PRN-003/004/005، UI-005/006، PERF-005/003، SEC-002/003، DB-003/009 (۱۱ مورد) + SEC-004 FalsePositive مستند
- رگرسیون کامل نهایی ۴.۰.۲: **۸۲۸ سبز / صفر شکست** (+۵ گارد جدید: escpos×۳، ماشینی×۲)
- باقی‌مانده پس از R8: DB-008 (High-Needs-runtime) + DB-010 (Needs-runtime) + Runtime ویندوز/اندروید NOT RUN + PRN-006 (ویژگی فونت چندگانه — معوق به موج ویژگی) + انتخابگر کدپیج چاپ حرارتی (نیازمند تعیین سطح تنظیم — معوق به تصمیم محصول)

## وضعیت پس از موج ۴.۱.۰ (R9 — ۱۴۰۵/۰۹/۲۱)

- **JSH-DB-008 | High → Fixed (4.1.0)** — رمزنگاری/رمزگشایی قطعه‌ای AEAD جریانی (قالب جدید JSHENC2/JSHMACH2): حافظه ثابت O(قطعه ۱MB) مستقل از حجم بانک (پیش از این ۲..۳ برابر حجم کل فایل در RAM)، نونس یکتا per قطعه (پیشون تصادفی ۸ بایتی + شماره قطعه)، AAD هر قطعه = سرآیند کامل + شماره قطعه (ضد جابجایی/برش/الحاق)، اعتبارسنجی تعداد/ترتیب/طول قطعه‌ها و پایان دقیق فایل، بازبینی کامل خروجی (تأیید MAC همه قطعه‌ها) پیش از جایگزینی اتمیک، حذف امن فایل موقت (رونویسی صفر) در شکست، سازگاری کامل بک‌آپ‌های JSHENC1/JSHMACH1 قدیمی. گارد ۱۷ تستی `v4_1_0_backup_chunked_guard_test.dart` (فایل ۲۴MB با گارد حافظه ثابت largestBufferSeen، دست‌کاری قطعه/سرآیند، جابجایی قطعه، فایل ناقص، داده الحاقی، فایل خالی، مرز قطعه±۱، بک‌آپ قدیمی، شکست تزریقی وسط کار ×۲، درجا، سرویس کامل).
- **FIN-003 باقیمانده → Fixed (4.1.0)** — دلتای صندوق/بانک پرداخت موبایل با تصمیم محصول مستند: مقصد وجه = dest_kind/dest_id معتبر از خود ردیف گوشی، وگرنه حساب پیش‌فرض همان نوع (bank → نخستین حساب بانکی، بقیه → نخستین صندوق)؛ account_ops ایده‌مپوتنت با client_uuid + اتصال op_id به payments + ثبت مقصد تفکیک‌شده روی ردیف + ویرایش مبلغ گوشی = فقط دلتای تفاوت. گارد ۵ تستی `v4_1_0_mobile_cashbox_guard_test.dart`.
- **انتخابگر کدپیج چاپ حرارتی → Fixed (4.1.0)** — تصمیم محصول: تنظیم سراسری `thermal_codepage` (utf8|cp1256، پیش‌فرض utf8) + انتخابگر UI در دیالوگ «قالب و مقصد چاپ» فقط در مقصد حرارتی + اعمال در EscPosDocService. گارد ۴ تستی `v4_1_0_thermal_codepage_guard_test.dart`.
- **JSH-SEC-005 | Info → Fixed (4.1.0)** — debugHiddenPath با @visibleForTesting.
- **JSH-FIN-007 | Info → AlreadyFixed (بازبینی 4.1.0)** — رفع در 4.0.1 با کامنت R1-FIN-007 در invoices.dart موجود بود (نتیجه ابطال بررسی و پیام شرطی می‌شود)؛ رجیستری هم‌گام شد.
- **JSH-DB-010 | Low → Needs-runtime (آماده تست)** — پروتکل کامل تست دستی با معیار قبولی در `docs/testing/RUNTIME_ACCEPTANCE_FA.md` (RT-W/RT-B/RT-P/RT-A/RT-F).
- **فهرست باز نهایی (پس از R9):** فقط موارد نیازمند دستگاه/تصمیم موج ویژگی — ۱) Runtime ویندوز/اندروید NOT RUN (پروتکل RT آماده؛ اجرا با صاحب برنامه) ۲) راستی‌آزمایی runtime بک‌آپ چند گیگابایتی روی دستگاه واقعی (RT-B-1 — کد و گارد سبز است، شاهد دستگاهی مانده) ۳) PRN-006 فونت چندگانه (معوق به موج ویژگی، نه اصلاح).
- **هیچ High باز در سطح کد باقی نمانده** — گیت انتشار کامل فقط به شواهد runtime وابسته است.
