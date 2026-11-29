/// تنظیمات فرم‌ها و چاپ (v0.14.0) — طراح قالب PDF با جانمایی آزاد اجزا
///
/// قالب هر فرم (پذیرش / پیش‌فاکتور / فاکتور قطعی) به‌صورت JSON در تنظیمات
/// ذخیره می‌شود؛ هر جزء با مختصات درصدی (نسبت به صفحه) جانمایی می‌شود تا
/// خروجی پرینت دقیقاً مطابق دلخواه کاربر باشد:
///  - text: متن تایپی آزاد (تعهدات، سربرگ و هر متن دیگر) با اندازه/بولد/چینش
///  - field: یکی از ریز اقلام برنامه (کد سفارش، نام مشتری، تاریخ، مبلغ و …)
///  - items_table: جدول اقلام (اقلام مصرفی/خدمات فاکتور یا لوازم پذیرش)
///    با انتخاب ستون‌ها (شرح، تعداد، قیمت واحد، جمع)
///  - logo / stamp / sign_seller: تصاویر فروشگاه (بند ۶)
///  - sign_customer: کادر خالی امضای مشتری
///  - qr: کد QR سفارش — totals: جمع/تخفیف/خالص فاکتور
library;

import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../db/db.dart';
import '../models.dart';
import '../repos.dart';
import '../utils.dart';
import 'pdf_service.dart';
import 'shop_settings_service.dart';

// ── مدل جزء قالب ──
class PrintBlock {
  String id;
  String type; // text|field|lfield|pattern|checklist|workshop_table|items_table|logo|stamp|sign_seller|sign_customer|qr|totals
  double x, y, w, h; // درصد نسبت به عرض/ارتفاع صفحه
  double fontSize;
  bool bold;
  String align; // right|center|left
  String value; // متن تایپی یا توکن فیلد {…} — چندخطی مجاز
  String columns; // برای items_table — مانند 'desc,qty,price,total'
  String tableTitle;
  String label; // v0.14.3 — برچسب جزء (برای lfield و checklist)

  PrintBlock({
    required this.id,
    required this.type,
    this.x = 5,
    this.y = 5,
    this.w = 40,
    this.h = 4,
    this.fontSize = 11,
    this.bold = false,
    this.align = 'right',
    this.value = '',
    this.columns = 'desc,qty,price,total',
    this.tableTitle = '',
    this.label = '',
  });

  Map<String, Object?> toJson() => {
        'id': id,
        'type': type,
        'x': x,
        'y': y,
        'w': w,
        'h': h,
        'fontSize': fontSize,
        'bold': bold,
        'align': align,
        'value': value,
        'columns': columns,
        'tableTitle': tableTitle,
        'label': label,
      };

  static PrintBlock fromJson(Map<String, Object?> m) => PrintBlock(
        id: (m['id'] ?? '') as String,
        type: (m['type'] ?? 'text') as String,
        x: (m['x'] as num?)?.toDouble() ?? 5,
        y: (m['y'] as num?)?.toDouble() ?? 5,
        w: (m['w'] as num?)?.toDouble() ?? 40,
        h: (m['h'] as num?)?.toDouble() ?? 4,
        fontSize: (m['fontSize'] as num?)?.toDouble() ?? 11,
        bold: (m['bold'] ?? false) as bool,
        align: (m['align'] ?? 'right') as String,
        value: (m['value'] ?? '') as String,
        columns: (m['columns'] ?? 'desc,qty,price,total') as String,
        tableTitle: (m['tableTitle'] ?? '') as String,
        label: (m['label'] ?? '') as String,
      );
}

// ── مدل قالب ──
class PrintFormTemplate {
  final String formKey; // intake | invoice_pre | invoice_final
  String page; // a4 | a5
  List<double> margins; // میلی‌متر: [بالا، پایین، چپ، راست]
  List<PrintBlock> blocks;

  PrintFormTemplate({
    required this.formKey,
    this.page = 'a4',
    List<double>? margins,
    List<PrintBlock>? blocks,
  })  : margins = margins ?? [10, 10, 10, 10],
        blocks = blocks ?? [];

  Map<String, Object?> toJson() => {
        'formKey': formKey,
        'page': page,
        'margins': margins,
        'blocks': [for (final b in blocks) b.toJson()],
      };

  static PrintFormTemplate fromJson(Map<String, Object?> m) => PrintFormTemplate(
        formKey: (m['formKey'] ?? '') as String,
        page: (m['page'] ?? 'a4') as String,
        margins: [
          for (final v in ((m['margins'] ?? const []) as List)) (v as num).toDouble()
        ],
        blocks: [
          for (final b in ((m['blocks'] ?? const []) as List))
            PrintBlock.fromJson((b as Map).cast<String, Object?>()),
        ],
      );
}

// ── سرویس ──
class PrintFormService {
  /// نام فرم‌ها برای انتخاب در طراح — v0.14.3: فرم‌های پیش‌فرض فایل ورد
  /// (رسید سپردن، رسید تعهد، رسید تحویل، فرم تست) همیشه بدون قالب سفارشی هم چاپ می‌شوند
  static const Map<String, String> forms = {
    'intake': 'رسید سپردن دستگاه (فرم کارگاه)',
    'intake_commitment': 'رسید تعهد سفارش تعمیرات گوشی',
    'delivery': 'رسید تحویل گوشی',
    'test_ok': 'فرم تست کامل گوشی',
    'invoice_pre': 'پیش‌فاکتور',
    'invoice_final': 'فاکتور قطعی',
    // فاز ۱۱ — قالب‌های خرید
    'purchase_pre': 'پیش‌فاکتور خرید',
    'purchase_invoice': 'فاکتور خرید',
  };

  static const _settingsKey = 'print_form_templates';

  /// کاتالوگ ریز اقلام قابل درج به تفکیک فرم — توکن → برچسب فارسی
  /// v0.14.3 — توکن‌های جدید: {due_datetime}، {pattern}، {accessories} و کاتالوگ فرم‌های تعهد/تحویل/تست
  static const Map<String, Map<String, String>> fieldCatalog = {
    'intake': {
      '{code}': 'کد سفارش',
      '{customer_name}': 'نام مشتری',
      '{phone}': 'تلفن مشتری',
      '{national_id}': 'کد ملی',
      '{device_model}': 'مدل دستگاه',
      '{serial}': 'شماره سریال / IMEI',
      '{defect}': 'عیب اعلامی',
      '{device_state}': 'وضعیت ظاهری کالا',
      '{intake_date}': 'تاریخ پذیرش',
      '{due_date}': 'تاریخ تحویل',
      '{due_datetime}': 'تاریخ و ساعت تحویل',
      '{deposit}': 'بیعانه',
      '{tag}': 'برچسب مشتری',
      '{estimate}': 'قیمت احتمالی',
      '{pattern}': 'پترن قفل (رشته اعداد)',
      '{accessories}': 'لوازم همراه (انتخاب‌شده)',
    },
    'intake_commitment': {
      '{code}': 'کد سفارش',
      '{customer_name}': 'نام مشتری',
      '{phone}': 'تلفن مشتری',
      '{national_id}': 'کد ملی / شناسه',
      '{device_model}': 'مدل دستگاه',
      '{serial}': 'شماره سریال / IMEI',
      '{defect}': 'عیب اعلامی',
      '{device_state}': 'وضعیت ظاهری کالا',
      '{intake_date}': 'تاریخ ثبت سفارش',
      '{due_datetime}': 'تاریخ و ساعت تقریبی تحویل',
      '{deposit}': 'بیعانه',
      '{estimate}': 'هزینه احتمالی',
      '{accessories}': 'لوازم همراه (انتخاب‌شده)',
    },
    'delivery': {
      '{code}': 'کد سفارش',
      '{customer_name}': 'نام مشتری',
      '{phone}': 'تلفن مشتری',
      '{national_id}': 'شماره / شناسه ملی',
      '{device_model}': 'مدل دستگاه',
      '{serial}': 'شماره سریال / IMEI',
      '{due_datetime}': 'تاریخ و ساعت تحویل',
      '{accessories}': 'لوازم تحویل‌شده',
    },
    'test_ok': {
      '{code}': 'کد سفارش',
      '{customer_name}': 'نام مشتری',
      '{phone}': 'تلفن مشتری',
      '{national_id}': 'شماره / شناسه ملی',
      '{device_model}': 'مدل دستگاه',
      '{serial}': 'شماره سریال / IMEI',
      '{accessories}': 'لوازم همراه (انتخاب‌شده)',
    },
    'invoice_pre': {
      '{invoice_number}': 'شماره سند',
      '{invoice_date}': 'تاریخ صدور',
      '{customer_name}': 'نام مشتری',
      '{phone}': 'تلفن مشتری',
      '{code}': 'کد سفارش',
      '{device_model}': 'مدل دستگاه',
      '{serial}': 'شماره سریال / IMEI',
      '{total}': 'مبلغ کل',
      '{discount}': 'تخفیف',
      '{net}': 'مبلغ نهایی',
    },
    'invoice_final': {
      '{invoice_number}': 'شماره سند',
      '{invoice_date}': 'تاریخ صدور',
      '{customer_name}': 'نام مشتری',
      '{phone}': 'تلفن مشتری',
      '{code}': 'کد سفارش',
      '{device_model}': 'مدل دستگاه',
      '{serial}': 'شماره سریال / IMEI',
      '{total}': 'مبلغ کل',
      '{discount}': 'تخفیف',
      '{net}': 'مبلغ نهایی',
    },
    // فاز ۱۱ — کاتالوگ فاکتور خرید (با توکن‌های سربرگ)
    'purchase_pre': {
      '{shop_name}': 'نام فروشگاه (سربرگ)',
      '{shop_address}': 'آدرس فروشگاه (سربرگ)',
      '{shop_mobile}': 'همراه فروشگاه (سربرگ)',
      '{shop_phone}': 'تلفن فروشگاه (سربرگ)',
      '{p_number}': 'شماره فاکتور خرید',
      '{p_date}': 'تاریخ خرید',
      '{vendor_name}': 'فروشنده',
      '{p_total}': 'مبلغ کل خرید',
      '{p_discount}': 'تخفیف',
      '{p_overhead}': 'هزینه سربار',
      '{p_paid}': 'پرداخت‌شده',
      '{p_remaining}': 'مانده',
      '{p_note}': 'یادداشت',
    },
    'purchase_invoice': {
      '{shop_name}': 'نام فروشگاه (سربرگ)',
      '{shop_address}': 'آدرس فروشگاه (سربرگ)',
      '{shop_mobile}': 'همراه فروشگاه (سربرگ)',
      '{shop_phone}': 'تلفن فروشگاه (سربرگ)',
      '{p_number}': 'شماره فاکتور خرید',
      '{p_date}': 'تاریخ خرید',
      '{vendor_name}': 'فروشنده',
      '{p_total}': 'مبلغ کل خرید',
      '{p_discount}': 'تخفیف',
      '{p_overhead}': 'هزینه سربار',
      '{p_paid}': 'پرداخت‌شده',
      '{p_remaining}': 'مانده',
      '{p_note}': 'یادداشت',
    },
  };

  /// برچسب انواع جزء — برای افزودن در طراح (v0.14.3: +lfield/pattern/checklist/workshop_table)
  static const Map<String, String> blockTypeLabels = {
    'text': 'متن تایپی (تعهدات/سربرگ…)',
    'field': 'فیلد برنامه (توکن {…})',
    'lfield': 'فیلد برچسب‌دار (برچسب: مقدار)',
    'pattern': 'پترن قفل (گراف + رشته اعداد)',
    'checklist': 'چک‌لیست لوازم همراه',
    'workshop_table': 'جدول عیوب و قطعات (۵ ردیف + جمع به حروف)',
    'items_table': 'جدول اقلام',
    'logo': 'لوگو',
    'stamp': 'مهر فروشگاه',
    'sign_seller': 'امضای فروشنده (تصویر)',
    'sign_customer': 'کادر امضای مشتری',
    'qr': 'کد QR سفارش',
    'totals': 'جمع/تخفیف/خالص',
  };

  static Future<Map<String, Object?>> _readAll() async {
    try {
      final raw = await SettingsRepo.get(_settingsKey, '{}');
      return (jsonDecode(raw) as Map).cast<String, Object?>();
    } catch (_) {
      return {};
    }
  }

  static Future<PrintFormTemplate?> load(String formKey) async {
    final all = await _readAll();
    final m = all[formKey];
    if (m == null) return null;
    try {
      return PrintFormTemplate.fromJson((m as Map).cast<String, Object?>());
    } catch (_) {
      return null;
    }
  }

  static Future<bool> exists(String formKey) async =>
      (await load(formKey)) != null;

  static Future<void> save(PrintFormTemplate t) async {
    final all = await _readAll();
    all[t.formKey] = t.toJson();
    await SettingsRepo.set(_settingsKey, jsonEncode(all));
  }

  static Future<void> remove(String formKey) async {
    final all = await _readAll();
    all.remove(formKey);
    await SettingsRepo.set(_settingsKey, jsonEncode(all));
  }

  // ═══ قالب‌های پیش‌فرض فایل ورد (v0.14.3) ═══
  /// این قالب‌ها درون برنامه ساخته شده‌اند تا با نصب برنامه، بدون هیچ
  /// تنظیمی، فرم‌ها دقیقاً مطابق فایل ورد صاحب برنامه چاپ شوند؛ هر
  /// فروشگاه می‌تواند از طراح، نسخه شخصی‌سازی‌شده خودش را ذخیره کند و
  /// با «حذف قالب» به همین پیش‌فرض‌ها برگردد.
  static PrintFormTemplate? defaultTemplate(String formKey) {
    List<PrintBlock> blocks;
    switch (formKey) {
      case 'intake':
        blocks = _defaultIntake();
        break;
      case 'intake_commitment':
        blocks = _defaultCommitment();
        break;
      case 'delivery':
        blocks = _defaultDelivery();
        break;
      case 'test_ok':
        blocks = _defaultTestOk();
        break;
      // فاز ۱۱ — قالب پیش‌فرض پیش‌فاکتور/فاکتور خرید
      case 'purchase_pre':
        blocks = _defaultPurchase('پیش‌فاکتور خرید');
        break;
      case 'purchase_invoice':
        blocks = _defaultPurchase('فاکتور خرید');
        break;
      default:
        return null; // فاکتور فروش قالب پیش‌فرض ورد ندارند — مسیر قدیمی
    }
    return PrintFormTemplate(formKey: formKey, page: 'a4', blocks: blocks);
  }

  /// فاز ۱۱ — قالب پیش‌فرض خرید: سربرگ فروشگاه + مشخصات سند + جدول اقلام
  /// + جمع/تخفیف/سربار/پرداخت‌شده/مانده + یادداشت + امضاها
  static List<PrintBlock> _defaultPurchase(String title) => [
        // سربرگ — با کلید سربرگ خاموش/روشن می‌شود
        lb('logo', x: 3, y: 2, w: 11, h: 11),
        lb('lfield', label: '', value: '{shop_name}',
            x: 55, y: 3, w: 42, h: 5, bold: true, fontSize: 13),
        lb('lfield', label: '', value: '{shop_address}',
            x: 55, y: 8, w: 42, h: 3.5, fontSize: 8.5),
        lb('lfield', label: '', value: '{shop_mobile}',
            x: 4, y: 8, w: 42, h: 3.5, fontSize: 8.5),
        lb('lfield', label: '', value: '{shop_phone}',
            x: 4, y: 11.5, w: 42, h: 3.5, fontSize: 8.5),
        // عنوان
        lb('text', value: title,
            x: 35, y: 16, w: 30, h: 6, bold: true, fontSize: 15),
        // مشخصات سند
        lb('lfield', label: 'شماره سند', value: '{p_number}',
            x: 55, y: 23, w: 42, h: 4),
        lb('lfield', label: 'تاریخ', value: '{p_date}',
            x: 4, y: 23, w: 42, h: 4),
        lb('lfield', label: 'فروشنده', value: '{vendor_name}',
            x: 4, y: 27, w: 92, h: 4),
        // جدول اقلام — ستون نوع: انبار مقصد
        lb('items_table', x: 4, y: 33, w: 92, h: 30, fontSize: 10)
          ..columns = 'desc,qty,price,total,type'
          ..tableTitle = 'اقلام خرید',
        // جمع‌ها
        lb('lfield', label: 'سربار', value: '{p_overhead}',
            x: 55, y: 66, w: 40, h: 4),
        lb('lfield', label: 'پرداخت‌شده', value: '{p_paid}',
            x: 55, y: 70, w: 40, h: 4),
        lb('lfield', label: 'مانده', value: '{p_remaining}',
            x: 55, y: 74, w: 40, h: 4, bold: true),
        // یادداشت + امضاها
        lb('lfield', label: 'یادداشت', value: '{p_note}',
            x: 4, y: 82, w: 92, h: 4),
        lb('text', value: 'امضای فروشنده: ............................................',
            x: 55, y: 90, w: 42, h: 4.5),
        lb('text', value: 'امضای خریدار: ............................................',
            x: 4, y: 90, w: 42, h: 4.5),
      ];

  /// قالب مؤثر چاپ — قالب سفارشی کاربر در اولویت؛ در نبود آن پیش‌فرض ورد
  static Future<PrintFormTemplate?> resolve(String formKey) async =>
      await load(formKey) ?? defaultTemplate(formKey);

  /// فرم ۱ ورد — رسید سپردن دستگاه (فرم کارگاه) با جدول عیوب و قطعات
  static List<PrintBlock> _defaultIntake() => [
        lb('lfield', label: 'تاریخ ورود', value: '{intake_date}',
            x: 51, y: 4, w: 45, h: 3.5),
        lb('lfield', label: 'تاریخ و ساعت خروج از کارگاه', value: '{due_datetime}',
            x: 4, y: 4, w: 45, h: 3.5, fontSize: 9.5),
        lb('lfield', label: 'نام مشتری', value: '{customer_name}',
            x: 51, y: 8.5, w: 45, h: 3.5),
        lb('lfield', label: 'تلفن', value: '{phone}',
            x: 4, y: 8.5, w: 45, h: 3.5),
        lb('lfield', label: 'مدل', value: '{device_model}',
            x: 51, y: 13, w: 45, h: 3.5),
        lb('lfield', label: 'شماره سریال', value: '{serial}',
            x: 4, y: 13, w: 45, h: 3.5),
        lb('text', value: 'تعمیر کار: ......................................',
            x: 51, y: 17.5, w: 45, h: 3.5),
        lb('text', value: 'کد یا رمز :  ......................................',
            x: 4, y: 17.5, w: 45, h: 3.5),
        // محل درج پترن — هم به صورت گراف و هم به صورت رشته‌ای از اعداد (فایل ورد)
        lb('pattern', x: 38, y: 22, w: 24, h: 17),
        lb('lfield', label: 'عیب دستگاه', value: '{defect}',
            x: 4, y: 40.5, w: 92, h: 5),
        lb('lfield', label: 'وضعیت ظاهری دستگاه', value: '{device_state}',
            x: 4, y: 46.5, w: 92, h: 4.5),
        lb('workshop_table', x: 4, y: 52, w: 92, h: 30, fontSize: 10.5),
        lb('text', value: 'امضاء', x: 76, y: 86, w: 20, h: 4),
      ];

  /// فرم ۲ ورد — رسید تعهد سفارش تعمیرات گوشی (توجه‌ها + چک‌لیست + اقرار)
  static List<PrintBlock> _defaultCommitment() => [
        lb('lfield', label: 'تاریخ ثبت سفارش', value: '{intake_date}',
            x: 51, y: 4, w: 45, h: 3.5),
        lb('lfield', label: 'تاریخ و ساعت تقریبی تحویل', value: '{due_datetime}',
            x: 4, y: 4, w: 45, h: 3.5, fontSize: 9.5),
        lb('lfield', label: 'نام مشتری', value: '{customer_name}',
            x: 51, y: 8.5, w: 45, h: 3.5),
        lb('lfield', label: 'مدل دستگاه', value: '{device_model}',
            x: 4, y: 8.5, w: 45, h: 3.5),
        lb('lfield', label: 'شماره سریال', value: '{serial}',
            x: 51, y: 13, w: 45, h: 3.5),
        lb('lfield', label: 'هزینه احتمالی', value: '{estimate}',
            x: 4, y: 13, w: 45, h: 3.5),
        lb('lfield', label: 'عیب دستگاه', value: '{defect}',
            x: 51, y: 17.5, w: 45, h: 4.5),
        lb('lfield', label: 'بیعانه', value: '{deposit}',
            x: 4, y: 17.5, w: 45, h: 3.5),
        lb('text',
            value: 'توجه :\n'
                '✓ آوردن فیش تعمیر گوشی شناخته می شود .\n'
                '✓ اعتبار این فیش از تاریخ صدور بعد یکماه می باشد )در غیر اینصورت '
                'فروشگاه مجاز است قطعات خود را برداشته و خسارت خود را دریافت نماید(\n'
                '✓ این تعمیرگاه در قبال گوشیهای معیوب (ضربه خورده و آب خورده) '
                'هیچ\u200cگونه مسئولیتی ندارد.\n'
                '✓ این تعمیرگاه در قبال گوشیهایی که جعبه\u200cای نمی\u200cباشد '
                'هیچ\u200cگونه مسئولیتی ندارد.\n'
                '✓ هزینه تعمیر گوشی تا مبلغ ۲۰۰,۰۰۰ تومان با مشتری هماهنگ نمی\u200cشود.\n'
                '✓ منطقة تحویل داده شده به مشتری :',
            x: 4, y: 23.5, w: 92, h: 21, fontSize: 10),
        // چک‌لیست لوازم — انتخاب‌شده‌ها خودکار تیک می‌خورند
        lb('checklist', x: 8, y: 46, w: 84, h: 5),
        lb('text',
            value: 'اینجانب {customer_name} با کدملی/شناسه : {national_id} '
                'تمام موارد فوق را با دقت مطالعه نموده و می\u200cپذیرم.',
            x: 4, y: 53, w: 92, h: 8, fontSize: 11.5),
        lb('sign_customer', x: 66, y: 78, w: 26, h: 8),
        lb('text', value: 'امضاء مشتری :', x: 66, y: 86.5, w: 26, h: 4,
            fontSize: 10.5),
        lb('text', value: 'نام و امضاء تحویل گیرنده:',
            x: 8, y: 86.5, w: 40, h: 4, fontSize: 10.5),
      ];

  /// فرم ۳ ورد — رسید تحویل گوشی (اقلام تحویلی خودکار + اقرار تحویل)
  static List<PrintBlock> _defaultDelivery() => [
        lb('text', value: 'اقلام تحویل شده به مشتری:',
            x: 4, y: 7, w: 60, h: 4.5, bold: true, fontSize: 12),
        lb('checklist', x: 8, y: 13, w: 84, h: 5),
        lb('text',
            value: 'اینجانب آقای / خانم {customer_name} به شماره / شناسه ملی '
                '{national_id} در صورت بروز هرگونه مشکل و خاموش شدن گوشی خود '
                'نسبت به این فروشگاه هیچگونه ادعایی ندارم .',
            x: 4, y: 22, w: 92, h: 10, fontSize: 12),
        lb('sign_customer', x: 66, y: 74, w: 26, h: 8),
        lb('text', value: 'امضاء', x: 66, y: 83, w: 26, h: 4, fontSize: 11.5),
      ];

  /// فرم ۴ ورد — فرم تست کامل گوشی
  static List<PrintBlock> _defaultTestOk() => [
        lb('text',
            value: 'اینجانب آقای / خانم {customer_name} به شماره / شناسه ملی '
                '{national_id} کلیه قسمت های گوشی خود را تست کرده ام و نسبت به '
                'این فروشگاه هیچگونه ادعایی ندارم .',
            x: 4, y: 18, w: 92, h: 10, fontSize: 12),
        lb('sign_customer', x: 66, y: 72, w: 26, h: 8),
        lb('text', value: 'امضاء', x: 66, y: 81, w: 26, h: 4, fontSize: 11.5),
      ];

  /// ساخت کوتاه جزء پیش‌فرض
  static PrintBlock lb(String type,
      {String label = '',
      String value = '',
      double x = 5,
      double y = 5,
      double w = 40,
      double h = 4,
      double fontSize = 10.5,
      bool bold = false}) {
    final b = PrintBlock(
      id: 'd${formKeySeq++}',
      type: type,
      x: x,
      y: y,
      w: w,
      h: h,
      fontSize: fontSize,
      bold: bold,
    );
    b.label = label;
    b.value = value;
    return b;
  }

  static int formKeySeq = 0;

  // ═══ رندر PDF از قالب ═══
  /// جای‌گذاری توکن‌های {…} در متن تایپی — v0.14.3 (اقرارنامه‌های فایل ورد)
  static String _interpolate(String s, Map<String, String> data) {
    if (!s.contains('{')) return s;
    var out = s;
    for (final e in data.entries) {
      out = out.replaceAll(e.key, e.value);
    }
    return out;
  }

  /// متن با نویسه تیک (✓) که در وزیرمتن نیست — تیک‌ها با فونت نشانه رسم می‌شوند
  static pw.Widget mixedSymbolText(String text, pw.TextStyle base) {
    if (!text.contains('✓')) return pw.Text(text, style: base);
    final spans = <pw.TextSpan>[];
    for (final part in text.split('✓')) {
      if (spans.isNotEmpty) {
        spans.add(pw.TextSpan(
            text: '✓',
            style: pw.TextStyle(
                font: PdfService.symbolFont, fontSize: base.fontSize)));
      }
      if (part.isNotEmpty) spans.add(pw.TextSpan(text: part, style: base));
    }
    return pw.RichText(
        text: pw.TextSpan(children: spans),
        textAlign: pw.TextAlign.right);
  }

  /// [data] نگاشت توکن → مقدار نهایی؛ [items] سطرهای جدول اقلام؛
  /// [signatureBytes] امضای ثبت‌شده پذیرش (اختیاری — جایگزین کادر می‌شود)
  static Future<String> build({
    required PrintFormTemplate t,
    required Map<String, String> data,
    List<List<String>> items = const [],
    String tableTitle = '',
    Uint8List? signatureBytes,
  }) async {
    await PdfService.ensureFonts();
    // فاز ۱۱ — کلید سربرگ: خاموش → لوگو/مهر فروشگاه در همه قالب‌ها حذف می‌شود
    final letterheadOn = await ShopSettingsService.letterheadEnabled();
    final logo = letterheadOn ? await ShopSettingsService.bytesOf(ShopImage.logo) : null;
    final stamp = letterheadOn ? await ShopSettingsService.bytesOf(ShopImage.stamp) : null;
    final seller = await ShopSettingsService.bytesOf(ShopImage.signature);

    pw.MemoryImage? logoImg;
    pw.MemoryImage? stampImg;
    pw.MemoryImage? sellerImg;
    pw.MemoryImage? custImg;
    try {
      if (logo != null && logo.isNotEmpty) {
        logoImg = pw.MemoryImage(Uint8List.fromList(logo));
      }
      if (stamp != null && stamp.isNotEmpty) {
        stampImg = pw.MemoryImage(Uint8List.fromList(stamp));
      }
      if (seller != null && seller.isNotEmpty) {
        sellerImg = pw.MemoryImage(Uint8List.fromList(seller));
      }
      if (signatureBytes != null && signatureBytes.isNotEmpty) {
        custImg = pw.MemoryImage(signatureBytes);
      }
    } catch (_) {}

    final pageFormat = t.page == 'a5' ? PdfPageFormat.a5 : PdfPageFormat.a4;
    final m = t.margins;
    final doc = pw.Document();

    pw.Widget imageFor(PrintBlock b) {
      final pw.MemoryImage? img = switch (b.type) {
        'logo' => logoImg,
        'stamp' => stampImg,
        'sign_seller' => sellerImg,
        _ => null,
      };
      if (img == null) {
        return pw.Container(
          alignment: pw.Alignment.center,
          child: pw.Text('(تصویر ${blockTypeLabels[b.type] ?? b.type} ثبت نشده)',
              style: pw.TextStyle(
                  font: PdfService.regularFont,
                  fontSize: 8,
                  color: PdfColors.grey600)),
        );
      }
      return pw.Image(img, fit: pw.BoxFit.contain);
    }

    pw.Widget boxFor(PrintBlock b) {
      final size = b.fontSize;
      final font = b.bold ? PdfService.boldFont : PdfService.regularFont;
      final align = switch (b.align) {
        'center' => pw.TextAlign.center,
        'left' => pw.TextAlign.left,
        _ => pw.TextAlign.right,
      };
      switch (b.type) {
        case 'logo':
        case 'stamp':
        case 'sign_seller':
          return imageFor(b);
        case 'sign_customer':
          return custImg != null
              ? pw.Image(custImg, fit: pw.BoxFit.contain)
              : pw.Container(
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.grey500, width: 0.7),
                  ),
                  alignment: pw.Alignment.bottomCenter,
                  padding: const pw.EdgeInsets.only(bottom: 3),
                  child: pw.Text('امضای مشتری',
                      style: pw.TextStyle(
                          font: PdfService.regularFont,
                          fontSize: size - 1,
                          color: PdfColors.grey600)),
                );
        case 'qr':
          final code = data['{code}'] ?? '';
          if (code.isEmpty) return pw.SizedBox();
          return pw.BarcodeWidget(
            barcode: pw.Barcode.qrCode(),
            data: code,
            color: PdfColors.black,
          );
        case 'text':
          // v0.14.3 — متن تایپی هم از توکن‌های {…} پشتیبانی می‌کند (اقرارنامه‌های فرم‌های ورد)
          final interpolated = _interpolate(b.value, data);
          return interpolated.contains('✓')
              ? mixedSymbolText(interpolated,
                  pw.TextStyle(
                      font: font, fontSize: size, lineSpacing: size * 0.6))
              : pw.Text(interpolated,
                  textAlign: align,
                  style: pw.TextStyle(
                      font: font, fontSize: size, lineSpacing: size * 0.6));
        case 'field':
          final resolved = data[b.value] ?? '';
          return pw.Text(resolved,
              textAlign: align,
              style: pw.TextStyle(font: font, fontSize: size));
        case 'lfield':
          // v0.14.3 — فیلد برچسب‌دار: «برچسب: مقدار» مطابق سطرهای فایل ورد
          return pw.Text('${b.label}: ${_interpolate(data[b.value] ?? '', data)}',
              textAlign: align,
              style: pw.TextStyle(font: font, fontSize: size));
        case 'pattern':
          // v0.14.3 — پترن قفل: هم به صورت گراف (شبکه ۳×۳ با ترتیب مسیر)
          // و هم به صورت رشته‌ای از اعداد — مطابق فایل ورد
          final raw = data['{pattern}'] ?? '';
          final order = raw
              .split('-')
              .map((e) => int.tryParse(e.trim()) ?? 0)
              .where((e) => e >= 1 && e <= 9)
              .toList();
          String labelFor(int n) => order.contains(n)
              ? toPersianDigits('${order.indexOf(n) + 1}')
              : '•';
          final grid = pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.6),
            children: [
              for (var r = 0; r < 3; r++)
                pw.TableRow(children: [
                  for (var c = 0; c < 3; c++)
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(3),
                      child: pw.Text(
                          labelFor(r * 3 + c + 1),
                          textAlign: pw.TextAlign.center,
                          style: pw.TextStyle(
                              font: order.contains(r * 3 + c + 1)
                                  ? PdfService.boldFont
                                  : PdfService.regularFont,
                              fontSize: size,
                              color: order.contains(r * 3 + c + 1)
                                  ? PdfColors.blue800
                                  : PdfColors.grey600)),
                    ),
                ]),
            ],
          );
          final nums = order.isEmpty
              ? 'ثبت نشده'
              : toPersianDigits(order.join(' - '));
          return pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            children: [
              pw.SizedBox(
                width: double.infinity,
                child: pw.Center(child: pw.SizedBox(width: size * 6, child: grid)),
              ),
              pw.SizedBox(height: 3),
              pw.Text('پترن قفل: $nums',
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                      font: PdfService.regularFont, fontSize: size - 1.5,
                      color: PdfColors.grey700)),
            ],
          );
        case 'checklist':
          // v0.14.3 — چک‌لیست لوازم همراه: اقلام فروشگاه + تیک خودکار انتخاب‌شده‌ها
          final allAcc = (data['{accessories_all}'] ?? '')
              .split('|')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList();
          final selAcc = (data['{accessories}'] ?? '')
              .split('|')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toSet();
          if (allAcc.isEmpty) return pw.SizedBox();
          return pw.Wrap(
            spacing: size * 1.6,
            runSpacing: 4,
            alignment: pw.WrapAlignment.end,
            children: [
              for (final a in allAcc)
                pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
                  pw.Container(
                    width: size * 0.95,
                    height: size * 0.95,
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(
                          color: PdfColors.grey600, width: 0.8),
                    ),
                    alignment: pw.Alignment.center,
                    child: selAcc.contains(a)
                        ? pw.Text('✓',
                            style: pw.TextStyle(
                                font: PdfService.symbolFont,
                                fontSize: size * 0.85,
                                color: PdfColors.black))
                        : null,
                  ),
                  pw.SizedBox(width: 4),
                  pw.Text(a,
                      style: pw.TextStyle(
                          font: PdfService.regularFont, fontSize: size)),
                ]),
            ],
          );
        case 'workshop_table':
          // v0.14.3 — جدول فرم کارگاه فایل ورد: ردیف | عیوب و قطعات تعویض شده | مبلغ (تومان)
          // با ۵ ردیف شماره‌دار + سطر جمع به حروف (خودکار) + جمع عددی
          final sum = items.fold<int>(0, (s, r) => s + (int.tryParse(r[3]) ?? 0));
          final minRows = 5;
          final dataRows = items.length < minRows ? minRows : items.length;
          pw.Widget cell(String text, pw.Font f, double fs,
                  {pw.TextAlign ta = pw.TextAlign.center}) =>
              pw.Padding(
                padding: const pw.EdgeInsets.all(3),
                child: pw.Text(text,
                    textAlign: ta,
                    style: pw.TextStyle(font: f, fontSize: fs)),
              );
          return pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey700, width: 0.6),
            columnWidths: const {
              0: pw.FlexColumnWidth(1),
              1: pw.FlexColumnWidth(4.2),
              2: pw.FlexColumnWidth(1.8),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                children: [
                  cell('ردیف', PdfService.boldFont, size),
                  cell('عیوب و قطعات تعویض شده', PdfService.boldFont, size),
                  cell('مبلغ (تومان)', PdfService.boldFont, size),
                ],
              ),
              for (var i = 0; i < dataRows; i++)
                pw.TableRow(children: [
                  cell(toPersianDigits('${i + 1}'),
                      PdfService.regularFont, size - 0.5),
                  cell(
                      i < items.length
                          ? (int.tryParse(items[i][1]) ?? 0) > 1
                              ? '${items[i][0]} × ${toPersianDigits(items[i][1])}'
                              : items[i][0]
                          : '',
                      PdfService.regularFont, size - 0.5,
                      ta: pw.TextAlign.right),
                  cell(
                      i < items.length && (int.tryParse(items[i][3]) ?? 0) > 0
                          ? money(int.tryParse(items[i][3]) ?? 0)
                          : '',
                      PdfService.regularFont, size - 0.5),
                ]),
              // سطر جمع به حروف — مطابق فایل ورد: «جمع به حروف : …» + جمع عددی
              pw.TableRow(children: [
                cell('', PdfService.regularFont, size - 0.5),
                cell('جمع به حروف : ${numberToPersianWords(sum)} تومان',
                    PdfService.boldFont, size - 0.5,
                    ta: pw.TextAlign.right),
                cell(sum > 0 ? money(sum) : '', PdfService.boldFont, size - 0.5),
              ]),
            ],
          );
        case 'totals':
          final lines = <pw.Widget>[];
          pw.Widget line(String l, String v) => pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(l,
                      style: pw.TextStyle(font: PdfService.boldFont, fontSize: size)),
                  pw.Text(v,
                      style: pw.TextStyle(font: font, fontSize: size)),
                ],
              );
          if ((data['{total}'] ?? '').isNotEmpty) {
            lines.add(line('جمع کل', data['{total}']!));
          }
          if ((data['{discount}'] ?? '').isNotEmpty) {
            lines.add(line('تخفیف', data['{discount}']!));
          }
          if ((data['{net}'] ?? '').isNotEmpty) {
            lines.add(line('مبلغ نهایی', data['{net}']!));
          }
          return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: lines);
        case 'items_table':
          // ستون‌ها بر اساس انتخاب کاربر
          final cols = b.columns.split(',');
          final widths = <pw.TableColumnWidth>[];
          final headers = <pw.Widget>[];
          final labels = {
            'desc': 'شرح',
            'qty': 'تعداد',
            'price': 'قیمت واحد',
            'total': 'جمع',
            'type': 'نوع',
          };
          final n = cols.length;
          for (var i = 0; i < n; i++) {
            final c = cols[i].trim();
            final flexible = c == 'desc';
            widths.add(flexible
                ? const pw.FlexColumnWidth(3)
                : const pw.FlexColumnWidth(1));
            headers.add(pw.Padding(
              padding: const pw.EdgeInsets.all(3),
              child: pw.Text(labels[c] ?? c,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                      font: PdfService.boldFont, fontSize: size)),
            ));
          }
          final rows = <pw.TableRow>[
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: PdfColors.grey200),
              children: headers,
            ),
            for (final r in items)
              pw.TableRow(
                children: [
                  for (final c in cols)
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(3),
                      child: pw.Text(
                          switch (c.trim()) {
                            'qty' => toPersianDigits(r[1]),
                            'price' => moneyToman(int.tryParse(r[2]) ?? 0),
                            'total' => moneyToman(int.tryParse(r[3]) ?? 0),
                            'type' => r.length > 4 ? r[4] : '',
                            _ => r[0],
                          },
                          textAlign: c.trim() == 'desc'
                              ? pw.TextAlign.right
                              : pw.TextAlign.center,
                          style: pw.TextStyle(
                              font: PdfService.regularFont, fontSize: size - 0.5)),
                    ),
                ],
              ),
          ];
          return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                if (b.tableTitle.isNotEmpty)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 3),
                    child: pw.Text(b.tableTitle,
                        style: pw.TextStyle(
                            font: PdfService.boldFont, fontSize: size)),
                  ),
                pw.Table(
                  border: pw.TableBorder.all(
                      color: PdfColors.grey400, width: 0.5),
                  columnWidths: {
                    for (var i = 0; i < widths.length; i++) i: widths[i],
                  },
                  children: rows,
                ),
              ]);
        default:
          return pw.SizedBox();
      }
    }

    final stackChildren = <pw.Widget>[];
    for (final b in t.blocks) {
      stackChildren.add(pw.Positioned(
        left: b.x / 100 * pageFormat.width,
        top: b.y / 100 * pageFormat.height,
        child: pw.SizedBox(
          width: b.w / 100 * pageFormat.width,
          height: b.h / 100 * pageFormat.height,
          child: boxFor(b),
        ),
      ));
    }

    doc.addPage(pw.Page(
      pageFormat: pageFormat,
      margin: pw.EdgeInsets.fromLTRB(m[2], m[0], m[3], m[1]),
      build: (ctx) => pw.Stack(children: stackChildren),
    ));

    final dir = await PdfService.receiptsDir();
    await Directory(dir).create(recursive: true);
    final path =
        '$dir/print_${t.formKey}_${DateTime.now().millisecondsSinceEpoch}.pdf';
    await File(path).writeAsBytes(await doc.save());
    return path;
  }

  /// داده‌های واقعی یک سفارش/فاکتور برای رندر
  static Future<Map<String, String>> intakeData({
    required Ticket ticket,
    required Customer customer,
    required Device device,
    Map<String, String> shop = const {},
  }) async {
    // v0.14.3 — تاریخ و ساعت تحویل (با حالت بی‌تاریخ بند ۱۰) + پترن قفل + لوازم
    final dueDateTime = ticket.dueUnknown
        ? 'بعد از بررسی دستگاه به مشتری اعلام می گردد'
        : '${shamsiDate(ticket.dueDate)} — ${toPersianDigits(ticket.dueTime)}';
    final accAll = await ShopSettingsService.loadAccessories();
    return {
      '{code}': ticket.code,
      '{customer_name}': customer.name,
      '{phone}': customer.phone,
      '{national_id}': customer.nationalId,
      '{device_model}': device.model,
      '{serial}': device.serial,
      '{defect}': ticket.defect,
      '{device_state}': ticket.phoneState,
      '{intake_date}': shamsiDate(ticket.intakeDate),
      '{due_date}': shamsiDate(ticket.dueDate),
      '{due_datetime}': dueDateTime,
      '{deposit}': ticket.depositAmount > 0
          ? moneyToman(ticket.depositAmount)
          : '—',
      '{tag}': customer.tag,
      '{estimate}': ticket.estimateAmount > 0
          ? moneyToman(ticket.estimateAmount)
          : '—',
      '{pattern}': ticket.lockPattern,
      '{accessories}': ticket.accessories.join('|'),
      '{accessories_all}': accAll.join('|'),
    };
  }

  /// v0.14.3 — چاپ یکی از فرم‌های پیش‌فرض/سفارشی برای یک سفارش
  /// (رسید سپردن / رسید تعهد / رسید تحویل / فرم تست — فایل ورد صاحب برنامه)
  static Future<String> buildForTicket({
    required String formKey,
    required Ticket ticket,
    required Customer customer,
    required Device device,
    Map<String, String> shop = const {},
  }) async {
    final t = await resolve(formKey);
    if (t == null) throw Exception('قالب چاپ «$formKey» یافت نشد');
    final data = await intakeData(
        ticket: ticket, customer: customer, device: device, shop: shop);
    // جدول کارگاه فقط در رسید سپردن پر می‌شود — از اقلام ثبت‌شده سفارش
    final items = formKey == 'intake' && ticket.id != null
        ? await invoiceItemsRows(ticket.id!)
        : const <List<String>>[];
    Uint8List? sig;
    try {
      if (ticket.signaturePath.isNotEmpty) {
        sig = await File(ticket.signaturePath).readAsBytes();
      }
    } catch (_) {}
    return build(
      t: t,
      data: data,
      items: items,
      tableTitle: 'اقلام سفارش',
      signatureBytes: sig,
    );
  }

  /// اقلام پذیرش — لیست لوازم همراه
  static List<List<String>> accessoriesRows(Ticket t) => [
        for (final a in t.accessories) [a],
      ];

  /// اقلام فاکتور — از ticket_items
  static Future<List<List<String>>> invoiceItemsRows(int ticketId) async {
    final rows = <List<String>>[];
    try {
      for (final it in await TicketItemRepo.byTicket(ticketId)) {
        final desc = it.description;
        final kindFa = it.type == 'piece'
            ? 'قطعه'
            : it.type == 'discount'
                ? 'تخفیف'
                : it.type == 'damage'
                    ? 'خسارت'
                    : (it.kind == 'part' ? 'قطعه' : 'خدمات');
        rows.add([
          desc,
          '${it.qty}',
          '${it.price}',
          '${it.qty * it.price}',
          kindFa,
        ]);
      }
    } catch (_) {}
    return rows;
  }

  /// فاز ۱۱ — اقلام فاکتور خرید برای items_table قالب خرید
  /// [name, qty, unitCost, total, انبار مقصد]
  static List<List<String>> purchaseItemsRows(
      List<Map<String, Object?>> items) => [
        for (final it in items)
          [
            '${it['name']}',
            '${it['qty'] ?? 1}',
            '${((it['unit_cost'] ?? 0) as num).toInt()}',
            '${((it['unit_cost'] ?? 0) as num).toInt() * ((it['qty'] ?? 1) as num).toInt()}',
            '${it['warehouse_name'] ?? 'انبار مرکزی'}',
          ],
      ];

  /// فاز ۱۱ — داده فاکتور خرید برای قالب (توکن‌های p_* + توکن‌های سربرگ)
  static Future<Map<String, String>> purchaseData({
    required Map<String, Object?> inv,
    required List<Map<String, Object?>> items,
    List<Map<String, Object?>> overheads = const [],
    Map<String, String> shop = const {},
  }) async {
    final total = ((inv['total'] ?? 0) as num).toInt();
    final disc = ((inv['discount'] ?? 0) as num).toInt();
    final paid = ((inv['paid'] ?? 0) as num).toInt();
    final overheadSum = overheads
        .fold<int>(0, (s, h) => s + ((h['amount'] ?? 0) as num).toInt());
    final remaining = total - disc - paid;
    final date = DateTime.tryParse('${inv['date']}') ?? DateTime.now();
    final shopMap = await ShopSettingsService.applyLetterhead(shop);
    return {
      '{shop_name}': shopMap['name'] ?? '',
      '{shop_address}': shopMap['address'] ?? '',
      '{shop_mobile}': shopMap['mobile'] ?? '',
      '{shop_phone}': shopMap['phone'] ?? '',
      '{p_number}': '${inv['number'] ?? ''}',
      '{p_date}': shamsiDate(date),
      '{vendor_name}': '${inv['vendor_name'] ?? ''}',
      '{p_total}': moneyToman(total),
      '{p_discount}': disc > 0 ? moneyToman(disc) : '—',
      '{p_overhead}': overheadSum > 0 ? moneyToman(overheadSum) : '—',
      '{p_paid}': moneyToman(paid),
      '{p_remaining}': moneyToman(remaining.clamp(0, 1 << 62)),
      '{p_note}': '${inv['note'] ?? ''}',
      // هم‌ارزها برای جزء totals
      '{total}': moneyToman(total),
      '{discount}': disc > 0 ? moneyToman(disc) : '',
      '{net}': moneyToman(remaining.clamp(0, 1 << 62)),
    };
  }

  /// فاز ۱۱ — چاپ فاکتور خرید با موتور قالب (قالب سفارشی یا پیش‌فرض)
  static Future<String> buildForPurchase({
    required String formKey,
    required Map<String, Object?> inv,
    required List<Map<String, Object?>> items,
    List<Map<String, Object?>> overheads = const [],
    Map<String, String> shop = const {},
  }) async {
    final t = await resolve(formKey);
    if (t == null) throw Exception('قالب چاپ «$formKey» یافت نشد');
    final data = await purchaseData(
        inv: inv, items: items, overheads: overheads, shop: shop);
    return build(
      t: t,
      data: data,
      items: purchaseItemsRows(items),
      tableTitle: 'اقلام خرید',
    );
  }

  /// داده فاکتور — از ردیف invoices
  static Future<Map<String, String>> invoiceData({
    required Map<String, Object?> inv,
    required Ticket ticket,
    required Customer customer,
    required Device device,
  }) async {
    final total = (inv['total'] ?? 0) as int;
    final disc = (inv['discount'] ?? 0) as int;
    final issued = DateTime.tryParse((inv['issued_at'] ?? '') as String);
    return {
      '{invoice_number}': (inv['number'] ?? '') as String,
      '{invoice_date}':
          issued == null ? '' : shamsiDate(issued),
      '{customer_name}': customer.name,
      '{phone}': customer.phone,
      '{code}': ticket.code,
      '{device_model}': device.model,
      '{serial}': device.serial,
      '{total}': moneyToman(total),
      '{discount}': disc > 0 ? moneyToman(disc) : '—',
      '{net}': moneyToman(total),
    };
  }
}
