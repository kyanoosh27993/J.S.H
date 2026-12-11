/// خروجی اکسل عمومی (نسخه ۰.۱۵) — xlsx معتبر بدون بسته بیرونی
/// الگو برداری‌شده از DailyReportService.buildXlsx (فاز ۹ — بند ۲۷)
library;

import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class XlsxExportService {
  static String _xmlEsc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  /// نسخه ۳ — فاز ۳ (بند ۵): سلول عددی واقعی اکسل — فقط ارقام خالص بدون صفر
  /// ابتدایی و بدون کد/تلفن (تلفن با صفر اول باید متن بماند تا صفرها نیفتند)
  static String _cell(int col, int r, String text) {
    // نام ستون اکسل: A, B, ..., Z, AA, ...
    var c = col;
    var letters = '';
    while (true) {
      final m = c % 26;
      letters = String.fromCharCode(65 + m) + letters;
      c = c ~/ 26 - 1;
      if (c < 0) break;
    }
    final v = text.trim();
    final isPureNumber = RegExp(r'^\d{1,14}$').hasMatch(v) &&
        (v.length == 1 || v.codeUnitAt(0) != 0x30); // بدون صفر آغازین
    if (isPureNumber) {
      return '<c r="$letters$r"><v>$v</v></c>';
    }
    return '<c r="$letters$r" t="inlineStr"><is><t xml:space="preserve">'
        '${_xmlEsc(text)}</t></is></c>';
  }

  static String _row(int r, List<String> cells) {
    final sb = StringBuffer('<row r="$r">');
    for (var i = 0; i < cells.length; i++) {
      sb.write(_cell(i, r, cells[i]));
    }
    sb.write('</row>');
    return sb.toString();
  }

  /// ساخت بایت‌های xlsx از یک جدول عمومی: [عنوان، سربرگ، ردیف‌ها، ردیف جمع]
  static List<int> build(
      String title, List<String> header, List<List<String>> rows,
      {List<String>? sumRow, String sheetName = 'گزارش'}) {
    final sb = StringBuffer();
    sb.write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
    sb.write('<worksheet xmlns="http://schemas.openxmlformats.org/'
        'spreadsheetml/2006/main"><sheetData>');
    sb.write(_row(1, [title, '', '']));
    var r = 2;
    if (header.isNotEmpty) {
      sb.write(_row(r, header));
      r++;
    }
    for (final row in rows) {
      sb.write(_row(r, row));
      r++;
    }
    if (sumRow != null) {
      sb.write(_row(r, sumRow));
    }
    sb.write('</sheetData></worksheet>');

    const contentTypes =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '</Types>';
    const rels =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>';
    final workbook =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="${_xmlEsc(sheetName)}" sheetId="1" r:id="rId1"/>'
        '</sheets></workbook>';
    const workbookRels =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '</Relationships>';

    final archive = Archive()
      ..addFile(ArchiveFile.string('[Content_Types].xml', contentTypes))
      ..addFile(ArchiveFile.string('_rels/.rels', rels))
      ..addFile(ArchiveFile.string('xl/workbook.xml', workbook))
      ..addFile(ArchiveFile.string('xl/_rels/workbook.xml.rels', workbookRels))
      ..addFile(ArchiveFile.string('xl/worksheets/sheet1.xml', sb.toString()));
    return ZipEncoder().encode(archive);
  }

  /// PERF-006 (v3.6.1) — ساخت xlsx روی isolate جدا؛ XML/Zip گزارش‌های بزرگ
  /// روی isolate اصلی (UI) اجرا نمی‌شود و صفحه فریم نمی‌اندازد.
  static Future<List<int>> buildAsync(
      String title, List<String> header, List<List<String>> rows,
      {List<String>? sumRow, String sheetName = 'گزارش'}) {
    return compute(_buildSync,
        (title, header, rows, sumRow, sheetName));
  }

  static List<int> _buildSync(
          (String, List<String>, List<List<String>>, List<String>?, String)
              args) =>
      build(args.$1, args.$2, args.$3, sumRow: args.$4, sheetName: args.$5);
}

/// ذخیره گزارش عمومی در Documents/JSH_reports
Future<String> saveXlsxReport({
  required String baseName,
  required String title,
  required List<String> header,
  required List<List<String>> rows,
  List<String>? sumRow,
}) async {
  // R8-PRN-007 (4.0.3) — فشرده‌سازی zip گزارش در isolate اجرا می‌شود؛
  // گزارش بزرگ دیگر UI را قفل نمی‌کند
  final bytes = await Isolate.run(
      () => XlsxExportService.build(title, header, rows, sumRow: sumRow));
  final dir = await xlsxDir();
  final path = '$dir/$baseName-${DateTime.now().millisecondsSinceEpoch}.xlsx';
  await File(path).writeAsBytes(bytes, flush: true);
  return path;
}

/// پوشه گزارش‌ها — Documents/JSH_reports
Future<String> xlsxDir() async {
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory('${docs.path}${Platform.pathSeparator}JSH_reports');
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir.path;
}
