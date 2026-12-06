# AUDIT_35 — گزارش ممیزی هسته مالی (v3.4.0)

مبنای قرارداد دفتر: `balance = Σdebit − Σcredit` (مثبت = مشتری به ما بدهکار) — `lib/core/repos_accounting.dart:3-6`
ممیزی: اکسپلور عمیق فقط‌خواندنی روی سورس کلون‌شده v3.4.0 (کامیت 9fa2986).

## ۱) دفتر حساب — محاسبه مانده (سه مسیر ناسازگار!)

**مسیر A — جدول `ledger`:**
- `personBalance` = Σdebit−Σcredit از جدول ledger — `repos_accounting.dart:295-302`
- `allParties` (GROUP BY ledger) — `repos_accounting.dart:325-333`
- **باگ ریشه‌ای:** `postSaleInvoice` (بدهکار کردن مشتری هنگام صدور فاکتور فروش) — `repos_accounting.dart:826-849` — **هیچ‌جا صدا زده نمی‌شود** (کد مرده). جدول ledger فقط بستانکاری پرداخت‌ها (`receiveFromCustomer`→`_post` `repos_accounting.dart:807-822`)، برگشت از فروش (`repos_returns.dart:210-221`) و برگشت وجه نقدی (`repos_returns.dart:243-256`) دارد. نتیجه: مشتری بدهکار در لیست اشخاص (`reports_page.dart:642-645`) «طلبکار» (منفی) نمایش داده می‌شود — **همان باگ معروف «مانده اشتباه» است.**

**مسیر B — بازسازی در صفحه دفتر حساب (UI واقعی):** `LedgerPage._openPerson` — `reports_page.dart:78-226` — جدول ledger را نمی‌خواند؛ از فاکتورها/تخفیف/پرداخت بازسازی می‌کند:
- مشتری: فاکتور غیرابطالی (pre+final)→بدهکار `total` (۹۴-۱۱۳)؛ بستانکار `discount` (۱۱۴-۱۲۵)؛ پرداخت‌ها payments (۱۲۷-۱۴۳)؛ دریافت دستی `account_ops ref_kind='manual'` (۱۴۶-۱۶۲)؛ مانده جاری ۲۱۱-۲۲۴.
- فروشنده: خرید→بستانکار `total` (۱۶۹-۱۸۱)؛ تخفیف→بدهکار (۱۸۲-۱۹۱)؛ پرداخت‌ها `ref_kind='purchase'` (۱۹۲-۲۰۸).
- **از قلم افتاده‌ها (علت مستقیم مانده غلط):** ① برگشت از فروش نادیده (returned/refunded و sales_returns خوانده نمی‌شود) ② برگشت از خرید کاملاً غایب برای فروشنده (`repos_returns.dart:653-700`) ③ عملیات دستی kind='pay' فیلتر نمی‌شود، فقط `receive` (خط ۱۵۰) ④ مانده اول دوره اشخاص وجود ندارد (اسکیما `db.dart:437-452`).

**مسیر C — بدهکاران/بستانکاران:** `DebtorsPage._load` — `reports_page.dart:731-763` — `balance = max(مانده ledger، بدهی فاکتورها)`؛ بدهی فاکتورها فرمول نسخه ۴ `(total−discount−returned)−(paid−refunded)` از `invoiceDebtsByCustomer` (`repos_accounting.dart:309-322`). چون ledger خراب است، سه گزارش با هم نمی‌خوانند.
- نکته: `personBalance` در هیچ صفحه‌ای استفاده نمی‌شود؛ فقط `allParties`.

## ۲) صندوق/بانک — قرارداد علامت و سایتهای ایجاد

کنوانسیون: `_applySource(db, source, sourceId, delta)` — مثبت=ورود، منفی=خروج — `repos_accounting.dart:873-888`؛ فقط `bank`→`bank_accounts`، `cashbox` و `pos`→`cashboxes` (balance ستون ذخیره‌شده).

| # | سند | مکان | اثر صندوق/بانک |
|---|-----|------|----------------|
| 1 | ثبت فاکتور خرید | `createPurchaseInvoice` `repos_accounting.dart:416-531`؛ بستانکاری فروشنده ۴۹۹-۵۱۰ | بدون پرداخت اولیه هیچ |
| 2 | پرداخت به فروشنده | `payPurchaseInvoice` ۶۶۶-۷۵۲؛ `_applySource(−amount)` خط ۷۰۰؛ گارد مانده نسخه۴ ۶۷۹-۶۹۹ | خروج |
| 3 | دریافت از مشتری | `receiveFromCustomer` ۷۵۷-۸۲۳؛ `_applySource(+amount)` خط ۷۷۳ | ورود |
| 4 | برگشت فروش نقدی | `SalesReturnRepo.create` `repos_returns.dart:223-256`؛ `_applySourceTxn(−cashRefund)` ۲۲۴-۲۲۵ | خروج |
| 5 | ابطال برگشت فروش | `SalesReturnRepo.cancel` ۲۸۷-۴۰۳؛ `_applySourceTxn(+refunded)` ۳۳۶-۳۳۸ | ورود |
| 6 | برگشت خرید نقدی | `PurchaseReturnRepo.create` ۶۶۷-۷۰۰؛ `_applySourceTxn(+cashRefund)` ۶۶۸-۶۶۹ | ورود |
| 7 | ابطال برگشت خرید | `PurchaseReturnRepo.cancel` ۷۷۴-۸۰۶؛ `_applySourceTxn(−refunded)` ۷۷۵-۷۷۶ | خروج |
| 8 | سربار خرید | `addOverhead` ۵۸۷-۶۴۰؛ `_applySource(−amount)` خط ۶۱۹ | خروج |
| 9 | حذف عملیات | `reverseOp` ۸۵۲-۸۷۰ + `cash_ops_page.dart:288-345` | برگرداندن دلتا ۸۵۸-۸۵۹ |
| 10 | موجودی اول دوره صندوق/بانک | `addCashbox` ۶۶-۷۴؛ `addBankAccount` ۷۵-۸۰؛ ویرایش اول دوره `definitions_page.dart:170-179` و ۲۵۶-۲۶۶ | UPDATE بدون سند/لاگ |
| 11 | تسویه از صفحه صندوق | `cashbox_page.dart:304-318`→receiveFromCustomer | ورود |
| 12 | پرداخت/دریافت دستی | `cash_ops_page.dart:81-125` و ۱۲۸-۲۰۰ | بله |

**مسیرهای دور زدن صندوق:** بیعانه پذیرش `intake.dart:225-232` (مستقیم `PaymentRepo.insert`)؛ «تسویه کامل و تحویل» `delivery_service.dart:62-71` (مستقیم PaymentRepo — ولی `board.dart:502-504` مستقیم `deliver(settleAndDeliver)` می‌زند → وجه وصولی کارتابل هرگز به صندوق نمی‌رسد)؛ پرداخت‌های سینک گوشی `mobile_link_service.dart:471-492`؛ `InvoiceRepo.settle` `repos.dart:1174-1191` (کد مرده).

**گزراه‌های غایب:** انتقال صندوق↔بانک **پیاده‌سازی ندارد**؛ بستن دوره ندارد؛ موجودی صندوق ستون ذخیره‌شده افزایشی (بدون بازمحاسبه از اسناد).
**دفتر حساب صندوق/بانک در UI:** `_openCashLedger` `reports_page.dart:328-358` — از صفر شروع می‌شود؛ opening_balance لحاظ نمی‌شود؛ همه صندوق‌ها/بانک‌ها مانده مشترک می‌گیرند (منبع pos هم خط ۳۳۴ پوشش داده).

## ۳) برگشت‌ها و ابطال‌ها — اثرهای مالی

**برگشت از فروش** (`repos_returns.dart:60-283`) در یک تراکنش: ورود کالا `ref_kind='sales_return'`+`recalcPartQty` (۱۹۲-۲۰۶)؛ بستانکار دفتر به ارزش اقلام (۲۱۰-۲۲۱)؛ نقدی: خروج وجه+ops+بدهکار (۲۲۳-۲۵۶)؛ فرمول نسخه ۴ روی فاکتور (۲۵۸-۲۷۲). گاردها: سقف قلم (۸۵-۱۳۰)، `cashRefund≤goods` (۱۳۳-۱۳۶)، `cashRefund≤paid−refunded` (۱۳۷-۱۴۲). بهای برگشتی=بهای حرکت فروش (۱۶۶-۱۷۸).
**برگشت از خرید** (`repos_returns.dart:506-723`): آینه کامل — خروج انبار (۶۳۶-۶۵۱)، بدهکار فروشنده (۶۵۴-۶۶۵)، دریافت نقدی (۶۶۷-۷۰۰)، status فاکتور خرید (۷۰۲-۷۱۳). بهای برگشتی `purchase_items.cost_price` (۶۱۱-۶۲۲).
**اظبال برگشت‌ها:** ردیف‌های معکوس+حذف نرم گردش+recalcPartQty (`repos_returns.dart:300-401` و ۷۳۹-۸۳۴) — متقارن و درست.

**ناسازگاری‌ها:**
1. **ابطال فاکتور فروش هیچ برگشت مالی ندارد:** `InvoiceRepo.cancel` `repos.dart:902-911` فقط status/cancelled_at؛ انبار/صندوق/دفتر دست‌نخورده؛ `refreshForTicket` ابطالی‌ها را مستثنی (`repos.dart:1007-1008`). در مقابل فاکتور خرید «ابطال» ندارد و **حذف فیزیکی** می‌شود (`deletePurchaseInvoice` `repos_accounting.dart:141-173` با گاردها ۱۴۳-۱۵۲ و برگرداندن انبار ۱۵۴-۱۶۶) — عدم تقارن.
2. برگرداندن موجودی مسیرهای قدیمی با `MAX(0,qty−…)` به‌جای `recalcPartQty`: حذف خرید ۱۵۸-۱۶۴، `consumePart` ۵۷۹-۵۸۲، `reverseOp` ۸۶۵-۸۶۷ — ناسازگار با قانون طلایی انبار (`warehouse_report_service.dart:394-403`).
3. `reverseOp` روی بازگشت وجه برگشت فروش: دفتر/ops حذف ولی `invoices.refunded` و سند sales_returns به‌روز نمی‌شود (۸۵۲-۸۷۰).
4. `reverseOp` پس از برگشت پرداخت خرید، status `settled`→`open` نمی‌شود (۸۶۴-۸۶۸) → فاکتور باقی‌مانده‌دار «تسویه‌شده» می‌ماند و از `openPurchaseInvoices` (status-based، ۳۳۷-۳۵۰) می‌افتد.
5. `reverseOp` ردیف `payments` را حذف نمی‌کند ولی `receiveFromCustomer` هم payments هم ops می‌سازد → بعد از حذف عملیات، `paidSum` (`repos.dart:543-549`) و `refreshForTicket` (`repos.dart:994-1022`) پرداخت را دوباره حساب می‌کنند در حالی که صندوق کم شده.

## ۴) بهای تمام‌شده

**میانگین موزون سطح قطعه:**
- ورود `_partReceive` — `avg=(oldQty*oldBuy+qty*unitCost)/newQty` (رُند) → `parts.buy_price` — `repos_accounting.dart:534-549`؛ از `createPurchaseInvoice` (۴۹۳-۴۹۶).
- موجودی اولیه: `recordOpeningStock` فقط اگر buy_price==0 — `warehouse_report_service.dart:339-376` (۳۶۶-۳۷۴ در میانگین ورود نمی‌شود).
- خروج `consumePart` ۵۵۲-۵۸۳ — منبع بهای خروجِ فروش = `parts.buy_price` لحظه فروش از `WarehouseItemPicker` (`warehouse_item_picker.dart:65-66, 320-325`) مصرف در `ticket_detail.dart:416-425` و `cashbox_page.dart:777-787`.
- کارتکس: seed از buy_price فعلی + ورودهای بازه؛ خروج میانگین را تغییر نمی‌دهد — `warehouse_report_service.dart:88-188` (۱۰۶، ۱۴۹-۱۵۲).
**سربار خرید:** `addOverhead`→`_reallocateOverhead` نسبت به مبلغ قلم؛ `share=round(overhead*itemTotal/total)`؛ unit_cost+share~/qty (کسر صحیح→خطای رُندینگ) — `repos_accounting.dart:587-640، ۶۴۲-۶۶۳`؛ ذخیره cost_price (۶۵۹-۶۶۱).
**سربار ساخت (قطعه+دستمزد+سربار سفارش): چنین موتوری وجود ندارد.** قطعه‌ها با قیمت فروش و خدمات با دستی ثبت می‌شوند (`ticket_detail.dart:283-351`)؛ cost/damage فیلدهای دستی دیالوگ (`orders_page.dart:44-140` فراخوان ۴۲۹؛ ویرایش `invoices.dart:223-255`→`updateFinancials` `repos.dart:851-890`). سود خالص سند: `netProfitOf=total−discount−cost−damage` — `repos.dart:822-826`.
**سود و زیان** (`profitLoss` `repos_accounting.dart:934-1008`):
- درآمد شامل پیش‌فاکتورها (`kind IN ('pre','final')` خط ۹۴۵)؛ cogs اولیه ستون دستی `invoices.cost` (۹۵۶-۹۶۰)؛ realCogs از Σ(cost_price*qty) خروجی انبار (۹۷۰-۹۷۷)؛ fallback qty*buy_price (۹۷۹-۹۹۳)؛ `bestCogs=max(سه)` (۹۹۴-۹۹۶) ولی `profit` فقط نسخه قدیمی را کم می‌کند (خط ۹۶۸ و ۱۰۰۴) → عدد نمایش bestCogs با عدد سود از دو محاسبه متفاوت.
- **برگشت از فروش در سود و زیان هیچ اثری ندارد.**
- بهای برگشتی: فروش—آخرین cost_price حرکت فروش (`repos_returns.dart:166-178`)؛ خرید—cost_price قلم (`repos_returns.dart:611-622`)؛ در هر دو `parts.buy_price` بازمحاسبه (میانگین) نمی‌شود.

## ۵) تخفیف

- **اعمال:** `InvoiceRepo.applyDiscount` `repos.dart:1027-1073` — درصدی `round(total*p/100)`؛ نقدی amount؛ درصد اولویت دارد (۱۰۳۹-۱۰۴۱)؛ **تخفیف جدید جایگزین قبلی (جمع‌شونده نیست)** (۱۰۴۴-۱۰۴۵)؛ تاییدیه `discount_approvals` (۱۰۵۶-۱۰۷۲).
- **UI:** نقدی/درصدی از صندوق `cashbox_page.dart:336-389، ۳۹۲-۴۴۵`؛ اصلاح/حذف تاییدیه `repos.dart:1092-1121، ۱۱۲۶-۱۱۷۱`.
- مسیرهای دیگر: تخفیف قلم‌سطحی آیتم discount قیمت منفی `ticket_detail.dart:283-296` (۲۹۲)؛ جمع‌ها `models.dart:265`، `repos.dart:753-758، ۱۰۰۱-۱۰۰۵`؛ تخفیف خطی پیکر انبار `(unitPrice*qty−discount)/qty` `ticket_detail.dart:402-404` و `cashbox_page.dart:763-765`؛ گارد حداقل قیمت≥خرید `warehouse_item_picker.dart:289-291`؛ تخفیف خرید فقط از «اصلاح سند» `updatePurchaseInvoiceMeta` `repos_accounting.dart:208-223` (گارد ≤total خط ۲۱۲-۲۱۴؛ اصلاح بستانکاری ۲۱۸-۲۲۰)؛ فرم خرید فیلد تخفیف ندارد (`purchase_page.dart:558-999`)؛ اصلاح مستقیم `updateFinancials` `repos.dart:851-890` بدون تاییدیه.
- **اثرها:** ستون فاکتور؛ مانده نسخه ۴ (`repos.dart:1046-1052`)؛ ردیف بستانکار بازسازی دفتر (`reports_page.dart:114-125`)؛ سود و زیان (`repos_accounting.dart:954-968`)؛ آمار مدیر (`manager_stats_service.dart:131-135`)؛ **اثری روی صندوق و جدول ledger ندارد.**
- **ناسازگاری‌ها:** گارد تخفیف>total فقط برای خرید؛ فروش می‌تواند remaining منفی بسازد (UIها با clamp می‌پوشانند — `cash_ops_page.dart:186`، `print_form_service.dart:1600`)؛ تخفیف درصدی بعداً با تغییر اقلام ثابت می‌ماند و نسبتش غلط می‌شود.

## ۶) شماره‌گذاری اسناد

- رسید سفارش `RCP-<شمسی YYYYMMDD>-###`: `TicketRepo.nextCode` `repos.dart:163-173` — COUNT LIKE+۱؛ UNIQUE روی tickets.code (`db.dart:64`) → رقابت=خطا بدون retry.
- فاکتور فروش `YYYYMMDD-####` به تفکیک kind: `InvoiceRepo.nextNumber` `repos.dart:716-737` — شروع از settings `invoice_start`/`pre_invoice_start` (`settings.dart:84-114`)؛ UNIQUE(number,kind) `db.dart:848-849`؛ خواندن-سپس-درج اتمیک نیست.
- برگشت فروش `RTR-<سال>-####`: `repos_returns.dart:47-55` — **هیچ UNIQUE روی sales_returns.number نیست** (`db.dart:126-159`) → تکرار بی‌سروصدا.
- برگشت خرید `PTR-<سال>-####`: `repos_returns.dart:494-503` — بدون UNIQUE (`db.dart:161-193`).
- فاکتور خرید: شماره دستی با پیش‌فرض `PI-<millis%100000>` — `purchase_page.dart:597-598` — بدون بررسی یکتایی.
- ابطال شماره را آزاد نمی‌کند (COUNT همه ردیف‌ها) — رفتار درست.

## ۷) گزارش‌های مالی — فرمول‌ها و هم‌خوانی نسخه ۴

| گزارش | مکان | فرمول | هم‌خوان v4؟ |
|---|---|---|---|
| دفتر حساب شخص (بازسازی) | `reports_page.dart:78-226` | بدون برگشت‌ها | ❌ |
| دفتر حساب صندوق/بانک | `reports_page.dart:328-358` | از صفر؛ بدون opening؛ مانده مشترک | ❌ |
| بدهکاران/بستانکاران | `reports_page.dart:731-763` + `repos_accounting.dart:309-322` | max(ledger، inv_debt) | ⚠️ |
| فاکتورهای باز فروش (عملیات صندوق) | `repos_accounting.dart:356-377` + `cash_ops_page.dart:73-78` | کوئری v4 ولی مانده نمایشی قدیمی | ❌ |
| فاکتورهای باز خرید | `repos_accounting.dart:337-350` + `cash_ops_page.dart:68-71` | status-based؛ نمایشی قدیمی | ❌ |
| صفحه صندوق (تسویه) | `cashbox_page.dart:36-47` | remaining=total−discount−paid | ❌ |
| لیست فاکتورها + اکسل | `invoices.dart:41، ۴۶۸، ۴۷۵` | قدیمی | ❌ |
| سربرگ‌های خرید | `purchase_page.dart:71-74`؛ `purchase_tabs.dart:83-86، ۳۸۶-۳۸۹` | قدیمی (بدون برگشت خرید) | ❌ |
| چاپ PDF فاکتور | `pdf_service.dart:265-268`؛ `print_form_service.dart:1582-1600، ۱۶۳۹-۱۶۴۵` | قدیمی؛ مالیات: taxable+tax−paid | ❌ |
| گزارش‌ساز invoices | `report_builder_page.dart:~90-105` | ستون i.remaining (v4) | ✅ |
| گزارش‌ساز ledger_customers | `report_builder_page.dart:176-188` | جدول ledger (بدون بدهی فروش) | ❌ |
| سود و زیان | `repos_accounting.dart:934-1008` + `reports_page.dart:849-1185` | ناسازگار درونی؛ بدون برگشت | ❌ |
| آمار مدیریتی | `manager_stats_service.dart:95-220` (net=gross−disc−returns خطوط ۲۱۰،۲۱۴؛ روند ۲۲۸-۳۱۲) | با برگشت | ✅ |
| خلاصه مالی خانه | `home_stats_service.dart:53-86` | net=gross−discount — بدون برگشت | ❌ |
| خرید از فروشندگان | `warehouse_report_service.dart:595-613` و ۷۶۳-۷۹۴ | debt قدیمی؛ buy_type قدیمی | ❌ |
| موجودی/کارتکس/نقطه سفارش/گارانتی‌دار | `warehouse_report_service.dart:20-84، ۸۸-۱۸۸، ۶۸۲-۷۳۸، ۶۳۷-۶۷۹` | ارزش=net_qty*buy_price (بدون opening قبل از from) | ⚠️ |
| گزارش روزانه | `daily_report_service.dart:31-98` | رخدادها | — |

نکته: مانده برآورد سفارش بدون قلم=`estimateAmount` (`repos.dart:758، ۱۰۰۵`)؛ پیش‌فاکتور لحظه پذیرش (`intake.dart:242-244`) بلافاصله بدهی می‌شود.

## ۸) فهرست رتبه‌بندی‌شده باگ‌های مشکوک

1. **(بحرانی)** `postSaleInvoice` هرگز صدا نمی‌شود — بدهی فروش هرگز به ledger پست نمی‌شود؛ همه نماهای ledger-based مانده غلط (`repos_accounting.dart:826-849`).
2. **(بحرانی)** صفحه دفتر حساب برگشت‌ها را نادیده می‌گیرد (`reports_page.dart:78-226`).
3. **(بالا)** فرمول مانده قدیمی `total−discount−paid` در ده‌ها نقطه UI/چاپ/گزارش — `cashbox_page.dart:46`، `invoices.dart:41،۴۶۸،۴۷۵`، `cash_ops_page.dart:68-78`، `purchase_page.dart:71-74`، `purchase_tabs.dart:83-86،۳۸۶-۳۸۹`، `warehouse_report_service.dart:605،۷۸۹-۷۹۰`، `pdf_service.dart:267`، `print_form_service.dart:1585`.
4. **(بالا)** وجه وصولی مسیرهای پذیرش/تحویل/کارتابل/گوشی به صندوق نمی‌رسد — `intake.dart:225-232`، `delivery_service.dart:62-71`، `board.dart:502-504`، `mobile_link_service.dart:471-492`.
5. **(بالا)** `remainingOf` تحویل تخفیف را نادیده می‌گیرد — `delivery_service.dart:40-43`؛ صفحه سفارش هم `ticket_detail.dart:276-281`.
6. **(بالا)** ناسازگاری درونی سود و زیان (`repos_accounting.dart:994-1004`).
7. **(متوسط)** `reverseOp` ناقص — payments حذف نمی‌شود؛ settled برنمی‌گردد؛ سند برگشت sync نمی‌شود (`repos_accounting.dart:852-870`).
8. **(متوسط)** حذف/ویرایش قلم سفارش انبار را ترمیم نمی‌کند — `ticket_detail.dart:987-1013`، `cashbox_page.dart:796-852`؛ ویرایش قلم ۹۳۲-۹۸۴ همگام نمی‌شود.
9. **(متوسط)** ابطال فاکتور فروش بدون برگشت مالی (`repos.dart:902-911`) در برابر حذف فیزیکی خرید (`repos_accounting.dart:141-173`).
10. **(متوسط)** دفتر حساب صندوق/بانک بدون opening و با مانده مشترک (`reports_page.dart:328-358`).
11. **(متوسط)** شماره‌گذاری غیراتمیک و بدون UNIQUE برای برگشت‌ها/خرید.
12. **(کم)** میانگین موزون فقط در خرید به‌روز می‌شود؛ رُندینگ سربار `~/qty` (`repos_accounting.dart:658`).
13. **(کم)** مانده اول دوره اشخاص نداریم؛ پرداخت دستی به فروشنده با ref_kind≠'purchase' از `_openPerson` می‌افتد (`reports_page.dart:192-197`).
14. **(کم)** امکان تخفیف>total در فروش (بدون گارد) — `repos.dart:1027-1053`؛ جایگزینی نه تجمیع.
15. **(کم)** خلاصه خانه و خرید فروشندگان برگشت‌ها را کسر نمی‌کنند (`home_stats_service.dart:53-86`).
16. **(کم)** `InvoiceRepo.settle` و `postSaleInvoice` کد مرده — اگر فعال شوند مسیرهای بدون سینک صندوق‌اند (`repos.dart:1174-1191`).
