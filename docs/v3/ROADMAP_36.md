# ROADMAP v3.6.1 (باقیمانده یافته‌های ممیزی — مالکیت و ترتیب)
وضعیت اجرا (۱۴۰۵/۰۹/۱۵ — اجرای فاز به فاز طبق دستور «شروع کن»):
- [x] فاز 1 امنیت (P1): SEC-001 whitelist pull ✓ | SEC-002 خاموشی legacy path ✓ | SEC-003 سقف stream ✓ | SEC-005 PBKDF2+قفل پایدار ✓ | RT-003 fail-closed ServiceGuard ✓ (b2f55ae) | RBAC-002 گارد نقش ✓ | RT-008 re-validate نشست ✓ — گارد: v3_6_1_phase1_security_test (۲۰ تست) — commit d005e38
- [x] فاز 2 مالی اتمیک: RT-001/FIN-002 transactionدار کردن مسیرها ✓ | RT-002 client_uuid+debounce ✓ | FIN-009 پست تخفیف ✓ | FIN-010 ✓ | FIN-011 ✓ | FIN-008 ✓ | FIN-003 ✓ — گارد: v3_6_1_phase2_finance_test (۸ تست) — commit ef3e397
- [x] فاز 3 RBAC سرویس‌لایه: RBAC-001 گارد همه تغییرات رجیستری گروه‌ها + manualBackup + تست deny ✓ | RBAC-003 گارد عمق‌مسیر fail-closed زنده (gateAny + ۵ صفحه + بای‌پس null بسته) ✓ | RBAC-004 تک‌منبع (logfile/kpi + مشتق PermPages + auditMenuConsistency) ✓ — گارد: v3_6_1_phase3_rbac_test (۱۸ تست) — رگرسیون ۸۰۲ سبز
- [x] فاز 4 DB/Restore: DB-003 finally ✓ | DB-004 دو مرحله‌ای rename + خودترمیمی ✓ | DB-005 سازگاری ✓ | DB-009 abort ✓ | DB-011 schema_migrations ✓ — گارد: v3_6_1_phase4_db_test (۹ تست) — commit 3e0eca7
- [x] فاز 5 UX/چاپ: UX-102 موتور قالب چندصفحه‌ای ✓ | UX-103 یک‌دست‌سازی ارقام ✓ | UX-104 حذف متن راهنما حرارتی ✓ | UX-106 کنتراست تقویم تاریک ✓ | UX-107 ارقام عربی ✓ | UX-109 empty-state عمومی ✓ — گارد: v3_6_1_phase5_ux_test (۱۸ تست) — commit d453225
- [x] فاز 6 دستیار: AI-001 گیت فعل سند ✓ | AI-003 گیت دوپذیرنده view|page ✓ | AI-004 گیت per-action سیستم ✓ | AI-005 audit دستیار ✓ | AI-006 تایید دقیق/انتخاب کوتاه ✓ | AI-007 بک‌آپ با تایید ✓ | AI-008 ماتریس ۳۶ مثال ✓ — گارد: v3_6_1_phase6_assistant_test (۱۷ تست) — commit bc39c5e
- [x] فاز 7 کارایی: PERF-001 ایندکس‌های داغ ✓ | PERF-002 N+1 یادآوری/دستیار ✓ | PERF-003 encode سینک روی isolate ✓ | PERF-005 آپلود استریم ۳۰MB ✓ | PERF-006 اکسل isolate ✓ | PERF-007 تایمر شرطی ✓ | PERF-008 جستجوی SQL ✓ — PERF-004 (صفحه‌بندی DB لیست‌ها) به v3.6.2 موکول شد (نیازمند بازطراحی UI؛ رندر lazy + تجمیع‌ها همین حالا) — گارد: v3_6_1_phase7_perf_test (۱۱ تست) — commit 67d06be
- [x] فاز 8 ریلیز: REL-001 مولد keystore + راهنمای فارسی ✓ (e168bad) | REL-002 امضای شرطی CI ✓ (e168bad) | REL-003 پین SHA همه اکشن‌ها ✓ | REL-005 checksums+SBOM ✓ | REL-006 پین Flutter 3.35.0 ✓ | REL-007 needs لایسنس ✓ — گارد: v3_6_1_phase8_rel_test (۷ تست) — commit 0230cd3
- [x] فاز 9 محصول: PROD-001 گارد موجودی ✓ | PROD-002 برگشت انبار حذف قلم ✓ | PROD-004 گارانتی از گذار تحویل ✓ | PROD-005 گذار رسمی ابطال (۶ گذار RBAC) ✓ | PROD-006 تلفن اختیار+اعتبارسنجی ✓ | PROD-009 ذخیره واقعی امضای خریدار ✓ | PROD-010 برچسب مشترک اکسل ✓ — گارد: v3_6_1_phase9_product_test (۱۳ تست) — commit d0212ea
- نیاز صاحب برنامه: اجرای مولد keystore روی ویندوز + ثبت چهار GitHub Secrets (راهنمای فارسی: tools/keystore-gen)
- نسخه: 3.6.1 — هم‌گامی سه‌نقطه + CHANGELOG — ریلیز با تگ v3.6.1

## پیوست v3.6.2 — ابزار سازنده + چرخش کلید لایسنس نسخه ۲ (۱۴۰۵/۰۹/۱۷)
- [x] ابزار «مولد و فعالساز» `JSH-License-Tool.exe` — سورس Go در [tools/lictool](../../tools/lictool/README.md): مولد کد v1 + مولد توکن v2 + فعالساز بانک مشتری + keygen + آرشیو CSV — سازگاری بیت‌به‌بیت با هسته Dart (fixture دوطرفه)
- [x] چرخش کلید عمومی لایسنس v2 — seed جدید فقط نزد صاحب برنامه؛ توکن v2 فقط در برنامه ۳٫۶٫۲+ تأیید می‌شود؛ کد v1 بدون تغییر روی همه نسخه‌ها
- [x] ARC-002/PERF-004 همچنان موکول (پس از این ریلیز به نسخه بعد)
- نسخه: 3.6.2 — ریلیز با تگ v3.6.2
