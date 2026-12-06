# DECISIONS — تصمیمات فنی ثبت‌شده

> هر تصمیم در ابهام‌ها اینجا ثبت می‌شود تا بعداً پرسیده نشود.

## v3.6.1 — RT-003: بای‌پس بدون نشست از «ضمنی» به «صریح»
- تصمیم قبلی (فاز ۱ Commercial 3.0): ServiceGuard در حالت بدون نشست بای‌پس می‌شد (سازگاری تست).
- تصمیم جدید (یافتهٔ رد تیم RT-003): پیش‌فرض **fail-closed** — هر فراخوانی بدون نشست رد می‌شود + در audit_log ثبت می‌شود (حتی اگر ثبت لاگ شکست بخورد، رد اتفاق می‌افتد). تنها مسیر عبور: فلگ صریح `ServiceGuard.testUnauthenticatedBypass = true` که فقط فایل‌های تست (accounting/journey_e2e/backup_restore) در setUpAll تنظیم می‌کنند. در اجرای واقعی برنامه هرگز true نمی‌شود.
- اثر: رفتار اجرای واقعی در حالت عادی تغییری نمی‌کند (همیشه نشست هست)؛ اما اگر هر مسیر بدون نشست به سرویس برسد، دیگر در باز نیست — به‌جایش استثنای مجوز + ردپای audit دارد.

## نقشه نسخه ۲ → پیاده‌سازی Flutter (نگاشت تکنولوژی)
- نقشه نسخه ۲ با واژگان وب نوشته شده (showSaveFilePicker، navigator.mediaDevices، WebSocket). این پروژه Flutter ویندوز/اندروید است؛ معادل‌های قطعی:
  - ExportService → `xlsx_export_service.dart` (دیالوگ ذخیره با file_selector).
  - PrintService/سربرگ → `print_form_service.dart` (قالب JSON در settings + پیش‌فرض فایل ورد) + موتور `pdf` با فونت فارسی.
  - CameraService → `camera` (دسکتاپ camera_windows) + `image_picker` (موبایل) + صفحه انتخاب دستگاه.
  - StatusMachine → ماتریس PermTransitions + `ticket_status_log`.
  - DateService → `shamsi_date` + فیلدهای شمسی برنامه.
  - WebSocket اسکن موبایل → سرویس HTTP/WiFi موجود (AttachService/LicenseGate) قابل گسترش.

## v0.15.1
- **ریشه صفحه خاکستری:** آیتم ۱۸ منو شرطی پلتفرم است (ویندوز: اتصال موبایل / اندروید: اسکن و دوربین) → طول `_items` روی ویندوز ۲۶ و روی اندروید ۲۷؛ گروه‌بندی و سوییچ با ایندکس ثابت اندرویدی نوشته شده بود → RangeError ایندکس ۲۶ روی ویندوز. **راه‌حل:** همه نگاشت‌های داخلی شل برچسب‌محور شدند (`_groupLabels` + `_groupIdx()` + سوییچ `_page` روی label) — آینده: افزودن آیتم منو هرگز ایندکس‌ها را نمی‌شکند. تست دود `test/shell_smoke_test.dart` گاردش می‌کند.
- **پاک‌سازی FK-امن:** `PRAGMA foreign_keys=ON` است؛ ترتیب حذف باید فرزند-قبل-از-والد باشد؛ `inventory_moves.ticket_id→tickets` علت شکست بود. ترتیب کامل + تراکنش در `BackupService.wipeAllData`.
- **آیکن تسک‌بار:** کلاس پنجره آیکن داشت ولی تسک‌بار عمومی نشان می‌داد → `WM_SETICON` صریح (ICON_BIG/SMALL) + `SetCurrentProcessExplicitAppUserModelID(L"Kyanoosh.JSH.ServiceDashboard")` در main.cpp (حالت اجرای فرزند از نصب‌کننده هم پوشش می‌شود).
- **لوازم جانبی:** اسکنر با WIA CommonDialog (ShowSelectDevice→ShowSelectItem→ShowTransfer با GUID JPEG + SaveFile) اجرا با `powershell -STA`؛ پرینترها با `Get-Printer`؛ دوربین‌ها با WIA DeviceManager + PnP Class Camera/Image؛ بارکدخوان‌ها با heuristics PnP (HID-کیبوردی‌ها بدون درایور کار می‌کنند)؛ اثر انگشت با `local_auth` (Windows Hello).
- **local_auth پین 3.0.1:** 3.0.2 کف Dart 3.10 دارد و بیلد اندروید CI (Flutter 3.35/Dart 3.9) را می‌شکند؛ API 3.x: `authenticate(localizedReason:)` ساده. MSVC 18 خطای experimental/coroutine پلاگین را با `add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)` در windows/CMakeLists.txt سرکوب کردیم.
- **تست دود:** pump های داخل `tester.runAsync` تا پرس‌وجوهای واقعی sqflite کامل و تایمرهای ۱۰ ثانیه‌ای امنیتی‌اش لغو شوند — وگرنه invariant «تایمر معلق» تست را می‌شکند.
- **ErrorWidget.builder** سراسری: خطای ویجت = پنل قرمز با متن خطا + راهنمای ارسال به پشتیبانی (جایگزین صفحه خاکستری).

## قبلی (خلاصه — متن کامل در MEMORY.md)
- فرم‌های چاپ پیش‌فرض = فایل ورد صاحب پروژه؛ حذف کامل سازنده از گزارش‌ها در لایه کوئری؛ ترتیب `_items` شل = مرجع منوها؛ فعال‌سازی کد دستگاه‌محور؛ بک‌آپ با شمارش ۱۱ جدول حسابداری.
