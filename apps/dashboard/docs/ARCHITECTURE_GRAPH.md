# نقشه گراف معماری برنامه (Graphify)

**آخرین به‌روزرسانی:** 2026-12-07T16:59:25
**فایل‌های Dart:** 144 — **خطوط کد:** 60507 — **لبه‌های وابستگی داخلی:** 139

## چطور استفاده کنم؟
قبل از هر اصلاح، فایل هدف را در گراف پیدا کن؛ مسیر وابستگی‌هایش نشان می‌دهد چه چیزهایی تحت‌تأثیر قرار می‌گیرد. بعد از اصلاح، دوباره graphify اجرا کن (اسکیل واچر).

## ماژول‌ها

| ماژول | فایل‌ها | خطوط |
|---|---|---|
| — | 2 | 327 |
| core | 7 | 4631 |
| core/db | 1 | 1063 |
| core/services | 53 | 17965 |
| core/services/thermal_printer | 4 | 1230 |
| core/theme | 3 | 1228 |
| features/accounting | 8 | 5712 |
| features/activation | 2 | 583 |
| features/activity | 1 | 418 |
| features/assistant | 1 | 376 |
| features/attachments | 1 | 225 |
| features/board | 1 | 745 |
| features/calendar | 1 | 530 |
| features/cashbox | 1 | 1077 |
| features/customers | 1 | 444 |
| features/dbmanager | 3 | 1072 |
| features/home | 2 | 1487 |
| features/intake | 2 | 1615 |
| features/invoices | 4 | 3084 |
| features/mobile_link | 2 | 756 |
| features/onboarding | 1 | 384 |
| features/orders | 2 | 845 |
| features/reminders | 1 | 389 |
| features/reports | 2 | 1076 |
| features/settings | 4 | 2848 |
| features/shell | 1 | 1502 |
| features/support | 2 | 312 |
| features/tickets | 1 | 1077 |
| features/users | 3 | 1291 |
| features/warranty | 1 | 909 |
| shared/charts | 1 | 776 |
| shared/data | 1 | 53 |
| shared/motion | 1 | 269 |
| shared/widgets | 23 | 4208 |

```mermaid
flowchart TD
  N0[""]::shared
  N1["core"]::core
  N2["core/db"]::core
  N3["core/services"]::core
  N4["core/services/thermal_printer"]::core
  N5["core/theme"]::core
  N6["features/accounting"]::feat
  N7["features/activation"]::feat
  N8["features/activity"]::feat
  N9["features/assistant"]::feat
  N10["features/attachments"]::feat
  N11["features/board"]::feat
  N12["features/calendar"]::feat
  N13["features/cashbox"]::feat
  N14["features/customers"]::feat
  N15["features/dbmanager"]::feat
  N16["features/home"]::feat
  N17["features/intake"]::feat
  N18["features/invoices"]::feat
  N19["features/mobile_link"]::feat
  N20["features/onboarding"]::feat
  N21["features/orders"]::feat
  N22["features/reminders"]::feat
  N23["features/reports"]::feat
  N24["features/settings"]::feat
  N25["features/shell"]::feat
  N26["features/support"]::feat
  N27["features/tickets"]::feat
  N28["features/users"]::feat
  N29["features/warranty"]::feat
  N30["shared/charts"]::shared
  N31["shared/data"]::shared
  N32["shared/motion"]::shared
  N33["shared/widgets"]::shared

  N2 --> N3
  N3 --> N1
  N3 --> N2
  N3 --> N33
  N4 --> N1
  N4 --> N3
  N5 --> N1
  N5 --> N32
  N6 --> N1
  N6 --> N2
  N6 --> N3
  N6 --> N33
  N7 --> N1
  N7 --> N3
  N7 --> N25
  N7 --> N28
  N8 --> N1
  N8 --> N2
  N8 --> N5
  N8 --> N33
  N9 --> N1
  N9 --> N2
  N9 --> N3
  N11 --> N1
  N11 --> N3
  N11 --> N27
  N11 --> N33
  N12 --> N1
  N12 --> N3
  N12 --> N27
  N12 --> N31
  N13 --> N1
  N13 --> N2
  N13 --> N3
  N13 --> N33
  N14 --> N1
  N14 --> N3
  N14 --> N27
  N14 --> N33
  N15 --> N1
  N15 --> N3
  N15 --> N33
  N16 --> N1
  N16 --> N2
  N16 --> N3
  N16 --> N5
  N16 --> N27
  N16 --> N30
  N16 --> N32
  N16 --> N33
  N17 --> N1
  N17 --> N2
  N17 --> N3
  N17 --> N27
  N17 --> N33
  N18 --> N1
  N18 --> N2
  N18 --> N3
  N18 --> N4
  N18 --> N33
  N19 --> N1
  N19 --> N2
  N19 --> N3
  N19 --> N6
  N19 --> N27
  N19 --> N33
  N20 --> N1
  N20 --> N3
  N21 --> N1
  N21 --> N2
  N21 --> N3
  N21 --> N27
  N21 --> N33
  N22 --> N1
  N22 --> N3
  N22 --> N27
  N22 --> N33
  N23 --> N1
  N23 --> N2
  N23 --> N3
  N23 --> N33
  N24 --> N1
  N24 --> N3
  N24 --> N5
  N24 --> N10
  N24 --> N30
  N24 --> N32
  N24 --> N33
  N25 --> N1
  N25 --> N3
  N25 --> N5
  N25 --> N6
  N25 --> N8
  N25 --> N9
  N25 --> N11
  N25 --> N12
  N25 --> N13
  N25 --> N14
  N25 --> N15
  N25 --> N16
  N25 --> N17
  N25 --> N18
  N25 --> N19
  N25 --> N21
  N25 --> N22
  N25 --> N23
  N25 --> N24
  N25 --> N26
  N25 --> N28
  N25 --> N29
  N25 --> N32
  N25 --> N33
  N26 --> N1
  N26 --> N3
  N27 --> N1
  N27 --> N3
  N27 --> N10
  N27 --> N21
  N27 --> N33
  N28 --> N1
  N28 --> N2
  N28 --> N3
  N28 --> N33
  N29 --> N1
  N29 --> N2
  N29 --> N3
  N29 --> N5
  N29 --> N27
  N29 --> N33
  N30 --> N1
  N30 --> N5
  N30 --> N33
  N32 --> N5
  N33 --> N1
  N33 --> N2
  N33 --> N3
  N33 --> N5
  N33 --> N31
  N33 --> N32
```

## فایل‌ها

| فایل | ماژول | خطوط |
|---|---|---|
| lib/app.dart |  | 247 |
| lib/core/constants.dart | core | 62 |
| lib/core/db/db.dart | core/db | 1063 |
| lib/core/models.dart | core | 501 |
| lib/core/repos.dart | core | 1541 |
| lib/core/repos_accounting.dart | core | 1339 |
| lib/core/repos_returns.dart | core | 880 |
| lib/core/services/a5_receipt_service.dart | core/services | 697 |
| lib/core/services/activation_service.dart | core/services | 227 |
| lib/core/services/app_session.dart | core/services | 271 |
| lib/core/services/assistant_commands_v23.dart | core/services | 848 |
| lib/core/services/assistant_commands_v3.dart | core/services | 142 |
| lib/core/services/assistant_registry.dart | core/services | 642 |
| lib/core/services/assistant_resolve.dart | core/services | 159 |
| lib/core/services/assistant_service.dart | core/services | 1191 |
| lib/core/services/attach_service.dart | core/services | 406 |
| lib/core/services/auth_service.dart | core/services | 465 |
| lib/core/services/backup_service.dart | core/services | 599 |
| lib/core/services/calendar_export_service.dart | core/services | 118 |
| lib/core/services/customer_signature_service.dart | core/services | 249 |
| lib/core/services/daily_report_service.dart | core/services | 262 |
| lib/core/services/delivery_service.dart | core/services | 156 |
| lib/core/services/device_service.dart | core/services | 228 |
| lib/core/services/doc_print_service.dart | core/services | 446 |
| lib/core/services/doc_registry.dart | core/services | 137 |
| lib/core/services/docx_template_service.dart | core/services | 651 |
| lib/core/services/export_saver.dart | core/services | 127 |
| lib/core/services/file_guard.dart | core/services | 75 |
| lib/core/services/font_service.dart | core/services | 107 |
| lib/core/services/forecast_service.dart | core/services | 154 |
| lib/core/services/home_stats_service.dart | core/services | 165 |
| lib/core/services/install_paths.dart | core/services | 113 |
| lib/core/services/install_report_service.dart | core/services | 110 |
| lib/core/services/license_gate_service.dart | core/services | 121 |
| lib/core/services/license_service.dart | core/services | 224 |
| lib/core/services/license_v2_service.dart | core/services | 153 |
| lib/core/services/list_print_service.dart | core/services | 101 |
| lib/core/services/manager_stats_service.dart | core/services | 313 |
| lib/core/services/menu_order.dart | core/services | 64 |
| lib/core/services/mobile_link_service.dart | core/services | 1348 |
| lib/core/services/pair_service.dart | core/services | 361 |
| lib/core/services/pdf_service.dart | core/services | 464 |
| lib/core/services/print_form_service.dart | core/services | 1820 |
| lib/core/services/print_targets.dart | core/services | 58 |
| lib/core/services/rbac_service.dart | core/services | 325 |
| lib/core/services/receipt_print_service.dart | core/services | 401 |
| lib/core/services/reminder_service.dart | core/services | 199 |
| lib/core/services/repair_service.dart | core/services | 126 |
| lib/core/services/report_template_seed.dart | core/services | 125 |
| lib/core/services/return_print_service.dart | core/services | 601 |
| lib/core/services/secure_link.dart | core/services | 295 |
| lib/core/services/sensitive_op_pin.dart | core/services | 54 |
| lib/core/services/service_guard.dart | core/services | 81 |
| lib/core/services/shop_settings_service.dart | core/services | 146 |
| lib/core/services/supervisor_service.dart | core/services | 215 |
| lib/core/services/sync_service.dart | core/services | 316 |
| lib/core/services/thermal_printer/escpos_doc_service.dart | core/services/thermal_printer | 333 |
| lib/core/services/thermal_printer/escpos_engine.dart | core/services/thermal_printer | 561 |
| lib/core/services/thermal_printer/thermal_device_dialog.dart | core/services/thermal_printer | 207 |
| lib/core/services/thermal_printer/thermal_send_service.dart | core/services/thermal_printer | 129 |
| lib/core/services/thermal_template_render.dart | core/services | 292 |
| lib/core/services/warehouse_report_service.dart | core/services | 802 |
| lib/core/services/warranty_guard_service.dart | core/services | 72 |
| lib/core/services/xlsx_export_service.dart | core/services | 143 |
| lib/core/theme/glass_tokens.dart | core/theme | 195 |
| lib/core/theme/motion_tokens.dart | core/theme | 239 |
| lib/core/theme/theme_config.dart | core/theme | 794 |
| lib/core/utils.dart | core | 162 |
| lib/core/warranty.dart | core | 146 |
| lib/features/accounting/cash_ops_page.dart | features/accounting | 583 |
| lib/features/accounting/definitions_page.dart | features/accounting | 711 |
| lib/features/accounting/parts_page.dart | features/accounting | 519 |
| lib/features/accounting/pending_pages.dart | features/accounting | 70 |
| lib/features/accounting/purchase_page.dart | features/accounting | 1031 |
| lib/features/accounting/reports_page.dart | features/accounting | 1220 |
| lib/features/accounting/stock_page.dart | features/accounting | 236 |
| lib/features/accounting/warehouse_reports_page.dart | features/accounting | 1342 |
| lib/features/activation/activation_page.dart | features/activation | 218 |
| lib/features/activation/pair_page.dart | features/activation | 365 |
| lib/features/activity/activity_page.dart | features/activity | 418 |
| lib/features/assistant/assistant_page.dart | features/assistant | 376 |
| lib/features/attachments/desktop_camera_page.dart | features/attachments | 225 |
| lib/features/board/board.dart | features/board | 745 |
| lib/features/calendar/calendar_page.dart | features/calendar | 530 |
| lib/features/cashbox/cashbox_page.dart | features/cashbox | 1077 |
| lib/features/customers/customers.dart | features/customers | 444 |
| lib/features/dbmanager/db_manager_page.dart | features/dbmanager | 714 |
| lib/features/dbmanager/repair_page.dart | features/dbmanager | 208 |
| lib/features/dbmanager/supervisor_gate.dart | features/dbmanager | 150 |
| lib/features/home/dashboard.dart | features/home | 1143 |
| lib/features/home/manager_stats_card.dart | features/home | 344 |
| lib/features/intake/intake.dart | features/intake | 1351 |
| lib/features/intake/intake_list.dart | features/intake | 264 |
| lib/features/invoices/invoices.dart | features/invoices | 638 |
| lib/features/invoices/purchase_tabs.dart | features/invoices | 753 |
| lib/features/invoices/return_forms.dart | features/invoices | 1198 |
| lib/features/invoices/return_tabs.dart | features/invoices | 495 |
| lib/features/mobile_link/mobile_link_page.dart | features/mobile_link | 336 |
| lib/features/mobile_link/scanner_page.dart | features/mobile_link | 420 |
| lib/features/onboarding/onboarding.dart | features/onboarding | 384 |
| lib/features/orders/barcode_scanner.dart | features/orders | 164 |
| lib/features/orders/orders_page.dart | features/orders | 681 |
| lib/features/reminders/reminders.dart | features/reminders | 389 |
| lib/features/reports/logfile_page.dart | features/reports | 295 |
| lib/features/reports/report_builder_page.dart | features/reports | 781 |
| lib/features/settings/devices_page.dart | features/settings | 415 |
| lib/features/settings/print_forms.dart | features/settings | 1144 |
| lib/features/settings/settings.dart | features/settings | 369 |
| lib/features/settings/theme_settings.dart | features/settings | 920 |
| lib/features/shell/shell.dart | features/shell | 1502 |
| lib/features/support/blocked.dart | features/support | 110 |
| lib/features/support/support.dart | features/support | 202 |
| lib/features/tickets/ticket_detail.dart | features/tickets | 1077 |
| lib/features/users/groups_page.dart | features/users | 254 |
| lib/features/users/login_page.dart | features/users | 272 |
| lib/features/users/users_page.dart | features/users | 765 |
| lib/features/warranty/warranty_page.dart | features/warranty | 909 |
| lib/main.dart |  | 80 |
| lib/shared/charts/modern_charts.dart | shared/charts | 776 |
| lib/shared/data/holidays.dart | shared/data | 53 |
| lib/shared/motion/motion_widgets.dart | shared/motion | 269 |
| lib/shared/widgets/app_text.dart | shared/widgets | 83 |
| lib/shared/widgets/attachment_viewer.dart | shared/widgets | 189 |
| lib/shared/widgets/data_table_pro.dart | shared/widgets | 599 |
| lib/shared/widgets/empty_state.dart | shared/widgets | 52 |
| lib/shared/widgets/gated_push.dart | shared/widgets | 27 |
| lib/shared/widgets/glass_backdrop.dart | shared/widgets | 115 |
| lib/shared/widgets/glass_card.dart | shared/widgets | 39 |
| lib/shared/widgets/glass_dialog.dart | shared/widgets | 114 |
| lib/shared/widgets/glass_surface.dart | shared/widgets | 185 |
| lib/shared/widgets/hover_tile.dart | shared/widgets | 97 |
| lib/shared/widgets/list_page_pro.dart | shared/widgets | 205 |
| lib/shared/widgets/lock_pattern_field.dart | shared/widgets | 196 |
| lib/shared/widgets/perm.dart | shared/widgets | 144 |
| lib/shared/widgets/persian_number_field.dart | shared/widgets | 126 |
| lib/shared/widgets/print_target_dialog.dart | shared/widgets | 267 |
| lib/shared/widgets/qr_box.dart | shared/widgets | 37 |
| lib/shared/widgets/receive_money_dialog.dart | shared/widgets | 196 |
| lib/shared/widgets/searchable_pick.dart | shared/widgets | 403 |
| lib/shared/widgets/shamsi_calendar.dart | shared/widgets | 271 |
| lib/shared/widgets/shamsi_date_field.dart | shared/widgets | 152 |
| lib/shared/widgets/smart_data_table.dart | shared/widgets | 299 |
| lib/shared/widgets/theme_swatch_icon.dart | shared/widgets | 82 |
| lib/shared/widgets/warehouse_item_picker.dart | shared/widgets | 330 |
