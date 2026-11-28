# نقشه گراف معماری برنامه (Graphify)

**آخرین به‌روزرسانی:** 2026-11-28T00:00:00
**فایل‌های Dart:** 74 — **خطوط کد:** 24954 — **لبه‌های وابستگی داخلی:** 339

## چطور استفاده کنم؟
قبل از هر اصلاح، فایل هدف را در گراف پیدا کن؛ مسیر وابستگی‌هایش نشان می‌دهد چه چیزهایی تحت‌تأثیر قرار می‌گیرند. بعد از اصلاح، دوباره graphify اجرا کن (اسکیل واچر).

## ماژول‌ها

| ماژول | فایل‌ها | خطوط |
|---|---|---|
| core/services | 24 | 6123 |
| shared/widgets | 10 | 1952 |
| features/settings | 3 | 1669 |
| features/home | 1 | 1107 |
| features/intake | 1 | 1073 |
| core/repos.dart | 1 | 1005 |
| features/users | 2 | 873 |
| features/dbmanager | 2 | 767 |
| shared/charts | 1 | 715 |
| features/tickets | 1 | 708 |
| features/orders | 2 | 697 |
| features/board | 1 | 696 |
| features/shell | 1 | 668 |
| features/warranty | 1 | 645 |
| features/cashbox | 1 | 566 |
| features/invoices | 1 | 523 |
| features/calendar | 1 | 517 |
| core/models.dart | 1 | 470 |
| core/db | 1 | 466 |
| core/theme | 1 | 465 |
| features/activation | 2 | 451 |
| features/activity | 1 | 418 |
| features/reminders | 1 | 385 |
| features/onboarding | 1 | 356 |
| features/mobile_link | 2 | 346 |
| features/support | 2 | 270 |
| features/customers | 1 | 264 |
| root | 2 | 242 |
| features/assistant | 1 | 184 |
| core/warranty.dart | 1 | 125 |
| core/utils.dart | 1 | 93 |
| core/constants.dart | 1 | 62 |
| shared/data | 1 | 53 |

## گراف وابستگی‌ها

```mermaid
flowchart LR
  N0["app"]:::core
  N1["core/constants"]:::core
  N2["core/db/db"]:::data
  N3["core/models"]:::data
  N4["core/repos"]:::data
  N5["core/services/a5_receipt_service"]:::svc
  N6["core/services/activation_service"]:::svc
  N7["core/services/app_session"]:::svc
  N8["core/services/assistant_service"]:::svc
  N9["core/services/attach_service"]:::svc
  N10["core/services/auth_service"]:::svc
  N11["core/services/backup_service"]:::svc
  N12["core/services/calendar_export_service"]:::svc
  N13["core/services/daily_report_service"]:::svc
  N14["core/services/delivery_service"]:::svc
  N15["core/services/font_service"]:::svc
  N16["core/services/forecast_service"]:::svc
  N17["core/services/home_stats_service"]:::svc
  N18["core/services/install_paths"]:::svc
  N19["core/services/install_report_service"]:::svc
  N20["core/services/license_gate_service"]:::svc
  N21["core/services/license_service"]:::svc
  N22["core/services/mobile_link_service"]:::svc
  N23["core/services/pair_service"]:::svc
  N24["core/services/pdf_service"]:::svc
  N25["core/services/print_form_service"]:::svc
  N26["core/services/reminder_service"]:::svc
  N27["core/services/shop_settings_service"]:::svc
  N28["core/services/supervisor_service"]:::svc
  N29["core/theme/theme_config"]:::core
  N30["core/utils"]:::core
  N31["core/warranty"]:::core
  N32["features/activation/activation_page"]:::feat
  N33["features/activation/pair_page"]:::feat
  N34["features/activity/activity_page"]:::feat
  N35["features/assistant/assistant_page"]:::feat
  N36["features/board/board"]:::feat
  N37["features/calendar/calendar_page"]:::feat
  N38["features/cashbox/cashbox_page"]:::feat
  N39["features/customers/customers"]:::feat
  N40["features/dbmanager/db_manager_page"]:::feat
  N41["features/dbmanager/supervisor_gate"]:::feat
  N42["features/home/dashboard"]:::feat
  N43["features/intake/intake"]:::feat
  N44["features/invoices/invoices"]:::feat
  N45["features/mobile_link/mobile_link_page"]:::feat
  N46["features/mobile_link/scanner_page"]:::feat
  N47["features/onboarding/onboarding"]:::feat
  N48["features/orders/barcode_scanner"]:::feat
  N49["features/orders/orders_page"]:::feat
  N50["features/reminders/reminders"]:::feat
  N51["features/settings/print_forms"]:::feat
  N52["features/settings/settings"]:::feat
  N53["features/settings/theme_settings"]:::feat
  N54["features/shell/shell"]:::feat
  N55["features/support/blocked"]:::feat
  N56["features/support/support"]:::feat
  N57["features/tickets/ticket_detail"]:::feat
  N58["features/users/login_page"]:::feat
  N59["features/users/users_page"]:::feat
  N60["features/warranty/warranty_page"]:::feat
  N61["main"]:::core
  N62["shared/charts/modern_charts"]:::shared
  N63["shared/data/holidays"]:::shared
  N64["shared/widgets/app_text"]:::shared
  N65["shared/widgets/attachment_viewer"]:::shared
  N66["shared/widgets/data_table_pro"]:::shared
  N67["shared/widgets/hover_tile"]:::shared
  N68["shared/widgets/lock_pattern_field"]:::shared
  N69["shared/widgets/persian_number_field"]:::shared
  N70["shared/widgets/qr_box"]:::shared
  N71["shared/widgets/shamsi_calendar"]:::shared
  N72["shared/widgets/shamsi_date_field"]:::shared
  N73["shared/widgets/smart_data_table"]:::shared
  classDef svc fill:#dbe9ff,stroke:#3b6db5
  classDef feat fill:#e2f7e2,stroke:#3d9e4f
  classDef shared fill:#fff3d6,stroke:#c99a2e
  classDef data fill:#f2dcff,stroke:#8a54b5
  classDef core fill:#eee,stroke:#555
  N0 --> N1
  N0 --> N6
  N0 --> N7
  N0 --> N11
  N0 --> N19
  N0 --> N26
  N0 --> N29
  N0 --> N32
  N0 --> N33
  N0 --> N45
  N0 --> N47
  N0 --> N54
  N0 --> N55
  N0 --> N58
  N2 --> N10
  N2 --> N18
  N4 --> N2
  N4 --> N3
  N4 --> N10
  N4 --> N28
  N4 --> N30
  N5 --> N3
  N5 --> N24
  N5 --> N27
  N5 --> N30
  N6 --> N1
  N6 --> N3
  N6 --> N4
  N6 --> N21
  N6 --> N28
  N6 --> N30
  N7 --> N1
  N7 --> N3
  N7 --> N4
  N7 --> N6
  N7 --> N10
  N7 --> N11
  N7 --> N19
  N7 --> N21
  N7 --> N26
  N7 --> N28
  N8 --> N2
  N8 --> N3
  N8 --> N4
  N8 --> N7
  N8 --> N10
  N8 --> N11
  N8 --> N13
  N8 --> N16
  N8 --> N17
  N8 --> N24
  N8 --> N26
  N8 --> N30
  N8 --> N31
  N9 --> N2
  N9 --> N20
  N9 --> N28
  N10 --> N2
  N10 --> N4
  N10 --> N28
  N11 --> N2
  N11 --> N4
  N12 --> N1
  N12 --> N4
  N12 --> N30
  N13 --> N2
  N13 --> N30
  N14 --> N3
  N14 --> N4
  N14 --> N7
  N14 --> N28
  N14 --> N31
  N16 --> N3
  N16 --> N4
  N16 --> N31
  N17 --> N2
  N19 --> N1
  N19 --> N21
  N21 --> N1
  N21 --> N4
  N21 --> N30
  N22 --> N1
  N22 --> N2
  N22 --> N3
  N22 --> N4
  N22 --> N6
  N22 --> N7
  N23 --> N1
  N23 --> N4
  N24 --> N1
  N24 --> N3
  N24 --> N30
  N25 --> N2
  N25 --> N3
  N25 --> N4
  N25 --> N24
  N25 --> N27
  N25 --> N30
  N26 --> N1
  N26 --> N2
  N26 --> N3
  N26 --> N4
  N27 --> N1
  N27 --> N4
  N28 --> N2
  N28 --> N4
  N28 --> N10
  N29 --> N4
  N31 --> N2
  N31 --> N4
  N32 --> N1
  N32 --> N6
  N32 --> N7
  N32 --> N30
  N33 --> N1
  N33 --> N7
  N33 --> N23
  N33 --> N54
  N33 --> N58
  N34 --> N2
  N34 --> N4
  N34 --> N28
  N34 --> N29
  N34 --> N30
  N34 --> N64
  N34 --> N72
  N35 --> N8
  N36 --> N1
  N36 --> N3
  N36 --> N4
  N36 --> N7
  N36 --> N10
  N36 --> N14
  N36 --> N30
  N36 --> N57
  N36 --> N64
  N37 --> N1
  N37 --> N3
  N37 --> N4
  N37 --> N12
  N37 --> N30
  N37 --> N57
  N37 --> N63
  N38 --> N3
  N38 --> N4
  N38 --> N7
  N38 --> N30
  N38 --> N49
  N38 --> N66
  N38 --> N69
  N39 --> N3
  N39 --> N4
  N39 --> N30
  N39 --> N57
  N39 --> N66
  N40 --> N11
  N40 --> N28
  N40 --> N30
  N40 --> N41
  N40 --> N66
  N41 --> N28
  N41 --> N30
  N42 --> N1
  N42 --> N2
  N42 --> N3
  N42 --> N4
  N42 --> N7
  N42 --> N10
  N42 --> N16
  N42 --> N17
  N42 --> N29
  N42 --> N30
  N42 --> N57
  N42 --> N62
  N42 --> N64
  N42 --> N72
  N43 --> N1
  N43 --> N3
  N43 --> N4
  N43 --> N5
  N43 --> N7
  N43 --> N9
  N43 --> N26
  N43 --> N27
  N43 --> N30
  N43 --> N68
  N43 --> N69
  N43 --> N72
  N44 --> N2
  N44 --> N3
  N44 --> N4
  N44 --> N7
  N44 --> N9
  N44 --> N25
  N44 --> N30
  N44 --> N49
  N44 --> N57
  N44 --> N64
  N44 --> N66
  N44 --> N70
  N45 --> N1
  N45 --> N22
  N46 --> N1
  N46 --> N23
  N47 --> N1
  N47 --> N4
  N47 --> N7
  N47 --> N19
  N47 --> N21
  N47 --> N30
  N49 --> N1
  N49 --> N3
  N49 --> N4
  N49 --> N5
  N49 --> N7
  N49 --> N9
  N49 --> N10
  N49 --> N22
  N49 --> N25
  N49 --> N30
  N49 --> N48
  N49 --> N57
  N49 --> N64
  N49 --> N66
  N49 --> N69
  N49 --> N70
  N50 --> N1
  N50 --> N3
  N50 --> N4
  N50 --> N13
  N50 --> N26
  N50 --> N30
  N50 --> N57
  N50 --> N72
  N51 --> N3
  N51 --> N4
  N51 --> N9
  N51 --> N24
  N51 --> N25
  N51 --> N29
  N51 --> N30
  N51 --> N64
  N52 --> N1
  N52 --> N4
  N52 --> N7
  N52 --> N27
  N52 --> N30
  N53 --> N15
  N53 --> N29
  N53 --> N30
  N53 --> N62
  N53 --> N64
  N53 --> N67
  N54 --> N1
  N54 --> N6
  N54 --> N7
  N54 --> N21
  N54 --> N29
  N54 --> N30
  N54 --> N34
  N54 --> N35
  N54 --> N36
  N54 --> N37
  N54 --> N38
  N54 --> N39
  N54 --> N40
  N54 --> N42
  N54 --> N43
  N54 --> N44
  N54 --> N45
  N54 --> N46
  N54 --> N49
  N54 --> N50
  N54 --> N51
  N54 --> N52
  N54 --> N53
  N54 --> N56
  N54 --> N59
  N54 --> N60
  N54 --> N64
  N54 --> N67
  N55 --> N1
  N56 --> N1
  N56 --> N6
  N56 --> N7
  N56 --> N30
  N57 --> N1
  N57 --> N3
  N57 --> N4
  N57 --> N7
  N57 --> N9
  N57 --> N14
  N57 --> N26
  N57 --> N28
  N57 --> N30
  N57 --> N48
  N57 --> N65
  N57 --> N70
  N58 --> N1
  N58 --> N7
  N58 --> N64
  N59 --> N4
  N59 --> N7
  N59 --> N10
  N59 --> N30
  N59 --> N64
  N59 --> N72
  N59 --> N73
  N60 --> N3
  N60 --> N4
  N60 --> N7
  N60 --> N29
  N60 --> N30
  N60 --> N31
  N60 --> N57
  N60 --> N64
  N60 --> N72
  N61 --> N0
  N61 --> N7
  N61 --> N15
  N61 --> N29
  N62 --> N29
  N62 --> N30
  N62 --> N64
  N64 --> N29
  N65 --> N9
  N65 --> N30
  N66 --> N4
  N66 --> N29
  N66 --> N30
  N66 --> N64
  N68 --> N30
  N69 --> N30
  N70 --> N30
  N71 --> N30
  N71 --> N63
  N72 --> N30
  N72 --> N71
  N73 --> N30
```

## فایل‌های بدون وابستگی ورودی (ورودی آزاد)

- lib/main.dart
