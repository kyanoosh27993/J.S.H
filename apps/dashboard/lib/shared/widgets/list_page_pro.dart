/// الگوی عمومی لیست‌ها (نسخه ۰.۱۵) — سربرگ بازه تاریخی + خروجی اکسل + چاپ PDF
/// + جدول حرفه‌ای (جستجو/فیلتر/سورت/جمع) — برای همه لیست‌های برنامه
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:shamsi_date/shamsi_date.dart' as j;

import '../../core/services/xlsx_export_service.dart';
import '../../core/utils.dart';
import 'data_table_pro.dart';
import 'shamsi_calendar.dart'; // نسخه ۳ — قانون تقویم شمسی (بند ۱۴)
import 'app_text.dart';

/// انتخاب بازه تاریخی شمسی — سربرگ لیست‌ها
class DateRangeBar extends StatelessWidget {
  final DateTime? from;
  final DateTime? to;
  final void Function(DateTime?, DateTime?) onChanged;

  const DateRangeBar({
    super.key,
    required this.from,
    required this.to,
    required this.onChanged,
  });

  static String _fmt(DateTime d) {
    final jdt = j.Jalali.fromDateTime(d);
    return toPersianDigits(
        '${jdt.year}/${jdt.month.toString().padLeft(2, '0')}/${jdt.day.toString().padLeft(2, '0')}');
  }

  Future<void> _pick(BuildContext context, bool isFrom) async {
    // نسخه ۳ — فاز ۷ (بند ۱۴ — قانون تقویم): همه فیلدهای تاریخ در کل برنامه
    // فقط با تقویم هجری شمسی باز می‌شوند (همان پاپ‌آپ فرم پذیرش)؛
    // تقویم میلادی/قمری در هیچ لیستی مجاز نیست.
    final now = DateTime.now();
    final initial = isFrom ? (from ?? now) : (to ?? now);
    final picked = await showShamsiDatePicker(context, initial: initial);
    if (picked != null) {
      if (isFrom) {
        onChanged(picked, to);
      } else {
        onChanged(from, picked);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      OutlinedButton.icon(
        icon: const Icon(Icons.calendar_today, size: 15),
        label: Text('از: ${from == null ? 'ابتدا' : _fmt(from!)}',
            style: const TextStyle(fontSize: 12)),
        onPressed: () => _pick(context, true),
      ),
      OutlinedButton.icon(
        icon: const Icon(Icons.calendar_today, size: 15),
        label: Text('تا: ${to == null ? 'امروز' : _fmt(to!)}',
            style: const TextStyle(fontSize: 12)),
        onPressed: () => _pick(context, false),
      ),
      if (from != null || to != null)
        ActionChip(
          label: const Text('حذف بازه', style: TextStyle(fontSize: 11)),
          avatar: Icon(Icons.close, size: 14, color: cs.error),
          onPressed: () => onChanged(null, null),
        ),
    ]);
  }
}

/// قاب عمومی لیست: سربرگ (بازه + دکمه‌های اختصاصی + خروجی اکسل) + جدول
class ListPagePro<T> extends StatelessWidget {
  final List<T> rows;
  final List<ProColumn<T>> columns;
  final String tableId;
  final String searchLabel;
  final String Function(T)? searchIndex;
  final Widget Function(T)? rowAction;
  final List<ProActionColumn<T>> actionColumns; // فاز ۷ (K-4)
  final void Function(T)? onRowTap;
  final DateTime? from;
  final DateTime? to;
  final void Function(DateTime?, DateTime?)? onRangeChanged;
  final List<Widget> actions; // دکمه‌های اختصاصی صفحه
  final String Function(List<T> current)? excelRows;
  final String excelBaseName;
  final String excelTitle;
  final void Function(List<T> current)? onPrint;

  const ListPagePro({
    super.key,
    required this.rows,
    required this.columns,
    required this.tableId,
    required this.actions,
    this.searchIndex,
    this.searchLabel = 'جستجو…',
    this.rowAction,
    this.actionColumns = const [],
    this.onRowTap,
    this.from,
    this.to,
    this.onRangeChanged,
    this.excelRows,
    this.excelBaseName = 'report',
    this.excelTitle = 'گزارش',
    this.onPrint,
  });

  Future<void> _exportExcel(BuildContext context) async {
    if (excelRows == null) return;
    try {
      // قانون سراسری ۶ — دیالوگ ذخیره با نام دلخواه (دسکتاپ)؛
      // اندروید فاقد ذخیره‌فایل سیستم است → مسیر پیش‌فرض JSH_reports
      String path;
      if (!Platform.isAndroid && !Platform.isIOS) {
        final loc = await getSaveLocation(
          suggestedName: '$excelBaseName-${DateTime.now()
                  .millisecondsSinceEpoch}.xlsx',
          acceptedTypeGroups: const [
            XTypeGroup(label: 'Excel', extensions: ['xlsx'])
          ],
        );
        if (loc == null) return; // کاربر لغو کرد — مقصد را کاربر تعیین می‌کند
        final bytes = await XlsxExportService.buildAsync(
          excelTitle,
          [for (final c in columns) c.label],
          excelRows!(rows).split('\n').map((l) => l.split('\t')).toList(),
        );
        final file = File(loc.path);
        await file.writeAsBytes(bytes, flush: true);
        path = loc.path;
      } else {
        path = await saveXlsxReport(
          baseName: excelBaseName,
          title: excelTitle,
          header: [for (final c in columns) c.label],
          rows: excelRows!(rows).split('\n').map((l) => l.split('\t')).toList(),
        );
      }
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('اکسل ذخیره شد: $path')));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('خطا در خروجی اکسل: $e'),
          backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (onRangeChanged != null)
          DateRangeBar(from: from, to: to, onChanged: onRangeChanged!),
        ...actions,
        const SizedBox(width: 6),
        if (excelRows != null)
          OutlinedButton.icon(
            icon: const Icon(Icons.table_view, size: 16),
            label: const Text('خروجی اکسل'),
            onPressed: () => _exportExcel(context),
          ),
        if (onPrint != null)
          OutlinedButton.icon(
            icon: const Icon(Icons.print, size: 16),
            label: const Text('چاپ PDF'),
            onPressed: () => onPrint!(rows),
          ),
      ]),
      const SizedBox(height: 8),
      Expanded(
        child: DataTablePro<T>(
          rows: rows,
          columns: columns,
          tableId: tableId,
          searchIndex: searchIndex,
          rowAction: rowAction,
          actionColumns: actionColumns,
          onRowTap: onRowTap,
        ),
      ),
    ]);
  }
}

/// قالب سربرگ گزارش برای چاپ/اکسل — ردیف‌ها را tab-separated برمی‌گرداند
String excelTable(List<String> header, List<List<String>> rows,
    [List<String>? sumRow]) {
  final lines = <String>[header.join('\t')];
  for (final r in rows) {
    lines.add(r.join('\t'));
  }
  if (sumRow != null) lines.add(sumRow.join('\t'));
  return lines.join('\n');
}
