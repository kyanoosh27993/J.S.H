# AUDIT — ثبت مسئله‌ها (ISSUE REGISTER — زنده؛ با هر فاز به‌روز می‌شود)

> شناسه: F-<فاز>-<شماره> — شدت: بحرانی/بالا/متوسط/کم — وضعیت: OPEN/IN-PROGRESS/FIXED/ACCEPTED-RISK

## فاز ۰ (خط مبنا)

| شناسه | مسئله | محل | شدت | وضعیت | فاز رفع |
|---|---|---|---|---|---|
| F-0-1 | قفل ۵تلاش ورود فقط حافظه‌ای — ری‌استارت دور می‌زند | auth_service.dart | بالا | FIXED — قفل پایدار در DB (users.locked_until/failed_attempts) + تست | ۱ ✅ |
| F-0-2 | مقایسه هش بدون زمان‌ثابت | auth_service.dart | متوسط | FIXED — fixedTimeEquals در verifyHash/verifyStrongHash/سوپروایزر + تست | ۱ ✅ |
| F-0-3 | سینک موبایل HTTP خام بدون TLS/انقضا/RateLimit | mobile_link_service.dart | بالا | OPEN | ۳ |
| F-0-4 | سرور عکس HTTP خام ۸۸۹۹ | attach_service.dart:224 | متوسط | OPEN | ۳ |
| F-0-5 | لایسنس HMAC با کلید در سورس مشتری | activation_core.dart:57 | بالا | OPEN | ۲ |
| F-0-6 | CI analyze با `|| true` | build.yml:32,54 | متوسط | OPEN | ۹ |
| F-0-7 | تم Glass Light و Glass Black استاندارد ناقص | theme_config.dart | تخصیص‌محور | OPEN | ۶ |
| F-0-8 | دیتابیس بدون رمزنگاری | db.dart | متوسط | OPEN | ۷ |
| F-0-9 | مهاجرت دیتابیس بدون نسخه‌بندی شفاف | db.dart:493 | متوسط | OPEN | ۷ |
| F-0-10 | بک‌آپ zip بدون رمز + Zip Slip نیازمند گارد | backup_service.dart | متوسط | PARTIAL — SafePath+پسوند+مانیفست هش برای آینه اتچمنتها (FIXED)؛ تصمیم رمزگذاری خود فایل DB بک‌آپ → فاز ۷ | ۱ ✅ |

## روش ثبت

- هر فاز جدید یافته‌ها را با همین قالب اضافه می‌کند؛ رفع‌شده‌ها FIXED با اشاره کامیت.
- هیچ یافته‌ای بدون شناسه و شدت بسته نمی‌شود؛ هیچ رفعی بدون تست گارد پذیرفته نمی‌شود.
