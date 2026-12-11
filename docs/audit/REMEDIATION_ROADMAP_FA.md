# نقشهٔ اصلاحات پس از ممیزی (R1..R5) — اولویت‌دار
- R1 مالی (قبل از هر عرضه): FIN-003 پست مالی pushRows موبایل درون تراکنش (فاکتور final → دفتر؛ payments → مانده صندوق/بانک) + FIN-004 بازگردانی اثر در restore یا مسدودسازی + FIN-005/006/007 کوچک‌ها
- R2 امنیت/سرویس: SEC-001 سیم‌کشی UI رمز بک‌آپ (دیالوگ رمز در db_manager + گذر به manualBackup/restoreBackup) + SEC-002 گارد مانیفست + SEC-003 گیت صفحه Wi-Fi + SEC-004 بازبذر PBKDF2 سازنده + DB-006 GC استارتاپی فایل‌های dec_tmp
- R3 چاپ: PRN-003 kill isolate با Isolate.spawn + PRN-004 span سلول‌ها + PRN-005 کدپیج UI + bidi + PRN-002 بنر fallback + PERF-002 ایندکس‌های ref + PERF-003 batch
- R4 مستندات/حقوقی: DOC-002 بخش بک‌آپ رمزدار در USER_MANUAL + DOC-005 EULA/حریم خصوصی/INSTALL_GUIDE + DOC-003 متن فارسی + DOC-004 قید README
- R5 runtime: نصب/ارتقا ویندوز، چاپ واقعی، پرینتر حرارتی، دوربین/اسکن اندروید — با شواهد صفحه‌نمایش → بازممیزی نقاط تغییر → حکم مجدد
