# AUDIT_35 — گزارش ممیزی کاربران/مجوزها/منو (v3.4.0)

ریشه: `apps/dashboard/lib/`

## ۱) مدل کاربر فعلی

`AuthUser` — `core/services/auth_service.dart:108-141`: `id, username, displayName, role, isActive, perms(Set<String>)`. سه نقش رشته‌ای: `kRoleCreator='creator'`، `kRoleAdmin='admin'`، `kRoleUser='user'` (۲۴-۲۶). `isAdmin` شامل سازنده (۱۲۶)؛ `can(permKey)=>isAdmin||perms.contains` (۱۳۱)؛ `canEdit(pageKey)` (۱۳۴)؛ `canDelete` (۱۳۷-۱۳۸).
**گروه کاربری وجود ندارد** — مجوزها flat per-user در `user_permissions` (`db.dart:323-328`: user_id, perm_key, UNIQUE).
جدول `users` (`db.dart:303-313`) + ستون‌های مهاجرتی failed_attempts/locked_until (`db.dart:725-729`).
**ورود:** `login_page.dart:44-76` → `AppSession.loginWith` (`app_session.dart:39-46`) → `AuthService.login` (`auth_service.dart:313-431`). PBKDF2-HMAC-SHA256 با مهاجرت شفاف از SHA-256 (۲۰۸-۲۶۳، ۴۰۲-۴۲۰)؛ مقایسه زمان‌ثابت (۱۸۲-۱۹۲)؛ قفل ۵-تلاش/۵-دقیقه (۳۲۹-۳۷۶)؛ چک is_active (۳۷۹-۳۸۲)؛ بارگذاری مجوزها هنگام ورود (۴۲۷). **نشست فقط حافظه** (`app_session.dart:27`)؛ هر اجرا → LoginPage (`app.dart:199-201`). پیش‌فرض admin/admin با تغییر رمز اجباری (`login_page.dart:30-34, 59-77, 79-163`؛ بذر `auth_service.dart:293-309`).
**حساب سازنده:** هاردکد hash+salt (`auth_service.dart:149-154`؛ بذر ایده‌مپوتنت ۲۷۱-۲۹۱)؛ ویرایش/حذف/تغییر نام و رمز ممنوع (`repos.dart:396-398، ۴۲۰-۴۲۲، ۴۴۳-۴۴۵، ۴۶۲-۴۶۴`)؛ مخفی در فهرست (`users_page.dart:36-39`)؛ رمز سازنده = رمز سوپروایزر (`supervisor_service.dart:34-40`؛ هم‌ارز `service_guard.dart:45`). اکانت سوپروایزر دوم با hash ثابت (`supervisor_service.dart:15-63`) فقط حافظه.

## ۲) رجیستری مجوز موجود و نقاط چک

**رجیستری** (`auth_service.dart`): `PermPages` — ۱۸ کلید صفحه (۲۹-۵۳): page.home, intake, orders, board, customers, invoices, cashbox, calendar, reminders, assistant, warranty, dbmanager, users, settings, theme, support, mobilelink, logfile. `PermActions` — ۵ عملیات (۵۶-۶۷): action.intake.create, action.ticket.settle, action.delegation.assign, action.status.revert, action.invoice.edit. `PermOps` — edit.<page.*> و delete.<page.*> برای همان ۱۸ صفحه (۷۱-۸۵) — **create کلید ندارد**. `PermTransitions` — ۶ گذار کارتابل (۸۹-۱۰۳).

**نقاط چک:**
1. گیت منو: `shell.dart` — `_groupVisibleIdx` ۵۳۲-۵۴۰، `_visibleIndexes` ۵۴۳-۵۵۰، `_openGroup` ۹۷۲-۹۷۷، `_groupItem` ۱۰۱۹-۱۰۲۵، نگهبان `_page` ۱۳۴۳-۱۳۴۵→DeniedPage، بازکشت اجباری به اولین صفحه مجاز ۶۲۷-۶۲۸، `_goFromHome` ۱۴۱۹-۱۴۲۲.
2. `PermGuard` (`shared/widgets/perm.dart:9-45`) — فقط ۲۵ سایت (حسابداری/مرجوعی/پذیرش/مشتری): purchase_tabs ۱۸۵،۳۹۵،۴۹۹،۶۵۶؛ warehouse_reports_page ۶۴۵،۷۸۸،۱۱۰۹،۱۳۰۵؛ purchase_page ۸۱،۱۰۸،۲۲۲،۵۱۷؛ cash_ops_page ۸۲،۱۲۹،۲۸۹؛ definitions_page ۶۱،۱۳۳،۱۸۴،۱۹۹،۳۰۰،۳۴۷،۴۴۱؛ intake_list ۹۳،۲۰۱؛ customers ۴۲.
3. چک دستی `me.can`: action.invoice.edit (invoices.dart:90,120,225؛ return_tabs.dart:69,289؛ orders_page.dart:416,665)؛ action.ticket.settle (cashbox_page.dart:130)؛ action.delegation.assign (board.dart:558)؛ گذار status (board.dart:97-101)؛ action.status.revert (delivery_service.dart:112-116)؛ page.logfile (logfile_page.dart:169-185)؛ page.orders (parts_page.dart:83-85)؛ page.kpi (dashboard.dart:415-419 — کلید page.kpi در PermPages تعریف نشده، فقط از perms خام)؛ دستیار (assistant_service.dart:117-120، ۳۶۹-۳۷۳، ۷۴۲، ۷۵۵، ۷۶۳).
4. `ServiceGuard.require/requireSupervisor` (`service_guard.dart:25-50`) — فقط backup_service.dart:393 (بازیابی) و :450 (پاک‌سازی).
5. `!me.isAdmin` حذف کامل فاکتور (invoices.dart:168-176).

**شکاف‌ها:** صفحات سفارشات/فاکتورها/صندوق/گارانتی/تنظیمات و همه دیالوگ‌های deep-link گیت edit./delete. ندارند؛ TicketDetailPage و CustomerHistoryPage و return_forms.dart صفر چک.

## ۳) منو و ناوبری

`_NavItem(icon, label, permKey, sections)` — shell.dart:58-65. درخت اصلی ۱۹ آیتم `_defaultItems` ۳۴۱-۴۱۰ (خانه/پذیرش/سفارشات/کارتابل/مشتریان/فاکتورها/صندوق/تقویم/یادآوری‌ها/دستیار/گارانتی/دیتابیس/کاربران/تنظیمات/تم/پشتیبانی/گزارش فعالیت‌ها/فرم‌ها و چاپ + شرطی «اتصال موبایل» یا «اسکن و دوربین» ۴۰۱-۴۰۹). آیتم‌های حسابداری ۱۰ آیتم `_restItems` ۴۳۰-۴۷۳ (فاکتور خرید/عملیات صندوق/عملیات انبار/تعاریف پایه/کالاها/گزارش‌ساز/LOGFILE/دفتر حساب/بدهکاران و بستانکاران/سود و زیان). گروه‌ها ۵ تا `_groupLabels` ۴۸۰-۴۹۵؛ آیکن‌ها ۵۰۷-۵۱۳. sections فقط نمایشی (کلیک→SnackBar ۷۸۶-۷۹۱). ترتیب شخصی `menu_order.dart:10-64` (اعمال shell.dart:106-111، ۲۵۲-۲۵۵).
**هیچ named route** — `MaterialApp` فقط home (app.dart:75-93)؛ ناوبری=تغییر index با setState `_navigate` ۱۳۳۱-۱۳۳۶؛ رندر با سوییچ برچسب فارسی `_page(i)` ۱۳۴۹-۱۴۱۶.
**پوش مستقیم از منو عبور می‌کند — ۲۸ سایت `Navigator.push`:** TicketDetailPage از dashboard.dart:654,761,831,942؛ board.dart:419؛ calendar_page.dart:379,442؛ orders_page.dart:527,604؛ reminders.dart:202؛ warranty_page.dart:346؛ customers.dart:248؛ invoices.dart:526؛ scanner_page.dart:213 — **هیچ‌کدام گیت ندارند**؛ IntakePage از intake_list.dart:138,211 (+ فرم داخل شل shell.dart:88، ۱۳۴۰-۱۳۴۱)؛ PurchasePage از scanner_page.dart:205؛ CustomerHistoryPage از customers.dart:92؛ SalesReturnFormPage/PurchaseReturnFormPage از return_tabs.dart:149,370؛ DevicesPage از settings.dart:294؛ DesktopCameraCapturePage از ticket_detail.dart:171 و devices_page.dart:68؛ BarcodeScannerPage از ticket_detail.dart:254 و orders_page.dart:363.

## ۴) اینونتوری کامل صفحات (برای مجوز فرم‌به‌فرم)

| صفحه | فایل |
|---|---|
| DashboardPage | features/home/dashboard.dart:29-30 (+manager_stats_card) |
| IntakeListPage/IntakePage | features/intake/intake_list.dart:23 / intake.dart:42 |
| OrdersPage | features/orders/orders_page.dart:339 (+barcode_scanner) |
| TicketDetailPage | features/tickets/ticket_detail.dart |
| BoardPage | features/board/board.dart |
| CustomersPage/CustomerHistoryPage | features/customers/customers.dart:41/:214 |
| InvoicesPage | features/invoices/invoices.dart:45 |
| SalesReturnFormPage/PurchaseReturnFormPage | features/invoices/return_forms.dart؛ return_tabs.dart |
| PurchaseTabsPage-معادل | features/invoices/purchase_tabs.dart |
| CashboxPage | features/cashbox/cashbox_page.dart |
| CalendarPage | features/calendar/calendar_page.dart |
| RemindersPage | features/reminders/reminders.dart |
| AssistantPage | features/assistant/assistant_page.dart |
| WarrantyPage | features/warranty/warranty_page.dart |
| DbManagerPage | features/dbmanager/db_manager_page.dart (+supervisor_gate) |
| UsersPage | features/users/users_page.dart:18 |
| SettingsPage/DevicesPage/PrintFormsPage | features/settings/settings.dart, devices_page.dart, print_forms.dart |
| ThemeSettingsPage | features/settings/theme_settings.dart |
| SupportPage/BlockedPage | features/support/support.dart, blocked.dart:8 |
| ActivityPage | features/activity/activity_page.dart |
| MobileLinkPage/ScannerPage | features/mobile_link/mobile_link_page.dart, scanner_page.dart |
| PurchasePage | features/accounting/purchase_page.dart |
| CashOpsPage | features/accounting/cash_ops_page.dart |
| WarehouseReportsPage | features/accounting/warehouse_reports_page.dart |
| DefinitionsPage | features/accounting/definitions_page.dart |
| PartsPage | features/accounting/parts_page.dart |
| ReportBuilderPage | features/reports/report_builder_page.dart |
| LogfilePage | features/reports/logfile_page.dart:21 |
| LedgerPage/DebtorsPage/PnlPage | features/accounting/reports_page.dart:30/714/850 |
| PendingPage/DeniedPage | features/accounting/pending_pages.dart:8/43 |
| ActivationPage/PairGate/LoginPage | features/activation/activation_page.dart:15, pair_page.dart:17, users/login_page.dart:13 |

## ۵) گارد اکشن‌ها

دیالوگ تأیید حذف: users_page.dart:91-107، invoices.dart:176+ (دو مرحله‌ای + فقط admin)، intake_list، reminders، purchase_page، warehouse_reports_page:1305، cash_ops_page:289، definitions_page، db_manager_page، attachment_viewer. گارد UI `PermGuard.edit/delete` (perm.dart:11-24، انکار SnackBar قرمز ۳۳-۴۴). گارد سرویس `ServiceGuard.require` (service_guard.dart:25-37، استثنا+لاگ perm_denied_service). گیت سوپروایزر `showSupervisorGate` (supervisor_gate.dart:11-19 قبل از پاک‌سازی db_manager_page.dart:305). رمز دوم عملیات حساس `sensitive_op_pin.dart` (لایسنس advanced/enterprise). حسابرسی زنجیره هش `AuditRepo.log` (supervisor_service.dart:68-139). قفل لایسنس BlockedPage (blocked.dart:8-110؛ app.dart:186-192، ۱۵۳-۱۷۸).

## ۶) نقاط ادغام RBAC چهارگانه

1. **رجیستری مرکزی:** گسترش PermPages/PermOps در `auth_service.dart:29-85` — افزودن بُعد view (جدای ورود به منو) و `create.<page.*>`؛ تک‌منبع بماند.
2. **مدل گروه:** جدول گروه در `db.dart` (کنار users:303-313 و user_permissions:323-328) + حلقه واسطه در UserRepo (`repos.dart:299-491`: permsOf:474-479، setPerms:481-490) تا perms کاربر = خودش ∪ گروهش؛ UI ماتریس `_PermsDialog` (users_page.dart:488-579، سکشن‌ها ۵۵۳-۵۵۷).
3. **بیلدر منو:** `_NavItem` فیلد pageKey پایدار بگیرد (امروز چند منو permKey مشترک: گزارش‌ساز/دفتر حساب/بدهکاران همه page.invoices در shell.dart:457-469)؛ گیت دید در `_visibleIndexes` ۵۴۳، `_groupVisibleIdx` ۵۳۲، `_groupItem` ۱۰۱۹، `_openGroup` ۹۷۲، نگهبان `_page` ۱۳۴۳ و `_goFromHome` ۱۴۱۹.
4. **گارد روت/دیپ‌لینک:** چون ۲۸ سایت پوش مستقیم — نگهبان سطح `_page` + wrapper در TicketDetailPage، CustomerHistoryPage، PurchasePage (scanner_page.dart:205)، IntakePage (intake_list.dart:138,211).
5. **دکمه‌های اکشن:** الگوی PermGuard → افزودن PermGuard.create و تعمیم به pages بدون گیت (orders_page، invoices، cashbox_page، warranty_page، reminders، settings/*، parts_page:84 فقط view).
6. **گارد سرویس:** تعمیم ServiceGuard به ریپوهای حساس (repos.dart و repos_accounting.dart — امروز فقط backup_service ۳۹۳،۴۵۰).
7. **پیام انکار:** DeniedPage (pending_pages.dart:43-70 «شما حق دسترسی به این منو را ندارید») و SnackBar (perm.dart:33-44) آماده‌اند.

نکته کلیدی: چند منو permKey مشترک دارند → برای مجوز فرم‌به‌فرم هر آیتم منو به pageKey اختصاصی نیاز دارد؛ page.kpi در رجیستری نیست؛ هیچ route-guard نیست چون روتی نیست — گیت در نقطه پوش/رندر تزریق شود.
