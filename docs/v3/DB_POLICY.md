# سیاست دیتابیس — Commercial 3.0
- موتور: SQLite (sqflite_common_ffi) — FK روشن، تراکنش اتمیک برای عملیات مالی.
- مهاجرت: الگوی «بررسی وجود ستون/جدول + ALTER» idempotent بدون version bump؛ هر تغییر با گارد تست (حسابرسی v2.5.2 الگوی مرجع است).
- ایندکس‌های داغ (فاز ۷): invoices(kind,issued_at) — inventory_moves(date,kind) — account_ops(date,kind) — audit_log(created_at) — sales_returns(date,status) — purchase_invoices(date,status)؛ EXPLAIN در تست قفل شده.
- رمزنگاری سکون بک‌آپ: پیاده‌سازی شد (فاز ۷ PKG-P7) — فایل بک‌آپ دستی با رمز انتخابی کاربر در AES-256-GCM (کلید از PBKDF2-HMAC-SHA256 با ۱۵۰ هزار دور) در کانتینر JSHENC1؛ بازیابی با تشخیص خودکار مهر و رمز اجباری؛ گارد ۷ تستی روی SQLite واقعی. بک‌آپ خودکار بدون رمز می‌ماند (کاربر حاضر نیست). اتچمنت‌ها جدا هستند (آینه).
- رمزنگاری سکون فایل بانک فعال: همچنان نیازمند اثبات بیلد CI (SQLCipher بومی) یا کلید DPAPI/Keystore — Needs-runtime؛ تا آن زمان بک‌آپ رمزدار + رمز دوم عملیات حساس + زنجیره audit پوشش می‌دهد.
- پاک‌سازی FK-امن فرزند→والد؛ حذف فیزیکی ممنوع — ابطال.

