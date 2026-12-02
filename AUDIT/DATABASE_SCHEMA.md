# AUDIT — نقشه شمای دیتابیس (فاز صفر — از db.dart واقعی)

> فایل مرجع: `apps/dashboard/lib/core/db/db.dart` (۸۴۵ خط) — SQLite با `sqflite_common_ffi`
> `PRAGMA foreign_keys = ON` فعال (db.dart:502) — نسخه OpenDatabaseOptions=1 و مهاجرت‌ها با بررسی وجود ستون/جدول اجرا می‌شوند (روش بدون version bump — یافته F-0-9 برای فاز ۷)

## ۱. جدول‌های اصلی و روابط (۱۹ REFERENCES واقعی در سورس)

| جدول | نقش | روابط (REFERENCES) |
|---|---|---|
| tickets | پذیرش/سفارش مادر | ۹ مرجع از ticket_items, attachments, payments(?), ticket_status_log, inventory_moves |
| ticket_items | اقلام سفارش | tickets |
| customers | مشتریان | ۲ مرجع (tickets, invoices) |
| vendors | فروشندگان | ۱ مرجع (purchase_invoices) |
| users / user_permissions | کاربران و کلیدها | users، devices |
| devices | دستگاه‌های لایسنس | license-known devices |
| invoices | فاکتور فروش (kind: pre/final) | customers؛ UNIQUE(number,kind) |
| payments | پرداخت/دریافت | customers(?)/invoices — پارامترتر |
| purchase_invoices / purchase_items | خرید | vendors, parts؛ ۳ مرجع به purchase_invoices |
| sales_returns / sales_return_items | برگشت فروش (نسخه ۴) | invoices، sales_returns، ticket_items |
| purchase_returns / purchase_return_items | برگشت خرید (نسخه ۴) | purchase_invoices، purchase_returns |
| inventory_moves | حرکت انبار (in/out/opening/…ref_kind) | tickets، parts |
| ledger | دفتر حساب دوستونی | customers/vendors |
| cashboxes / bank_accounts / account_ops | صندوق، بانک، عملیات وجه | — |
| overhead_costs | سربار خرید | purchase_invoices |
| warranties / warranty_records / warranty_adjusts | گارانتی | ticket_items |
| reminders / email_queue | یادآوری | tickets |
| discount_approvals | تاییدیه تخفیف (بند ۱۷ نسخه ۳) | invoices(?) |
| attachments | عکس‌ها/پیوست | tickets |
| audit_log | لاگ حسابرسی | — |
| settings | تنظیمات کلید-مقدار (قالب چاپ، توکن‌ها، تم…) | — |
| report_templates / units / warehouses / cashboxes | مستندهای پایه | UNIQUE name روی warehouses/cashboxes (اصلاح حسابرسی v2.5.2) |

## ۲. شاخص‌های یکتا (v2.5.2-prep)

- `idx_warehouses_name` — warehouses(name) — ریشه بذر تکراری انبار
- `idx_cashboxes_name` — cashboxes(name) — ریشه بذر تکراری صندوق
- `idx_invoices_number_kind` — invoices(number, kind)

## ۳. قواعد ثابت دیتابیس (از قوانین پروژه)

- حذف فیزیکی ممنوع — ابطال (status='cancelled') با ردیف‌های معکوس در برگشت‌ها
- همه کوئری‌های ورودی کاربر پارامتری (قانون ۱۲ — گارد CI)
- پاک‌سازی کامل FK-امن با ترتیب فرزند→والد (تست e2e بند ۹)
- sync: client_uuid idempotent + temp_id نگاشت FK؛ ترتیب pull حذف فرزند→والد

## ۴. نکات فاز ۷ (دیتابیس/معماری)

- نسخه‌بندی مهاجرت: امروز «بررسی وجود + ALTER» بدون افزایش version — باید نسخه‌بندی شفاف + تست مهاجرت از دیتابیس واقعی نسخه‌های قبلی شود (بدون حذف داده)
- رمزنگاری: SQLCipher فقط پس از اثبات سازگاری بیلد CI؛ راهکار جایگزین مستند: رمزنگاری فایل + کلید در DPAPI/Keystore
- Indexهای عملکردی روی جدول‌های سنگین (invoices/pays/inventory_moves) در فاز ۷ با اندازه‌گیری قبل/بعد
