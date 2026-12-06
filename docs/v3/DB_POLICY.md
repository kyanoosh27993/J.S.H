# سیاست دیتابیس — Commercial 3.0
- موتور: SQLite (sqflite_common_ffi) — FK روشن، تراکنش اتمیک برای عملیات مالی.
- مهاجرت: الگوی «بررسی وجود ستون/جدول + ALTER» idempotent بدون version bump؛ هر تغییر با گارد تست (حسابرسی v2.5.2 الگوی مرجع است).
- ایندکس‌های داغ (فاز ۷): invoices(kind,issued_at) — inventory_moves(date,kind) — account_ops(date,kind) — audit_log(created_at) — sales_returns(date,status) — purchase_invoices(date,status)؛ EXPLAIN در تست قفل شده.
- رمزنگاری سکون: تصمیم نهایی نیازمند اثبات بیلد CI؛ گزینه‌ها: SQLCipher (نیازمند بیلد بومی) یا رمزنگاری فایل + کلید DPAPI/Keystore. تا آن زمان: بک‌آپ با مانیفست هش، رمز دوم عملیات حساس، زنجیره audit.
- پاک‌سازی FK-امن فرزند→والد؛ حذف فیزیکی ممنوع — ابطال.

