# سند ریشه‌یابی و رفع دائمی آیکن تسک‌بار — v3.8 فاز ۵ (بند ج)

> گزارش صاحب برنامه: «آیکن برنامه بعد از نصب و اجرا در تسک‌بار ویندوز درست
> نمایش داده نمی‌شود… این اصلاح باید دائمی باشد و با ریلیزهای جدید دوباره
> خراب نشود.»

## روش: کاوش از صفر — هر ۷ لایه جداگانه ممیزی شد

| # | لایه | وضعیت قبل | اقدام v3.8 |
|---|---|---|---|
| ۱ | فایل ICO مرجع (`assets/logo/app_icon.ico`) | سالم اما **هر ۶ تصویر PNG-compressed** | بازسازی: ۵ بلاک BMP (16..128) + PNG (256) — استاندارد طلایی ویندوز |
| ۲ | یکسان‌سازی مقاصد (runner/app_icon/build_icons) | سالم | هم‌بایت‌سازی مجدد از مرجع جدید |
| ۳ | آیکن اندروید (mipmap ×۵ + playstore) | سالم | بازرندر از مرجع 2048 |
| ۴ | Runner.rc (IDI_APP_ICON=101) | سالم | بدون تغییر (تست شد) |
| ۵ | main.cpp — AUMID | `SetCurrentProcessExplicitAppUserModelID` موجود | بدون تغییر (تست شد) |
| ۶ | نصب‌کننده Inno | IconFilename + SHChangeNotify پس از نصب؛ **فاقد AUMID روی شورتکات‌ها و فلاش پس از حذف** | + `AppUserModelID: "Kyanoosh.JSH.ServiceDashboard"` روی هر دو شورتکات + `SHChangeNotify` در `usPostUninstall` |
| ۷ | win32_window.cpp — WM_SETICON | LoadImage با `LR_DEFAULTCOLOR`؛ **اندازه صفر SM_* در DPI خاص → ردیف خام 16px** | گارد صفر→`LR_DEFAULTSIZE` + `LR_CREATEDIBSECTION` (آلفای پرسیز) در هر دو مسیر Create و WM_ACTIVATE + لاگ `icon_diag.txt` در Create هم |

## سه ریشه واقعی (خلاصه)

1. **فرمت داخلی ICO**: PNG-compressed در همه سایزها؛ برخی مسیرهای رندر
   تسک‌بار (DPI خاص / سخت‌افزار ضعیف) PNG را در سایزهای کوچک بد هندل
   می‌کنند. → کوچک‌ها BMP 32bpp با AND-mask، ۲۵۶ PNG.
2. **مقصد LoadImage**: `GetSystemMetrics(SM_CX*)` می‌تواند صفر برگرداند؛
   LoadImage با cx=0 به‌جای مقصد، اندازه ذاتی اولین entry (16px) برمی‌گرداند
   → آیکن ریز/نامفهوم. → گارد صفر + `LR_DEFAULTSIZE` + `LR_CREATEDIBSECTION`.
3. **AUMID/کش**: شورتکات‌ها فاقد `AppUserModelID` بودند → تسک‌بار گروه‌بندی و
   آیکن را از کش جداگانه می‌ساخت؛ حذف برنامه کش را فلاش نمی‌کرد → آیکن
   کهنه پس از uninstall/نصب مجدد. → AUMID روی شورتکات‌ها (هم‌ارز main.cpp) +
   `SHChangeNotify(SHCNE_ASSOCCHANGED)` در `usPostUninstall`.

## گارد دائمی (برای همیشه)

`apps/dashboard/test/v3_8_taskbar_icon_guard_test.dart` — ۷ تست:
۵-۱ ساختار ICO، ۵-۲ هم‌بایتی مقاصد، ۵-۳ mipmap، ۵-۴ Runner.rc،
۵-۵ AUMID، ۵-۶ نصب‌کننده (AUMID+SHChangeNotify دوطرفه)، ۵-۷ WM_SETICON مسلح.
هر ریلیز آینده باید این ۷ تست را سبز بگذراند؛ واگرایی در هر لایه، CI را
قرمز می‌کند — یعنی «آیکن دیگر هرگز خراب نمی‌شود».
