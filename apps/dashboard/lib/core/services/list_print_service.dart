/// v3.6.5 — سرویس چاپ PDF عمومی لیست‌ها (آیتم ۳ گزارش صاحب برنامه)
/// «هر سطر از هر لیستی دارای دکمه‌های ویرایش و حذف و پرینت PDF باشد»
/// این سرویس یک PDF جدولی RTL از هر لیست دلخواه می‌سازد؛ صفحات لیست
/// برنامه از همین سرویس استفاده می‌کنند تا خروجی چاپ یکدست باشد.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'export_saver.dart';
import 'pdf_service.dart';

class ListPrintService {
  /// ساخت PDF جدولی RTL و ارائه دیالوگ «چاپ مستقیم / ذخیره» به کاربر
  /// [title] سربرگ سند | [columns] سرستون‌ها | [rows] ردیف‌های متنی
  static Future<void> printList(
    BuildContext context, {
    required String title,
    required List<String> columns,
    required List<List<String>> rows,
    String fileName = 'list',
    String? subtitle,
  }) async {
    final mess = ScaffoldMessenger.maybeOf(context);
    try {
      await PdfService.ensureFonts();
      final doc = pw.Document();
      doc.addPage(
        pw.MultiPage(
          textDirection: pw.TextDirection.rtl,
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(28),
          build: (ctx) => [
            pw.Container(
              alignment: pw.Alignment.centerRight,
              padding: const pw.EdgeInsets.only(bottom: 10),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(title,
                      style: pw.TextStyle(
                          font: PdfService.boldFont, fontSize: 15)),
                  if (subtitle != null && subtitle.isNotEmpty)
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(top: 4),
                      child: pw.Text(subtitle,
                          style: pw.TextStyle(
                              font: PdfService.regularFont,
                              fontSize: 10,
                              color: PdfColors.grey700)),
                    ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                      'تاریخ چاپ: ${DateTime.now().toIso8601String().substring(0, 10)}',
                      style: pw.TextStyle(
                          font: PdfService.regularFont,
                          fontSize: 9,
                          color: PdfColors.grey600)),
                ],
              ),
            ),
            pw.TableHelper.fromTextArray(
              headers: columns,
              data: rows,
              headerStyle: pw.TextStyle(
                  font: PdfService.boldFont,
                  fontSize: 10,
                  color: PdfColors.white),
              headerDecoration:
                  const pw.BoxDecoration(color: PdfColors.blueGrey800),
              cellStyle:
                  pw.TextStyle(font: PdfService.regularFont, fontSize: 9.5),
              cellAlignment: pw.Alignment.centerRight,
              headerAlignment: pw.Alignment.centerRight,
              cellPadding:
                  const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
              border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            ),
          ],
        ),
      );
      final bytes = await doc.save();
      // فایل موقت در پوشه رسیدها → دیالوگ استاندارد چاپ/ذخیره برنامه
      final dir = await PdfService.receiptsDir();
      final ts = DateTime.now().millisecondsSinceEpoch;
      final file = p.join(dir, '${fileName}_$ts.pdf');
      await File(file).writeAsBytes(bytes, flush: true);
      if (context.mounted) {
        await ExportSaver.printOrSave(context, file, '$fileName.pdf');
      }
    } catch (e) {
      mess?.showSnackBar(SnackBar(
          content: Text('چاپ لیست ناموفق بود: $e'),
          backgroundColor: Colors.red));
    }
  }
}
