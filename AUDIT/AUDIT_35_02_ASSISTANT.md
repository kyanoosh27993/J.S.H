# AUDIT_35 — گزارش ممیزی دستیار هوشمند (v3.4.0)

مسیرهای پایه: `lib/features/assistant/assistant_page.dart`، `lib/core/services/assistant_service.dart`، `assistant_registry.dart`، `assistant_commands_v23.dart`، `assistant_commands_v3.dart`

## ۱) معماری فعلی و فهرست کامل دستورها

**دو لایه تصمیم** در `AssistantService.handle(text)` (`assistant_service.dart:79`):
1. پیگیری شفاف‌سازی قبلی (۸۹-۹۳؛ منطق ۲۹۵-۳۱۱)
2. اجرای اکشن در انتظار تایید (۹۸-۱۱۰ — کلیدواژه «تایید/بله»)
3. تطبیق Registry (۱۱۱-۱۳۰ → `AssistantRegistry.match` `assistant_registry.dart:97-114`)
4. کد رسید در متن + کلیدواژه پرینت (۱۳۶-۱۳۸)
5. موتور نیت قدیمی با امتیاز کلیدواژه (۱۴۱-۱۵۱؛ کاتالوگ ۶۳-۷۶)
6. هیچ‌کدام → `_helpReply` (۹۵۴-۹۶۹)

**Registry = دقیقاً ۷۵ اکشن**: ۱۸ پایه (`assistant_registry.dart`) + ۵۲ v2.3 (`assistant_commands_v23.dart`) + ۵ v3 (`assistant_commands_v3.dart`). برچسب UI «۸۰+» (`assistant_page.dart:155-156`) با واقعیت ۷۵ نمی‌خواند.

**اکشن‌های پایه** (assistant_registry.dart): orders.print_receipt (۱۸۶-۲۲۲، needsConfirm، استخراج کد `([A-Za-z]{2,5}[-]?[0-9/\-]{3,})` خط ۱۹۶-۱۹۹، `_ticketByCode` ۶۱۸-۶۲۵، `PrintFormService.buildForTicket(formKey:'intake')` ۲۱۲-۲۱۸ — فقط مسیر PDF برمی‌گردد و باز نمی‌کند)؛ orders.status (۲۲۳-۲۴۵)؛ orders.open_count (۲۴۶-۲۶۱)؛ warranty.active_count (۲۶۶-۲۸۴)؛ warranty.expiring (۲۸۵-۳۰۵)؛ warranty.expired (۳۰۶-۳۲۴)؛ warehouse.part_qty (۳۲۹-۳۶۰)؛ warehouse.reorder (۳۶۱-۳۸۸)؛ warehouse.total_items (۳۸۹-۴۰۶)؛ finance.today_sales (۴۱۱-۴۳۵)؛ finance.cashboxes (۴۳۶-۴۵۹)؛ finance.receivable (۴۶۰-۴۸۱، فرمول نسخه ۴)؛ reminders.today/tomorrow/overdue (۴۸۶-۵۱۵)؛ customers.count (۵۴۶-۵۵۹)؛ customers.search (۵۶۰-۵۸۹)؛ customers.top (۵۹۰-۶۱۴).

**پک v2.3 (۵۲ اکشن)** — `_seedPurchases` (۴۰-۱۶۵، ۸ اکشن: buy.open_count/today/month/creditors/items_today/payments_month/avg_cost/overhead)؛ `_seedSales` (۱۶۸-۳۲۱، ۹ اکشن: sale.pre_open/remain_all/invoices_today/top_invoice/discount_month/profit_month/settled_count/net_month/revenue_month)؛ `_seedPartsWarehouse` (۳۲۴-۴۲۳، ۶ اکشن: wh.parts_count/value/below_min/out_today/by_warehouse/most_stock)؛ `_seedCustomers` (۴۲۶-۴۹۳، ۴ اکشن: cust.count/top_debtors/most_orders/new_this_month)؛ `_seedCash` (۴۹۶-۵۷۶، ۵ اکشن: cash.balances/in_today/out_today/receive_month/deposits_month)؛ `_seedOrdersExtra` (۵۷۹-۶۴۷، ۵ اکشن: ord.ready/waiting_part/today_count/repairing/delivered_month)؛ `_seedWarrantyExtra` (۶۵۰-۶۷۷، ۲ اکشن: war.count/expiring_7)؛ `_seedSystem` (۶۸۰-۷۷۴، ۸ اکشن: sys.backup_recent/db_size/users_count/records/report_builder/logfile/parts_help/menu_order)؛ `_seedCalendarExtra` (۷۷۷-۸۳۷، ۵ اکشن: cal.due_today/rem.week/cal.today/cal.month_orders/cal.holidays).

**پک v3 (۵ اکشن)** (assistant_commands_v3.dart): returns.month (۳۷-۵۴)؛ cancel.month (۵۸-۷۵)؛ cash.today (۷۹-۹۹)؛ buy.vendor_split (۱۰۳-۱۲۳)؛ cust.new_month (۱۲۷-۱۴۱).

**لایه نیت قدیمی** (assistant_service.dart:63-76 — ۱۲ نیت): print_receipt (۳۷۷-۳۸۳، ۸۱۵-۸۴۵ — `_printReceipt` فقط با کد کامل `rcp-\d+-\d+` ۸۰۱-۸۰۵، باز کردن با ProcessLauncher ۸۲۳-۸۴۰)؛ order_status (۴۱۷-۴۴۷)؛ orders_summary (۵۰۴-۵۴۲)؛ reminders (۵۴۹-۵۸۵)؛ finance (۵۸۹-۶۰۶)؛ user_performance (۶۴۱-۶۶۶، فقط مدیر)؛ warranty (۶۷۰-۶۸۸، ۹۰۴-۹۱۷)؛ cancelled_invoices (۶۹۲-۷۲۸)؛ daily_report (۷۳۲-۷۷۹)؛ balance (۴۰۰-۴۰۴، ۸۶۲-۹۰۲)؛ backup (۷۸۳-۷۹۵ → `BackupService.manualBackup`)؛ forecast (۹۱۹-۹۲۷).

**تایید اکشن تغییردهنده:** پاسخ «برای اجرا بنویسید: تایید» (۱۲۱-۱۲۷)؛ یک اسلات واحد `pendingConfirm` (assistant_registry.dart:72-73).
**چیپ‌های سریع UI:** «بک‌آپ بگیر/یادآوری‌های امروز/قابل وصول/فروش این ماه/سود خالص/گزارش کامل امروز» (assistant_page.dart:209-216)؛ فهرست قابل‌جستجوی دستورها، کلیک → ارسال titleFa (۱۴۸-۲۰۴).

## ۲) تجزیه ورودی

- نرمال‌سازی `normalizeQuery` (assistant_service.dart:160-198): ارقام عربی/فارسی→انگلیسی (۱۶۳-۱۶۶ + `toEnglishDigits` `utils.dart:15`)؛ یکسان‌سازی حروف عربی؛ حذف اعراب؛ نیم‌فاصله؛ حذف علائم بجز / و -؛ حذف واژه‌های پرکننده (۱۸۸-۱۹۷).
- نیت: (الف) Regex Registry با انتخاب طولانی‌ترین بازه (`assistant_registry.dart:97-114`)؛ (ب) امتیاز کلیدواژه `_scoreIntents` (۲۷۴-۲۸۹)؛ تساوی→پرسش شماره‌دار `_clarifyIntents` (۳۱۳-۳۳۳، انتخاب `^(?:گزینه|شماره)?\s*([1-9])$` ۳۰۵-۳۰۹).
- استخراج شماره: فقط دو استخراج‌کننده — پارامتر code در Registry (خط ۱۹۶-۱۹۹ و ۲۳۲-۲۳۴) و `_codeIn` `rcp-\d+-\d+` (۸۰۱-۸۰۵).
- بازه تاریخ `extractDateRange` (۲۰۳-۲۶۲): امروز/دیروز/فردا/هفته/ماه/N روز/تاریخ شمسی.
- **نزدیک‌ترین شماره وجود ندارد**؛ تطبیق دقیق `_ticketByCode` (۶۱۸-۶۲۵؛ ۸۰۷-۸۱۳). کد خالی → پاسخ باگ‌دار «سفارشی با کد «» پیدا نشد» (۲۰۳-۲۰۶). عبارت «کامل وارد کنید» هیچ‌جا نیست.
- گارد مجوز: `_modulePerm` (۳۴۲-۳۶۵) و `_guard` (۳۶۷-۳۷۳) با `AuthUser.can` (`auth_service.dart:131`).

## ۳) دسترسی اجزا

**در دسترس (فقط‌خواندنی):** سفارش‌ها، مشتریان، انبار، فاکتور فروش، خرید، صندوق/بانک/ops، گارانتی، یادآوری‌ها، شمارش برگشت/ابطال ماه، بک‌آپ دستی، حجم DB/کاربران/رکوردها.
**چاپ:** فقط `orders.print_receipt` (فرم intake) — و آن هم نسخه Registry فقط مسیر PDF در متن می‌دهد؛ نسخه قدیمی با ProcessLauncher باز می‌کرد.
**غیرقابل‌دسترس:** ناوبری هیچ (AssistantPage فقط reply.text را نشان می‌دهد و `reply.actions` نادیده — assistant_page.dart:92-97؛ `AssistantAction(routeKey:'ticket')` تولید در ۴۶۲ و ۸۵۸ ولی هیچ مصرف‌کننده‌ای ندارد — کد مرده)؛ چاپ پیش‌فاکتور/فروش/خرید/برگشت‌ها/ابطال/فرم‌های تعهد و تحویل؛ حرارتی؛ دیالوگ مقصد چاپ؛ ساخت/ویرایش هر موجودیت؛ عملیات صندوق؛ بازیابی؛ گزارش‌ساز و LOGFILE (فقط متن راهنما)؛ تقویم (فقط شمارش).

## ۴) زیرساخت چاپ/PDF قابل استفاده مجدد

- `PrintFormat` (a4/a5/t58/t80) `print_targets.dart:13-46`؛ `PrintTargets.last/remember` (۴۸-۵۸)؛ `PrintTargetDialog`/`PrintDestination` `print_target_dialog.dart:16-59` (decision 248-259).
- **PrintFormService** (`print_form_service.dart`): load:362، exists:373، save:376، remove:382، defaultTemplate:393، resolve:584، build:858، intakeData:1437، buildForTicket:1496، invoiceItemsRows:1535، purchaseItemsRows:1561، purchaseData:1574، buildForPurchase:1610، invoiceData:1630، salesReturnData:1680، purchaseReturnData:1709؛ کاتالوگ `forms` 130-143 (کلیدها: intake، intake_commitment، delivery، invoice_pre، invoice_final، purchase_pre، purchase_invoice، sales_return، purchase_return)؛ `fieldCatalog`:149.
- **PdfService**: ensureFonts:30، receiptsDir:72، buildIntakeReceipt:80، buildPurchaseInvoicePdf:244.
- **ReceiptPrintService**: buildBytes:24 (A5→A5ReceiptService:36-49)، saveToUserPath:384. **A5ReceiptService**: build:36، buildBytes:67، saveToUserPath:664.
- **ReturnPrintService**: SalesReturnDoc.load:55، PurchaseReturnDoc.load:97، buildSalesBytes:118، buildPurchaseBytes:177.
- **DocPrintService** (`doc_print_service.dart`) — نقطه ورود استاندارد با BuildContext: printDoc:42-112 (دیالوگ→`Printing.layoutPdf`:88 / ذخیره PDF:94-104 / حرارتی:62-74)؛ printTicketForm:127؛ printIntakeReceipt:198؛ printSalesInvoice:242؛ printPurchaseInvoice:312.
- **DocTemplateRegistry** (`doc_registry.dart`): ۸ سند رسمی ۵۲-۶۱؛ byKey:63؛ defaultRenderer:76؛ resolveTemplate:127؛ یادسپاری قالب ۱۰۰-۱۱۰.
- **حرارتی ESC/POS**: `EscPosDocService` (`thermal_printer/escpos_doc_service.dart`): build:35، fromTicketForm:63، fromIntakeReceipt:101، fromSalesInvoice:141، fromPurchaseInvoice:184، fromSalesReturn:222، fromPurchaseReturn:269؛ ارسال `sendThermalBytes` `thermal_device_dialog.dart:183`.
- **سایتهای استفاده UI:** invoices.dart:268؛ purchase_tabs.dart:103؛ orders_page.dart:149؛ return_tabs.dart:115،۳۳۵؛ return_forms.dart:347.

## ۵) ناوبری شل

`shell.dart` ایندکس‌محور: `_defaultItems` ۳۴۱-۴۱۰ (آیتم دستیار ۳۷۰-۳۷۲)؛ `_restItems` ۴۳۰-۴۷۳؛ `_groupLabels` ۴۸۰-۴۹۵؛ `_navigate(int i)` ۱۳۳۱-۱۳۳۶ = setState فقط؛ `_page(int i)` ۱۳۳۸-۱۴۱۶ گارد مجوز→DeniedPage ۱۳۴۳-۱۳۴۵، سوییچ برچسب فارسی، دستیار→AssistantPage ۱۳۶۹-۱۳۷۰؛ `_goFromHome` ۱۴۱۹-۱۴۲۲؛ `_navigate(14)` هاردکد ۶۹۸. زیرصفحه‌ها با `Navigator.push(MaterialPageRoute)`. **هیچ named route؛ پل ناوبری برای دستیار باید ساخته شود؛ AssistantPage خودش BuildContext دارد و `DocPrintService.printDoc` می‌تواند مستقیم از دستیار صدا زده شود.**

## ۶) داده resolution شماره به تفکیک سند

| سند | قالب | جستجوی شماره موجود | مرجع |
|---|---|---|---|
| سفارش/رسید | RCP-YYYYMMDD-### (`repos.dart:163-173`) | ندارد (دستیار exact در حافظه؛ UI جستجوی contains با تبدیل ارقام `orders_page.dart:376-383`) | `repos.dart:145,139`؛ `assistant_registry.dart:618-625` |
| فاکتور فروش/pre | YYYYMMDD-#### (`repos.dart:716-737`) | `findByNumberOrCode` LIKE روی number یا t.code ولی **LIMIT 1** | `repos.dart:1194-1204` |
| فاکتور خرید | دستی/PI-millis | ندارد (لیست status؛ UI in-memory) | `repos_accounting.dart:103,337`؛ `purchase_page.dart:76-77` |
| برگشت فروش | RTR-YYYY-#### | ندارد (فقط byTicket/allActive/itemsOf) | `repos_returns.dart:422,431,438` |
| برگشت خرید | PTR-YYYY-#### | ندارد | `repos_returns.dart:855,862` |
| گارانتی | بدون شماره — کلید ticket_id (`db.dart:253-261`) | forTicket(all:94) — resolution باید از کد سفارش | `core/warranty.dart:87,94` |
| مشتری | — | `CustomerRepo.search` | `repos.dart:53` |
| ابطالی | شماره فاکتور مرجع | `cancelledInRange` بازه‌ای | `repos.dart:1218-1228` |
| کمک resolution | allByTicketMap `repos.dart:709`؛ purchaseInvoices `repos_accounting.dart:103`؛ allActive برگشت‌ها؛ toEnglishDigits/parseShamsi `utils.dart` | | |

## ۷) شکاف‌های رتبه‌بندی‌شده نسبت به هدف

1. **(بحرانی)** پل ناوبری غایب — reply.actions کد مرده (assistant_page.dart:92-97).
2. **(بحرانی)** موتور «نزدیک‌ترین تطبیق» غایب — همه جستجوها دقیق یا LIMIT 1؛ برای برگشت/خرید/گارانتی هیچ.
3. **(بالا)** استخراج شماره ناقص کار نمی‌کند — regex فقط کد کامل؛ «چاپ رسید ۱۲۳» → «سفارشی با کد «123» پیدا نشد».
4. **(بالا)** پوشش چاپ = صفر به‌جز رسید پذیرش؛ زیرساخت کامل آماده (printSalesInvoice:242، printPurchaseInvoice:312، printDoc، DocTemplateRegistry).
5. **(بالا)** اکشن چاپ PDF را باز نمی‌کند (Registry فقط مسیر در متن).
6. **(متوسط)** پاسخ خطای غیریکدست برای شماره گمشده/ناقص؛ کد خالی چاپ می‌شود (۲۰۳-۲۰۶).
7. **(متوسط)** مکانیزم انتخاب از لیست عمومی نیست — `_lastOptions` فقط نیت‌ها/مشتری؛ pendingConfirm تک‌اسلات.
8. **(متوسط)** گارد مجوز چاپ: `_modulePerm` فقط صفحه؛ انتخاب فرمت/مقصد در دستیار باید از PrintTargets.last یا resolveTemplate باشد.
9. **(متوسط)** شمارش UI «۸۰+» نادرست؛ کلیک چیپ بدون پارامتر → خطای کد خالی — نیاز به حالت «درخواست پارامتر».
10. **(کم)** گارانتی/ابطال شماره سند ندارند — resolution از کد سفارش/شماره فاکتور مرجع.
