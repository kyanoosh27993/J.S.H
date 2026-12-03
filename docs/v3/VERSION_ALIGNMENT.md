# یکپارچگی نسخه — Commercial 3.0/3.1.0
سه نقطه نسخه که باید همیشه برابر باشند:
1. apps/dashboard/pubspec.yaml → `version:`
2. installer/jsh_dashboard.iss → `#define MyAppVersion`
3. apps/dashboard/lib/core/constants.dart → `AppInfo.version`
گارد: version_sync_test (رگرسیون) — ریلیز فقط با هر سه برابر مجاز است.
تاریخچه: 2.5.1 → **3.0.0** (فاز ۹) → **3.1.0** (فاز ۱۴).

