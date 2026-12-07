# نقشه گراف معماری برنامه (Graphify)

**آخرین به‌روزرسانی:** 2026-12-07T12:45:13
**فایل‌های Dart:** 133 — **خطوط کد:** 54762 — **لبه‌های وابستگی داخلی:** 204

## چطور استفاده کنم؟
قبل از هر اصلاح، فایل هدف را در گراف پیدا کن؛ مسیر وابستگی‌هایش نشان می‌دهد چه چیزهایی تحت‌تأثیر قرار می‌گیرد. بعد از اصلاح، دوباره graphify اجرا کن (اسکیل واچر).

## ماژول‌ها

| ماژول | فایل‌ها | خطوط |
|---|---|---|
| core/services | 47 | 15313 |
| features/accounting | 7 | 5087 |
| shared/widgets | 21 | 3792 |
| features/invoices | 4 | 3016 |
| features/settings | 4 | 2719 |
| features/intake | 2 | 1592 |
| features/home | 2 | 1487 |
| features/shell | 1 | 1491 |
| core/repos | 1 | 1229 |
| core/theme | 3 | 1228 |
| core/services/thermal_printer | 4 | 1210 |
| features/reports | 2 | 1076 |
| features/cashbox | 1 | 1069 |
| features/tickets | 1 | 1029 |
| core/repos_accounting | 1 | 1009 |
| features/users | 2 | 980 |
| features/warranty | 1 | 907 |
| core/db | 1 | 894 |
| core/repos_returns | 1 | 867 |
| features/orders | 2 | 851 |
| features/dbmanager | 2 | 811 |
| shared/charts | 1 | 776 |
| features/board | 1 | 745 |
| features/mobile_link | 2 | 784 |
| features/calendar | 1 | 517 |
| core/models | 1 | 491 |
| features/activation | 2 | 583 |
| features/activity | 1 | 418 |
| features/reminders | 1 | 385 |
| features/onboarding | 1 | 361 |
| features/support | 2 | 312 |
|  | 2 | 296 |
| features/assistant | 1 | 291 |
| features/customers | 1 | 268 |
| shared/motion | 1 | 263 |
| features/attachments | 1 | 225 |
| core/utils | 1 | 150 |
| core/warranty | 1 | 125 |
| core/constants | 1 | 62 |
| shared/data | 1 | 53 |

## گراف وابستگی (Mermaid)

```mermaid
flowchart TD
  N0[""]:::feat
  N1["core/constants"]:::core
  N2["core/db"]:::core
  N3["core/models"]:::core
  N4["core/repos"]:::core
  N5["core/repos_accounting"]:::core
  N6["core/repos_returns"]:::core
  N7["core/services"]:::core
  N8["core/services/thermal_printer"]:::core
  N9["core/theme"]:::core
  N10["core/utils"]:::core
  N11["core/warranty"]:::core
  N12["features/accounting"]:::feat
  N13["features/activation"]:::feat
  N14["features/activity"]:::feat
  N15["features/assistant"]:::feat
  N16["features/attachments"]:::feat
  N17["features/board"]:::feat
  N18["features/calendar"]:::feat
  N19["features/cashbox"]:::feat
  N20["features/customers"]:::feat
  N21["features/dbmanager"]:::feat
  N22["features/home"]:::feat
  N23["features/intake"]:::feat
  N24["features/invoices"]:::feat
  N25["features/mobile_link"]:::feat
  N26["features/onboarding"]:::feat
  N27["features/orders"]:::feat
  N28["features/reminders"]:::feat
  N29["features/reports"]:::feat
  N30["features/settings"]:::feat
  N31["features/shell"]:::feat
  N32["features/support"]:::feat
  N33["features/tickets"]:::feat
  N34["features/users"]:::feat
  N35["features/warranty"]:::feat
  N36["shared/charts"]:::shared
  N37["shared/data"]:::shared
  N38["shared/motion"]:::shared
  N39["shared/widgets"]:::shared

  N2 --> N7
  N7 --> N1
  N7 --> N2
  N7 --> N3
  N7 --> N4
  N7 --> N5
  N7 --> N10
  N7 --> N11
  N7 --> N39
  N8 --> N3
  N8 --> N4
  N8 --> N7
  N8 --> N10
  N9 --> N4
  N9 --> N38
  N12 --> N2
  N12 --> N3
  N12 --> N4
  N12 --> N5
  N12 --> N7
  N12 --> N10
  N12 --> N39
  N13 --> N1
  N13 --> N7
  N13 --> N10
  N13 --> N31
  N13 --> N34
  N14 --> N2
  N14 --> N4
  N14 --> N7
  N14 --> N9
  N14 --> N10
  N14 --> N39
  N15 --> N7
  N15 --> N10
  N17 --> N1
  N17 --> N3
  N17 --> N4
  N17 --> N7
  N17 --> N10
  N17 --> N33
  N17 --> N39
  N18 --> N1
  N18 --> N3
  N18 --> N4
  N18 --> N7
  N18 --> N10
  N18 --> N33
  N18 --> N37
  N19 --> N2
  N19 --> N3
  N19 --> N4
  N19 --> N5
  N19 --> N7
  N19 --> N10
  N19 --> N27
  N19 --> N39
  N20 --> N3
  N20 --> N4
  N20 --> N7
  N20 --> N10
  N20 --> N33
  N20 --> N39
  N21 --> N7
  N21 --> N10
  N21 --> N39
  N22 --> N1
  N22 --> N2
  N22 --> N3
  N22 --> N4
  N22 --> N7
  N22 --> N9
  N22 --> N10
  N22 --> N33
  N22 --> N36
  N22 --> N38
  N22 --> N39
  N23 --> N1
  N23 --> N2
  N23 --> N3
  N23 --> N4
  N23 --> N7
  N23 --> N10
  N23 --> N23
  N23 --> N27
  N23 --> N33
  N23 --> N39
  N24 --> N2
  N24 --> N3
  N24 --> N4
  N24 --> N5
  N24 --> N6
  N24 --> N7
  N24 --> N8
  N24 --> N10
  N24 --> N12
  N24 --> N27
  N24 --> N33
  N24 --> N39
  N25 --> N1
  N25 --> N2
  N25 --> N4
  N25 --> N7
  N25 --> N10
  N25 --> N12
  N25 --> N33
  N25 --> N39
  N26 --> N1
  N26 --> N4
  N26 --> N7
  N26 --> N10
  N27 --> N1
  N27 --> N2
  N27 --> N3
  N27 --> N4
  N27 --> N7
  N27 --> N10
  N27 --> N33
  N27 --> N39
  N28 --> N1
  N28 --> N3
  N28 --> N4
  N28 --> N7
  N28 --> N10
  N28 --> N33
  N28 --> N39
  N29 --> N2
  N29 --> N3
  N29 --> N7
  N29 --> N10
  N29 --> N39
  N30 --> N1
  N30 --> N3
  N30 --> N4
  N30 --> N7
  N30 --> N9
  N30 --> N10
  N30 --> N16
  N30 --> N36
  N30 --> N38
  N30 --> N39
  N31 --> N1
  N31 --> N7
  N31 --> N9
  N31 --> N10
  N31 --> N12
  N31 --> N14
  N31 --> N15
  N31 --> N17
  N31 --> N18
  N31 --> N19
  N31 --> N20
  N31 --> N21
  N31 --> N22
  N31 --> N23
  N31 --> N24
  N31 --> N25
  N31 --> N27
  N31 --> N28
  N31 --> N29
  N31 --> N30
  N31 --> N32
  N31 --> N34
  N31 --> N35
  N31 --> N38
  N31 --> N39
  N32 --> N1
  N32 --> N7
  N32 --> N10
  N33 --> N1
  N33 --> N3
  N33 --> N4
  N33 --> N5
  N33 --> N7
  N33 --> N10
  N33 --> N16
  N33 --> N27
  N33 --> N39
  N34 --> N1
  N34 --> N4
  N34 --> N7
  N34 --> N10
  N34 --> N39
  N35 --> N2
  N35 --> N3
  N35 --> N4
  N35 --> N7
  N35 --> N9
  N35 --> N10
  N35 --> N11
  N35 --> N33
  N35 --> N39
  N36 --> N9
  N36 --> N10
  N36 --> N39
  N38 --> N9
  N39 --> N2
  N39 --> N4
  N39 --> N5
  N39 --> N7
  N39 --> N9
  N39 --> N10
  N39 --> N37
  N39 --> N38
```

## فایل‌ها

| فایل | ماژول | خطوط |
|---|---|---|
| lib/app.dart |  | 216 |
| lib/core/constants.dart | core/constants | 62 |
| lib/core/db/db.dart | core/db | 894 |
| lib/core/models.dart | core/models | 491 |
| lib/core/repos.dart | core/repos | 1229 |
| lib/core/repos_accounting.dart | core/repos_accounting | 1009 |
| lib/core/repos_returns.dart | core/repos_returns | 867 |
| lib/core/services/a5_receipt_service.dart | core/services | 690 |
| lib/core/services/activation_service.dart | core/services | 227 |
| lib/core/services/app_session.dart | core/services | 205 |
| lib/core/services/assistant_commands_v23.dart | core/services | 838 |
| lib/core/services/assistant_commands_v3.dart | core/services | 142 |
| lib/core/services/assistant_registry.dart | core/services | 637 |
| lib/core/services/assistant_service.dart | core/services | 980 |
| lib/core/services/attach_service.dart | core/services | 406 |
| lib/core/services/auth_service.dart | core/services | 443 |
| lib/core/services/backup_service.dart | core/services | 486 |
| lib/core/services/calendar_export_service.dart | core/services | 118 |
| lib/core/services/daily_report_service.dart | core/services | 262 |
| lib/core/services/delivery_service.dart | core/services | 146 |
| lib/core/services/device_service.dart | core/services | 228 |
| lib/core/services/doc_print_service.dart | core/services | 368 |
| lib/core/services/doc_registry.dart | core/services | 137 |
| lib/core/services/export_saver.dart | core/services | 127 |
| lib/core/services/file_guard.dart | core/services | 75 |
| lib/core/services/font_service.dart | core/services | 107 |
| lib/core/services/forecast_service.dart | core/services | 154 |
| lib/core/services/home_stats_service.dart | core/services | 157 |
| lib/core/services/install_paths.dart | core/services | 113 |
| lib/core/services/install_report_service.dart | core/services | 110 |
| lib/core/services/license_gate_service.dart | core/services | 121 |
| lib/core/services/license_service.dart | core/services | 224 |
| lib/core/services/license_v2_service.dart | core/services | 96 |
| lib/core/services/manager_stats_service.dart | core/services | 313 |
| lib/core/services/menu_order.dart | core/services | 64 |
| lib/core/services/mobile_link_service.dart | core/services | 1102 |
| lib/core/services/pair_service.dart | core/services | 350 |
| lib/core/services/pdf_service.dart | core/services | 464 |
| lib/core/services/print_form_service.dart | core/services | 1746 |
| lib/core/services/print_targets.dart | core/services | 58 |
| lib/core/services/receipt_print_service.dart | core/services | 393 |
| lib/core/services/reminder_service.dart | core/services | 166 |
| lib/core/services/report_template_seed.dart | core/services | 125 |
| lib/core/services/return_print_service.dart | core/services | 588 |
| lib/core/services/secure_link.dart | core/services | 274 |
| lib/core/services/sensitive_op_pin.dart | core/services | 54 |
| lib/core/services/service_guard.dart | core/services | 51 |
| lib/core/services/shop_settings_service.dart | core/services | 146 |
| lib/core/services/supervisor_service.dart | core/services | 210 |
| lib/core/services/sync_service.dart | core/services | 315 |
| lib/core/services/thermal_printer/escpos_doc_service.dart | core/services/thermal_printer | 313 |
| lib/core/services/thermal_printer/escpos_engine.dart | core/services/thermal_printer | 561 |
| lib/core/services/thermal_printer/thermal_device_dialog.dart | core/services/thermal_printer | 207 |
| lib/core/services/thermal_printer/thermal_send_service.dart | core/services/thermal_printer | 129 |
| lib/core/services/thermal_template_render.dart | core/services | 295 |
| lib/core/services/warehouse_report_service.dart | core/services | 802 |
| lib/core/services/warranty_guard_service.dart | core/services | 72 |
| lib/core/services/xlsx_export_service.dart | core/services | 128 |
| lib/core/theme/glass_tokens.dart | core/theme | 195 |
| lib/core/theme/motion_tokens.dart | core/theme | 239 |
| lib/core/theme/theme_config.dart | core/theme | 794 |
| lib/core/utils.dart | core/utils | 150 |
| lib/core/warranty.dart | core/warranty | 125 |
| lib/features/accounting/cash_ops_page.dart | features/accounting | 565 |
| lib/features/accounting/definitions_page.dart | features/accounting | 489 |
| lib/features/accounting/parts_page.dart | features/accounting | 429 |
| lib/features/accounting/pending_pages.dart | features/accounting | 70 |
| lib/features/accounting/purchase_page.dart | features/accounting | 1007 |
| lib/features/accounting/reports_page.dart | features/accounting | 1185 |
| lib/features/accounting/warehouse_reports_page.dart | features/accounting | 1342 |
| lib/features/activation/activation_page.dart | features/activation | 218 |
| lib/features/activation/pair_page.dart | features/activation | 365 |
| lib/features/activity/activity_page.dart | features/activity | 418 |
| lib/features/assistant/assistant_page.dart | features/assistant | 291 |
| lib/features/attachments/desktop_camera_page.dart | features/attachments | 225 |
| lib/features/board/board.dart | features/board | 745 |
| lib/features/calendar/calendar_page.dart | features/calendar | 517 |
| lib/features/cashbox/cashbox_page.dart | features/cashbox | 1069 |
| lib/features/customers/customers.dart | features/customers | 268 |
| lib/features/dbmanager/db_manager_page.dart | features/dbmanager | 661 |
| lib/features/dbmanager/supervisor_gate.dart | features/dbmanager | 150 |
| lib/features/home/dashboard.dart | features/home | 1143 |
| lib/features/home/manager_stats_card.dart | features/home | 344 |
| lib/features/intake/intake.dart | features/intake | 1328 |
| lib/features/intake/intake_list.dart | features/intake | 264 |
| lib/features/invoices/invoices.dart | features/invoices | 638 |
| lib/features/invoices/purchase_tabs.dart | features/invoices | 753 |
| lib/features/invoices/return_forms.dart | features/invoices | 1155 |
| lib/features/invoices/return_tabs.dart | features/invoices | 470 |
| lib/features/mobile_link/mobile_link_page.dart | features/mobile_link | 364 |
| lib/features/mobile_link/scanner_page.dart | features/mobile_link | 420 |
| lib/features/onboarding/onboarding.dart | features/onboarding | 361 |
| lib/features/orders/barcode_scanner.dart | features/orders | 164 |
| lib/features/orders/orders_page.dart | features/orders | 687 |
| lib/features/reminders/reminders.dart | features/reminders | 385 |
| lib/features/reports/logfile_page.dart | features/reports | 295 |
| lib/features/reports/report_builder_page.dart | features/reports | 781 |
| lib/features/settings/devices_page.dart | features/settings | 402 |
| lib/features/settings/print_forms.dart | features/settings | 1028 |
| lib/features/settings/settings.dart | features/settings | 369 |
| lib/features/settings/theme_settings.dart | features/settings | 920 |
| lib/features/shell/shell.dart | features/shell | 1491 |
| lib/features/support/blocked.dart | features/support | 110 |
| lib/features/support/support.dart | features/support | 202 |
| lib/features/tickets/ticket_detail.dart | features/tickets | 1029 |
| lib/features/users/login_page.dart | features/users | 271 |
| lib/features/users/users_page.dart | features/users | 709 |
| lib/features/warranty/warranty_page.dart | features/warranty | 907 |
| lib/main.dart |  | 80 |
| lib/shared/charts/modern_charts.dart | shared/charts | 776 |
| lib/shared/data/holidays.dart | shared/data | 53 |
| lib/shared/motion/motion_widgets.dart | shared/motion | 263 |
| lib/shared/widgets/app_text.dart | shared/widgets | 83 |
| lib/shared/widgets/attachment_viewer.dart | shared/widgets | 189 |
| lib/shared/widgets/data_table_pro.dart | shared/widgets | 577 |
| lib/shared/widgets/glass_backdrop.dart | shared/widgets | 115 |
| lib/shared/widgets/glass_card.dart | shared/widgets | 39 |
| lib/shared/widgets/glass_dialog.dart | shared/widgets | 114 |
| lib/shared/widgets/glass_surface.dart | shared/widgets | 185 |
| lib/shared/widgets/hover_tile.dart | shared/widgets | 97 |
| lib/shared/widgets/list_page_pro.dart | shared/widgets | 205 |
| lib/shared/widgets/lock_pattern_field.dart | shared/widgets | 196 |
| lib/shared/widgets/perm.dart | shared/widgets | 45 |
| lib/shared/widgets/persian_number_field.dart | shared/widgets | 126 |
| lib/shared/widgets/print_target_dialog.dart | shared/widgets | 267 |
| lib/shared/widgets/qr_box.dart | shared/widgets | 37 |
| lib/shared/widgets/receive_money_dialog.dart | shared/widgets | 196 |
| lib/shared/widgets/searchable_pick.dart | shared/widgets | 187 |
| lib/shared/widgets/shamsi_calendar.dart | shared/widgets | 271 |
| lib/shared/widgets/shamsi_date_field.dart | shared/widgets | 152 |
| lib/shared/widgets/smart_data_table.dart | shared/widgets | 299 |
| lib/shared/widgets/theme_swatch_icon.dart | shared/widgets | 82 |
| lib/shared/widgets/warehouse_item_picker.dart | shared/widgets | 330 |
