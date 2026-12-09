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

import '../models.dart';
import '../repos.dart';
import '../utils.dart';
import 'pdf_service.dart';
import 'shop_settings_service.dart';
import 'return_print_service.dart';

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
    // فاز ۵ — قالب‌های برگشت (طراح قالب + فیش ESC/POS)
    'sales_return': 'برگشت از فروش',
    'purchase_return': 'برگشت از خرید',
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
      // v3.7 بند ۱۴ — «قیمت احتمالی» → «هزینه برآورد اولیه»
      '{estimate}': 'هزینه برآورد اولیه',
      // v3.7 بند ۸ — مانده برآورد اولیه پس از کسر بیعانه
      '{estimate_remaining}': 'مانده هزینه برآورد اولیه (پس از بیعانه)',
      '{pattern}': 'پترن قفل (رشته اعداد)',
      // v3.7 بند ۱۱ — پترن گرافیکی (شبکه ۳×۳ به ترتیب مسیر)
      '{pattern_graphic}': 'پترن قفل (شکل گرافیکی)',
      // v3.7 بند ۱۳ — کد/رمز دستگاه‌های بدون پترن
      '{device_code}': 'کد یا رمز دستگاه',
      // v3.7 بند ۷ — کاربری که پذیرش به او واگذار شده
      '{assigned_to}': 'کارمند مسئول (واگذاری)',
      // v3.7 بند ۱۶ — مالی قطعی: هزینه قطعی، جمع پرداختی‌ها و مانده
      '{final_cost}': 'هزینه قطعی',
      '{paid_total}': 'جمع پرداختی‌ها (بیعانه + پرداخت‌ها)',
      '{balance_due}': 'مانده حساب (بر اساس هزینه قطعی)',
      // v3.7 بند ۹ — توکن QR رسید پذیرش (محتوای کامل بند ۱۰)
      '{qrcode}': 'کد QR رسید پذیرش',
      '{accessories}': 'لوازم همراه (انتخاب‌شده)',
      // نسخه ۳ — فاز ۲: شماره‌های سند و سربرگ فروشگاه
      '{pre_invoice_number}': 'شماره پیش‌فاکتور',
      '{invoice_number}': 'شماره فاکتور',
      '{shop_name}': 'نام فروشگاه (سربرگ)',
      '{shop_address}': 'آدرس فروشگاه (سربرگ)',
      '{shop_phone}': 'تلفن فروشگاه (سربرگ)',
      '{shop_mobile}': 'همراه فروشگاه (سربرگ)',
      '{shop_ein}': 'شناسه ملی / کد اقتصادی',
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
      // v3.7 بند ۱۴ — برچسب واحد «هزینه برآورد اولیه»
      '{estimate}': 'هزینه برآورد اولیه',
      '{estimate_remaining}': 'مانده هزینه برآورد اولیه (پس از بیعانه)',
      '{pattern}': 'پترن قفل (رشته اعداد)',
      '{pattern_graphic}': 'پترن قفل (شکل گرافیکی)',
      '{device_code}': 'کد یا رمز دستگاه',
      '{assigned_to}': 'کارمند مسئول (واگذاری)',
      '{final_cost}': 'هزینه قطعی',
      '{paid_total}': 'جمع پرداختی‌ها (بیعانه + پرداخت‌ها)',
      '{balance_due}': 'مانده حساب (بر اساس هزینه قطعی)',
      '{qrcode}': 'کد QR رسید پذیرش',
      '{accessories}': 'لوازم همراه (انتخاب‌شده)',
      // فاز ۵ — سربرگ فروشگاه
      '{shop_name}': 'نام فروشگاه (سربرگ)',
      '{shop_address}': 'آدرس فروشگاه (سربرگ)',
      '{shop_mobile}': 'همراه فروشگاه (سربرگ)',
      '{shop_phone}': 'تلفن فروشگاه (سربرگ)',
      '{shop_ein}': 'شناسه ملی / کد اقتصادی',
    },
    'delivery': {
      '{code}': 'کد سفارش',
      '{customer_name}': 'نام مشتری',
      '{phone}': 'تلفن مشتری',
      '{national_id}': 'شماره / شناسه ملی',
      '{device_model}': 'مدل دستگاه',
      '{serial}': 'شماره سریال / IMEI',
      '{due_datetime}': 'تاریخ و ساعت تحویل',
      // v3.7 — توکن‌های مشترک رسیدها در فرم تحویل کالا
      '{pattern}': 'پترن قفل (رشته اعداد)',
      '{pattern_graphic}': 'پترن قفل (شکل گرافیکی)',
      '{device_code}': 'کد یا رمز دستگاه',
      '{assigned_to}': 'کارمند مسئول (واگذاری)',
      '{final_cost}': 'هزینه قطعی',
      '{paid_total}': 'جمع پرداختی‌ها (بیعانه + پرداخت‌ها)',
      '{balance_due}': 'مانده حساب (بر اساس هزینه قطعی)',
      '{qrcode}': 'کد QR رسید پذیرش',
      '{accessories}': 'لوازم تحویل‌شده',
      // فاز ۵ — سربرگ فروشگاه
      '{shop_name}': 'نام فروشگاه (سربرگ)',
      '{shop_address}': 'آدرس فروشگاه (سربرگ)',
      '{shop_mobile}': 'همراه فروشگاه (سربرگ)',
      '{shop_phone}': 'تلفن فروشگاه (سربرگ)',
      '{shop_ein}': 'شناسه ملی / کد اقتصادی',
    },
    'test_ok': {
      '{code}': 'کد سفارش',
      '{customer_name}': 'نام مشتری',
      '{phone}': 'تلفن مشتری',
      '{national_id}': 'شماره / شناسه ملی',
      '{device_model}': 'مدل دستگاه',
      '{serial}': 'شماره سریال / IMEI',
      // v3.7 — توکن‌های مشترک رسیدها در فرم تست کامل
      '{assigned_to}': 'کارمند مسئول (واگذاری)',
      '{pattern}': 'پترن قفل (رشته اعداد)',
      '{pattern_graphic}': 'پترن قفل (شکل گرافیکی)',
      '{device_code}': 'کد یا رمز دستگاه',
      '{qrcode}': 'کد QR رسید پذیرش',
      '{accessories}': 'لوازم همراه (انتخاب‌شده)',
      // فاز ۵ — سربرگ فروشگاه
      '{shop_name}': 'نام فروشگاه (سربرگ)',
      '{shop_address}': 'آدرس فروشگاه (سربرگ)',
      '{shop_mobile}': 'همراه فروشگاه (سربرگ)',
      '{shop_phone}': 'تلفن فروشگاه (سربرگ)',
      '{shop_ein}': 'شناسه ملی / کد اقتصادی',
    },
    'invoice_pre': {
      // فاز ۵ — توکن‌های سربرگ (invoiceData پر می‌کند — طراح قالب)
      '{shop_name}': 'نام فروشگاه (سربرگ)',
      '{shop_address}': 'آدرس فروشگاه (سربرگ)',
      '{shop_mobile}': 'همراه فروشگاه (سربرگ)',
      '{shop_phone}': 'تلفن فروشگاه (سربرگ)',
      '{shop_ein}': 'شناسه ملی / کد اقتصادی',
      '{invoice_number}': 'شماره سند',
      '{invoice_date}': 'تاریخ صدور',
      '{customer_name}': 'نام مشتری',
      '{phone}': 'تلفن مشتری',
      '{code}': 'کد سفارش',
      '{device_model}': 'مدل دستگاه',
      '{serial}': 'شماره سریال / IMEI',
      // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل کالا در همه قالب‌ها
      '{due_datetime}': 'تاریخ و ساعت تحویل کالا',
      '{total}': 'مبلغ کل',
      '{discount}': 'تخفیف',
      '{net}': 'مبلغ نهایی',
      // v3.7 بند ۱۶ — هزینه قطعی و مانده بر اساس پرداختی‌ها
      '{final_cost}': 'هزینه قطعی',
      '{paid_total}': 'جمع پرداختی‌ها (بیعانه + پرداخت‌ها)',
      '{balance_due}': 'مانده حساب',
    },
    'invoice_final': {
      // فاز ۵ — توکن‌های سربرگ (invoiceData پر می‌کند — طراح قالب)
      '{shop_name}': 'نام فروشگاه (سربرگ)',
      '{shop_address}': 'آدرس فروشگاه (سربرگ)',
      '{shop_mobile}': 'همراه فروشگاه (سربرگ)',
      '{shop_phone}': 'تلفن فروشگاه (سربرگ)',
      '{shop_ein}': 'شناسه ملی / کد اقتصادی',
      '{invoice_number}': 'شماره سند',
      '{invoice_date}': 'تاریخ صدور',
      '{customer_name}': 'نام مشتری',
      '{phone}': 'تلفن مشتری',
      '{code}': 'کد سفارش',
      '{device_model}': 'مدل دستگاه',
      '{serial}': 'شماره سریال / IMEI',
      // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل کالا در همه قالب‌ها
      '{due_datetime}': 'تاریخ و ساعت تحویل کالا',
      '{total}': 'مبلغ کل',
      '{discount}': 'تخفیف',
      '{net}': 'مبلغ نهایی',
      // v3.7 بند ۱۶ — هزینه قطعی و مانده بر اساس پرداختی‌ها
      '{final_cost}': 'هزینه قطعی',
      '{paid_total}': 'جمع پرداختی‌ها (بیعانه + پرداخت‌ها)',
      '{balance_due}': 'مانده حساب',
    },
    // فاز ۱۱ — کاتالوگ فاکتور خرید (با توکن‌های سربرگ)
    'purchase_pre': {
      '{shop_name}': 'نام فروشگاه (سربرگ)',
      '{shop_address}': 'آدرس فروشگاه (سربرگ)',
      '{shop_mobile}': 'همراه فروشگاه (سربرگ)',
      '{shop_phone}': 'تلفن فروشگاه (سربرگ)',
      '{p_number}': 'شماره فاکتور خرید',
      '{p_date}': 'تاریخ خرید',
      // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل کالا
      '{p_datetime}': 'تاریخ و ساعت تحویل کالا',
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
      // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل کالا
      '{p_datetime}': 'تاریخ و ساعت تحویل کالا',
      '{vendor_name}': 'فروشنده',
      '{p_total}': 'مبلغ کل خرید',
      '{p_discount}': 'تخفیف',
      '{p_overhead}': 'هزینه سربار',
      '{p_paid}': 'پرداخت‌شده',
      '{p_remaining}': 'مانده',
      '{p_note}': 'یادداشت',
    },
    // فاز ۵ — کاتالوگ توکن سند برگشت از فروش
    'sales_return': {
      '{shop_name}': 'نام فروشگاه (سربرگ)',
      '{shop_address}': 'آدرس فروشگاه (سربرگ)',
      '{shop_mobile}': 'همراه فروشگاه (سربرگ)',
      '{shop_phone}': 'تلفن فروشگاه (سربرگ)',
      '{r_number}': 'شماره سند برگشت',
      '{r_date}': 'تاریخ برگشت',
      // v3.6.5 (آیتم ۵) — تحویل کالا در برگشت از سفارش مرجع
      '{due_datetime}': 'تاریخ و ساعت تحویل کالا (سفارش مرجع)',
      '{customer_name}': 'نام مشتری',
      '{phone}': 'تلفن مشتری',
      '{invoice_number}': 'شماره فاکتور مرجع',
      '{order_code}': 'کد سفارش مرجع',
      '{reason}': 'دلیل برگشت',
      '{refund_kind}': 'روش بازگشت وجه',
      '{refund_source}': 'مقصد وجه نقدی',
      '{fish_no}': 'شماره فیش',
      '{goods_amount}': 'جمع برگشت کالا',
      '{refund_amount}': 'وجه بازگشتی',
    },
    // فاز ۵ — کاتالوگ توکن سند برگشت از خرید
    'purchase_return': {
      '{shop_name}': 'نام فروشگاه (سربرگ)',
      '{shop_address}': 'آدرس فروشگاه (سربرگ)',
      '{shop_mobile}': 'همراه فروشگاه (سربرگ)',
      '{shop_phone}': 'تلفن فروشگاه (سربرگ)',
      '{r_number}': 'شماره سند برگشت',
      '{r_date}': 'تاریخ برگشت',
      // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل/بازگشت کالا
      '{r_datetime}': 'تاریخ و ساعت تحویل کالا (برگشت)',
      '{vendor_name}': 'فروشنده',
      '{invoice_number}': 'شماره فاکتور خرید مرجع',
      '{reason}': 'دلیل برگشت',
      '{refund_kind}': 'روش بازگشت وجه',
      '{refund_source}': 'مقصد وجه نقدی',
      '{fish_no}': 'شماره فیش',
      '{goods_amount}': 'جمع برگشت کالا',
      '{refund_amount}': 'وجه دریافتی از فروشنده',
    },
  };

  /// برچسب انواع جزء — برای افزودن در طراح (v0.14.3: +lfield/pattern/checklist/workshop_table)
  static const Map<String, String> blockTypeLabels = {
    'text': 'متن تایپی (تعهدات/سربرگ…)',
    'field': 'فیلد برنامه (توکن {…})',
    'lfield': 'فیلد برچسب‌دار (برچسب: مقدار)',
    'pattern': 'پترن قفل (گراف + رشته اعداد)',
    // v3.7 بند ۱۱ — پترن فقط گرافیکی (توکن {pattern_graphic})
    'pattern_graphic': 'پترن قفل (فقط شکل گرافیکی)',
    // v3.7 بند ۱۶ — جدول خدمات و قطعات ثبت‌شده سفارش
    'services_table': 'جدول خدمات و قطعات سفارش',
    'checklist': 'چک‌لیست لوازم همراه',
    'workshop_table': 'جدول عیوب و قطعات (۵ ردیف + جمع به حروف)',
    'items_table': 'جدول اقلام',
    'logo': 'لوگو',
    'stamp': 'مهر فروشگاه',
    'sign_seller': 'امضای فروشنده (تصویر)',
    'sign_customer': 'کادر امضای مشتری',
    'qr': 'کد QR سفارش',
    'totals': 'جمع/تخفیف/خالص',
    // نسخه ۳ — فاز ۲ (بند ۴): سربرگ سه‌خانه‌ای فرم‌های کاغذی
    'lh_top': 'سربرگ بالا (لوگو | نام | تاریخ و شماره فاکتور)',
    'lh_bottom': 'سربرگ پایین (مهر | آدرس و تلفن | QR سند)',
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
    var page = 'a4';
    switch (formKey) {
      case 'intake':
      case 'intake_commitment':
      case 'delivery':
      case 'invoice_pre':
      case 'invoice_final':
        // نسخه ۳ — فاز ۲ (بند ۴): سه فرم پذیرش و پیش‌فاکتور/فاکتور قطعی
        // دقیقاً مطابق «فرم های پذیرش.pdf» روی کاغذ A5
        page = 'a5';
        break;
      case 'test_ok':
        blocks = _defaultTestOk();
        return PrintFormTemplate(formKey: formKey, page: page, blocks: blocks);
      // فاز ۱۱ — قالب پیش‌فرض پیش‌فاکتور/فاکتور خرید
      case 'purchase_pre':
        blocks = _defaultPurchase('پیش‌فاکتور خرید');
        return PrintFormTemplate(formKey: formKey, page: 'a4', blocks: blocks);
      case 'purchase_invoice':
        blocks = _defaultPurchase('فاکتور خرید');
        return PrintFormTemplate(formKey: formKey, page: 'a4', blocks: blocks);
      // فاز ۵ — قالب پیش‌فرض اسناد برگشت (رجیستری ۸×۴ + طراح قالب)
      case 'sales_return':
        blocks = _defaultSalesReturn();
        return PrintFormTemplate(formKey: formKey, page: 'a4', blocks: blocks);
      case 'purchase_return':
        blocks = _defaultPurchaseReturn();
        return PrintFormTemplate(formKey: formKey, page: 'a4', blocks: blocks);
    }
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
      case 'invoice_pre':
        blocks = _defaultSaleInvoice('پیش‌فاکتور');
        break;
      case 'invoice_final':
        blocks = _defaultSaleInvoice('فاکتور فروش (قطعی)', finalInvoice: true);
        break;
      default:
        return null;
    }
    return PrintFormTemplate(formKey: formKey, page: page, blocks: blocks);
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
        // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل کالا
        lb('lfield', label: 'تاریخ و ساعت تحویل کالا', value: '{p_datetime}',
            x: 4, y: 31, w: 92, h: 4, fontSize: 9),
        lb('lfield', label: 'فروشنده', value: '{vendor_name}',
            x: 4, y: 27, w: 92, h: 4),
        // جدول اقلام — ستون نوع: انبار مقصد
        lb('items_table', x: 4, y: 35.5, w: 92, h: 27.5, fontSize: 10)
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

  /// فاز ۵ — قالب پیش‌فرض «برگشت از فروش» — سربرگ + مشخصات + جدول اقلام
  /// برگشتی + دلیل/روش بازگشت وجه + جمع‌ها + امضاها
  static List<PrintBlock> _defaultSalesReturn() => [
        lb('logo', x: 3, y: 2, w: 11, h: 11),
        lb('lfield', label: '', value: '{shop_name}',
            x: 55, y: 3, w: 42, h: 5, bold: true, fontSize: 13),
        lb('lfield', label: '', value: '{shop_address}',
            x: 55, y: 8, w: 42, h: 3.5, fontSize: 8.5),
        lb('lfield', label: '', value: '{shop_mobile}',
            x: 4, y: 8, w: 42, h: 3.5, fontSize: 8.5),
        lb('lfield', label: '', value: '{shop_phone}',
            x: 4, y: 11.5, w: 42, h: 3.5, fontSize: 8.5),
        lb('text', value: 'برگشت از فروش',
            x: 35, y: 16, w: 30, h: 6, bold: true, fontSize: 15),
        lb('lfield', label: 'شماره سند', value: '{r_number}',
            x: 55, y: 23, w: 42, h: 4),
        lb('lfield', label: 'تاریخ', value: '{r_date}',
            x: 4, y: 23, w: 42, h: 4),
        lb('lfield', label: 'مشتری', value: '{customer_name}',
            x: 4, y: 27, w: 48, h: 4),
        lb('lfield', label: 'تلفن', value: '{phone}',
            x: 55, y: 27, w: 42, h: 4),
        lb('lfield', label: 'فاکتور مرجع', value: '{invoice_number}',
            x: 4, y: 31, w: 48, h: 4),
        lb('lfield', label: 'کد سفارش', value: '{order_code}',
            x: 55, y: 31, w: 42, h: 4),
        // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل کالا
        lb('lfield', label: 'تاریخ و ساعت تحویل کالا', value: '{due_datetime}',
            x: 4, y: 34.9, w: 92, h: 3.8, fontSize: 9),
        lb('items_table', x: 4, y: 39.5, w: 92, h: 23, fontSize: 10)
          ..columns = 'desc,qty,price,total'
          ..tableTitle = 'اقلام برگشتی',
        lb('lfield', label: 'دلیل برگشت', value: '{reason}',
            x: 4, y: 64, w: 92, h: 4),
        lb('lfield', label: 'روش بازگشت وجه', value: '{refund_kind}',
            x: 4, y: 68, w: 48, h: 4),
        lb('lfield', label: 'مقصد وجه', value: '{refund_source}',
            x: 55, y: 68, w: 42, h: 4),
        lb('lfield', label: 'شماره فیش', value: '{fish_no}',
            x: 4, y: 72, w: 48, h: 4),
        lb('lfield', label: 'جمع برگشت کالا', value: '{goods_amount}',
            x: 55, y: 76, w: 42, h: 4),
        lb('lfield', label: 'وجه بازگشتی', value: '{refund_amount}',
            x: 55, y: 80, w: 42, h: 4, bold: true),
        // نسخه ۲.۵.۱ — امضای فروشگاه از تصویر ثبت‌شده برنامه چاپ می‌شود (بدون کادر)
        // نسخه ۳.۲.۱ — دو سمت امضا آینه‌ای و هم‌سطر: جعبه امضا (y:۸۶.۵) +
        // برچسب (y:۹۳) برای «فروشگاه» و «مشتری» در یک راستا
        lb('sign_seller', x: 4, y: 86.5, w: 30, h: 6.5),
        lb('text', value: 'امضای فروشگاه',
            x: 4, y: 93, w: 30, h: 3, fontSize: 8.5),
        lb('sign_customer', x: 55, y: 86.5, w: 30, h: 6.5),
        lb('text', value: 'امضای مشتری',
            x: 55, y: 93, w: 30, h: 3, fontSize: 8.5),
      ];

  /// فاز ۵ — قالب پیش‌فرض «برگشت از خرید» — آینه فروشنده
  static List<PrintBlock> _defaultPurchaseReturn() => [
        lb('logo', x: 3, y: 2, w: 11, h: 11),
        lb('lfield', label: '', value: '{shop_name}',
            x: 55, y: 3, w: 42, h: 5, bold: true, fontSize: 13),
        lb('lfield', label: '', value: '{shop_address}',
            x: 55, y: 8, w: 42, h: 3.5, fontSize: 8.5),
        lb('lfield', label: '', value: '{shop_mobile}',
            x: 4, y: 8, w: 42, h: 3.5, fontSize: 8.5),
        lb('lfield', label: '', value: '{shop_phone}',
            x: 4, y: 11.5, w: 42, h: 3.5, fontSize: 8.5),
        lb('text', value: 'برگشت از خرید',
            x: 35, y: 16, w: 30, h: 6, bold: true, fontSize: 15),
        lb('lfield', label: 'شماره سند', value: '{r_number}',
            x: 55, y: 23, w: 42, h: 4),
        lb('lfield', label: 'تاریخ', value: '{r_date}',
            x: 4, y: 23, w: 42, h: 4),
        lb('lfield', label: 'فروشنده', value: '{vendor_name}',
            x: 4, y: 27, w: 92, h: 4),
        lb('lfield', label: 'فاکتور خرید مرجع', value: '{invoice_number}',
            x: 4, y: 31, w: 92, h: 4),
        // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل/بازگشت کالا
        lb('lfield', label: 'تاریخ و ساعت تحویل کالا', value: '{r_datetime}',
            x: 4, y: 34.9, w: 92, h: 3.8, fontSize: 9),
        lb('items_table', x: 4, y: 39.5, w: 92, h: 23, fontSize: 10)
          ..columns = 'desc,qty,price,total'
          ..tableTitle = 'اقلام برگشتی',
        lb('lfield', label: 'دلیل برگشت', value: '{reason}',
            x: 4, y: 64, w: 92, h: 4),
        lb('lfield', label: 'روش بازگشت وجه', value: '{refund_kind}',
            x: 4, y: 68, w: 48, h: 4),
        lb('lfield', label: 'منبع وجه', value: '{refund_source}',
            x: 55, y: 68, w: 42, h: 4),
        lb('lfield', label: 'شماره فیش', value: '{fish_no}',
            x: 4, y: 72, w: 48, h: 4),
        lb('lfield', label: 'جمع برگشت کالا', value: '{goods_amount}',
            x: 55, y: 76, w: 42, h: 4),
        lb('lfield', label: 'وجه دریافتی', value: '{refund_amount}',
            x: 55, y: 80, w: 42, h: 4, bold: true),
        lb('text', value: 'امضای فروشنده: ............................................',
            x: 55, y: 90, w: 42, h: 4.5),
        lb('text', value: 'امضای خریدار: ............................................',
            x: 4, y: 90, w: 42, h: 4.5),
      ];

  /// قالب مؤثر چاپ — قالب سفارشی کاربر در اولویت؛ در نبود آن پیش‌فرض ورد
  static Future<PrintFormTemplate?> resolve(String formKey) async =>
      await load(formKey) ?? defaultTemplate(formKey);

  /// نسخه ۳ — فاز ۲ (بند ۴): بازسازی عیناً فرم ۱ «رسید سپردن دستگاه (فرم کارگاه)»
  /// مطابق صفحه ۱ «فرم های پذیرش.pdf» روی A5 — سربرگ سه‌خانه‌ای + شماره سفارش/
  /// پیش‌فاکتور در خانه تاریخ/شماره + QR سند در پانویس (بند ۱۱)
  /// بند ۱۰: خانه راست امضا = امضای مشتری (هرگز تصویر امضای فروشنده اینجا نمی‌نشیند)
  static List<PrintBlock> _defaultIntake() => [
        lb('lh_top', x: 4, y: 1.5, w: 92, h: 12, fontSize: 9),
        lb('text',
            value: 'رسید سپردن دستگاه (فرم کارگاه)',
            x: 26, y: 14, w: 48, h: 4.5, bold: true, fontSize: 12.5),
        lb('text',
            value: 'شماره سفارش: {code}    |    شماره پیش‌فاکتور: {pre_invoice_number}',
            x: 4, y: 18.8, w: 92, h: 3.6, fontSize: 9.5),
        lb('lfield', label: 'تاریخ ورود', value: '{intake_date}',
            x: 51, y: 23, w: 45, h: 3.5),
        lb('lfield', label: 'تاریخ و ساعت خروج از کارگاه', value: '{due_datetime}',
            x: 4, y: 23, w: 45, h: 3.5, fontSize: 9),
        lb('lfield', label: 'نام مشتری', value: '{customer_name}',
            x: 51, y: 27.5, w: 45, h: 3.5),
        lb('lfield', label: 'تلفن', value: '{phone}',
            x: 4, y: 27.5, w: 45, h: 3.5),
        lb('lfield', label: 'مدل', value: '{device_model}',
            x: 51, y: 32, w: 45, h: 3.5),
        lb('lfield', label: 'شماره سریال', value: '{serial}',
            x: 4, y: 32, w: 45, h: 3.5),
        lb('text', value: 'تعمیر کار: ......................................',
            x: 51, y: 36.5, w: 45, h: 3.5),
        lb('text', value: 'کد یا رمز :  ......................................',
            x: 4, y: 36.5, w: 45, h: 3.5),
        lb('text', value: 'پترن قفل دستگاه پذیرش شده',
            x: 30, y: 40.8, w: 40, h: 3.4, fontSize: 9),
        lb('pattern', x: 38, y: 44.2, w: 24, h: 14, fontSize: 9),
        lb('lfield', label: 'عیب دستگاه', value: '{defect}',
            x: 4, y: 59.5, w: 92, h: 4.4),
        lb('lfield', label: 'وضعیت ظاهری دستگاه', value: '{device_state}',
            x: 4, y: 64.4, w: 92, h: 4),
        lb('workshop_table', x: 4, y: 69, w: 92, h: 15.5, fontSize: 8.5),
        // بند ۱۰ — خانه امضای مشتری جدا از امضای تعمیرکار/انبار
        // نسخه ۳.۲.۱ — سطر امضاها هم‌تراز: برچسب مشتری و خطوط تعمیرکار/انبار
        // روی یک سطر (y:۹۲) — نشانه‌گذاری امضا بالای برچسب‌ها
        lb('sign_customer', x: 64, y: 85.5, w: 28, h: 6.5),
        lb('text', value: 'امضای مشتری', x: 64, y: 92, w: 28, h: 2.8,
            fontSize: 8.5),
        lb('text', value: 'امضای تعمیرکار: ....................',
            x: 34, y: 92, w: 28, h: 2.8, fontSize: 8.5),
        lb('text', value: 'امضای انبار: ....................',
            x: 4, y: 92, w: 28, h: 2.8, fontSize: 8.5),
        lb('lh_bottom', x: 4, y: 93.4, w: 92, h: 6.2, fontSize: 8.5),
      ];

  /// نسخه ۳ — فاز ۲ (بند ۴): بازسازی عیناً فرم ۲ «رسید تعهد سفارش تعمیرات گوشی»
  /// مطابق صفحه ۲ «فرم های پذیرش.pdf» روی A5
  static List<PrintBlock> _defaultCommitment() => [
        lb('lh_top', x: 4, y: 1.5, w: 92, h: 12, fontSize: 9),
        lb('text',
            value: 'رسید تعهد سفارش تعمیرات گوشی',
            x: 26, y: 14, w: 48, h: 4.5, bold: true, fontSize: 12.5),
        lb('text',
            value: 'شماره سفارش: {code}    |    شماره پیش‌فاکتور: {pre_invoice_number}',
            x: 4, y: 18.8, w: 92, h: 3.6, fontSize: 9.5),
        lb('lfield', label: 'تاریخ ثبت سفارش', value: '{intake_date}',
            x: 51, y: 23, w: 45, h: 3.5),
        lb('lfield', label: 'تاریخ و ساعت تقریبی تحویل', value: '{due_datetime}',
            x: 4, y: 23, w: 45, h: 3.5, fontSize: 9),
        lb('lfield', label: 'نام مشتری', value: '{customer_name}',
            x: 51, y: 27.5, w: 45, h: 3.5),
        lb('lfield', label: 'تلفن', value: '{phone}',
            x: 4, y: 27.5, w: 45, h: 3.5),
        lb('lfield', label: 'مدل دستگاه', value: '{device_model}',
            x: 51, y: 32, w: 45, h: 3.5),
        lb('lfield', label: 'شماره سریال', value: '{serial}',
            x: 4, y: 32, w: 45, h: 3.5),
        lb('lfield', label: 'عیب دستگاه', value: '{defect}',
            x: 51, y: 36.5, w: 45, h: 4.2),
        lb('lfield', label: 'هزینه احتمالی', value: '{estimate}',
            x: 4, y: 36.5, w: 45, h: 3.5),
        lb('lfield', label: 'بیعانه', value: '{deposit}',
            x: 4, y: 40.5, w: 45, h: 3.5),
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
            // نسخه ۳.۲.۱ — فونت ۸ و ارتفاع ۲۱٪ تا متن «توجه» با چک‌لیست
            // اقلام همراه تداخل نکند (رفتگِ متن به بلوک پایینی رفع شد)
            x: 4, y: 44.5, w: 92, h: 21, fontSize: 8),
        // نسخه ۳.۲.۱ — چک‌لیست کمی پایین‌تر تا از متن توجه فاصله امن داشته باشد
        lb('checklist', x: 8, y: 65.8, w: 84, h: 4.5, fontSize: 9),
        lb('text',
            value: 'اینجانب {customer_name} با کدملی/شناسه : {national_id} '
                'تمام موارد فوق را با دقت مطالعه نموده و می\u200cپذیرم.',
            x: 4, y: 70, w: 92, h: 7, fontSize: 10),
        lb('sign_customer', x: 66, y: 78, w: 26, h: 6.5),
        lb('text', value: 'امضاء مشتری :', x: 66, y: 85, w: 26, h: 3.2,
            fontSize: 10),
        lb('text', value: 'نام و امضاء تحویل گیرنده:',
            x: 8, y: 85, w: 40, h: 3.4, fontSize: 10),
        lb('lh_bottom', x: 4, y: 93.4, w: 92, h: 6.2, fontSize: 8.5),
      ];

  /// نسخه ۳ — فاز ۲ (بند ۴): بازسازی عیناً فرم ۳ «رسید تحویل گوشی»
  /// مطابق صفحه ۳ «فرم های پذیرش.pdf» روی A5 — اقلام تحویلی خودکار +
  /// اقرار تحویل + اقرار تست، هر کدام با امضای مشتری جدا (بند ۱۰)
  static List<PrintBlock> _defaultDelivery() => [
        lb('lh_top', x: 4, y: 1.5, w: 92, h: 12, fontSize: 9),
        lb('text',
            value: 'رسید تحویل گوشی',
            x: 26, y: 14, w: 48, h: 4.5, bold: true, fontSize: 12.5),
        lb('text',
            value: 'شماره سفارش: {code}    |    شماره پیش‌فاکتور: {pre_invoice_number}',
            x: 4, y: 18.8, w: 92, h: 3.6, fontSize: 9.5),
        lb('text', value: 'اقلام تحویل شده به مشتری:',
            x: 4, y: 23.5, w: 60, h: 4, bold: true, fontSize: 11),
        // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل کالا در فرم تحویل
        lb('lfield', label: 'تاریخ و ساعت تحویل کالا', value: '{due_datetime}',
            x: 4, y: 28.1, w: 92, h: 3.4, fontSize: 9),
        lb('checklist', x: 8, y: 31.9, w: 84, h: 4.5, fontSize: 9),
        lb('text',
            value: 'اینجانب آقای / خانم {customer_name} به شماره / شناسه ملی '
                '{national_id} در صورت بروز هرگونه مشکل و خاموش شدن گوشی خود '
                'نسبت به این فروشگاه هیچگونه ادعایی ندارم .',
            x: 4, y: 36.8, w: 92, h: 9, fontSize: 10.5),
        lb('sign_customer', x: 66, y: 46.8, w: 26, h: 6.5),
        lb('text', value: 'امضای مشتری', x: 66, y: 53.8, w: 26, h: 3,
            fontSize: 9.5),
        lb('text',
            value: 'اینجانب آقای / خانم {customer_name} به شماره / شناسه ملی '
                '{national_id} کلیه قسمت های گوشی خود را تست کرده ام و نسبت به '
                'این فروشگاه هیچگونه ادعایی ندارم .',
            x: 4, y: 58, w: 92, h: 9, fontSize: 10.5),
        lb('sign_customer', x: 66, y: 68, w: 26, h: 6.5),
        lb('text', value: 'امضای مشتری', x: 66, y: 75, w: 26, h: 3,
            fontSize: 9.5),
        lb('lh_bottom', x: 4, y: 93.4, w: 92, h: 6.2, fontSize: 8.5),
      ];

  /// نسخه ۳ — فاز ۲ (بند ۴): قالب پیش‌فرض پیش‌فاکتور و فاکتور قطعی فروش
  /// روی A5 — شامل موارد استاندارد فاکتور: شماره یکتا، تاریخ، مشخصات کامل
  /// فروشنده (سربرگ + شناسه ملی/کد اقتصادی) و خریدار (کد ملی)، جدول اقلام با
  /// تعداد/مبلغ واحد/جمع، جمع کل، تخفیف، مالیات بر ارزش افزوده (اختیاری)،
  /// پرداخت‌شده و مانده، توضیحات و امضاها
  static List<PrintBlock> _defaultSaleInvoice(String title,
      {bool finalInvoice = false}) => [
        lb('lh_top', x: 4, y: 1.5, w: 92, h: 12, fontSize: 9),
        lb('text', value: title,
            x: 26, y: 14, w: 48, h: 4.5, bold: true, fontSize: 12.5),
        lb('text',
            value: 'شماره سند: {invoice_number}    |    تاریخ: {invoice_date}    |    شماره سفارش: {code}',
            x: 4, y: 18.8, w: 92, h: 3.6, fontSize: 9.5),
        lb('lfield', label: 'مشتری', value: '{customer_name}',
            x: 51, y: 23.2, w: 45, h: 3.4),
        lb('lfield', label: 'تلفن', value: '{phone}',
            x: 4, y: 23.2, w: 45, h: 3.4),
        if (finalInvoice) ...[
          lb('lfield', label: 'کد ملی خریدار', value: '{national_id}',
              x: 51, y: 27, w: 45, h: 3.4),
          lb('lfield', label: 'شناسه ملی / کد اقتصادی فروشنده', value: '{shop_ein}',
              x: 4, y: 27, w: 45, h: 3.4),
        ],
        lb('lfield', label: 'مدل دستگاه', value: '{device_model}',
            x: 51, y: 30.9, w: 45, h: 3.4),
        lb('lfield', label: 'شماره سریال', value: '{serial}',
            x: 4, y: 30.9, w: 45, h: 3.4),
        // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل کالا در فاکتور فروش
        lb('lfield', label: 'تاریخ و ساعت تحویل کالا', value: '{due_datetime}',
            x: 4, y: 34.4, w: 92, h: 3.4, fontSize: 8.5),
        lb('items_table', x: 4, y: 38.5, w: 92, h: 24, fontSize: 8.5)
          ..columns = 'desc,qty,price,total'
          ..tableTitle = 'اقلام',
        lb('totals', x: 4, y: 63.5, w: 58, h: finalInvoice ? 15 : 10.5,
            fontSize: 9.5),
        lb('lfield', label: 'توضیحات', value: '{note}',
            x: 4, y: finalInvoice ? 79.5 : 75, w: 92, h: 3.8, fontSize: 9),
        lb('sign_customer', x: 66, y: finalInvoice ? 84 : 80, w: 26, h: 6),
        lb('text', value: 'امضای مشتری', x: 66, y: finalInvoice ? 90.2 : 86.2,
            w: 26, h: 2.8, fontSize: 8.5),
        // نسخه ۳.۲.۱ — امضای فروشگاه هم‌سطر برچسب امضای مشتری (یک راستا)
        lb('text', value: 'امضای فروشگاه: ....................',
            x: 8, y: finalInvoice ? 90.2 : 86.2, w: 30, h: 2.8, fontSize: 8.5),
        lb('lh_bottom', x: 4, y: 93.4, w: 92, h: 6.2, fontSize: 8.5),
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

  /// نسخه ۳ — فاز ۲ (بند ۱۱): داده QR سند — دقیقاً شماره سفارش + شماره
  /// پیش‌فاکتور (+ شماره فاکتور قطعی اگر موجود) — قالب JSH-DOC|RCP:…|PRE:…|INV:…
  static String _docQrData(Map<String, String> data) {
    final parts = <String>[];
    final code = data['{code}'] ?? '';
    final inv = data['{invoice_number}'] ?? '';
    final pre = (data['{pre_invoice_number}'] ?? '').isNotEmpty
        ? data['{pre_invoice_number}']!
        : inv;
    if (code.isNotEmpty) parts.add('RCP:$code');
    if (pre.isNotEmpty) parts.add('PRE:$pre');
    if (inv.isNotEmpty && inv != pre) parts.add('INV:$inv');
    return parts.isEmpty ? '' : 'JSH-DOC|${parts.join('|')}';
  }

  /// v3.7 بند ۱۰ — محتوای QR فرم‌های پذیرش: خط اول شماره رسید پذیرش با اینتر
  /// (قابل استفاده به‌عنوان بارکد در اسکن اول) سپس: تاریخ پذیرش، تاریخ تحویل،
  /// نام کالای پذیرش‌شده، عیب کالا، شماره سریال، نام مشتری، نام فروشنده (فروشگاه).
  /// فقط برای فرم‌های خانواده پذیرش داده می‌شود (حضور {intake_date})؛ خروجی
  /// خالی یعنی این سند از خانواده پذیرش نیست → موتورهای دیگر JSH-DOC می‌سازند.
  static String intakeQrData(Map<String, String> data) {
    final code = (data['{code}'] ?? '').trim();
    if (code.isEmpty || (data['{intake_date}'] ?? '').trim().isEmpty) {
      return '';
    }
    return [
      code,
      (data['{intake_date}'] ?? '').trim(),
      (data['{due_datetime}'] ?? data['{due_date}'] ?? '').trim(),
      (data['{device_model}'] ?? '').trim(),
      (data['{defect}'] ?? '').trim(),
      (data['{serial}'] ?? '').trim(),
      (data['{customer_name}'] ?? '').trim(),
      (data['{shop_name}'] ?? '').trim(),
    ].join('\n');
  }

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
  /// UX-103 (v3.6.1) — یک‌دست‌سازی ارقام در چاپ: مقدار توکنی که فقط رقم و
  /// جداکننده است با رقم فارسی نمایش می‌یابد؛ کدهای حرف‌دار (کد سفارش،
  /// سریال دستگاه و شماره‌های ترکیبی) به‌شکل فنی لاتین می‌مانند. داده خام
  /// دست‌نخورده می‌ماند — QR/بارکد هر دو موتور از همان data خام می‌خواند.
  static String _displayValue(String v) {
    if (v.isEmpty || RegExp(r'[A-Za-z]').hasMatch(v)) return v;
    return toPersianDigits(v);
  }

  static String _interpolate(String s, Map<String, String> data) {
    if (!s.contains('{')) return s;
    var out = s;
    for (final e in data.entries) {
      out = out.replaceAll(e.key, _displayValue(e.value));
    }
    return out;
  }

  /// نسخه ۴ — فاز ۴: نسخه عمومی جای‌گذاری توکن‌ها برای موتورهای دیگر
  /// (رندر حرارتی قالب‌ها و سرویس‌های چاپ برگشت‌ها) — بدون تغییر رفتار
  /// موتور فعلی A4/A5.
  static String interpolate(String s, Map<String, String> data) =>
      _interpolate(s, data);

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
    Uint8List? patternGraphicBytes,
  }) async {
    await PdfService.ensureFonts();
    // v3.7 بند ۱۲ — پترن ثبت‌نشده در همه مسیرهای رندر با عبارت «پترن ندارد»
    // چاپ می‌شود (نه «ثبت نشده» و نه خالی) — از این‌جا به بعد داده مؤثر است.
    data = Map<String, String>.of(data)
      ..addAll((data['{pattern}'] ?? '').trim().isEmpty
          ? const {'{pattern}': 'پترن ندارد'}
          : const {});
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
    // نسخه ۲.۵.۱ — مختصات بلوک‌ها نسبت به «ناحیه محتوا» (کاغذ − حاشیه‌ها)
    // تا حاشیه سفید دورتادور همیشه حفظ شود و هیچ بلوکی (به‌ویژه پانویس مهر/امضا)
    // زیر حاشیه نرود و در چاپ بریده نشود (بند چاپ صاحب برنامه)
    final contentW = pageFormat.width - (m[2] + m[3]);
    final contentH = pageFormat.height - (m[0] + m[1]);

    pw.Widget imageFor(PrintBlock b) {
      final pw.MemoryImage? img = switch (b.type) {
        'logo' => logoImg,
        'stamp' => stampImg,
        'sign_seller' => sellerImg,
        _ => null,
      };
      // نسخه ۲.۵.۱ — تصویر ثبت‌نشده در خروجی چاپی «فضای خالی» می‌ماند؛
      // نه متن راهنما و نه کادر (قانون طلایی: هیچ محتوای استاتیک در چاپ)
      if (img == null) return pw.SizedBox();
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
          // نسخه ۲.۵.۱ — امضای ثبت‌شده مشتری بی‌کادر چاپ می‌شود؛ در نبودِ
          // تصویر، فضای خالی برای امضای دست‌نویس می‌ماند (هیچ خط‌کشی در چاپ)
          return custImg != null
              ? pw.Image(custImg, fit: pw.BoxFit.contain)
              : pw.SizedBox();
        case 'qr':
          // v3.7 بند ۱۰ — QR فرم‌های پذیرش: خط اول شماره رسید پذیرش با اینتر
          // (قابل استفاده به‌عنوان بارکد در اسکن اول) سپس تاریخ پذیرش/تحویل،
          // نام کالا، عیب، سریال، مشتری و فروشنده. سایر اسناد: JSH-DOC (قانون ۱۸)
          final intakeQr = intakeQrData(data);
          final qrData = intakeQr.isNotEmpty
              ? intakeQr
              : (_docQrData(data) != ''
                  ? _docQrData(data)
                  : (data['{code}'] ?? ''));
          if (qrData.isEmpty) return pw.SizedBox();
          return pw.BarcodeWidget(
            barcode: pw.Barcode.qrCode(),
            data: qrData,
            color: PdfColors.black,
          );
        case 'text':
          // v0.14.3 — متن تایپی هم از توکن‌های {…} پشتیبانی می‌کند (اقرارنامه‌های فرم‌های ورد)
          // نسخه ۲.۵.۱ — پاراگراف چندخطی با چینش راست → جاستیفای تا لبه‌ها
          // (بند صاحب برنامه: نوشتارها جاستیفای و شرینک‌توفیت باشند)
          final interpolated = _interpolate(b.value, data);
          final isMultiline = interpolated.contains('\n') || interpolated.length > 80;
          final effectiveAlign = (align == pw.TextAlign.right && isMultiline)
              ? pw.TextAlign.justify
              : align;
          return interpolated.contains('✓')
              ? mixedSymbolText(interpolated,
                  pw.TextStyle(
                      font: font, fontSize: size, lineSpacing: size * 0.6))
              : pw.Text(interpolated,
                  textAlign: effectiveAlign,
                  style: pw.TextStyle(
                      font: font, fontSize: size, lineSpacing: size * 0.6));
        case 'field':
          // v3.7 بند ۹ — توکن {qrcode} در قالب: رندر تصویر QR با محتوای کامل
          if (b.value == '{qrcode}') {
            final qd = intakeQrData(data).isNotEmpty
                ? intakeQrData(data)
                : (_docQrData(data) != ''
                    ? _docQrData(data)
                    : (data['{code}'] ?? ''));
            if (qd.isEmpty) return pw.SizedBox();
            return pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(), data: qd, color: PdfColors.black);
          }
          final resolved = data[b.value] ?? '';
          // نسخه ۲.۵.۱ — شرینک‌توفیت: متن طولانی به‌جای بریده‌شدن، کوچک می‌شود
          if (resolved.isEmpty) return pw.SizedBox();
          return pw.FittedBox(
            fit: pw.BoxFit.scaleDown,
            alignment: align == pw.TextAlign.center
                ? pw.Alignment.center
                : align == pw.TextAlign.left
                    ? pw.Alignment.centerLeft
                    : pw.Alignment.centerRight,
            child: pw.Text(resolved,
                style: pw.TextStyle(font: font, fontSize: size)),
          );
        case 'lfield':
          // v0.14.3 — فیلد برچسب‌دار: «برچسب: مقدار» مطابق سطرهای فایل ورد
          // نسخه ۲.۵.۱ — برچسب خالی → فقط مقدار (بدون دونقطه)
          // نسخه ۲.۵.۱ — شرینک‌توفیت تک‌خطی
          final lfieldText = b.label.isEmpty
              ? _interpolate(data[b.value] ?? '', data)
              : '${b.label}: ${_interpolate(data[b.value] ?? '', data)}';
          if (lfieldText.trim().isEmpty || lfieldText.trim() == ':') {
            return pw.SizedBox();
          }
          return pw.FittedBox(
            fit: pw.BoxFit.scaleDown,
            alignment: align == pw.TextAlign.center
                ? pw.Alignment.center
                : align == pw.TextAlign.left
                    ? pw.Alignment.centerLeft
                    : pw.Alignment.centerRight,
            child: pw.Text(lfieldText,
                style: pw.TextStyle(font: font, fontSize: size)),
          );
        case 'pattern':
          // v0.14.3 — پترن قفل: هم به صورت گراف (شبکه ۳×۳ با ترتیب مسیر)
          // و هم به صورت رشته‌ای از اعداد — مطابق فایل ورد
          // v3.7 بند ۱۲ — گوشیِ بدون پترن: فقط عبارت «پترن ندارد» چاپ می‌شود
          final raw = data['{pattern}'] ?? '';
          final patternValid =
              RegExp(r'^\d{1,2}(-\d{1,2})*$').hasMatch(raw.trim());
          if (!patternValid) {
            return pw.Center(
              child: pw.Text('پترن ندارد',
                  textAlign: pw.TextAlign.center,
                  style:
                      pw.TextStyle(font: PdfService.boldFont, fontSize: size)),
            );
          }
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
        case 'pattern_graphic':
          // v3.7 بند ۱۱ — پترن فقط گرافیکی: اولویت با PNG ذخیره‌شده هنگام
          // پذیرش؛ در نبود آن شبکه ۳×۳ برداری به ترتیب مسیر رسم می‌شود
          if (patternGraphicBytes != null && patternGraphicBytes.isNotEmpty) {
            try {
              return pw.Center(
                  child: pw.Image(pw.MemoryImage(patternGraphicBytes),
                      fit: pw.BoxFit.contain));
            } catch (_) {}
          }
          final orderG = (data['{pattern}'] ?? '')
              .split('-')
              .map((e) => int.tryParse(e.trim()) ?? 0)
              .where((e) => e >= 1 && e <= 9)
              .toList();
          if (orderG.isEmpty) {
            return pw.Center(
                child: pw.Text('پترن ندارد',
                    textAlign: pw.TextAlign.center,
                    style:
                        pw.TextStyle(font: PdfService.boldFont, fontSize: size)));
          }
          String labelG(int n) => orderG.contains(n)
              ? toPersianDigits('${orderG.indexOf(n) + 1}')
              : '•';
          return pw.Center(
            child: pw.SizedBox(
              width: size * 6,
              child: pw.Table(
                border:
                    pw.TableBorder.all(color: PdfColors.grey500, width: 0.6),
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
                                      ? PdfService.boldFont
                                      : PdfService.regularFont,
                                  fontSize: size,
                                  color: orderG.contains(r * 3 + c + 1)
                                      ? PdfColors.blue800
                                      : PdfColors.grey600)),
                        ),
                    ]),
                ],
              ),
            ),
          );
        case 'checklist':
          // v0.14.3 — چک‌لیست لوازم همراه: اقلام فروشگاه + تیک خودکار انتخاب‌شده‌ها
          // v3.7 بند ۱۵ — فقط اقلام انتخاب‌شده چاپ می‌شوند نه کل فهرست؛
          // اقلام افزوده از تنظیمات هم اگر انتخاب شده باشند چاپ می‌شوند.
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
          final chosen = allAcc.where((a) => selAcc.contains(a)).toList();
          if (chosen.isEmpty) return pw.SizedBox();
          return pw.Wrap(
            spacing: size * 1.6,
            runSpacing: 4,
            // نسخه ۳.۲.۱ — اقلام همراه وسط‌چین (سطر و چندسطر) و هر آیتم
            // از وسط خط هم‌تراز (چک‌باکس و متن روی یک خط میانی)
            alignment: pw.WrapAlignment.center,
            runAlignment: pw.WrapAlignment.center,
            crossAxisAlignment: pw.WrapCrossAlignment.center,
            children: [
              for (final a in chosen)
                pw.Row(
                    mainAxisSize: pw.MainAxisSize.min,
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                  pw.Container(
                    width: size * 0.95,
                    height: size * 0.95,
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(
                          color: PdfColors.grey600, width: 0.8),
                    ),
                      alignment: pw.Alignment.center,
                      child: pw.Text('✓',
                          style: pw.TextStyle(
                              font: PdfService.symbolFont,
                              fontSize: size * 0.85,
                              color: PdfColors.black)),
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
        case 'lh_top':
          // نسخه ۳ — فاز ۲ (بند ۴): سربرگ سه‌خانه‌ای مطابق «فرم های پذیرش.pdf»
          // راست: محل لوگو | وسط: محل نام شرکت | چپ: محل تاریخ و شماره فاکتور
          // + خط «بنام خدا» بالای آن — با داده واقعی فروشگاه اگر ثبت شده باشد
          final shopName = data['{shop_name}'] ?? '';
          // نسخه ۲.۵.۱ — هیچ کادر راهنما در خروجی چاپی رسم نمی‌شود؛ خانه‌های
          // بی‌داده فضای خالی می‌مانند (قانون طلایی: چاپ فقط از داده واقعی)
          pw.Widget lhBox(pw.Widget child,
              {pw.Alignment al = pw.Alignment.center}) => pw.Container(
              alignment: al,
              padding: const pw.EdgeInsets.all(2),
              child: child);
          final dateBoxLines = <pw.Widget>[
            if ((data['{intake_date}'] ?? '').isNotEmpty)
              pw.Text('تاریخ: ${data['{intake_date}']}',
                  style: pw.TextStyle(
                      font: PdfService.regularFont, fontSize: size - 1)),
            if ((data['{code}'] ?? '').isNotEmpty)
              pw.Text('شماره سفارش: ${data['{code}']}',
                  style: pw.TextStyle(
                      font: PdfService.regularFont, fontSize: size - 1)),
            if ((data['{invoice_number}'] ?? '').isNotEmpty)
              pw.Text('شماره سند: ${data['{invoice_number}']}',
                  style: pw.TextStyle(
                      font: PdfService.regularFont, fontSize: size - 1))
            else if ((data['{pre_invoice_number}'] ?? '').isNotEmpty)
              pw.Text('شماره پیش‌فاکتور: ${data['{pre_invoice_number}']}',
                  style: pw.TextStyle(
                      font: PdfService.regularFont, fontSize: size - 1)),
          ];
          return pw.Column(mainAxisSize: pw.MainAxisSize.min, children: [
            // خط «بنام خدا» — با Container وسط‌چین (Center در Column بی‌کران
            // همه ارتفاع را می‌بلعد و خانه‌ها را بیرون می‌برد)
            pw.Container(
              alignment: pw.Alignment.center,
              child: pw.Text('بنام خدا',
                  style: pw.TextStyle(
                      font: PdfService.boldFont, fontSize: size - 0.5)),
            ),
            pw.SizedBox(height: 3),
            // نسخه ۳ — فاز ۲: ارتفاع قطعی ردیف سربرگ — نسخه ۲.۵.۱ نسبت به ناحیه محتوا
            pw.SizedBox(
                height: (b.h / 100 * contentH) - (size + 11),
                child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
              pw.Expanded(
                child: lhBox(logoImg != null
                    ? pw.Image(logoImg, fit: pw.BoxFit.contain)
                    : pw.SizedBox()),
              ),
              pw.SizedBox(width: 4),
              pw.Expanded(
                child: lhBox(shopName.isNotEmpty
                    ? pw.Text(shopName,
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(
                            font: PdfService.boldFont, fontSize: size + 1))
                    : pw.SizedBox()),
              ),
              pw.SizedBox(width: 4),
              pw.Expanded(
                child: lhBox(
                  pw.Column(
                      mainAxisAlignment: pw.MainAxisAlignment.center,
                      children: dateBoxLines),
                  al: pw.Alignment.center,
                ),
              ),
            ])),
          ]);
        case 'lh_bottom':
          // نسخه ۳ — فاز ۲ (بند ۴ و ۱۱): پانویس سه‌خانه‌ای — راست: مهر شرکت |
          // وسط: آدرس و شماره تلفن | چپ: محل QR سند (شامل شماره سفارش/پیش‌فاکتور)
          final shopAddr2 = data['{shop_address}'] ?? '';
          final shopPhone2 = data['{shop_phone}'] ?? '';
          final shopMobile2 = data['{shop_mobile}'] ?? '';
          final qrContent = _docQrData(data);
          pw.Widget lhBox2(pw.Widget child) => pw.Container(
              alignment: pw.Alignment.center,
              padding: const pw.EdgeInsets.all(2),
              child: child);
          return pw.SizedBox(
              height: b.h / 100 * contentH,
              child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
            // نسخه ۲.۵.۱ — مهر فروشگاه با داده واقعی و بدون کادر چاپ می‌شود
            pw.Expanded(
              child: lhBox2(stampImg != null
                  ? pw.Image(stampImg, fit: pw.BoxFit.contain)
                  : pw.SizedBox()),
            ),
            pw.SizedBox(width: 4),
            pw.Expanded(
              child: lhBox2(pw.Column(
                  mainAxisAlignment: pw.MainAxisAlignment.center,
                  children: [
                    if (shopAddr2.isNotEmpty)
                      pw.Text('آدرس و شماره تلفن',
                          textAlign: pw.TextAlign.center,
                          style: pw.TextStyle(
                              font: PdfService.boldFont,
                              fontSize: size - 1.5,
                              color: PdfColors.black)),
                    if (shopAddr2.isNotEmpty)
                      pw.Text(shopAddr2,
                          textAlign: pw.TextAlign.center,
                          style: pw.TextStyle(
                              font: PdfService.regularFont,
                              fontSize: size - 2)),
                    if (shopPhone2.isNotEmpty || shopMobile2.isNotEmpty)
                      pw.Text(
                          'تلفن: ${toPersianDigits(shopPhone2)}'
                          '${shopMobile2.isNotEmpty ? ' — همراه: ${toPersianDigits(shopMobile2)}' : ''}',
                          textAlign: pw.TextAlign.center,
                          style: pw.TextStyle(
                              font: PdfService.regularFont,
                              fontSize: size - 2)),
                  ])),
            ),
            pw.SizedBox(width: 4),
            pw.Expanded(
              child: lhBox2(qrContent.isNotEmpty
                  ? pw.BarcodeWidget(
                      barcode: pw.Barcode.qrCode(),
                      data: qrContent,
                      color: PdfColors.black)
                  : pw.SizedBox()),
            ),
          ]));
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
          // نسخه ۳ — فاز ۲ (بند ۴): موارد استاندارد فاکتور قطعی — مالیات،
          // پرداخت‌شده و مانده وقتی داده دارند نمایش داده می‌شوند
          if ((data['{tax}'] ?? '').isNotEmpty) {
            lines.add(line('مالیات بر ارزش افزوده', data['{tax}']!));
          }
          if ((data['{net}'] ?? '').isNotEmpty) {
            lines.add(line('مبلغ نهایی', data['{net}']!));
          }
          if ((data['{paid}'] ?? '').isNotEmpty) {
            lines.add(line('پرداخت‌شده', data['{paid}']!));
          }
          if ((data['{remaining}'] ?? '').isNotEmpty) {
            lines.add(line('مانده', data['{remaining}']!));
          }
          return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: lines);
        case 'items_table':
        case 'services_table':
          // v3.7 بند ۱۶ — نام مستعار: جدول خدمات و قطعات سفارش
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

    // UX-102 (v3.6.1) — چندصفحه‌ای: بلوک‌هایی که y از ۱۰۰٪ فراتر رفته به
    // صفحه بعد می‌روند (قبلاً clamp می‌شد و محتوا بی‌صدا حذف می‌شد). قالب‌های
    // تک‌صفحه‌ای موجود دقیقاً همان خروجی قبلی را دارند.
    final pageBands = <List<pw.Widget>>[
      <pw.Widget>[]
    ];
    for (final b in t.blocks) {
      final pageIdx = (b.y / 100).floor().clamp(0, 1 << 30);
      while (pageBands.length <= pageIdx) {
        pageBands.add(<pw.Widget>[]);
      }
      final bandTop = b.y - pageIdx * 100;
      // کلیپ به ناحیه محتوا — x هرگز از حاشیه‌ها بیرون نمی‌زند
      final left = (b.x / 100 * contentW).clamp(0.0, contentW);
      final top = (bandTop / 100 * contentH).clamp(0.0, contentH);
      final w = (b.w / 100 * contentW).clamp(0.0, contentW - left);
      final h = (b.h / 100 * contentH).clamp(0.0, contentH - top);
      pageBands[pageIdx].add(pw.Positioned(
        left: left,
        top: top,
        child: pw.SizedBox(
          width: w,
          height: h,
          child: boxFor(b),
        ),
      ));
    }

    // نسخه ۳ — فاز ۲ (بند ۳ گزارش کاربر): ریشه حروف جدا/چپ‌به‌راست —
    // صفحه قالب بدون textDirection بود؛ موتور pdf همه متن‌ها را LTR می‌چید.
    // با Directionality سراسری RTL، همه Text/Row/Alignment زیرمجموعه درست می‌شوند.
    for (final band in pageBands) {
      doc.addPage(pw.Page(
        textDirection: pw.TextDirection.rtl,
        pageFormat: pageFormat,
        margin: pw.EdgeInsets.fromLTRB(m[2], m[0], m[3], m[1]),
        build: (ctx) => pw.Stack(children: band),
      ));
    }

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
    // نسخه ۳ — فاز ۲ (بند ۱۱): شماره پیش‌فاکتور تولیدشده در ثبت پذیرش
    String preNumber = '';
    try {
      final inv = (await InvoiceRepo.allByTicketMap())[ticket.id];
      if (inv != null && '${inv['number'] ?? ''}'.isNotEmpty) {
        preNumber = '${inv['number']}';
      }
    } catch (_) {}
    // نسخه ۳ — فاز ۲ (بند ۴): جاهای خالی سربرگ از اطلاعات فروشگاه پر می‌شود
    final shopMap = await ShopSettingsService.applyLetterhead(shop);
    final ein = await SettingsRepo.get('shop_ein', '');
    // v3.7 بند ۷ — نام کارمند مسئول واگذاری (کاربری که پذیرش به او سپرده شده)
    String assignedName = '';
    if (ticket.assignedTo != null) {
      try {
        assignedName = await UserRepo.displayNameOf(ticket.assignedTo!);
      } catch (_) {}
    }
    // v3.7 بند ۱۶ — هزینه قطعی از خدمات/قطعات ثبت‌شده سفارش
    // (تخفیف کسر، خسارت اضافه، خدمات/قطعات جمع)
    int finalCost = 0;
    if (ticket.id != null) {
      try {
        for (final it in await TicketItemRepo.byTicket(ticket.id!)) {
          if (it.type == 'discount') {
            finalCost -= (it.qty * it.price).abs();
          } else if (it.type == 'damage') {
            finalCost += (it.qty * it.price).abs();
          } else {
            finalCost += it.qty * it.price;
          }
        }
      } catch (_) {}
    }
    // v3.7 بند ۱۶ — جمع همه پرداختی‌ها (بیعانه + پرداخت‌های بعدی مشتری)
    int paidTotal = 0;
    if (ticket.id != null) {
      try {
        for (final pay in await PaymentRepo.byTicket(ticket.id!)) {
          paidTotal += pay.amount;
        }
      } catch (_) {}
    }
    final balanceDue = (finalCost - paidTotal).clamp(0, 1 << 62);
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
      // v3.7 بند ۸ — مانده برآورد اولیه پس از کسر بیعانه
      '{estimate_remaining}': ticket.estimateAmount > 0
          ? moneyToman(
              (ticket.estimateAmount - ticket.depositAmount).clamp(0, 1 << 62))
          : '—',
      '{pattern}': ticket.lockPattern,
      // v3.7 بند ۱۱/۱۳ — رشته پترن + کد/رمز با پیام صریح نبود
      '{device_code}': ticket.devicePassword.trim().isEmpty
          ? 'کد/رمز ندارد'
          : ticket.devicePassword,
      '{assigned_to}': assignedName,
      // v3.7 بند ۱۶ — مالی قطعی
      '{final_cost}': finalCost > 0 ? moneyToman(finalCost) : '—',
      '{paid_total}': paidTotal > 0 ? moneyToman(paidTotal) : '—',
      '{balance_due}': finalCost > 0 ? moneyToman(balanceDue) : '—',
      // v3.7 بند ۱۱ — داده گرافیکی پترن (توکن ساختاری؛ رندر از همین رشته)
      '{pattern_graphic}': ticket.lockPattern,
      '{accessories}': ticket.accessories.join('|'),
      '{accessories_all}': accAll.join('|'),
      // نسخه ۳ — فاز ۲ (بند ۱۱ و ۴): شماره‌ها و سربرگ فروشگاه
      '{pre_invoice_number}': preNumber,
      '{invoice_number}': '',
      '{shop_name}': shopMap['name'] ?? '',
      '{shop_address}': shopMap['address'] ?? '',
      '{shop_phone}': shopMap['phone'] ?? '',
      '{shop_mobile}': shopMap['mobile'] ?? '',
      '{shop_ein}': ein,
    };
  }

  /// v0.14.3 — چاپ یکی از فرم‌های پیش‌فرض/سفارشی برای یک سفارش
  /// (رسید سپردن / رسید تعهد / رسید تحویل / فرم تست — فایل ورد صاحب برنامه)
  /// فاز ۵ — [forceDefault] = انتخاب «پیش‌فرض برنامه» در دیالوگ چاپ؛
  /// حتی اگر قالب سفارشی طراح موجود باشد پیش‌فرض استفاده می‌شود.
  static Future<String> buildForTicket({
    required String formKey,
    required Ticket ticket,
    required Customer customer,
    required Device device,
    Map<String, String> shop = const {},
    bool forceDefault = false,
  }) async {
    final t = forceDefault
        ? defaultTemplate(formKey)
        : await resolve(formKey);
    if (t == null) throw Exception('قالب چاپ «$formKey» یافت نشد');
    final data = await intakeData(
        ticket: ticket, customer: customer, device: device, shop: shop);
    // v3.7 بند ۱۶ — جدول خدمات/قطعات برای همه فرم‌های پذیرش (نه فقط رسید سپردن)
    final items = ticket.id != null &&
            const ['intake', 'intake_commitment', 'delivery', 'test_ok']
                .contains(formKey)
        ? await invoiceItemsRows(ticket.id!)
        : const <List<String>>[];
    // v3.7 بند ۱۱ — پترن گرافیکی ذخیره‌شده هنگام پذیرش (PNG base64)
    Uint8List? patPng;
    try {
      if (ticket.lockPatternPng.isNotEmpty) {
        patPng = base64Decode(ticket.lockPatternPng);
      }
    } catch (_) {}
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
      tableTitle: formKey == 'intake' ? 'اقلام سفارش' : 'خدمات و قطعات',
      signatureBytes: sig,
      patternGraphicBytes: patPng,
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
    // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل کالا (زمان ثبت فاکتور خرید)
    final createdAt = DateTime.tryParse('${inv['created_at'] ?? ''}') ?? date;
    final pDateTime =
        '${shamsiDate(date)} — ${toPersianDigits('${createdAt.hour.toString().padLeft(2, '0')}:${createdAt.minute.toString().padLeft(2, '0')}')}';
    final shopMap = await ShopSettingsService.applyLetterhead(shop);
    return {
      '{shop_name}': shopMap['name'] ?? '',
      '{shop_address}': shopMap['address'] ?? '',
      '{shop_mobile}': shopMap['mobile'] ?? '',
      '{shop_phone}': shopMap['phone'] ?? '',
      '{p_number}': '${inv['number'] ?? ''}',
      '{p_date}': shamsiDate(date),
      '{p_datetime}': pDateTime,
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
    Map<String, String> shop = const {},
  }) async {
    final total = (inv['total'] ?? 0) as int;
    final disc = (inv['discount'] ?? 0) as int;
    final paid = ((inv['paid'] ?? 0) as num).toInt();
    final taxPercent = int.tryParse(await SettingsRepo.get('invoice_tax_percent', '0')) ?? 0;
    // نسخه ۳ — فاز ۲: مالیات بر ارزش افزوده اختیاری (درصد از تنظیمات) —
    // پایه محاسبه: پس از تخفیف (مطابق قانون فاکتور رسمی)
    final taxable = total - disc;
    final tax = (taxable * taxPercent) ~/ 100;
    final remaining = (taxable + tax - paid).clamp(0, 1 << 62);
    final issued = DateTime.tryParse((inv['issued_at'] ?? '') as String);
    // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل کالا از سفارش مرجع
    final dueDateTime = ticket.dueUnknown
        ? 'بعد از بررسی دستگاه به مشتری اعلام می گردد'
        : '${shamsiDate(ticket.dueDate)} — ${toPersianDigits(ticket.dueTime)}';
    final shopMap = await ShopSettingsService.applyLetterhead(shop);
    final ein = await SettingsRepo.get('shop_ein', '');
    return {
      '{invoice_number}': (inv['number'] ?? '') as String,
      '{invoice_date}':
          issued == null ? '' : shamsiDate(issued),
      // v3.6.5 (آیتم ۵) — تحویل کالا
      '{due_datetime}': dueDateTime,
      '{due_date}': shamsiDate(ticket.dueDate),
      '{customer_name}': customer.name,
      '{phone}': customer.phone,
      '{national_id}': customer.nationalId,
      '{code}': ticket.code,
      '{device_model}': device.model,
      '{serial}': device.serial,
      '{total}': moneyToman(total),
      '{discount}': disc > 0 ? moneyToman(disc) : '—',
      '{tax}': taxPercent > 0 ? moneyToman(tax) : '',
      '{paid}': paid > 0 ? moneyToman(paid) : '',
      '{remaining}': moneyToman(remaining),
      // بند ۴ — مبلغ نهایی = جمع − تخفیف (+ مالیات) — پیش از کسر پرداخت‌ها؛
      // قبلاً اشتباهاً «مانده» (پس از کسر پرداخت) چاپ می‌شد و فاکتور تسویه‌شده
      // «مبلغ نهایی: ۰» می‌گرفت (رفع نسخه ۲.۵.۱)
      '{net}': moneyToman(taxable + tax),
      // v3.7 بند ۱۶ — هزینه قطعی و مانده بر اساس بیعانه + پرداختی‌های دیگر
      '{final_cost}': moneyToman(taxable + tax),
      '{paid_total}': paid > 0 ? moneyToman(paid) : '—',
      '{balance_due}': moneyToman(remaining),
      '{note}': '${inv['note'] ?? ''}',
      // سربرگ فروشگاه — نسخه ۳ فاز ۲
      '{pre_invoice_number}': '',
      '{shop_name}': shopMap['name'] ?? '',
      '{shop_address}': shopMap['address'] ?? '',
      '{shop_phone}': shopMap['phone'] ?? '',
      '{shop_mobile}': shopMap['mobile'] ?? '',
      '{shop_ein}': ein,
    };
  }

  /// فاز ۵ — داده سند برگشت از فروش برای موتور توکن (طراح قالب + ESC/POS)
  static Future<Map<String, String>> salesReturnData({
    required SalesReturnDoc doc,
  }) async {
    final r = doc.row;
    final shopMap = await ShopSettingsService.applyLetterhead(
        await SettingsRepo.all());
    final kind = refundKindFa('${r['refund_kind'] ?? 'credit'}');
    final fish = '${r['fish_no'] ?? ''}';
    // v3.6.5 (آیتم ۵) — تحویل کالا از سفارش مرجع
    final t = doc.ticket;
    final dueDateTime = (t == null)
        ? ''
        : (t.dueUnknown
            ? 'بعد از بررسی دستگاه به مشتری اعلام می گردد'
            : '${shamsiDate(t.dueDate)} — ${toPersianDigits(t.dueTime)}');
    return {
      '{shop_name}': shopMap['name'] ?? '',
      '{shop_address}': shopMap['address'] ?? '',
      '{shop_mobile}': shopMap['mobile'] ?? '',
      '{shop_phone}': shopMap['phone'] ?? '',
      '{r_number}': '${r['number'] ?? ''}',
      '{r_date}': shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now()),
      '{due_datetime}': dueDateTime,
      '{customer_name}': doc.customer?.name ?? '${r['customer_name'] ?? ''}',
      '{phone}': doc.customer?.phone ?? '',
      '{invoice_number}': doc.invoiceNumber,
      '{order_code}': doc.ticket?.code ?? '',
      '{reason}': '${r['reason'] ?? ''}',
      '{refund_kind}': kind,
      '{refund_source}': kind.contains('نقدی') ? refundSourceFa('${r['refund_source'] ?? ''}') : '',
      '{fish_no}': fish,
      '{goods_amount}': moneyToman(((r['goods_amount'] ?? 0) as num).toInt()),
      '{refund_amount}': moneyToman(((r['refund_amount'] ?? 0) as num).toInt()),
    };
  }

  /// فاز ۵ — داده سند برگشت از خرید برای موتور توکن
  static Future<Map<String, String>> purchaseReturnData({
    required PurchaseReturnDoc doc,
  }) async {
    final r = doc.row;
    final shopMap = await ShopSettingsService.applyLetterhead(
        await SettingsRepo.all());
    final kind = refundKindFa('${r['refund_kind'] ?? 'credit'}', purchase: true);
    final fish = '${r['fish_no'] ?? ''}';
    // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل/بازگشت کالا (زمان ثبت برگشت)
    final rDate = DateTime.tryParse('${r['date']}') ?? DateTime.now();
    final rCreated = DateTime.tryParse('${r['created_at'] ?? ''}') ?? rDate;
    final rDateTime =
        '${shamsiDate(rDate)} — ${toPersianDigits('${rCreated.hour.toString().padLeft(2, '0')}:${rCreated.minute.toString().padLeft(2, '0')}')}';
    return {
      '{shop_name}': shopMap['name'] ?? '',
      '{shop_address}': shopMap['address'] ?? '',
      '{shop_mobile}': shopMap['mobile'] ?? '',
      '{shop_phone}': shopMap['phone'] ?? '',
      '{r_number}': '${r['number'] ?? ''}',
      '{r_date}': shamsiDate(rDate),
      '{r_datetime}': rDateTime,
      '{vendor_name}': '${r['vendor_name'] ?? ''}',
      '{invoice_number}': doc.invoiceNumber,
      '{reason}': '${r['reason'] ?? ''}',
      '{refund_kind}': kind,
      '{refund_source}': kind.contains('نقدی') ? refundSourceFa('${r['refund_source'] ?? ''}') : '',
      '{fish_no}': fish,
      '{goods_amount}': moneyToman(((r['goods_amount'] ?? 0) as num).toInt()),
      '{refund_amount}': moneyToman(((r['refund_amount'] ?? 0) as num).toInt()),
    };
  }

  /// فاز ۵ — اقلام سند برگشت برای items_table
  static List<List<String>> returnItemsRows(List<Map<String, Object?>> items) => [
        for (final it in items)
          [
            '${it['name'] ?? ''}',
            '${it['qty'] ?? 0}',
            '${((it['price'] ?? 0) as num).toInt()}',
            '${(((it['price'] ?? 0) as num).toInt() * ((it['qty'] ?? 0) as num).toInt())}',
            '${it['unit_name'] ?? 'عدد'}',
          ],
      ];
}
