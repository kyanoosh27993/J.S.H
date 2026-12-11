/// گارد موج R8 (نسخه ۴.۰.۳) — Lowهای اصلاح‌شده
/// FIN-005 (شکست مهاجرت بی‌صدا ممنوع — تست رفتار در db.dart با مهاجرت سالم)،
/// PRN-007 (xlsx در isolate)، PRN-008 (w:p خودبسته + آخرین pgSz)
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:archive/archive.dart';
import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/docx_template_service.dart';
import 'package:jsh_service_dashboard/core/services/xlsx_export_service.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_r8_lows');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    // FIN-005 — بانک آزمونی: مهاجرت invoices کامل و بی‌خطا اجرا می‌شود
    // (اگر بازسازی legacy بی‌صدا می‌شکست، اینجا trace/audit ثبت می‌شد)
    await Db.instance();
  });

  tearDownAll(() async {
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('R8-PRN-008 — سند چندبخشی: آخرین pgSz مرجع است (رفتار Word)', () {
    // جلد A5 + بدنه A4 — باید 11906×16838 برگردد نه 8390×11906
    final xml = '<w:document>'
        '<w:sectPr><w:pgSz w:w="8390" w:h="11906"/></w:sectPr>'
        '<w:p><w:r><w:t>متن</w:t></w:r></w:p>'
        '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/></w:sectPr>'
        '</w:document>';
    // zip ساختگی با word/document.xml
    final doc = DocxTemplateService.docxPageSizeTwips(_zipDoc(xml));
    expect(doc, isNotNull);
    expect(doc!.$1, 11906, reason: 'باید آخرین بخش (بدنه) ملاک باشد');
    expect(doc.$2, 16838);
  });

  test('R8-PRN-008 — پاراگراف خودبسته <w:p/> حذف نمی‌شود', () {
    final xml = '<w:document>'
        '<w:p><w:r><w:t>اول</w:t></w:r></w:p>'
        '<w:p/>'
        '<w:p><w:r><w:t>دوم</w:t></w:r></w:p>'
        '</w:document>';
    final els = DocxTemplateService.parseDocx(_zipDoc(xml));
    expect(els.length, 3, reason: 'پاراگراف خالی وسط باید حفظ شود');
  });

  test('R8-PRN-007 — saveXlsxReport در isolate کامل و سالم می‌سازد', () async {
    final path = await saveXlsxReport(
      baseName: 'r8-test',
      title: 'گزارش آزمون R8',
      header: ['ستون ۱', 'ستون ۲'],
      rows: [
        ['الف', '۱'],
        ['ب', '۲'],
      ],
      sumRow: ['جمع', '۳'],
    );
    final f = File(path);
    expect(await f.exists(), isTrue);
    final bytes = await f.readAsBytes();
    expect(bytes.length, greaterThan(100));
    // امضای zip
    expect(bytes[0], 0x50);
    expect(bytes[1], 0x4B);
  });
}

/// کوچک‌ترین docx معتبر: zip با یک ورودی word/document.xml
List<int> _zipDoc(String xml) {
  final enc = ZipEncoder();
  final arch = Archive()
    ..addFile(ArchiveFile('word/document.xml', xml.codeUnits.length,
        xml.codeUnits));
  return enc.encode(arch)!;
}
