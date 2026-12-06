# گزارش امنیت — Commercial 3.0 (فاز ۱ و ۳ و ۸)
## اعمال‌شده
| کنترل | وضعیت | تست |
|---|---|---|
| قفل ورود پایدار (DB) | ✅ | v3_phase1_security |
| مقایسه زمان‌ثابت رمز | ✅ | همان |
| زنجیره هش audit_log + verifyChain | ✅ | همان |
| ServiceGuard عملیات حساس | ✅ | همان |
| SafePath/FileGuard ضد Zip Slip | ✅ | همان |
| مانیفست هش آینه بک‌آپ | ✅ | همان |
| تغییر رمز اجباری admin | ✅ | همان |
| کانال امن موبایل X25519+AES-GCM+ضد Replay | ✅ | v3_phase3_secure_link (HTTP واقعی) |
| Rate limit/سقف حجم/Schema/ابطال | ✅ | همان |
| رمز دوم عملیات حساس (advanced+) | ✅ | v3_phase8_commercial |
| لایسنس Ed25519 با کلید عمومی در مشتری | ✅ | license_v2_test + v3_phase2_license |
## باقی‌مانده صادقانه
- رمزنگاری در حالت سکون دیتابیس (SQLCipher/DPAPI): تصمیم‌گرفته‌نشده نهایی — نیازمند اثبات بیلد CI (فاز ۷ پایه ریخته شد: DB_POLICY).
- تست نفوذ واقعی دستگاه انجام نشده؛ همه گاردها تست نرم‌افزاری هستند.
- امنیت باینری Release (obfuscation) در CI فعال نیست — گزینه flutter build --obfuscate برای دور بعد پیشنهاد می‌شود.

