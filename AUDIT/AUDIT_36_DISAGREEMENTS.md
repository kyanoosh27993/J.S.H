# AUDIT_36_DISAGREEMENTS — اختلاف‌ها و داوری
1) گارانتی از updatedAt یا DateTime.now؟ Agent-08 گفت updatedAt (warranty_page:164)؛ Red-Team گفت DateTime.now (core/warranty.dart:60). داوری: هر دو مسیر وجود دارد — مسیر گزارش/دفتر از updatedAt و مسیر محاسبه سقف از now؛ ناسازگاری تأیید شد → PROD-004 (ثبت delivered_at) در ROADMAP.
2) رد شد سناریوی zip-slip اتچ بین Agent-05 و Agent-12: هر دو SafePath را سالم یافتند؛ فقط «مانیفست بدون entry» (DB-012) باقی است — در CSV.
3) «۷۵۲ تست» ادعای v3.5 در برابر ۴۹۳ محلی: توضیح — عدد ۷۵۲ از اجرای CI/full با پکیج‌ها بود؛ محلی --exclude-tags=golden = ۴۹۳. BASELINE هر دو را ثبت می‌کند؛ عدد README از اجرای رسمی (CI) می‌آید.
