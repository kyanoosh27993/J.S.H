# AUDIT_35 — گزارش ممیزی بک‌آپ/بازیابی (v3.4.0)

## ۱) ساخت بک‌آپ امروز

**فرمت: فایل خام SQLite کامل** (نه JSON).
- ساخت: `BackupService._make()` — `backup_service.dart:248-273` — نام `JSH_backup_{manual|auto}_YYYYMMDD_HHMMSS.db` در `backupDir()`.
- مسیر: `backupDir()` ۲۳۰-۲۴۱ — settings کلید `backup_dir` (UI: db_manager_page.dart:528-567؛ `setBackupDir` ۲۴۳-۲۴۶)؛ پیش‌فرض `اسناد کاربر/JSH_backups`.
- موتور: `Db.backupTo()` `db.dart:874-893` — `VACUUM INTO` (اسنپ‌شات سازگار با اتصال باز)، فالبک `PRAGMA wal_checkpoint(TRUNCATE)`+کپی (۲۵۹-۲۶۹).
- **محتوا: همه جداول+اسکیما+settings+users+user_permissions+license_state+audit_log+sqlite_sequence** (فهرست `_countTables` ۷۸-۹۰ فقط گزارش شمارش).
- آینه پیوست‌ها: `mirrorAttachments()` ۲۷۸-۳۰۸ — کپی افزایشی به `attachments_mirror` + مانیفست sha256 `{'version':1,'files':{rel:sha256}}` (`_writeMirrorManifest` ۳۱۱-۳۲۵).
- بک‌آپ اتومات هنگام خروج: `AppLifecycleListener.onExitRequested` `app.dart:46-51` → `autoBackup()` و `cleanupAutoBackups(days:30)` (۳۳۷-۳۴۵، ۳۶۸-۳۸۱).
- فراخوان‌های دستی: db_manager_page.dart:58-72، shell.dart:599، assistant_service.dart:785، بک‌آپ اضطراری قبل پاک‌سازی db_manager_page.dart:319.
- **استمپ نسخه داخل فایل بک‌آپ: وجود ندارد** (نه نسخه برنامه نه اسکیما؛ فقط user_version=1 ضمنی sqflite — db.dart:491-494).
- تست مرجع: test/backup_restore_test.dart.

## ۲) بازیابی امروز

**UI:** `DbManagerPage._restore` (db_manager_page.dart:74-97) — دو دیالوگ تایید (`_confirm` ۲۶۳-۲۸۰)؛ از فایل دلخواه `_restoreFromFile` ۲۱۸-۲۴۸ — **تنها اعتبارسنجی: پسوند .db** (۲۲۱-۲۲۴).
**سرویس:** `BackupService.restoreBackup` ۳۹۱-۴۴۲:
1. `ServiceGuard.require('page.dbmanager')` (۳۹۳)
2. وجود فایل (۳۹۴-۳۹۵)
3. **تنها اعتبارسنجی پیش از import:** `verifyBackup()` ۹۴-۱۵۴ = کپی تمپ + `PRAGMA integrity_check` (ری‌تای ۱۰۶-۱۱۹) + شمارش `_countTables` + چک attachments_mirror؛ اگر integrity≠ok → استثنا و دست‌نخوردگی (۳۹۸-۴۰۱)
4. `Db.reset()` — بستن بانک جاری (db.dart:860-866)
5. تعویض فایل: بک‌آپ→`jsh_dashboard.db.restore_tmp`، حذف -wal/-shm، حذف بانک فعلی، rename (۴۰۲-۴۱۱)
6. بازگشایی → اجرای `kSchema` و `_migrate` روی بانک بازیابی‌شده + بذر مدیر و قالب گزارش (db.dart:506-510)
7. بازیابی پیوست‌ها با SafePath/پسوند/هش مانیفست: `_restoreAttachments` ۱۶۶-۲۱۳ (گاردها file_guard.dart:14-32)
8. `RestoreReport` (۴۱۸-۴۴۱)؛ دیالوگ گزارش+یادآوری ری‌استارت (db_manager_page.dart:100-184).

**سرنوشت DB فعلی:** جایگزینی کامل (حذف فیزیکی فایل قدیمی ۴۱۰). **هیچ بک‌آپ اضطراری قبل از بازیابی گرفته نمی‌شود** (برخلاف پاک‌سازی ۳۱۹).
**کاونترها بعد از restore:** سازگارند چون شماره‌گذاری «مشتق از داده» است (nextNumber از اسکن invoices repos.dart:716-737؛ nextCode COUNT repos.dart:163-173) و sqlite_sequence داخل فایل است.
**تراکنشی بودن:** تقریبا اتمیک (verify+tmp/rename) ولی پنجره ریسک بین حذف بانک و rename (۴۱۰-۴۱۱)؛ بازیابی پیوست‌ها فایل‌به‌فایل غیرتراکنشی (خطاها بی‌صدا skip ۲۰۲-۲۱۰)؛ **لایه staging وجود ندارد**.

## ۳) نسخه‌گذاری اسکیما

`PRAGMA user_version` از sqflite: `version:1` (db.dart:491-494) — **همیشه ۱، هیچ bump و هیچ onCreate/onUpgrade callback**. مهاجرت واقعی: `kSchema` کامل (db.dart:38-470 همه CREATE IF NOT EXISTS) + `_migrate` ایدمپوتنت (db.dart:572-851): ستون‌های متنی (۵۷۴-۶۰۹)، عددی/NULL (۶۳۰-۶۹۵)، client_uuid/synced (۶۱۱-۶۲۷)، امنیتی (۷۲۴-۷۵۴)، ایندکس‌ها (۷۵۶-۷۷۴)، dedup بذرها (۵۲۰-۵۶۹، فراخوان ۷۸۲-۷۹۵)، بک‌فیل invoices.kind='final' (۷۹۷-۸۰۲)، بازسازی جدول invoices حذف UNIQUE سراسری قدیمی (۸۰۴-۸۵۰). **نسخه اسکیمای منطقی فقط در کامنت‌ها** → برای تشخیص «بک‌آپ قدیمی» باید مکانیزم جدید ساخت.

## ۴) اعتبارسنجی فیلدهای الزامی موجود (مرجع لیست ناقص‌ها)

**پذیرش** (`intake.dart:153-168`): مدل دستگاه الزامی (۱۵۵)؛ عیب (۱۵۶)؛ مشتری موجود (۱۵۷)؛ نام مشتری جدید (۱۵۸)؛ کد ملی ۱۰ رقم/شناسه شرکت ۱۱ رقم — اختیاری ولی اگر پر شود معتبر (`isValidNationalId` utils.dart:132-136؛ خالی=قبول) (۱۵۹-۱۶۱)؛ اقرارنامه (۱۶۲).
**مشتریان:** فقط نام الزامی (customers.dart:185؛ لیبل ۱۶۸) — کد ملی/تلفن اختیاری → رکورد بدون national_id کاملاً محتمل بعد از restore قدیمی.
**ریپو برگشت‌ها** (repos_returns.dart): حداقل یک قلم (۷۶-۷۷)؛ دلیل برگشت فروش (۷۸-۸۰)؛ دلیل ابطال برگشت فروش (۲۹۴)؛ قلم+دلیل برگشت خرید (۵۲۱-۵۲۵)؛ دلیل ابطال برگشت خرید (۷۳۳).
**UI برگشت/ابطال:** return_forms.dart:462، ۸۴۱؛ invoices.dart:98؛ return_tabs.dart:103، ۳۲۳؛ board.dart:548؛ cashbox_page.dart:884.
**سایر:** کالا — نام الزامی (parts_page.dart:153-158)؛ قلم سفارش — شرح+مبلغ>۰ (ticket_detail.dart:296)؛ سربار خرید — عنوان+مبلغ (purchase_page.dart:187)؛ قلم خرید — نام+تعداد>۰ (۷۵۰)؛ حواله — نام، تعداد>۰، گیرنده (warehouse_reports_page.dart:757؛ ۵۹۵، ۵۲۳)؛ فروشنده — نام (definitions_page.dart:386)؛ آنبوردینگ — ایمیل (onboarding.dart:73).
**بلااستفاده:** `isValidIranianMobile` (utils.dart:125-129) هیچ‌جا enforce نمی‌شود؛ `SchemaValidator` (secure_link.dart:221-246) فقط payload موبایل.
**NOT NULL اسکیما:** customers.name (db.dart:45)؛ devices.model/customer_id (۵۵-۵۶)؛ tickets.code/customer_id/device_id/intake_date/due_date/status (۶۳-۷۷)؛ invoices.number/total/issued_at (۱۱۱-۱۱۶) و بقیه در kSchema.

## ۵) رفتار با بک‌آپ قدیمی‌تر

- **نمی‌شکند، silent-drop ندارد؛ merge ساختاری:** kSchema دوباره اجرا → جداول جدید ساخته؛ `_migrate` ستون‌های جدید ALTER+پیش‌فرض ''/NULL/0 (۶۹۶-۷۲۲، ۷۳۱-۷۵۴) + بک‌فیل (۷۹۷-۸۰۲).
- هر دو طرف version:1 → مسیر upgrade/downgrade فعال نمی‌شود (پوشش در backup_restore_test.dart:88-101). ریسک تئوریک user_version=0 بدون گارد.
- **جهت معکوس خطرناک:** بک‌آپ نسخه جدیدتر روی برنامه قدیمی‌تر — ستون‌های اضافه می‌مانند، کد INSERT نام‌ستون‌محور معمولا کار می‌کند؛ **چک «نسخه بک‌آپ>نسخه برنامه» ندارد**.
- پیامدها: فیلدهای الزامی امروز (national_id، phone، address) در قدیمی‌ها خالی؛ invoices.kind خالی بک‌فیل می‌شود؛ کاونترها سازگار.
- restore، users/user_permissions/license_state/settings را هم جایگزین می‌کند — کاربر لاگین‌شده ممکن است در بک‌آپ نباشد (نشست حافظه‌ای؛ بعد ری‌استارت با کاربر بک‌آپ وارد شوید)؛ مسیر backup_dir ممکن عوض شود.

## ۶) نقاط اتصال برای فلو هدف

**(a) هشدار قبل از بازیابی:** جای فعلی دو `_confirm` در db_manager_page.dart:75-82 و ۲۲۶-۲۳۳ — تعویض با دیالوگ غنی (نمایش نتیجه verifyBackup از قبل موجود — الگوی `_verify` خط ۲۰۷)؛ نقطه سرویس‌سطح: ابتدای `restoreBackup` ۳۹۱-۴۰۱ قبل از Db.reset.
**(b) staging:** جای تعویض فایل ۴۰۲-۴۱۱ → import به staging+اعتبارسنجی+commit. زیرساخت آماده: verifyBackup خودش کپی تمپ باز می‌کند (۹۷-۱۲۷)؛ درزها: `Db.reset()`/`Db.dbPath()` db.dart:853-866؛ الگوی تراکنشی import مشابه sync (`_pullAll` PRAGMA foreign_keys=OFF+تراکنش+ترتیب فرزند→والد — sync_service.dart:260-314).
**(c) لیست ناقص با کلیک-رفع:** نقطه نمایش بعد از موفقیت restore در `_showReport(..., remindRestart:true)` (db_manager_page.dart:90-91، ۲۴۰-۲۴۲)؛ کلاس `RestoreReport` (backup_service.dart:58-74) گسترش‌پذیر با فیلد «رکوردهای ناقص» (اسکن customers/tickets با الزامات بند ۴)؛ ناوبری رفع: `_page`/`_navigate` شل (سوییچ «مشتریان» shell.dart:1359-1360) و `_goFromHome` ۱۴۱۹-۱۴۲۲؛ فرم ویرایش مشتری آماده customers.dart:142-205.
**(d) قفل repair-mode:** بهترین نقطه `_RootGate.build` (app.dart:147-206) — زنجیره دروازه‌ها (bootError→blocked، PairGate، قفل لایسنس ۱۸۷، Activation ۱۹۷، Login ۲۰۰، return MainShell ۲۰۲)؛ گام repairMode→صفحه repair قبل از MainShell همان الگو. سطح منو: نگهبان shell.dart:1343-1345 و فیلتر `_visibleIndexes` ۵۴۳ (استفاده ۸۹۰، ۱۳۰۱، ۱۴۲۰)؛ آیتم منوی دیتابیس shell.dart:376-378 و رندر DbManagerPage ۱۳۷۳-۱۳۷۴. پرچم در جدول settings (الگوی backup_dir repos.dart:15-40؛ خواندن backup_service.dart:230-241) یا AppSession؛ گارد سرویس‌سطح service_guard.dart:21-51 برای جلوگیری از هر نوشتن غیر-restore در حالت repair.

نکته پایانی: هیچ import/export JSON داده‌ای برای DB نیست — فقط بک‌آپ .db؛ خروجی‌ها XLSX/PDF/ICS یک‌طرفه (xlsx_export_service، calendar_export_service، export_saver).
