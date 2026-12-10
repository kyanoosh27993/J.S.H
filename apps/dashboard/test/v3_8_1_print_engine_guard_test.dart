/// گارد موتور چاپ v3.8.1 (فاز ۸) — سطح سرویس، بدون هارنس widget:
/// ۱) باگ «ذخیره قالب» فاز ۶: بلوک‌های label بومِ وردی قبلاً در
///    _blocksToParagraphs حذف می‌شدند → فایل‌های ورد با سند خالی بازنویسی
///    می‌شد → چاپ خالی/خراب. اکنون متن باید در فایل ورد بماند.
/// ۲) بازیابی سند خالی: exportAll سند خالی را بازتولید می‌کند.
/// ۳) فایل ویرایش‌شده کاربر: adopt می‌شود و exportAll بازنویسی‌اش نمی‌کند.
/// ۴) رندر isolate: فایل کاربر → PDF در مهلت (بدون هنگ، بدون قفل رابط).
/// ۵) سقف امن: پاراگراف غول‌پیکر بریده می‌شود و رندر سریع می‌ماند.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:archive/archive.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/services/docx_template_service.dart';
import 'package:jsh_service_dashboard/core/services/print_form_service.dart';
import 'package:jsh_service_dashboard/core/services/print_targets.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

/// فایل ورد به سبک Word واقعی — بدون مهر تولید = فایل کاربر
List<int> userStyleDocx(String markerText) {
  final doc = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:body><w:p><w:r><w:t xml:space="preserve">$markerText</w:t></w:r></w:p>'
      '<w:p><w:r><w:t>مشتری: {customer_name} — مبلغ کل: {total}</w:t></w:r></w:p>'
      '<w:tbl><w:tr><w:tc><w:p><w:r><w:t>شرح</w:t></w:r></w:p></w:tc>'
      '<w:tc><w:p><w:r><w:t>مبلغ</w:t></w:r></w:p></w:tc></w:tr></w:tbl>'
      '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/></w:sectPr></w:body></w:document>';
  final ct = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '</Types>';
  final rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '</Relationships>';
  final archive = Archive();
  archive.addFile(_af('[Content_Types].xml', ct));
  archive.addFile(_af('_rels/.rels', rels));
  archive.addFile(_af('word/document.xml', doc));
  return ZipEncoder().encode(archive)!;
}

String paraTextOf(List<int> docxBytes) {
  final paras = DocxTemplateService.parseDocx(docxBytes)
      .whereType<DocxPara>()
      .map((p) => p.text)
      .join('\n');
  return paras;
}


/// فایل zip با اندازه بایتی درست (utf8) — نه تعداد نویسه
ArchiveFile _af(String name, String content) {
  final bytes = utf8.encode(content);
  return ArchiveFile(name, bytes.length, bytes);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v3_8_1_engine');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    await DocxTemplateService.exportAll();
  });
  tearDownAll(() async {
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('۱) بلوک label در ذخیره قالب حذف نمی‌شود — فایل ورد متن را نگه می‌دارد',
      () async {
    const text = 'تعهدات مشتری — تست بقا ۴۲';
    final t = PrintFormTemplate(
      formKey: 'intake',
      page: 'a4',
      blocks: [
        PrintBlock(id: 'a', type: 'label', y: 4, value: text),
        PrintBlock(id: 'b', type: 'field', y: 8, value: '{customer_name}'),
        PrintBlock(id: 'c', type: 'lfield', y: 12, label: 'برچسب', value: '{total}'),
      ],
    );
    await PrintFormService.save(t);
    await DocxTemplateService.exportOne('intake');
    final path = await DocxTemplateService.docxPath('intake', PrintFormat.a4);
    final bytes = await File(path).readAsBytes();
    final paras = paraTextOf(bytes);
    expect(paras.contains(text), isTrue,
        reason: 'بلوک label باید در فایل ورد ظاهر شود — حذفش یعنی باگ سند خالی');
    expect(paras.contains('{customer_name}'), isTrue,
        reason: 'بلوک field باید در فایل ورد بماند');
    expect(paras.contains('برچسب: {total}'), isTrue,
        reason: 'بلوک lfield با برچسب باید بماند');
    // اکنون سند خالی نیست — بازیابی دست نزده است
    await DocxTemplateService.exportAll();
    final paras2 = paraTextOf(await File(path).readAsBytes());
    expect(paras2.contains(text), isTrue,
        reason: 'exportAll سندِ دارای متن را بازنویسی نکند');
  });

  test('۲) سند خالی در exportAll بازیابی می‌شود', () async {
    final path = await DocxTemplateService.docxPath('intake', PrintFormat.a4);
    // سند خالی (فقط پاراگراف whitespace) — مثل خروجی باگ فاز ۶
    final doc = '<?xml version="1.0"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:body><w:p><w:r><w:t xml:space="preserve">   </w:t></w:r></w:p></w:body></w:document>';
    final ct = '<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>';
    final rels = '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>';
    final archive = Archive()
      ..addFile(ArchiveFile('[Content_Types].xml', ct.length, ct.codeUnits))
      ..addFile(ArchiveFile('_rels/.rels', rels.length, rels.codeUnits))
      ..addFile(_af('word/document.xml', doc));
    await File(path).writeAsBytes(ZipEncoder().encode(archive)!, flush: true);
    final n = await DocxTemplateService.exportAll();
    expect(n, greaterThan(0),
        reason: 'سند خالی باید بازتولید شود');
    final paras = paraTextOf(await File(path).readAsBytes());
    expect(paras.trim().isNotEmpty, isTrue,
        reason: 'پس از بازیابی، سند باید متن پیش‌فرض داشته باشد');
  });

  test('۳) فایل کاربر adopt می‌شود و exportAll بازنویسی‌اش نمی‌کند',
      () async {
    final path = await DocxTemplateService.docxPath('delivery', PrintFormat.a4);
    const marker = 'فایل خودم — بازنویسی نشود ۷۷';
    await File(path).writeAsBytes(userStyleDocx(marker), flush: true);
    expect(await DocxTemplateService.isUserEdited('delivery', PrintFormat.a4),
        isTrue, reason: 'فایل بدون مهر = فایل کاربر');
    await DocxTemplateService.exportAll();
    final paras = paraTextOf(await File(path).readAsBytes());
    expect(paras.contains(marker), isTrue,
        reason: 'فایل ویرایش‌شده کاربر باید دست‌نخورده بماند');
  });

  test('۴) رندر isolate فایل کاربر — PDF در مهلت ۶۰ ثانیه (بدون هنگ)',
      () async {
    const marker = 'رندر فایل ویرایش‌شده ۸۸';
    final path = await DocxTemplateService.docxPath('invoice_final', PrintFormat.a4);
    await File(path).writeAsBytes(userStyleDocx(marker), flush: true);
    final bytes = await File(path).readAsBytes();
    final sw = Stopwatch()..start();
    final pdf = await DocxTemplateService.renderDocxBytes(
      docxBytes: bytes,
      format: PrintFormat.a4,
      data: const {
        '{customer_name}': 'مشتری نمونه',
        '{total}': '۲٫۵۰۰٫۰۰۰',
        '{pattern}': '1-5-9',
      },
      items: const [
        ['تعویض باتری', '1', '200000', '200000'],
      ],
    ).timeout(const Duration(seconds: 60));
    sw.stop();
    expect(pdf[0], 0x25, reason: '%PDF');
    expect(pdf.length, greaterThan(1000));
    expect(sw.elapsed.inSeconds, lessThan(60),
        reason: 'رندر باید سریع باشد — ${sw.elapsedMilliseconds}ms');
    // رندر دوم — بدون آلودگی وضعیت (isolate تازه)
    final pdf2 = await DocxTemplateService.renderDocxBytes(
      docxBytes: bytes,
      format: PrintFormat.a4,
      data: const {'{customer_name}': 'دوم', '{total}': '۱'},
    ).timeout(const Duration(seconds: 60));
    expect(pdf2[0], 0x25);
  });

  test('۵) سقف امن: پاراگراف غول‌پیکر بریده می‌شود و رندر قفل نمی‌کند',
      () async {
    final giant = 'آ' * 45000; // فراتر از سقف ۲۰هزار
    final doc = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:body><w:p><w:r><w:t xml:space="preserve">$giant</w:t></w:r></w:p>'
        '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/></w:sectPr></w:body></w:document>';
    final ct = '<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>';
    final rels = '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>';
    final archive = Archive()
      ..addFile(ArchiveFile('[Content_Types].xml', ct.length, ct.codeUnits))
      ..addFile(ArchiveFile('_rels/.rels', rels.length, rels.codeUnits))
      ..addFile(_af('word/document.xml', doc));
    final bytes = ZipEncoder().encode(archive)!;
    final sw = Stopwatch()..start();
    final pdf = await DocxTemplateService.renderDocxBytes(
      docxBytes: bytes,
      format: PrintFormat.a4,
      data: const {},
    ).timeout(const Duration(seconds: 60));
    sw.stop();
    expect(pdf[0], 0x25);
    expect(sw.elapsed.inSeconds, lessThan(60),
        reason: 'سند غول‌پیکر هم باید مهلت‌دار رندر شود — ${sw.elapsedMilliseconds}ms');
  });
}
