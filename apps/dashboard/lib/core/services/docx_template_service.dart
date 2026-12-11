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
import 'dart:async';
import 'dart:isolate';
import 'package:flutter/services.dart';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../repos.dart';
import '../utils.dart';
import 'install_paths.dart';
import 'pdf_service.dart';
import 'print_form_service.dart';
import 'print_targets.dart';
import 'shop_settings_service.dart';
import 'windows_font_resolver.dart';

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
      // v3.8.1 (فاز ۸) — مبنای بازتولید، قالب ذخیره‌شده کاربر است (اگر
      // وجود دارد)؛ قبلاً همیشه قالب پیش‌فرض بود → بعد از هر exportAll،
      // همگامی بوم↔ورد قالب شخصی از بین می‌رفت و چاپ از پیش‌فرض می‌شد
      final t = await PrintFormService.load(formKey) ??
          PrintFormService.defaultTemplate(formKey);
      final catalog = PrintFormService.fieldCatalog[formKey] ?? const {};
      for (final fmt in PrintFormat.values) {
        final f = File(p.join(dir.path, '${paperFile(fmt)}.docx'));
        final hKey = 'docx_hash_${formKey}_${paperFile(fmt)}';
        final aKey = 'docx_adopt_${formKey}_${paperFile(fmt)}';
        final storedHash = await SettingsRepo.get(hKey, '');
        if (f.existsSync() && !force) {
          final bytes = await f.readAsBytes();
          final curHash = sha256.convert(bytes).toString();
          // v3.8.1 (فاز ۸) — بازیابی سند خالی: فایل‌هایی که با باگ «ذخیره قالب»
          // به سند خالی تبدیل شده بودند باید بازتولید شوند؛ سند خالی هیچ‌گاه
          // ویرایش معتبر کاربر نیست.
          if (_isEmptyDocx(bytes)) {
            final bytesNew = _buildDocx(formKey, t, catalog, fmt);
            await f.writeAsBytes(bytesNew, flush: true);
            await SettingsRepo.set(hKey, sha256.convert(bytesNew).toString());
            await SettingsRepo.set(aKey, '');
            n++;
            continue;
          }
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

  /// v3.7 بند ۵ — همگامی بوم↔ورد: پس از هر ذخیره در طراح بوم، فایل ورد
  /// همان فرم از بلوک‌های تازه بازتولید می‌شود تا تغییرات بوم دقیقاً در
  /// فایل ورد هم اعمال گردد. هش ثبت می‌شود تا چاپ از همین نسخه بخواند و
  /// پرچم adopt پاک می‌شود (این بازنویسی اراده صریح کاربر در بوم است).
  static Future<int> exportOne(String formKey) async {
    var n = 0;
    final root = await templatesRoot();
    final dir = Directory(p.join(root, _folderOf(formKey)));
    await dir.create(recursive: true);
    final t = await PrintFormService.load(formKey) ??
        PrintFormService.defaultTemplate(formKey);
    final catalog = PrintFormService.fieldCatalog[formKey] ?? const {};
    for (final fmt in PrintFormat.values) {
      final bytes = _buildDocx(formKey, t, catalog, fmt);
      final f = File(p.join(dir.path, '${paperFile(fmt)}.docx'));
      await f.writeAsBytes(bytes, flush: true);
      await SettingsRepo.set(
          'docx_hash_${formKey}_${paperFile(fmt)}',
          sha256.convert(bytes).toString());
      await SettingsRepo.set('docx_adopt_${formKey}_${paperFile(fmt)}', '');
      n++;
    }
    await _writeGuide(dir.path, formKey);
    return n;
  }

  /// مهر تولید — بخش اضافی داخل zip خروجی خودمان؛ Word حفظش می‌کند ولی
  /// اگر کاربر از نو ذخیره کند معمولاً حذف می‌شود؛ نبودِ مهر + نبودِ هش
  /// یعنی فایل دست‌ساز کاربر است و نباید بازنویسی شود (آیتم ۹).
  static const String _markerName = 'docProps/jsh_gen.txt';

  /// v3.8.1 (فاز ۸) — آیا سند ورد فاقد پاراگراف/جدول متنی است؟
  /// سند خالی = قربانی باگ بازنویسی خالی (فاز ۶) یا خرابی؛ قابل بازیابی.
  static bool _isEmptyDocx(List<int> docxBytes) {
    try {
      final els = parseDocx(docxBytes);
      for (final e in els) {
        if (e is DocxPara && e.text.trim().isNotEmpty) return false;
        if (e is DocxTable && e.rows.isNotEmpty) return false;
      }
      return true;
    } catch (_) {
      return false; // خراب ساختاری — مسیر fallback چاپ داخلی هندل می‌کند
    }
  }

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
    sb.writeln('این پوشه قالب چاپ «${formTitleOf(formKey)}» است و چاپ همین قالب');
    sb.writeln('فقط و فقط بر اساس همین فایل‌های ورد انجام می‌شود.');
    sb.writeln('هر فایل مخصوص یک کاغذ است:');
    sb.writeln('  A4.docx  → کاغذ A4');
    sb.writeln('  A5.docx  → کاغذ A5');
    sb.writeln('  58.docx  → کاغذ پرینتر حرارتی ۵ سانتی‌متر (فیش ۵۸)');
    sb.writeln('  80.docx  → کاغذ پرینتر حرارتی ۸ سانتی‌متر (فیش ۸۰)');
    sb.writeln();
    sb.writeln('نحوه ویرایش در Word:');
    sb.writeln('۱) فایل ورد مربوط به کاغذ موردنظر را در Word باز کنید.');
    sb.writeln('۲) سربرگ، جای مهر، جای امضا و … را بازطراحی کنید.');
    sb.writeln('۳) از داخل Word ذخیره کنید (همان قالب .docx).');
    sb.writeln('۴) برنامه هنگام چاپ همان قالب، از همین فایل ورد استفاده می‌کند');
    sb.writeln('   (چاپ داخلیِ جداگانه برای این قالب‌ها حذف شده است).');
    sb.writeln('۵) برای بازگشت به قالب پیش‌فرض: فایل را حذف کنید و در برنامه');
    sb.writeln('   «فرم‌ها و چاپ ← قالب‌های ورد ← ساخت دوباره فایل‌های ورد» را بزنید.');
    sb.writeln();
    sb.writeln('مهم — اندازه کاغذ (همگامی بوم و ورد):');
    sb.writeln('• اندازه کاغذ فایل ورد باید دقیقاً با اندازه کاغذ بوم چاپی یکی باشد');
    sb.writeln('  (Page Layout ← Size) تا بعد از ویرایش، چیدمان به هم نریزد.');
    sb.writeln('• اگر در ورد اندازه کاغذ را عوض کردید، برنامه به‌صورت خودکار این');
    sb.writeln('  تغییر را تشخیص می‌دهد و اندازه بوم و ساختار چاپ همان قالب را');
    sb.writeln('  نیز به همان کاغذ تغییر می‌دهد (A4/A5/58/80).');
    sb.writeln();
    sb.writeln('مهم — فونت هوشمند:');
    sb.writeln('• اگر از فونتی در ورد استفاده کنید که در برنامه نباشد، برنامه');
    sb.writeln('  همان فونت را از پوشه فونت‌های ویندوز تشخیص می‌دهد، برمی‌دارد و');
    sb.writeln('  در چاپ به‌کار می‌برد تا خروجی دقیقاً مطابق Word باشد.');
    sb.writeln('  (اگر فونت در ویندوز نصب نباشد، فونت پیش‌فرض برنامه چاپ می‌شود.)');
    sb.writeln();
    sb.writeln('مهم — ویرایش دوطرفه ورد↔بوم:');
    sb.writeln('• قالب وردِ ویرایش‌شده شما به‌عنوان قالب پیش‌فرض چاپ همان سند');
    sb.writeln('  در بوم نمایش و استفاده می‌شود.');
    sb.writeln('• اگر همان قالب را از طریق بوم برنامه ویرایش کنید، تغییرات بوم');
    sb.writeln('  در فایل ورد این پوشه هم دقیقاً اعمال می‌شود (دو سمت همیشه');
    sb.writeln('  هم‌گام می‌مانند).');
    sb.writeln();
    sb.writeln('توکن‌های این قالب (به‌جای هر توکن، مقدار واقعی سند چاپ می‌شود):');
    for (final e in catalog.entries) {
      sb.writeln('  ${e.key}  →  ${e.value}');
    }
    sb.writeln();
    sb.writeln('توکن‌های ساختاری:');
    sb.writeln('  {items_table}      → جدول اقلام سند (سطرها خودکار ساخته می‌شوند)');
    sb.writeln('  {services_table}   → جدول خدمات و قطعات ثبت‌شده سفارش');
    sb.writeln('  {workshop_table}   → جدول کارگاه (برآورد/بیعانه/برچسب)');
    sb.writeln('  {totals}           → بلوک جمع‌ها (کل/تخفیف/مالیات/مانده/هزینه قطعی)');
    sb.writeln('  {logo}             → تصویر لوگوی فروشگاه');
    sb.writeln('  {stamp}            → تصویر مهر فروشگاه');
    sb.writeln('  {sign_seller}      → تصویر امضای فروشگاه');
    sb.writeln('  {sign_customer}    → تصویر امضای مشتری (ثبت‌شده روی سند)');
    sb.writeln('  {checklist}        → لوازم همراه انتخاب‌شده (فقط انتخاب‌شده‌ها با تیک)');
    sb.writeln('  {qrcode}           → کد QR رسید پذیرش (شماره رسید در خط اول +');
    sb.writeln('                       تاریخ پذیرش/تحویل، کالا، عیب، سریال، مشتری، فروشنده)');
    sb.writeln('  {pattern_graphic}  → پترن قفل به‌صورت شکل گرافیکی (شبکه ۳×۳ به ترتیب مسیر)');
    sb.writeln();
    sb.writeln('نکته‌های پترن و کد/رمز:');
    sb.writeln('  {pattern}          → رشته اعداد پترن؛ اگر گوشی پترن نداشته باشد');
    sb.writeln('                       عبارت «پترن ندارد» چاپ می‌شود.');
    sb.writeln('  {device_code}      → کد/رمز دستگاه‌های بدون پترن؛ اگر ثبت نشده');
    sb.writeln('                       باشد «کد/رمز ندارد» چاپ می‌شود.');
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
    sb.writeln('چاپ هر سند فقط و فقط بر اساس همین فایل‌های ورد انجام می‌شود؛');
    sb.writeln('بعد از ویرایش و ذخیره در Word، همان فایل مبنای چاپ و بوم است.');
    sb.writeln('• اندازه کاغذ ورد باید با بوم یکی باشد؛ تغییر اندازه در ورد');
    sb.writeln('  خودکار به بوم و ساختار چاپ همان قالب منتقل می‌شود.');
    sb.writeln('• فونت غیربرنامه‌ای ورد از ویندوز بارگیری و در چاپ استفاده می‌شود.');
    sb.writeln('• ویرایش از بوم هم در فایل ورد همان قالب اعمال می‌شود.');
    sb.writeln('• حذف فایل = بازگشت به قالب پیش‌فرض (بازتولید خودکار).');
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
        case 'label':
          // v3.8.1 (فاز ۸) — 'label' اکنون تایپ اصلی بومِ وردی است؛ قبلاً
          // بدون case بود → default: break → «ذخیره قالب» فایل‌های ورد را
          // با سند خالی بازنویسی می‌کرد و چاپ از آن به بعد خالی می‌شد.
          paras.add(_para(b.value));
          break;
        case 'field':
          // فیلد توکن‌دار (مثل {customer_name}) — همان متن توکن چاپ می‌شود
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
    // ═══ v3.8 (فاز ۶) — بسته کامل OOXML (رفع خطای باز شدن در Word) ═══
    // قبلاً بسته حداقلی بود (فقط document+rels) و Word برای برخی نسخه‌ها
    // پیام «یافتن مشکلات در محتوا / ترمیم» می‌داد. اکنون بسته استاندارد کامل:
    // [Content_Types] + _rels/.rels + word/document.xml + word/styles.xml +
    // word/settings.xml + word/fontTable.xml + word/webSettings.xml +
    // docProps/core.xml + docProps/app.xml + مهر تولید.
    final contentTypes =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Default Extension="txt" ContentType="text/plain"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
        '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
        '<Override PartName="/word/settings.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml"/>'
        '<Override PartName="/word/fontTable.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.fontTable+xml"/>'
        '<Override PartName="/word/webSettings.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.webSettings+xml"/>'
        '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
        '<Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>'
        '</Types>';
    final rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
        '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/>'
        '</Relationships>';
    final docRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/settings" Target="settings.xml"/>'
        '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/fontTable" Target="fontTable.xml"/>'
        '<Relationship Id="rId4" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/webSettings" Target="webSettings.xml"/>'
        '</Relationships>';
    // استایل پایه: فونت پیش‌فرض وزیرمتن + راست‌به‌چپ + جدول با خطوط
    final styles =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:docDefaults>'
        '<w:rPrDefault><w:rPr>'
        '<w:rFonts w:ascii="Vazirmatn" w:hAnsi="Vazirmatn" w:cs="Vazirmatn"/>'
        '<w:sz w:val="22"/><w:szCs w:val="22"/>'
        '<w:lang w:val="fa-IR" w:bidi="fa-IR"/>'
        '</w:rPr></w:rPrDefault>'
        '<w:pPrDefault><w:pPr><w:bidi/></w:pPr></w:pPrDefault>'
        '</w:docDefaults>'
        '<w:style w:type="paragraph" w:default="1" w:styleId="Normal">'
        '<w:name w:val="Normal"/><w:qFormat/>'
        '<w:pPr><w:bidi/></w:pPr>'
        '</w:style>'
        '<w:style w:type="table" w:styleId="TableGrid">'
        '<w:name w:val="Table Grid"/>'
        '<w:tblPr>'
        '<w:tblBorders>'
        '<w:top w:val="single" w:sz="4" w:color="auto"/>'
        '<w:left w:val="single" w:sz="4" w:color="auto"/>'
        '<w:bottom w:val="single" w:sz="4" w:color="auto"/>'
        '<w:right w:val="single" w:sz="4" w:color="auto"/>'
        '<w:insideH w:val="single" w:sz="4" w:color="auto"/>'
        '<w:insideV w:val="single" w:sz="4" w:color="auto"/>'
        '</w:tblBorders>'
        '<w:bidiVisual/>'
        '</w:tblPr>'
        '</w:style>'
        '</w:styles>';
    // تنظیمات سند: rtlGutter + حتی‌الصفحه و جداکننده
    final settings =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:settings xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:zoom w:percent="100"/>'
        '<w:bordersDoNotSurroundHeader/><w:bordersDoNotSurroundFooter/>'
        '<w:defaultTabStop w:val="420"/>'
        '<w:drawingGridHorizontalSpacing w:val="156"/>'
        '<w:drawingGridVerticalSpacing w:val="156"/>'
        '<w:displayHorizontalDrawingGridEvery>0</w:displayHorizontalDrawingGridEvery>'
        '<w:displayVerticalDrawingGridEvery>0</w:displayVerticalDrawingGridEvery>'
        '<w:compat/>'
        '</w:settings>';
    final fontTable =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:fonts xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:font w:name="Vazirmatn">'
        '<w:charset w:val="00"/><w:family w:val="swiss"/><w:pitch w:val="variable"/>'
        '</w:font>'
        '</w:fonts>';
    final webSettings =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:webSettings xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:optimizeForBrowser/>'
        '</w:webSettings>';
    final now = DateTime.now();
    final coreProps =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
        'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">'
        '<dc:title>${formTitleOf(formKey)} — ${paperFile(fmt)}</dc:title>'
        '<dc:creator>JSH Service Dashboard</dc:creator>'
        '<cp:lastModifiedBy>JSH Service Dashboard</cp:lastModifiedBy>'
        '<dcterms:created xsi:type="dcterms:W3CDTF">${now.toIso8601String()}</dcterms:created>'
        '<dcterms:modified xsi:type="dcterms:W3CDTF">${now.toIso8601String()}</dcterms:modified>'
        '</cp:coreProperties>';
    final appProps =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties" '
        'xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes">'
        '<Application>JSH Service Dashboard</Application>'
        '<Company>Kyanoosh</Company>'
        '</Properties>';
    final encoder = ZipEncoder();
    final archive = Archive()
      ..addFile(_zipFile('[Content_Types].xml', utf8.encode(contentTypes)))
      ..addFile(_zipFile('_rels/.rels', utf8.encode(rels)))
      ..addFile(_zipFile('word/_rels/document.xml.rels', utf8.encode(docRels)))
      ..addFile(_zipFile('word/document.xml', utf8.encode(doc)))
      ..addFile(_zipFile('word/styles.xml', utf8.encode(styles)))
      ..addFile(_zipFile('word/settings.xml', utf8.encode(settings)))
      ..addFile(_zipFile('word/fontTable.xml', utf8.encode(fontTable)))
      ..addFile(_zipFile('word/webSettings.xml', utf8.encode(webSettings)))
      ..addFile(_zipFile('docProps/core.xml', utf8.encode(coreProps)))
      ..addFile(_zipFile('docProps/app.xml', utf8.encode(appProps)))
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
  /// v3.7 بند ۴ — اندازه صفحه (w,h) به twips از sectPr فایل ورد؛ null = بدون تعریف
  static (double, double)? docxPageSizeTwips(List<int> bytes) {
    try {
      final arc = ZipDecoder().decodeBytes(bytes);
      ArchiveFile? docFile;
      for (final f in arc.files) {
        if (f.name == 'word/document.xml') docFile = f;
      }
      if (docFile == null) return null;
      final xml = utf8.decode(docFile.content as List<int>);
      // R8-PRN-008 — سند چندبخشی: آخرین sectPr بدنه مرجع اندازهٔ صفحه
      // است (رفتار Word)؛ قبلاً اولین pgSz (بخش جلد) گرفته می‌شد
      final pgs = RegExp(r'<w:pgSz[^>]*>')
          .allMatches(xml)
          .toList();
      final m = pgs.isNotEmpty ? pgs.last : null;
      if (m == null) return null;
      final tag = m.group(0)!;
      final w = RegExp(r'w:w="(\d+)"').firstMatch(tag)?.group(1);
      final h = RegExp(r'w:h="(\d+)"').firstMatch(tag)?.group(1);
      if (w == null || h == null) return null;
      return (double.parse(w), double.parse(h));
    } catch (_) {
      return null;
    }
  }

  /// v3.7 بند ۴ — نوع کاغذ تشخیص‌داده‌شده از فایل ورد برای همگامی بوم/چاپ:
  /// a4 | a5 | t80 | t58 | null — تحمل ±۳mm برای اندازه‌های استاندارد بازار
  static String? detectPaperKind(List<int> bytes) {
    final pg = docxPageSizeTwips(bytes);
    if (pg == null) return null;
    final wmm = pg.$1 * 25.4 / 1440;
    final hmm = pg.$2 * 25.4 / 1440;
    bool near(double a, double b) => (a - b).abs() <= 3;
    if (near(wmm, 210) && near(hmm, 297)) return 'a4';
    if (near(wmm, 148) && near(hmm, 210)) return 'a5';
    if (near(wmm, 80) || near(wmm, 79.5) || near(wmm, 76)) return 't80';
    if (near(wmm, 58) || near(wmm, 57)) return 't58';
    return null;
  }

  /// v3.7 بند ۴ — نام فونت‌های به‌کاررفته در فایل ورد (document + styles)
  static List<String> docxFontNames(List<int> bytes) {
    final names = <String>{};
    try {
      final arc = ZipDecoder().decodeBytes(bytes);
      for (final f in arc.files) {
        if (f.name != 'word/document.xml' && f.name != 'word/styles.xml') {
          continue;
        }
        final xml = utf8.decode(f.content as List<int>);
        for (final m
            in RegExp(r'w:(?:ascii|hAnsi|cs)="([^"]+)"').allMatches(xml)) {
          final v = m.group(1)!;
          if (v.isEmpty) continue;
          if (v == 'theme' || v.startsWith('minor') || v.startsWith('major')) {
            continue;
          }
          names.add(v);
        }
      }
    } catch (_) {}
    return names.toList();
  }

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
    // v3.8.1 (فاز ۸) — سقف امن سند: سندِ غیرعادی هرگز نباید موتور چیدمان
    // را قفل کند؛ با خطای روشن رد می‌شود تا fallback داخلی چاپ کند
    if (xml.length > 12000000) {
      throw Exception('سند ورد بسیار بزرگ است '
          '(${(xml.length / 1048576).toStringAsFixed(1)}MB) — حداکثر ۱۲ مگابایت '
          'متن ساده پشتیبانی می‌شود.');
    }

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
    // R8-PRN-008 (4.0.3) — پاراگراف خودبسته <w:p/> هم جزء است تا فاصلهٔ
    // عمودی سند ورد حفظ شود (قبلاً حذف می‌شد و چیدمان با Word فرق می‌کرد)
    final re = RegExp(
        r'<w:tbl[\s\S]*?</w:tbl>|<w:p(?:\s[^>]*)?/>|<w:p[\s\S]*?</w:p>');
    var seen = 0;
    for (final m in re.allMatches(xml)) {
      // سقف تعداد اجزا — جلوگیری از سند‌های میلیونی-پاراگرافی
      if (++seen > 2000) {
        throw Exception('سند ورد بیش از ۲۰۰۰ جزء (پاراگراف/جدول) دارد — '
            'برای چاپ، سند را ساده‌تر کنید.');
      }
      final el = m.group(0)!;
      if (el.startsWith('<w:tbl')) {
        final rows = <List<String>>[];
        for (final trM in RegExp(r'<w:tr[\s\S]*?</w:tr>').allMatches(el)) {
          final cells = <String>[];
          for (final tcM in RegExp(r'<w:tc[\s\S]*?</w:tc>')
              .allMatches(trM.group(0)!)) {
            // سقف سلول جدول — سطر جدول قابل‌شکستن نیست و متن غول‌پیکر
            // چیدمان جدول را با «Widget won't fit» می‌شکند
            final cell = stripAll(tcM.group(0)!);
            cells.add(cell.length > 2000
                ? '${cell.substring(0, 2000)}… [بریده شد]'
                : cell);
          }
          if (cells.isNotEmpty) rows.add(cells);
        }
        if (rows.isNotEmpty) elements.add(DocxTable(rows));
      } else {
        var text = stripAll(el);
        // سقف طول هر پاراگراف — متن غول‌پیکر موتور شکستن خط را کند می‌کند
        const maxPara = 20000;
        if (text.length > maxPara) {
          text = '${text.substring(0, maxPara)}… [بریده شد]';
        }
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
  /// v3.8.1 (فاز ۸) — رندر سنگین (parse + چیدمان + ساخت PDF) به isolate جدا
  /// منتقل شد: با هر فایل کاربری، رابط کاربری هرگز قفل نمی‌شود (رفع «هنگ
  /// چاپ آزمایشی»). فونت‌ها/تصاویر روی isolate اصلی آماده و به‌صورت بایت
  /// پاس می‌شوند؛ سقف امن سند در parseDocx است.
  static Future<Uint8List> renderDocxBytes({
    required List<int> docxBytes,
    required PrintFormat format,
    required Map<String, String> data,
    List<List<String>> items = const [],
    List<String> itemColumns = const ['شرح', 'تعداد', 'مبلغ واحد', 'جمع'],
    Uint8List? signatureBytes,
    Uint8List? patternGraphicBytes,
  }) async {
    await PdfService.ensureFonts();
    // v3.7 بند ۱۲ — پترن ثبت‌نشده در چاپ «پترن ندارد» می‌شود
    data = Map<String, String>.of(data)
      ..addAll((data['{pattern}'] ?? '').trim().isEmpty
          ? const {'{pattern}': 'پترن ندارد'}
          : const {});
    // v3.7 بند ۴ — فونت هوشمند: فونت‌های به‌کاررفته در فایل ورد که در برنامه
    // نیستند از ویندوز بارگیری می‌شوند تا چاپ دقیقاً مطابق Word باشد
    List<int>? customFontBytes;
    for (final name in docxFontNames(docxBytes)) {
      if (WindowsFontResolver.isBundled(name)) continue;
      final fb = await WindowsFontResolver.load(name);
      if (fb != null && fb.length > 8) {
        customFontBytes = fb;
        break;
      }
    }
    // تصاویر توکن‌ها — فقط از مرجع واقعی (قانون ۱۷ + قانون ۲۰)
    final logo = await ShopSettingsService.bytesOf(ShopImage.logo);
    final stamp = await ShopSettingsService.bytesOf(ShopImage.stamp);
    final shopSig = await ShopSettingsService.bytesOf(ShopImage.signature);
    final regBytes =
        (await rootBundle.load('assets/fonts/Vazirmatn-Regular.ttf'))
            .buffer
            .asUint8List();
    final boldBytes = (await rootBundle.load('assets/fonts/Vazirmatn-Bold.ttf'))
        .buffer
        .asUint8List();
    // R5-PRN-003 (4.0.2) — Isolate.run قابل kill نیست و پس از timeout زامبی
    // باقی می‌ماند؛ spawn دستی با kill فوری در timeout و پاک‌سازی پورت
    final rp = ReceivePort();
    Isolate? iso;
    try {
      iso = await Isolate.spawn(
        _renderDocxIsolateEntry,
        (
          payload: _RenderPayload(
            docxBytes: docxBytes,
            formatIndex: format.index,
            data: data,
            items: items,
            itemColumns: itemColumns,
            signatureBytes: signatureBytes,
            patternGraphicBytes: patternGraphicBytes,
            logoBytes: logo,
            stampBytes: stamp,
            shopSigBytes: shopSig,
            regularFontBytes: regBytes,
            boldFontBytes: boldBytes,
            customFontBytes: customFontBytes,
          ),
          port: rp.sendPort,
        ),
      );
      final result = await rp.first.timeout(const Duration(seconds: 120));
      if (result is Uint8List) return result;
      throw Exception('$result');
    } on TimeoutException {
      try {
        iso?.kill(priority: Isolate.immediate);
      } catch (_) {}
      throw Exception(
          'ساخت PDF بیش از ۱۲۰ ثانیه طول کشید — سند ورد بسیار بزرگ یا پیچیده است؛ '
          'متن‌های خیلی طولانی را کوتاه کنید یا فایل را ساده‌تر بازطراحی کنید.');
    } finally {
      rp.close();
    }
  }

  /// بدنه رندر — داخل isolate اجرا می‌شود (_RenderPayload بایت‌ها را می‌برد)
  static Future<Uint8List> _renderDocxPayload(_RenderPayload pl) async {
    final format = PrintFormat.values[pl.formatIndex];
    final docxBytes = pl.docxBytes;
    final data = pl.data;
    final items = pl.items;
    final itemColumns = pl.itemColumns;
    final signatureBytes = pl.signatureBytes;
    final patternGraphicBytes = pl.patternGraphicBytes;
    final regularFont =
        pw.Font.ttf(ByteData.sublistView(Uint8List.fromList(pl.regularFontBytes)));
    final boldFont =
        pw.Font.ttf(ByteData.sublistView(Uint8List.fromList(pl.boldFontBytes)));
    pw.Font? customFont;
    if (pl.customFontBytes != null && pl.customFontBytes!.length > 8) {
      try {
        customFont = pw.Font.ttf(ByteData.sublistView(
            Uint8List.fromList(pl.customFontBytes!)));
      } catch (_) {}
    }
    final bodyFont = customFont ?? regularFont;
    final headFont = customFont ?? boldFont;
    final elements = parseDocx(docxBytes);

    // تصاویر از payload (isolate اصلی از DB/settings خوانده است)
    pw.MemoryImage? logoImg = pl.logoBytes == null
        ? null
        : _safeImg(Uint8List.fromList(pl.logoBytes!));
    pw.MemoryImage? stampImg = pl.stampBytes == null
        ? null
        : _safeImg(Uint8List.fromList(pl.stampBytes!));
    pw.MemoryImage? shopSigImg = pl.shopSigBytes == null
        ? null
        : _safeImg(Uint8List.fromList(pl.shopSigBytes!));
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
        case '{qrcode}':
          // v3.7 بند ۹/۱۰ — QR رسید پذیرش: خط اول شماره رسید (بارکد اسکن اول)
          // سپس تاریخ پذیرش/تحویل، کالا، عیب، سریال، مشتری، فروشنده
          final qd = PrintFormService.intakeQrData(data).isNotEmpty
              ? PrintFormService.intakeQrData(data)
              : (data['{code}'] ?? '');
          if (qd.isEmpty) return pw.SizedBox();
          // نکته: Center داخل MultiPage ارتفاع بی‌کران می‌گیرد و کرش می‌کند؛
          // تراز مرکز با Row(mainAxisAlignment) انجام می‌شود
          return pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 4),
            child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.center,
                children: [
                  // عرض و ارتفاع صریح — در بافت بی‌کران MultiPage،
                  // BarcodeWidget بی‌ارتفاع به Infinity می‌رسد و کرش می‌کند
                  pw.BarcodeWidget(
                      barcode: pw.Barcode.qrCode(),
                      data: qd,
                      color: PdfColors.black,
                      width: 92,
                      height: 92),
                ]),
          );
        case '{pattern_graphic}':
          // v3.7 بند ۱۱ — پترن گرافیکی داخل قالب وردی: اولویت PNG پذیرش،
          // در نبود آن شبکه ۳×۳ برداری به ترتیب مسیر
          if (patternGraphicBytes != null && patternGraphicBytes.isNotEmpty) {
            try {
              return pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 4),
                child: pw.Center(
                    child: pw.Image(pw.MemoryImage(patternGraphicBytes),
                        width: 96)),
              );
            } catch (_) {}
          }
          final orderG = (data['{pattern}'] ?? '')
              .split('-')
              .map((e) => int.tryParse(e.trim()) ?? 0)
              .where((e) => e >= 1 && e <= 9)
              .toList();
          if (orderG.isEmpty) {
            return pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 4),
                child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.center,
                    children: [
                      pw.Text('پترن ندارد',
                          textAlign: pw.TextAlign.center,
                          style: pw.TextStyle(font: headFont, fontSize: 12)),
                    ]));
          }
          String labelG(int n) => orderG.contains(n)
              ? toPersianDigits('${orderG.indexOf(n) + 1}')
              : '•';
          return pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 4),
            child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.center,
                children: [
                  pw.SizedBox(
                    width: 84,
                    child: pw.Table(
                      border: pw.TableBorder.all(
                          color: PdfColors.grey500, width: 0.6),
                      children: [
                        for (var r = 0; r < 3; r++)
                          pw.TableRow(children: [
                            for (var c = 0; c < 3; c++)
                              pw.Padding(
                                padding: const pw.EdgeInsets.all(3),
                                child: pw.Text(labelG(r * 3 + c + 1),
                                    textAlign: pw.TextAlign.center,
                                    style: pw.TextStyle(
                                        font: orderG.contains(r * 3 + c + 1)
                                            ? headFont
                                            : bodyFont,
                                        fontSize: 11,
                                        color: orderG.contains(r * 3 + c + 1)
                                            ? PdfColors.blue800
                                            : PdfColors.grey600)),
                              ),
                          ]),
                      ],
                    ),
                  ),
                ]),
          );
        case '{items_table}':
        case '{services_table}':
          // v3.7 بند ۱۶ — نام مستعار: جدول خدمات و قطعات سفارش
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
                  font: headFont, fontSize: 9.5),
              cellStyle:
                  pw.TextStyle(font: bodyFont, fontSize: 9),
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
                pw.TextStyle(font: headFont, fontSize: 9.5),
            cellStyle: pw.TextStyle(font: bodyFont, fontSize: 9),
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
                        font: headFont, fontSize: 10)),
                pw.Expanded(
                    child: pw.Text(v,
                        style: pw.TextStyle(
                            font: bodyFont, fontSize: 10))),
              ]),
            ));
          }

          row('مبلغ کل', data['{total}'] ?? '');
          row('تخفیف', data['{discount}'] ?? '');
          row('مالیات', data['{tax}'] ?? '');
          row('پرداخت‌شده', data['{paid}'] ?? '');
          row('مانده', data['{remaining}'] ?? '');
          row('مبلغ نهایی', data['{net}'] ?? '');
          // v3.7 بند ۱۶ — مالی قطعی در قالب‌های وردی
          row('هزینه قطعی', data['{final_cost}'] ?? '');
          row('جمع پرداختی‌ها (بیعانه + پرداخت‌ها)', data['{paid_total}'] ?? '');
          row('مانده حساب', data['{balance_due}'] ?? '');
          if (lines.isEmpty) return pw.SizedBox();
          return pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 4),
              child: pw.Column(children: lines));
        case '{checklist}':
          // v3.7 بند ۱۵ — فقط اقلام انتخاب‌شده با تیک چاپ می‌شوند
          final acc = (data['{accessories}'] ?? '')
              .split('|')
              .where((s) => s.trim().isNotEmpty)
              .map((s) => '✓ $s')
              .toList();
          if (acc.isEmpty) return pw.SizedBox();
          return pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 3),
              child: pw.Column(
                  children: [
                for (final a in acc)
                  pw.Align(
                      alignment: pw.Alignment.centerRight,
                      child: PrintFormService.mixedSymbolText(a,
                          pw.TextStyle(font: bodyFont, fontSize: 10)))
              ]));
        default:
          break;
      }
      // توکن‌ها را جایگزین کن؛ توکن تصویر/جدول باقی‌مانده در متنِ پاراگراف هم
      // حل می‌شود (مثلا «مهر: {stamp}» داخل یک خط)
      final out = interpolateToken(text, data);
      // v3.8.1 (فاز ۸) — overflow.span: پاراگراف بلندتر از صفحه به صفحه بعد
      // می‌شکند؛ قبلاً Text غیر-spanning با هر متن بلند کل چاپ را با
      // «Widget won't fit into the page» می‌شکست (علت اصلی چاپ خراب کاربر)
      return pw.Text(out.isEmpty ? ' ' : out,
          textAlign: pw.TextAlign.right,
          style: pw.TextStyle(font: bodyFont, fontSize: 11),
          textDirection: pw.TextDirection.rtl,
          overflow: pw.TextOverflow.span);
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
        final header = [for (final c in rows.first) interpolateToken(c, data)];
        final body = [
          for (var i = 1; i < rows.length; i++)
            [for (final c in rows[i]) interpolateToken(c, data)],
        ];
        // R5-PRN-004 (4.0.2) — سطر بلندتر از صفحه قبلاً کرش می‌کرد؛
        // اکنون fallback: همان جدول به‌صورت متن ساده (سکوت/کرش ممنوع)
        try {
          children.add(pw.TableHelper.fromTextArray(
            headers: header,
            data: body,
            headerStyle: pw.TextStyle(font: headFont, fontSize: 9.5),
            cellStyle: pw.TextStyle(font: bodyFont, fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellAlignment: pw.Alignment.centerRight,
            headerAlignment: pw.Alignment.centerRight,
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            cellPadding:
                const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          ));
        } catch (_) {
          children.add(pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Text('جدول بسیار بلند/پیچیده — به‌صورت متن ساده:',
                    style: pw.TextStyle(font: headFont, fontSize: 9.5)),
                for (final r in body)
                  pw.Text(r.join(' | '),
                      style: pw.TextStyle(font: bodyFont, fontSize: 8.5)),
              ]));
        }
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
    // v3.7 بند ۴ — سایز کاغذ فایل ورد مرجع است: اگر کاربر در Word اندازه
    // کاغذ را تغییر داده باشد، رندر دقیقاً با همان اندازه انجام می‌شود تا
    // چیدمان چاپ با Word یکی بماند (twips → point: ×72/1440)
    final pgSz = docxPageSizeTwips(docxBytes);
    final effectiveFormat = pgSz != null
        ? PdfPageFormat(pgSz.$1 * 72 / 1440, pgSz.$2 * 72 / 1440)
        : pageFormat;
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      textDirection: pw.TextDirection.rtl,
      pageFormat: effectiveFormat,
      margin: margin,
      maxPages: 20,
      build: (ctx) => children.isEmpty
          ? [pw.SizedBox()]
          : children,
    ));
    // R5-PRN-004 (4.0.2) — سرریز سقف ۲۰ صفحه هرگز بی‌صدا نیست: پیام روشن
    // به کاربر + ثبت در notice سراسری برای بنر UI
    final Uint8List bytes;
    try {
      bytes = await doc.save();
    } catch (e) {
      if ('${e.toString()}'.toLowerCase().contains('overflow') ||
          '${e.toString()}'.contains('maxPages') ||
          '${e.toString()}'.contains('page')) {
        DocxTemplateService.lastPrintNotice =
            'سند از سقف ۲۰ صفحه گذشت و کامل رندر نشد — سند را کوتاه‌تر کنید';
      }
      rethrow;
    }
    return bytes;
  }

  /// R5-PRN-004 — یادداشت آخرین رندر (سرریز صفحه/بریده‌شدن) برای بنر UI
  static String? lastPrintNotice;

  /// R5-PRN-003 — ورودی isolate رندر ورد؛ نتیجه (بایت‌های PDF) یا پیام خطای
  /// کپی‌پذیر از پورت برمی‌گردد تا فریم اصلی بتواند روی timeout بکشدش
  static Future<void> _renderDocxIsolateEntry(
      ({_RenderPayload payload, SendPort port}) args) async {
    try {
      args.port.send(await _renderDocxPayload(args.payload));
    } catch (e) {
      args.port.send('خطا در رندر سند ورد: $e');
    }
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
      '{services_table}',
      '{workshop_table}',
      '{totals}',
      '{checklist}',
      '{logo}',
      '{stamp}',
      '{sign_seller}',
      '{sign_customer}',
      '{qrcode}',
      '{pattern_graphic}',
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

/// v3.8.1 (فاز ۸) — بار رندر برای isolate (همه فیلدها قابل‌ارسال بین isolate)
class _RenderPayload {
  final List<int> docxBytes;
  final int formatIndex;
  final Map<String, String> data;
  final List<List<String>> items;
  final List<String> itemColumns;
  final Uint8List? signatureBytes;
  final Uint8List? patternGraphicBytes;
  final List<int>? logoBytes;
  final List<int>? stampBytes;
  final List<int>? shopSigBytes;
  final List<int> regularFontBytes;
  final List<int> boldFontBytes;
  final List<int>? customFontBytes;

  const _RenderPayload({
    required this.docxBytes,
    required this.formatIndex,
    required this.data,
    required this.items,
    required this.itemColumns,
    this.signatureBytes,
    this.patternGraphicBytes,
    this.logoBytes,
    this.stampBytes,
    this.shopSigBytes,
    required this.regularFontBytes,
    required this.boldFontBytes,
    this.customFontBytes,
  });
}
