# چک‌لیست ریلیز
1. رگرسیون کامل سبز (flutter test --exclude-tags=golden) و analyze بدون خطا.
2. سه نقطه نسخه برابر (VERSION_ALIGNMENT).
3. کامیت نهایی → مرج develop-v3 به main → push main.
4. تگ v* → push تگ → CI: تست + بیلد exe/APK/installer → Release گیت‌هاب.
5. سبز بودن CI ریلیز و وجود فایل‌ها در Release — راستی‌آزمایی با API.
6. مولد لایسنس در Release نیست (فاز ۲) — ابزار صدور فقط نزد سازنده.
7. «همراهِ سورس» قبل از تگ بروز باشد: STATE + CHANGELOG + گراف معماری + WIRING_MATRIX + VERSION_ALIGNMENT (قانون ۲۱).
8. پیوست سورس کامل زیپ‌شده `JSH-source-vX.Y.Z.zip` به ریلیز — از v3.3.0 خودکار در CI (قدم «بسته‌بندی سورس» در build-windows)؛ راستی‌آزمایی با API.
9. همه کامیت‌های محلی push شده باشند — تگِ روی مخزنی که از محلی عقب است ممنوع (خطای جلسه ۱۴۰۵/۰۹/۱۴: تگ v3.3.0 بدون پوش main).

