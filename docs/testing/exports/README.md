# گالری تم‌ها و خروجی‌های برنامه J.S.H — نسخه ۳.۲.۰

این بسته شامل **اسکرین‌شات واقعی (رندر موتور Flutter، ابعاد ۱۴۴۰×۹۰۰)** از **همه فرم‌ها و صفحات برنامه در هر ۶ تم رسمی**، به‌همراه **۱۰ خروجی PDF** و **۸ فایل اکسل** است که همگی با موتور خودِ برنامه روی داده واقعی دیتابیس ساخته شده‌اند (بدون دست‌کاری دستی).

## ساختار پوشه‌ها

| پوشه | تم | کلید داخلی |
|---|---|---|
| `01-dark` | تیره مدرن | `dark` |
| `02-light` | روشن کلاسیک | `light` |
| `03-cream-gold` | کرمی طلایی | `creamGold` |
| `04-glass-black` | Glass Black (شیشه‌ای تاریک) | `darkGlass` |
| `05-glass-white` | Glass White (شیشه‌ای روشن) | `glassLight` |
| `06-royal-glass` | Royal Glass (جدید) | `royalGlass` |

## فهرست فرم‌های هر تم (۲۹ تصویر)

| فایل | فرم |
|---|---|
| `00-shell-home` | پوسته اصلی برنامه با سایدبار (خانه) |
| `01-dashboard` | داشبورد / خانه |
| `02-login` | صفحه ورود |
| `03-intake` | پذیرش (فرم رسید سپردن) |
| `04-orders` | سفارشات |
| `05-board` | کارتابل |
| `06-customers` | مشتریان |
| `07-invoices` | فاکتورها |
| `08-cashbox` | صندوق |
| `09-calendar` | تقویم |
| `10-reminders` | یادآوری‌ها |
| `11-assistant` | دستیار |
| `12-warranty` | گارانتی |
| `13-parts` | بانک قطعات |
| `14-purchase` | فاکتور خرید |
| `15-warehouse-reports` | گزارش‌های انبار |
| `16-ledger` | دفتر حساب |
| `17-debtors` | بدهکاران/بستانکاران |
| `18-pnl` | سود و زیان |
| `19-cash-ops` | عملیات صندوق |
| `20-definitions` | تعاریف پایه |
| `21-activity-log` | گزارش فعالیت‌ها |
| `22-dbmanager` | دیتابیس (بک‌آپ) |
| `23-users` | کاربران |
| `24-settings` | تنظیمات |
| `25-theme-settings` | تم و ظاهر (۶ تم + کنترل افکت شیشه) |
| `26-print-forms` | فرم‌ها و چاپ (طراح قالب) |
| `27-support` | پشتیبانی و لایسنس |
| `28-mobile-link` | اتصال موبایل |

## خروجی‌های PDF (`pdf-outputs/`) — از موتور چاپ خود برنامه

| فایل | سند |
|---|---|
| `1-intake-receipt-A5-3part.pdf` | رسید پذیرش A5 سه‌برگی |
| `2-intake-receipt-A4.pdf` | رسید پذیرش A4 |
| `3-intake-receipt-thermal58.pdf` | رسید پذیرش فیش حرارتی ۵۸ میلی‌متری |
| `4-deposit-form.pdf` | رسید سپردن دستگاه (فرم کارگاه) |
| `5-commitment-form.pdf` | رسید تعهد سفارش تعمیرات |
| `6-delivery-form.pdf` | رسید تحویل گوشی |
| `7-test-ok-form.pdf` | فرم تست کامل گوشی |
| `8-preinvoice.pdf` | پیش‌فاکتور فروش |
| `9-final-invoice.pdf` | فاکتور قطعی فروش |
| `10-purchase-invoice.pdf` | فاکتور خرید |

## خروجی‌های اکسل (`excel-outputs/`) — از موتور خروجی خود برنامه

| فایل | گزارش |
|---|---|
| `1-orders.xlsx` | سفارشات |
| `2-customers.xlsx` | مشتریان |
| `3-sales-invoices.xlsx` | فاکتورهای فروش |
| `4-parties-ledger.xlsx` | دفتر حساب اشخاص (بدهکاران/بستانکاران) |
| `5-purchase-invoices.xlsx` | فاکتورهای خرید |
| `6-profit-loss.xlsx` | سود و زیان ماه جاری |
| `7-warehouses.xlsx` | انبارها |
| `8-cashboxes.xlsx` | صندوق‌ها |

## روش بازتولید (تست‌های برنامه)

```bash
cd apps/dashboard
# اسکرین‌شات همه تم‌ها (خروجی: docs/testing/screenshots/themes/<theme>/<page>.png)
flutter test --update-goldens test/theme_screenshots_test.dart
# خروجی‌های PDF و Excel (خروجی: docs/testing/exports/)
flutter test test/exports_gallery_test.dart
```

- داده اسکرین‌شات‌ها: ۴ سفارش واقعی در مراحل مختلف + فاکتور پیش/قطعی از دیتابیس واقعی برنامه.
- داده PDF/Excel: همان سفارش‌ها + فاکتور خرید واقعی (P-101، تأمین قطعات پارس).
- نسخه برنامه: 3.2.0 — همه تم‌ها با پیش‌نمایش واقعی و کنترل «کیفیت افکت شیشه‌ای».
