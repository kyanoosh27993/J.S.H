# یکپارچگی نسخه — Commercial 3.0/3.1.0
سه نقطه نسخه که باید همیشه برابر باشند:
1. apps/dashboard/pubspec.yaml → `version:`
2. installer/jsh_dashboard.iss → `#define MyAppVersion`
3. apps/dashboard/lib/core/constants.dart → `AppInfo.version`
گارد: version_sync_test (رگرسیون) — ریلیز فقط با هر سه برابر مجاز است.
سطوح تکمیلی (قانون ۲۲ — گارد check_readme_sync): سرتیتر صدر `docs/dashboard/CHANGELOG.md` و خط «نسخه جاری» در `docs/dashboard/STATE.md` و توضیح مخزن (About — با بات status-sync) هم باید با نسخه pubspec برابر باشند.
تاریخچه: 2.5.1 → **3.0.0** (فاز ۹) → **3.1.0** (فاز ۱۴) → **3.2.0** (پرامپت ۳.۱) → **3.3.0** (پرامپت ۳.۳) → **3.4.0** (پرامپت ۳.۴ — سیستم حرکت) → **3.5.0** (پرامپت ۳.۵ — ممیزی مالی، RBAC چهارگانه، بازیابی امن، دستیار نسل ۴) → **3.6.0** (پرامپت ۳.۶ — ممیزی مستقل ۱۲ عامل، رفع DB-001/002 و DEV-001، ریلیز با known-issues مستند) → **3.6.1** (اجرای کامل ROADMAP_36 — فازهای ۵..۹ + سخت‌سازی ریلیز، ۵۸ رفع با گارد فازبه‌فاز).

