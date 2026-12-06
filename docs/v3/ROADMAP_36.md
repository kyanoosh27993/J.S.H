# ROADMAP v3.6.1 (باقیمانده یافته‌های ممیزی — مالکیت و ترتیب)
وضعیت اجرا (۱۴۰۵/۰۹/۱۵ — اجرای فاز به فاز طبق دستور «شروع کن»):
- [x] فاز 1 امنیت (P1): SEC-001 whitelist pull ✓ | SEC-002 خاموشی legacy path ✓ | SEC-003 سقف stream ✓ | SEC-005 PBKDF2+قفل پایدار ✓ | RT-003 fail-closed ServiceGuard ✓ (b2f55ae) | RBAC-002 گارد نقش ✓ | RT-008 re-validate نشست ✓ — گارد: v3_6_1_phase1_security_test (۲۰ تست) — commit d005e38
- [x] فاز 2 مالی اتمیک: RT-001/FIN-002 transactionدار کردن مسیرها ✓ | RT-002 client_uuid+debounce ✓ | FIN-009 پست تخفیف ✓ | FIN-010 ✓ | FIN-011 ✓ | FIN-008 ✓ | FIN-003 ✓ — گارد: v3_6_1_phase2_finance_test (۸ تست) — commit ef3e397
- [x] فاز 3 RBAC سرویس‌لایه: RBAC-001 گارد همه تغییرات رجیستری گروه‌ها + manualBackup + تست deny ✓ | RBAC-003 گارد عمق‌مسیر fail-closed زنده (gateAny + ۵ صفحه + بای‌پس null بسته) ✓ | RBAC-004 تک‌منبع (logfile/kpi + مشتق PermPages + auditMenuConsistency) ✓ — گارد: v3_6_1_phase3_rbac_test (۱۸ تست) — رگرسیون ۸۰۲ سبز
- [x] فاز 4 DB/Restore: DB-003 finally ✓ | DB-004 دو مرحله‌ای rename + خودترمیمی ✓ | DB-005 سازگاری ✓ | DB-009 abort ✓ | DB-011 schema_migrations ✓ — گارد: v3_6_1_phase4_db_test (۹ تست) — commit 3e0eca7
- [ ] فاز 5 UX/چاپ: UX-102 صفحات چندگانه، UX-103/104/106/107/109
- [ ] فاز 6 دستیار: AI-001 گیت فعل چاپ، AI-003/004/005/006/007/008
- [ ] فاز 7 کارایی: PERF-001..008 (ایندکس‌ها اول)
- [x] فاز 8 ریلیز (بخش سازنده): REL-001 مولد keystore + راهنمای فارسی صاحب برنامه ✓ (e168bad) | REL-002 امضای شرطی CI ✓ (e168bad) — بقیه: REL-003 پین SHA، REL-005 checksum/SBOM، REL-006 پین Flutter، REL-007 needs
- [ ] فاز 9 محصول: PROD-001/002/004/005/006/009/010
- نیاز صاحب برنامه: اجرای مولد keystore روی ویندوز + ثبت چهار GitHub Secrets (راهنمای فارسی: tools/keystore-gen) | تصمیم وضعیت cancelled | امضای مشتری واقعی یا حذف ادعا
- رگرسیون فعلی: 811 تست سبز — analyze صفر خطا — ریلیز v3.6.1 پس از اتمام فازهای ۵..۹
