# BASELINE v3.6 (فاز 0 — سند مبنای ممیزی)
- Commit مبنا: `f0fd9cc` (تگ v3.5.0-7-gf0fd9cc) — شاخه main — ۲۰۲۶/۱۲/۰۶
- Flutter 3.35.0 stable / Dart — pubspec 3.5.0+1 → هدف 3.6.0
- رگرسیون محلی مبنا: **۴۹۳ تست سبز** (exit 0) با `flutter test --exclude-tags=golden`
- CI مبنا: build سبز روی f0fd9cc — Release v3.5.0 با ۴ فایل منتشر شده
- skipهای ایستا: ۲ (شرطی، بادلیل — install_paths روی ویندوز) + ۳ placeholder همیشه‌سبز (QA-004)
- NOT RUN مستند: دستگاه واقعی ویندوز/اندروید، پرینتر، EXPLAIN QUERY PLAN (sqlite3/دستگاه در سندباکس نیست)
