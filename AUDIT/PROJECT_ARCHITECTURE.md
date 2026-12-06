# AUDIT — معماری واقعی پروژه (فاز صفر — از سورس استخراج شد، نه از طراحی)

> همه مسیرها نسبت به `apps/dashboard/` است مگر خلافش ذکر شود.

## ۱. لایه‌بندی فعلی

```
lib/
├── main.dart                 نقطه ورود ویندوز/اندروید
├── app.dart                  MaterialApp + Directionality سراسری RTL + تم
├── core/
│   ├── constants.dart        نسخه محصول (AppInfo.version) — یکی از سه نقطه نسخه
│   ├── db/db.dart            SQLite: بازکردن، مهاجرت‌ها، بذر، FK=ON
│   ├── models.dart           مدل‌های داده
│   ├── repos.dart            ریپو اصلی (customers, tickets, invoices, settings, users, audit…)
│   ├── repos_accounting.dart ریپو مالی (ledger, payments, account_ops, debts…)
│   ├── repos_returns.dart    ریپو برگشت‌ها (sales/purchase returns نسخه ۴)
│   ├── services/             ۳۳ سرویس (جدول §۳)
│   └── theme/theme_config.dart پالت‌ها + ThemePreset
├── features/                 ۱۷ ماژول رابط کاربری (جدول §۲)
└── shared/
    ├── charts/               DonutChart, BarChart… (RepaintBoundary)
    ├── data/                 holidays.dart (تعطیلات ثابت شمسی)
    └── widgets/              list_page_pro.dart (DateRangeBar/SmartDataTable/ListPagePro), شمسی…
```

پکیج‌های هم‌مخزن:
- `packages/activation_core` — هسته مشترک فعال‌سازی (اثر انگشت + HMAC) برای برنامه و مولد
- `apps/license_gen` — مولد کد فعال‌سازی (منتشر می‌شود در Release؛ طبق پرامپت ۳.۰ باید خصوصی شود — فاز ۲)

## ۲. ماژول‌ها (features) و نقش هر یک

| ماژول | نقش |
|---|---|
| shell | شل اصلی: سایدبار آبشاری، ریل ویندوز، کشویی اندروید، نگاشت برچسب→صفحه |
| home | داشبورد: نمودارها + کارت آمار مدیریتی مقایسه بازه‌ای (فاز ۶ نسخه ۴) |
| intake | پذیرش: فرم چندبخشی با گارد خطا، پترن ۹نقطه‌ای، عکس، برآورد |
| tickets / board / orders | سفارشات، کارتابل لیستی رنگی، گذار وضعیت با «فقط تغییردهنده» |
| invoices | فاکتورها ۷ سربرگ (فروش/خرید/برگشت‌ها…) + فرم‌های برگشت |
| accounting | خرید، صندوق، تعاریف پایه، گزارش‌ها، انبار |
| cashbox | صندوق و تسویه |
| customers | مشتریان + جستجوی زنده |
| warranty | دفتر گارانتی دو لیستی + گارد هشدار فروشنده |
| calendar / reminders | تقویم شمسی رنگی + ICS + یادآوری‌ها |
| reports | گزارش‌ساز قالب‌محور (۱۲ منبع) + LOGFILE |
| assistant | صفحه گفتگوی دستیار (رجیستری اکشن) |
| users | ورود، کاربران، دسترسی‌ها |
| activation / onboarding | دروازه لایسنس، ویزارد اطلاعات پایه |
| mobile_link / attachments | سرور LAN گوشی (3000)، عکس گوشی (8899)، جفت‌سازی QR |
| settings / dbmanager / support | تنظیمات، تم، لوازم، بک‌آپ، پاک‌سازی، لوازم جانبی، دیاگ |

## ۳. سرویس‌ها (۳۳)

| سرویس | وظیفه |
|---|---|
| auth_service | ورود، رمز (PBKDF2 + مهاجرت شفاف)، قفل ۵تلاش (حافظه‌ای — F-0-1) |
| supervisor_service | اکانت سوپروایزر: هش در سورس، نشست حافظه‌ای، لاگ |
| license_service / license_gate_service / activation_service | لایسنس، دروازه، فعال‌سازی (HMAC — فاز ۲ بازطراحی) |
| install_report_service | ثبت نصب گزارش‌شده |
| sync_service | سینک گوشی↔PC با client_uuid idempotent + temp_id نگاشت FK |
| mobile_link_service / pair_service | سرور HTTP پورت 3000 + جفت‌سازی QR (HTTP خام — F-0-3) |
| attach_service | عکس‌ها + سرور ۸۸۹۹ (HTTP خام — F-0-4) |
| backup_service | بک‌آپ دستی/خروج اتومات/بازیابی + integrity_check + آینه اتچمنت |
| delivery_service | تحویل با تاییدیه + undo مجوزدار |
| warranty_guard_service | هشدار گارانتی فروشنده |
| manager_stats_service / home_stats_service / daily_report_service / forecast_service | آمار و گزارش |
| report_template_seed / warehouse_report_service | گزارش‌ساز و گزارش انبار |
| print_form_service / pdf_service / doc_print_service / receipt_print_service / return_print_service / a5_receipt_service | موتور چاپ چندفرمتی + قالب توکن + فونت‌های پچ‌شده |
| escpos_doc_service / thermal_send_service | موتور ESC/POS + سه اتصال حرارتی |
| xlsx_export_service | اکسل (قانون ۶ — دیالوگ ذخیره) |
| calendar_export_service / reminder_service / daily_report_service | تقویم و یادآوری |
| assistant_service / assistant_registry / assistant_commands_v23 | دستیار رجیستری (فاز ۴ ممیزی تک‌به‌تک) |
| device_service / font_service / shop_settings_service / app_session | لوازم جانبی، فونت، فروشگاه، نشست |

## ۴. گردش داده‌ها (زنجیره واقعی)

- ثبت سند مالی: UI (صفحه) → سرویس (InvoiceRepo/PurchaseRepo/…) → db.dart (SQLite، تراکنش واحد) → audit_log
- فرمول مانده نسخه ۴: `(total−discount−returned)−(paid−refunded)` — در InvoiceRepo.remainingOf و ۵ نقطه محاسبه (تثبیت‌شده با تست v4_fix_remaining_formula_test)
- سینک: push (ردیف‌های client_uuidدار) → ثبت idempotent روی PC → pull کامل FK-امن فرزند→والد
- چاپ: قالب توکن (print_form_service) → موتور PDF/A5/فیش → دیالوگ مقصد (چاپ/ذخیره/حرارتی) → ESC/POS سه اتصال

## ۵. دیتابیس — ۳۸ جدول

attachments, audit_log, bank_accounts, cashboxes, customers, devices, discount_approvals, email_queue, inventory_moves, invoices, ledger, license_state, license_known_devices (در settings/license)، overhead_costs, parts, payments, purchase_invoices, purchase_items, purchase_return_items, purchase_returns, reminders, report_templates, sales_return_items, sales_returns, settings, ticket_items, ticket_status_log, tickets, units, user_permissions, users, vendors, warehouses, warranties, warranty_adjusts, warranty_records, warranty_records + مستندها — فهرست کامل از CREATE TABLEهای db.dart؛ نقشه روابط در DATABASE_SCHEMA.md.

## ۶. شاخه‌ها و انتشار

- `main` — شاخه اصلی؛ CI سبز روی آخرین کامیت‌ها
- `develop-v3` — شاخه توسعه جدید Commercial 3.0 (این فاز ساخته شد)
- تگ‌ها: v2.5.0، v2.5.1 (ریلیز ۵ فایل)، phase-*-done
- Release فعلی: exe installer + zip + APK + مولد لایسنس — همه در یک Release گیت‌هاب
