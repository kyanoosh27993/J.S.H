# WIRING_36 — نقشه سیم‌کشی تغییرات v3.6.0
| تغییر | ورودی | خروجی | تست |
|---|---|---|---|
| ادغام intCols (DB-001/002) | db.dart بلوک مهاجرت | ستون‌های synced/op_id/user_id/dest_*/cost/returned روی هر نصب | V36-01 |
| unique ایندکس‌ها (DB-007/008) | بلوک ایندکس | uq_purchase_invoices_number + uq_*_uuid | regression BUG-11 الگو |
| مجوز INTERNET (DEV-001) | AndroidManifest main | شبکه در release | V36-02 |
| FIN-007 صندوق پیش‌فرض بیعانه | PaymentRepo.insert | receiveFromCustomer با sourceId صندوق | BUG-04 مسیر |
| ARC-003 گارد ابطال دوبل | InvoiceRepo.cancel | پیام «قبلاً ابطال شده» | regression BUG-09 |
| PROD-003 گارد تحویل | DeliveryService.deliver | StateError وضعیت | phase3_board regression |
| UX-101 money() | pdf_service | بدون «تومان تومان» | v3_phase2_forms |
| SEC-004 پیام عمومی | mobile_link_service ×۸ | بدون افشای استثنا | — |
