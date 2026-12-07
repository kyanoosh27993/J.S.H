/// v3.6.5 — قالب‌های چاپ وردپذیر (آیتم ۶ گزارش صاحب برنامه)
/// «قالب‌های چاپی که به‌صورت پیش‌فرض در برنامه گذاشتی را می‌خواهم جوری فرمت
/// آنها را عوض کنی که بتوانم این فایل‌ها را مستقیماً در نرم‌افزار ورد باز کنم
/// و بعد اصلاحات لازم را انجام دهم … و درنهایت فایل را از داخل ورد ذخیره کنم
/// و برنامه براساس این فایل ورد جدید طراحی شده چاپ لازم را انجام دهد.»
///
/// ساختار روی دیسک (در محل داده برنامه — حالت پرتابل کنار exe):
///   templates/
///     01_رسید-سپردن/A4.docx | A5.docx | 58.docx | 80.docx | راهنما.txt
///     02_رسید-تعهد-مشتری/…
///     … (۱۰ قالب توکن‌محور)
///   README-قالب‌ها.txt
///
/// نام پوشه = نام قالب (با شماره ترتیب) — نام فایل = کاغذ (A4 / A5 / 58 / 80
/// سانتی‌متر حرارتی). اندازه صفحه داخل خود فایل ورد هم همان کاغذ است.
///
/// چاپ: اگر فایل ورد توسط کاربر ویرایش شده باشد (هش فایل با هش خروجی
/// برنامه تفاوت داشته باشد) همان فایل ورد مبنای چاپ است؛ اگر حذف شود یا
/// دست‌نخورده باشد، موتور داخلی برنامه چاپ می‌کند.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../repos.dart';
import 'install_paths.dart';
import 'pdf_service.dart';
import 'print_form_service.dart';
import 'print_targets.dart';
import 'shop_settings_service.dart';

class DocxTemplateService {
  /// ۱۰ قالب توکن‌محور — پوشه‌های هم‌نام با ترتیب
  static const List<(String, String)> tokenForms = [
    ('intake', '01_رسید-سپردن'),
    ('intake_commitment', '02_رسید-تعهد-مشتری'),
    ('delivery', '03_رسید-تحویل-گوشی'),
    ('test_ok', '04_فرم-تست-گوشی'),
    ('invoice_pre', '05_پیش-فاکتور-فروش'),
    ('invoice_final', '06_فاکتور-فروش-قطعی'),
    ('purchase_pre', '07_پیش-فاکتور-خرید'),
    ('purchase_invoice', '08_فاکتور-خرید'),
    ('sales_return', '09_برگشت-از-فروش'),
    ('purchase_return', '10_برگشت-از-خرید'),
  ];

  static String _folderOf(String formKey) {
    for (final e in tokenForms) {
      if (e.$1 == formKey) return e.$2;
    }
    return formKey;
  }

  static String formTitleOf(String formKey) =>
      PrintFormService.forms[formKey] ?? formKey;

  /// نام فایل کاغذ — «مشخص باشد که این قالب برای کاغذ a4 یا a5 یا حرارتی ۵ یا ۸ است»
  static String paperFile(PrintFormat fmt) => switch (fmt) {
        PrintFormat.a4 => 'A4',
        PrintFormat.a5 => 'A5',
        PrintFormat.t58 => '58',
        PrintFormat.t80 => '80',
      };

  static Future<String> templatesRoot() async {
    final base = await InstallPaths.resolveBaseDir();
    final dir = p.join(base, 'templates');
    await Directory(dir).create(recursive: true);
    return dir;
  }

  static Future<String> docxPath(String formKey, PrintFormat fmt) async {
    final root = await templatesRoot();
    return p.join(root, _folderOf(formKey), '${paperFile(fmt)}.docx');
  }

  // ═══════════════ خروجی گرفتن قالب‌های پیش‌فرض به ورد ═══════════════

  /// ساخت/بازسازی همه فایل‌های ورد — تعداد فایل‌های نوشته‌شده را برمی‌گرداند.
  /// فایلِ ویرایش‌شدهٔ کاربر بازنویسی نمی‌شود مگر [force] باشد.
  /// v3.6.6 (آیتم ۹) — «پذیرش فایل موجود»: اگر تنظیمات هش نداشت (بازیابی
  /// بک‌آپ قدیمی/پاک شدن settings) ولی فایل روی دیسک هست و مهر تولید ما
  /// ندارد، یعنی فایل خودِ کاربر است — با پرچم adopt ثبت می‌شود و هرگز
  /// بازنویسی نمی‌شود؛ و چاپ از همین فایل انجام می‌شود (isUserEdited=true).
  static Future<int> exportAll({bool force = false}) async {
    var n = 0;
    final root = await templatesRoot();
    for (final (formKey, folder) in tokenForms) {
      final dir = Directory(p.join(root, folder));
      await dir.create(recursive: true);
      final t = PrintFormService.defaultTemplate(formKey);
      final catalog = PrintFormService.fieldCatalog[formKey] ?? const {};
      for (final fmt in PrintFormat.values) {
        final f = File(p.join(dir.path, '${paperFile(fmt)}.docx'));
        final hKey = 'docx_hash_${formKey}_${paperFile(fmt)}';
        final aKey = 'docx_adopt_${formKey}_${paperFile(fmt)}';
        final storedHash = await SettingsRepo.get(hKey, '');
        if (f.existsSync() && !force) {
          final bytes = await f.readAsBytes();
          final curHash = sha256.convert(bytes).toString();
          if (storedHash.isNotEmpty) {
            // فایل موجود — اگر ویرایش نشده و محتوای آن همان خروجی ماست، تازه‌سازی
            if (curHash != storedHash) continue; // ویرایش کاربر — دست‌نخورده
          } else if (!_hasGenMarker(bytes)) {
            // آیتم ۹ — فایل بدون هشِ ثبت‌شده و بدون مهر تولید = فایل کاربر
            // پرچم adopt (نه هش!) — تا isUserEdited همیشه true بماند
            await SettingsRepo.set(aKey, '1');
            continue;
          }
        }
        final bytes = _buildDocx(formKey, t, catalog, fmt);
        await f.writeAsBytes(bytes, flush: true);
        await SettingsRepo.set(hKey, sha256.convert(bytes).toString());
        // بازتولید برنامه‌ای — پرچم adopt پاک می‌شود
        await SettingsRepo.set(aKey, '');
        n++;
      }
      await _writeGuide(dir.path, formKey);
    }
    await _writeRootReadme(root);
    return n;
  }

  /// مهر تولید — بخش اضافی داخل zip خروجی خودمان؛ Word حفظش می‌کند ولی
  /// اگر کاربر از نو ذخیره کند معمولاً حذف می‌شود؛ نبودِ مهر + نبودِ هش
  /// یعنی فایل دست‌ساز کاربر است و نباید بازنویسی شود (آیتم ۹).
  static const String _markerName = 'docProps/jsh_gen.txt';

  static bool _hasGenMarker(List<int> docxBytes) {
    try {
      final arc = ZipDecoder().decodeBytes(docxBytes);
      for (final f in arc.files) {
        if (f.name == _markerName) return true;
      }
    } catch (_) {}
    return false;
  }

  static Future<void> _writeGuide(String dirPath, String formKey) async {
    final catalog = PrintFormService.fieldCatalog[formKey] ?? const {};
    final sb = StringBuffer();
    sb.writeln('پوشه قالب «${formTitleOf(formKey)}»');
    sb.writeln('==================================================');
    sb.writeln('این پوشه قالب چاپ «${formTitleOf(formKey)}» است.');
    sb.writeln('هر فایل مخصوص یک کاغذ است:');
    sb.writeln('  A4.docx  → کاغذ A4');
    sb.writeln('  A5.docx  → کاغذ A5');
    sb.writeln('  58.docx  → کاغذ پرینتر حرارتی ۵ سانتی‌متر (فیش ۵۸)');
    sb.writeln('  80.docx  → کاغذ پرینتر حرارتی ۸ سانتی‌متر (فیش ۸۰)');
    sb.writeln();
    sb.writeln('نحوه استفاده:');
    sb.writeln('۱) فایل ورد مربوط به کاغذ موردنظر را در Word باز کنید.');
    sb.writeln('۲) سربرگ، جای مهر، جای امضا و … را بازطراحی کنید.');
    sb.writeln('۳) از داخل Word ذخیره کنید (همان قالب .docx).');
    sb.writeln('۴) برنامه هنگام چاپ همان قالب، از همین فایل ورد استفاده می‌کند.');
    sb.writeln('۵) برای بازگشت به قالب پیش‌فرض: فایل را حذف کنید و در برنامه');
    sb.writeln('   «فرم‌ها و چاپ ← قالب‌های ورد ← ساخت دوباره فایل‌های ورد» را بزنید.');
    sb.writeln();
    sb.writeln('توکن‌های این قالب (به‌جای هر توکن، مقدار واقعی سند چاپ می‌شود):');
    for (final e in catalog.entries) {
      sb.writeln('  ${e.key}  →  ${e.value}');
    }
    sb.writeln();
    sb.writeln('توکن‌های ساختاری:');
    sb.writeln('  {items_table}  → جدول اقلام سند (سطرها خودکار ساخته می‌شوند)');
    sb.writeln('  {totals}       → بلوک جمع‌ها (کل/تخفیف/مالیات/مانده)');
    sb.writeln('  {logo}         → تصویر لوگوی فروشگاه');
    sb.writeln('  {stamp}        → تصویر مهر فروشگاه');
    sb.writeln('  {sign_seller}  → تصویر امضای فروشگاه (فقط کادر فروشگاه)');
    sb.writeln('  {sign_customer}→ تصویر امضای مشتری (ثبت‌شده روی سند)');
    sb.writeln('  {checklist}    → چک‌لیست لوازم همراه');
    final f = File(p.join(dirPath, 'راهنما.txt'));
    await f.writeAsString(sb.toString(), encoding: utf8);
  }

  static Future<void> _writeRootReadme(String root) async {
    final sb = StringBuffer();
    sb.writeln('قالب‌های چاپ برنامه J.S.H — نسخه ورد');
    sb.writeln('====================================');
    sb.writeln('هر پوشه یک قالب است؛ داخل هر پوشه، فایل ورد هر کاغذ:');
    sb.writeln('A4 = کاغذ A4 | A5 = کاغذ A5 | 58 و 80 = پرینتر حرارتی ۵ و ۸ سانتی‌متر');
    sb.writeln();
    for (final (formKey, folder) in tokenForms) {
      sb.writeln('- $folder  (${formTitleOf(formKey)})');
    }
    sb.writeln();
    sb.writeln('بعد از ویرایش و ذخیره در Word، برنامه همان فایل را مبنای چاپ');
    sb.writeln('همان قالب/کاغذ قرار می‌دهد. حذف فایل = بازگشت به قالب پیش‌فرض.');
    final f = File(p.join(root, 'README-قالب-ها.txt'));
    await f.writeAsString(sb.toString(), encoding: utf8);
  }

  // ── ساخت سند OOXML حداقلی (Word-compatible) از بلوک‌های قالب پیش‌فرض ──

  static String _esc(String s) {
    final x = s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;');
    return x;
  }

  static String _run(String text, {bool bold = false, int size = 24}) {
    final rpr = '<w:rPr>${bold ? '<w:b/><w:bCs/>' : ''}'
        '<w:rtl/><w:sz w:val="$size"/><w:szCs w:val="$size"/>'
        '<w:rFonts w:ascii="Vazirmatn" w:hAnsi="Vazirmatn" w:cs="Vazirmatn"/>'
        '</w:rPr>';
    return '<w:r>$rpr<w:t xml:space="preserve">${_esc(text)}</w:t></w:r>';
  }

  static String _para(String text, {bool bold = false, int size = 24,
      bool center = false, int spacingBefore = 0}) {
    final ppr = '<w:pPr><w:bidi/>'
        '${center ? '<w:jc w:val="center"/>' : '<w:jc w:val="both"/>'}'
        '<w:spacing w:before="$spacingBefore" w:after="40"/></w:pPr>';
    return '<w:p>$ppr${_run(text, bold: bold, size: size)}</w:p>';
  }

  /// مپ بلوک قالب به پاراگراف‌های ورد — به ترتیب y
  static List<String> _blocksToParagraphs(List<PrintBlock> blocks) {
    final sorted = [...blocks]..sort((a, b) => a.y.compareTo(b.y));
    final paras = <String>[];
    for (final b in sorted) {
      switch (b.type) {
        case 'text':
          paras.add(_para(b.value));
          break;
        case 'lfield':
          final label = b.label.isEmpty ? '' : '${b.label}: ';
          paras.add(_para('$label${b.value}'));
          break;
        case 'items_table':
          paras.add(_para('{items_table}', bold: true));
          break;
        case 'workshop_table':
          paras.add(_para('{workshop_table}', bold: true));
          break;
        case 'checklist':
          paras.add(_para('{checklist}'));
          break;
        case 'pattern':
          paras.add(_para('{pattern}'));
          break;
        case 'totals':
          paras.add(_para('{totals}', bold: true));
          break;
        case 'logo':
          paras.add(_para('{logo}', center: true));
          break;
        case 'stamp':
          paras.add(_para('{stamp}', center: true));
          break;
        case 'sign_seller':
          paras.add(_para('{sign_seller}'));
          break;
        case 'sign_customer':
          paras.add(_para('{sign_customer}'));
          break;
        case 'lh_top':
          paras.add(_para('{shop_name}', bold: true, size: 28, center: true));
          paras.add(_para('{shop_address}', size: 20, center: true));
          paras.add(
              _para('تلفن: {shop_phone} — همراه: {shop_mobile}', size: 20, center: true));
          break;
        case 'lh_bottom':
          paras.add(_para('{shop_address} | تلفن: {shop_phone}', size: 18, center: true));
          break;
        default:
          break;
      }
    }
    return paras;
  }

  static List<int> _buildDocx(String formKey, PrintFormTemplate? t,
      Map<String, String> catalog, PrintFormat fmt) {
    final blocks = t?.blocks ?? const <PrintBlock>[];
    final paras = _blocksToParagraphs(blocks);
    // بخش راهنمای توکن‌ها به‌صورت کامنت — داخل سند چاپی نمی‌آید چون توکن‌های
    // ناشناخته در رندر حذف می‌شوند؛ این پاراگراف‌ها کلید=مقدار هستند و رندر
    // آنها را با داده جایگزین می‌کند (مقادیر خالی خط خالی می‌شوند)
    final pgSz = switch (fmt) {
      PrintFormat.a4 => '<w:pgSz w:w="11906" w:h="16838"/>',
      PrintFormat.a5 => '<w:pgSz w:w="8390" w:h="11906"/>',
      PrintFormat.t58 => '<w:pgSz w:w="3288" w:h="16838"/>',
      PrintFormat.t80 => '<w:pgSz w:w="4536" w:h="16838"/>',
    };
    final margin = switch (fmt) {
      PrintFormat.a4 => '<w:pgMar w:top="567" w:right="567" w:bottom="567" w:left="567"/>',
      PrintFormat.a5 => '<w:pgMar w:top="425" w:right="425" w:bottom="425" w:left="425"/>',
      _ => '<w:pgMar w:top="170" w:right="170" w:bottom="170" w:left="170"/>',
    };
    final doc = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:body>'
        '${paras.join()}'
        '<w:sectPr><w:bidi/>$pgSz$margin'
        '<w:cols w:space="708"/>'
        '</w:sectPr>'
        '</w:body></w:document>';
    final contentTypes =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
        '</Types>';
    final rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        '</Relationships>';
    final docRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '</Relationships>';
    final encoder = ZipEncoder();
    final archive = Archive()
      ..addFile(_zipFile('[Content_Types].xml', utf8.encode(contentTypes)))
      ..addFile(_zipFile('_rels/.rels', utf8.encode(rels)))
      ..addFile(_zipFile('word/_rels/document.xml.rels', utf8.encode(docRels)))
      ..addFile(_zipFile('word/document.xml', utf8.encode(doc)))
      // v3.6.6 (آیتم ۹) — مهر تولید برای تفکیک خروجی برنامه از فایل کاربر
      ..addFile(_zipFile(_markerName,
          utf8.encode('jsh-generated|$formKey|${paperFile(fmt)}')));
    return encoder.encode(archive)!;
  }

  static ArchiveFile _zipFile(String name, List<int> data) {
    final f = ArchiveFile(name, data.length, data);
    return f;
  }

  // ═══════════════ رندر فایل ورد کاربر به PDF چاپ ═══════════════

  /// آیا کاربر فایل ورد این قالب/کاغذ را ویرایش کرده است؟
  /// v3.6.6 (آیتم ۹) — سه حالت:
  /// ۱) هش ثبت‌شده و بایت‌ها فرق دارند → ویرایش‌شده؛
  /// ۲) پرچم adopt (فایل کاربرِ پذیرفته‌شده پس از بازیابی settings) → همیشه ورد؛
  /// ۳) هش خالی و فایل بدون مهر تولید → فایل دست‌ساز کاربر.
  static Future<bool> isUserEdited(String formKey, PrintFormat fmt) async {
    try {
      final f = File(await docxPath(formKey, fmt));
      if (!await f.exists()) return false;
      final bytes = await f.readAsBytes();
      final hKey = 'docx_hash_${formKey}_${paperFile(fmt)}';
      final aKey = 'docx_adopt_${formKey}_${paperFile(fmt)}';
      final stored = await SettingsRepo.get(hKey, '');
      if (stored.isEmpty) {
        final adopted = await SettingsRepo.get(aKey, '');
        if (adopted == '1') return true; // فایل کاربرِ پذیرفته‌شده
        return !_hasGenMarker(bytes); // فایل بدون مهر = فایل کاربر
      }
      final cur = sha256.convert(bytes).toString();
      return cur != stored;
    } catch (_) {
      return false;
    }
  }

  /// وضعیت هر قالب برای صفحه تنظیمات — (قالب، پوشه، فایل‌های ویرایش‌شده)
  static Future<List<(String, String, List<String>)>> statusList() async {
    final out = <(String, String, List<String>)>[];
    for (final (formKey, folder) in tokenForms) {
      final edited = <String>[];
      for (final fmt in PrintFormat.values) {
        if (await isUserEdited(formKey, fmt)) edited.add(paperFile(fmt));
      }
      out.add((formKey, folder, edited));
    }
    return out;
  }

  /// استخراج پاراگراف‌ها/جدول‌های فایل docx به ترتیب سند
  static List<DocxElement> parseDocx(List<int> bytes) {
    final arc = ZipDecoder().decodeBytes(bytes);
    ArchiveFile? docFile;
    for (final f in arc.files) {
      if (f.name == 'word/document.xml') docFile = f;
    }
    if (docFile == null) {
      throw Exception('فایل ورد معتبر نیست (word/document.xml یافت نشد)');
    }
    final xml = utf8.decode(docFile.content as List<int>);

    String stripAll(String el) {
      // متن همه w:t — به ترتیب
      final out = StringBuffer();
      final re = RegExp(r'<w:t[^>]*>([\s\S]*?)</w:t>');
      for (final m in re.allMatches(el)) {
        out.write(m.group(1) ?? '');
      }
      return out
          .toString()
          .replaceAll('&amp;', '&')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&quot;', '"');
    }

    final elements = <DocxElement>[];
    final re = RegExp(r'<w:tbl[\s\S]*?</w:tbl>|<w:p[\s\S]*?</w:p>');
    for (final m in re.allMatches(xml)) {
      final el = m.group(0)!;
      if (el.startsWith('<w:tbl')) {
        final rows = <List<String>>[];
        for (final trM in RegExp(r'<w:tr[\s\S]*?</w:tr>').allMatches(el)) {
          final cells = <String>[];
          for (final tcM in RegExp(r'<w:tc[\s\S]*?</w:tc>')
              .allMatches(trM.group(0)!)) {
            cells.add(stripAll(tcM.group(0)!));
          }
          if (cells.isNotEmpty) rows.add(cells);
        }
        if (rows.isNotEmpty) elements.add(DocxTable(rows));
      } else {
        final text = stripAll(el);
        // پاراگراف‌های خالی → فاصله عمودی
        if (text.trim().isEmpty) {
          elements.add(DocxSpacer());
        } else {
          elements.add(DocxPara(text));
        }
      }
    }
    return elements;
  }

  /// رندر فایل ورد به بایت‌های PDF چاپ — توکن‌ها با داده واقعی جایگزین می‌شوند
  static Future<Uint8List> renderDocxBytes({
    required List<int> docxBytes,
    required PrintFormat format,
    required Map<String, String> data,
    List<List<String>> items = const [],
    List<String> itemColumns = const ['شرح', 'تعداد', 'مبلغ واحد', 'جمع'],
    Uint8List? signatureBytes,
  }) async {
    await PdfService.ensureFonts();
    final elements = parseDocx(docxBytes);

    // تصاویر توکن‌ها — فقط از مرجع واقعی (قانون ۱۷ + قانون ۲۰)
    final logo = await ShopSettingsService.bytesOf(ShopImage.logo);
    final stamp = await ShopSettingsService.bytesOf(ShopImage.stamp);
    final shopSig = await ShopSettingsService.bytesOf(ShopImage.signature);
    pw.MemoryImage? logoImg = _safeImg(logo);
    pw.MemoryImage? stampImg = _safeImg(stamp);
    pw.MemoryImage? shopSigImg = _safeImg(shopSig);
    pw.MemoryImage? custSigImg = _safeImg(signatureBytes);

    final hasItems = items.isNotEmpty;

    pw.Widget resolve(String raw) {
      final text = raw.trim();
      switch (text) {
        case '{logo}':
          return logoImg != null
              ? pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 4),
                  child: pw.Center(child: pw.Image(logoImg, width: 56)))
              : pw.SizedBox();
        case '{stamp}':
          return stampImg != null
              ? pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 4),
                  child: pw.Center(child: pw.Image(stampImg, width: 52)))
              : pw.SizedBox();
        case '{sign_seller}':
          return shopSigImg != null
              ? pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 3),
                  child: pw.Center(child: pw.Image(shopSigImg, width: 46)))
              : pw.SizedBox(height: 18);
        case '{sign_customer}':
          return custSigImg != null
              ? pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 3),
                  child: pw.Center(child: pw.Image(custSigImg, width: 46)))
              : pw.SizedBox(height: 18);
        case '{items_table}':
          if (!hasItems) return pw.SizedBox();
          return pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 6),
            child: pw.TableHelper.fromTextArray(
              headers: itemColumns,
              data: [
                for (final r in items)
                  [for (final c in r) interpolateToken(c, data)],
              ],
              headerStyle: pw.TextStyle(
                  font: PdfService.boldFont, fontSize: 9.5),
              cellStyle:
                  pw.TextStyle(font: PdfService.regularFont, fontSize: 9),
              headerDecoration:
                  const pw.BoxDecoration(color: PdfColors.grey300),
              cellAlignment: pw.Alignment.centerRight,
              headerAlignment: pw.Alignment.centerRight,
              border: pw.TableBorder.all(
                  color: PdfColors.grey400, width: 0.5),
              cellPadding: const pw.EdgeInsets.symmetric(
                  horizontal: 4, vertical: 3),
            ),
          );
        case '{workshop_table}':
          // گسترش جدول کارگاه به سطرهای داده واقعی اگر توکن‌ها موجود باشند
          final rows = <(String, String)>[
            ('تاریخ و ساعت خروج از کارگاه', data['{due_datetime}'] ?? ''),
            ('مبلغ برآورد', data['{estimate}'] ?? ''),
            ('بیعانه', data['{deposit}'] ?? ''),
            ('برچسب مشتری', data['{tag}'] ?? ''),
          ].where((e) => e.$2.isNotEmpty).toList();
          if (rows.isEmpty) return pw.SizedBox();
          return pw.TableHelper.fromTextArray(
            headers: const ['مورد', 'مقدار'],
            data: [
              for (final e in rows) [e.$1, e.$2]
            ],
            headerStyle:
                pw.TextStyle(font: PdfService.boldFont, fontSize: 9.5),
            cellStyle: pw.TextStyle(font: PdfService.regularFont, fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellAlignment: pw.Alignment.centerRight,
            headerAlignment: pw.Alignment.centerRight,
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          );
        case '{totals}':
          final lines = <pw.Widget>[];
          void row(String label, String v) {
            if (v.isEmpty || v == '—') return;
            lines.add(pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
              child: pw.Row(children: [
                pw.Text('$label: ',
                    style: pw.TextStyle(
                        font: PdfService.boldFont, fontSize: 10)),
                pw.Expanded(
                    child: pw.Text(v,
                        style: pw.TextStyle(
                            font: PdfService.regularFont, fontSize: 10))),
              ]),
            ));
          }

          row('مبلغ کل', data['{total}'] ?? '');
          row('تخفیف', data['{discount}'] ?? '');
          row('مالیات', data['{tax}'] ?? '');
          row('پرداخت‌شده', data['{paid}'] ?? '');
          row('مانده', data['{remaining}'] ?? '');
          row('مبلغ نهایی', data['{net}'] ?? '');
          if (lines.isEmpty) return pw.SizedBox();
          return pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 4),
              child: pw.Column(children: lines));
        case '{checklist}':
          final acc = (data['{accessories}'] ?? '')
              .split('|')
              .where((s) => s.trim().isNotEmpty)
              .map((s) => '☐ $s')
              .toList();
          if (acc.isEmpty) return pw.SizedBox();
          return pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 3),
              child: pw.Column(
                  children: [
                for (final a in acc)
                  pw.Align(
                      alignment: pw.Alignment.centerRight,
                      child: pw.Text(a,
                          style: pw.TextStyle(
                              font: PdfService.regularFont, fontSize: 10)))
              ]));
        default:
          break;
      }
      // توکن‌ها را جایگزین کن؛ توکن تصویر/جدول باقی‌مانده در متنِ پاراگراف هم
      // حل می‌شود (مثلا «مهر: {stamp}» داخل یک خط)
      final out = interpolateToken(text, data);
      return pw.Text(out.isEmpty ? ' ' : out,
          textAlign: pw.TextAlign.right,
          style: pw.TextStyle(font: PdfService.regularFont, fontSize: 11),
          textDirection: pw.TextDirection.rtl);
    }

    final children = <pw.Widget>[];
    for (final el in elements) {
      if (el is DocxSpacer) {
        children.add(pw.SizedBox(height: 6));
      } else if (el is DocxPara) {
        children.add(resolve(el.text));
      } else if (el is DocxTable) {
        // جدول ورد کاربر — هر سلول توکن‌گذاری می‌شود
        final rows = el.rows;
        if (rows.isEmpty) continue;
        children.add(pw.TableHelper.fromTextArray(
          headers: [
            for (final c in rows.first) interpolateToken(c, data)
          ],
          data: [
            for (var i = 1; i < rows.length; i++)
              [for (final c in rows[i]) interpolateToken(c, data)],
          ],
          headerStyle: pw.TextStyle(font: PdfService.boldFont, fontSize: 9.5),
          cellStyle: pw.TextStyle(font: PdfService.regularFont, fontSize: 9),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
          cellAlignment: pw.Alignment.centerRight,
          headerAlignment: pw.Alignment.centerRight,
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          cellPadding:
              const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        ));
      }
    }

    final pageFormat = switch (format) {
      PrintFormat.a4 => PdfPageFormat.a4,
      PrintFormat.a5 => PdfPageFormat.a5,
      PrintFormat.t58 => PdfPageFormat.roll57,
      PrintFormat.t80 => PdfPageFormat.roll80,
    };
    final margin = switch (format) {
      PrintFormat.a4 => const pw.EdgeInsets.all(28),
      PrintFormat.a5 => const pw.EdgeInsets.all(18),
      _ => const pw.EdgeInsets.all(8),
    };
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      textDirection: pw.TextDirection.rtl,
      pageFormat: pageFormat,
      margin: margin,
      maxPages: 20,
      build: (ctx) => children.isEmpty
          ? [pw.SizedBox()]
          : children,
    ));
    return await doc.save();
  }

  /// جایگزینی توکن‌ها در یک رشته — با پاک‌سازی توکن‌های ساختاری
  static String interpolateToken(String s, Map<String, String> data) {
    var out = s;
    data.forEach((k, v) {
      out = out.replaceAll(k, v);
    });
    // توکن ساختاری داخل خط متنی — حذف (اگر خط فقط همان توکن بود قبلاً هندل شده)
    const structural = [
      '{items_table}',
      '{workshop_table}',
      '{totals}',
      '{checklist}',
      '{logo}',
      '{stamp}',
      '{sign_seller}',
      '{sign_customer}',
    ];
    for (final t in structural) {
      out = out.replaceAll(t, '');
    }
    return out.trim();
  }

  static pw.MemoryImage? _safeImg(List<int>? b) {
    if (b == null || b.length < 8) return null;
    final isPng =
        b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47;
    final isJpeg = b[0] == 0xFF && b[1] == 0xD8;
    if (!isPng && !isJpeg) return null;
    try {
      return pw.MemoryImage(Uint8List.fromList(b));
    } catch (_) {
      return null;
    }
  }
}

/// عناصر استخراج‌شده از فایل ورد
sealed class DocxElement {}

class DocxPara extends DocxElement {
  final String text;
  DocxPara(this.text);
}

class DocxSpacer extends DocxElement {}

class DocxTable extends DocxElement {
  final List<List<String>> rows;
  DocxTable(this.rows);
}
