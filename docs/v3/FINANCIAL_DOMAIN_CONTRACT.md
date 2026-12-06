# FINANCIAL_DOMAIN_CONTRACT (قرارداد مالی واحد — v3.6)
1. علامت: balance = Σdebit − Σcredit؛ مثبت = مشتری/فروشنده به ما بدهکار (repos_accounting.dart:3-6 مرجع).
2. مانده فروش = (total − discount − returned) − (paid − refunded)؛ مانده خرید = (total − discount − returned) − (paid − refunded) — تنها از InvoiceRepo.remainingOf / معادل خرید (ARC-009: ممنوعیت کپی فرمول).
3. تخفیف فقط با گارد ≤ total (BUG-14) و پست ledger ردیف بستانکار ref_kind='sale_discount' (v3.6.1 — FIN-009).
4. پرداخت/دریافت: سقف مانده + conditional update یا client_uuid یکتا (v3.6.1 — FIN-006/RT-002).
5. بیعانه بدون مقصد → صندوق پیش‌فرض (v3.6.0 اجرا شد — FIN-007).
6. برگشت: سقف به تفکیک part داخل transaction؛ وارون کامل ledger/cash/inventory/P&L.
7. ابطال: یک‌بار (گارد v3.6.0)؛ reversal قابل ردیابی؛ اصل سند حفظ.
8. سربار: توزیع با باقیمانده واحدی (v3.6.1 — FIN-003).
9. reconciliation چهارگانه شبانه: ledger↔مانده اشخاص↔cash↔inventory_moves با جدول reconciliations.
