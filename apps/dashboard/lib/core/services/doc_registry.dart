/// نسخه ۴ — فاز ۵: رجیستری قالب سند — هر یک از ۸ سند × ۴ فرمت
/// (A4 / A5 / فیش حرارتی ۵۸ / فیش ۸۰) یک قالب پیش‌فرض آماده دارد و
/// کاتالوگ توکن‌های خودش؛ انتخاب قالب (پیش‌فرض/سفارشی طراح) در لحظه چاپ
/// با کلید `print_last.<doc>.<fmt>` به‌خاطر سپرده می‌شود.
///
/// مسیر رندر هر ترکیب (renderer):
///  - `receipt`  → ReceiptPrintService (رسید پذیرش — موتور اختصاصی فاز ۱)
///  - `token`    → PrintFormService/ThermalTemplateRender (موتور توکن طراح)
///  - `return`   → ReturnPrintService (سند برگشت — موتور اختصاصی فاز ۴)
///  - `escpos`   → EscPosDocService (بایت مستقیم پرینتر حرارتی)
library;

import '../repos.dart';
import 'docx_template_service.dart'; // v3.6.6 (آیتم ۹) — گزینه فایل ورد کاربر
import 'print_form_service.dart';
import 'print_targets.dart';

/// نوع موتور رندر — رجیستری مسیر هر (سند × فرمت) را مشخص می‌کند
enum DocRenderer { receipt, token, returnDoc }

/// یک سند قابل چاپ — ۸ سند اصلی برنامه
class JshDoc {
  const JshDoc({
    required this.docKey,
    required this.label,
    required this.formKey,
    required this.kind,
  });

  /// کلید یکتا در settings (print_last.<docKey>)
  final String docKey;

  /// عنوان فارسی سند
  final String label;

  /// کلید قالب توکن‌محور در PrintFormService (برای برگشت‌ها هم قالب توکن دارد)
  final String formKey;

  /// kind: intake_receipt | ticket_form | sales_invoice | purchase_invoice | sales_return | purchase_return
  final String kind;

  const JshDoc.intakeReceipt({String docKey = 'intake_receipt'})
      : this(docKey: docKey, label: 'رسید پذیرش', formKey: 'intake', kind: 'intake_receipt');

  bool get isReturn => kind == 'sales_return' || kind == 'purchase_return';
}

/// رجیستری اسناد و قالب‌ها
class DocTemplateRegistry {
  DocTemplateRegistry._();

  /// ۸ سند اصلی — مطابق نقشه فاز ۴ و ۵
  /// v3.6.6 (آیتم ۹) — سه docKey ناقص اضافه شد: پیش‌تر «ticket.intake»
  /// (رسید سپردن از دکمه‌های سفارش)، «ticket.test_ok» و «purchase_pre»
  /// در رجیستری نبودند → دیالوگ چاپ فقط گزینه «پیش‌فرض» می‌دید و فایل ورد
  /// کاربر هرگز استفاده نمی‌شد (علت اصلی گزارش «برنامه از فایل ورد من
  /// استفاده نمی‌کند»).
  static const List<JshDoc> docs = [
    JshDoc(docKey: 'intake_receipt', label: 'رسید پذیرش', formKey: 'intake', kind: 'intake_receipt'),
    JshDoc(docKey: 'ticket.intake', label: 'رسید سپردن دستگاه (فرم کارگاه)', formKey: 'intake', kind: 'intake_receipt'),
    JshDoc(docKey: 'ticket.intake_commitment', label: 'رسید تعهد مشتری', formKey: 'intake_commitment', kind: 'ticket_form'),
    JshDoc(docKey: 'ticket.delivery', label: 'فرم تحویل کالا', formKey: 'delivery', kind: 'ticket_form'),
    JshDoc(docKey: 'ticket.test_ok', label: 'فرم تست کامل گوشی', formKey: 'test_ok', kind: 'ticket_form'),
    JshDoc(docKey: 'invoice_pre', label: 'پیش‌فاکتور فروش', formKey: 'invoice_pre', kind: 'sales_invoice'),
    JshDoc(docKey: 'invoice_final', label: 'فاکتور فروش', formKey: 'invoice_final', kind: 'sales_invoice'),
    JshDoc(docKey: 'purchase_pre', label: 'پیش‌فاکتور خرید', formKey: 'purchase_pre', kind: 'purchase_invoice'),
    JshDoc(docKey: 'purchase_invoice', label: 'فاکتور خرید', formKey: 'purchase_invoice', kind: 'purchase_invoice'),
    JshDoc(docKey: 'sales_return', label: 'برگشت از فروش', formKey: 'sales_return', kind: 'sales_return'),
    JshDoc(docKey: 'purchase_return', label: 'برگشت از خرید', formKey: 'purchase_return', kind: 'purchase_return'),
  ];

  static JshDoc? byKey(String docKey) {
    for (final d in docs) {
      if (d.docKey == docKey) return d;
    }
    return null;
  }

  /// تعداد ترکیب‌های قالب پیش‌فرض — گارد ۱۱×۴ = ۴۴ (v3.6.6: ۱۱ docKey)
  static int get combosCount => docs.length * 4;

  /// v3.6.6 (آیتم ۹) — کلید قالب ورد متناظر با docKey؛
  /// docKeyهای ناشناخته مثل «ticket.intake» به formKey خودشان نگاشت می‌شوند.
  static String? docxFormKeyOf(String docKey) {
    final doc = byKey(docKey);
    if (doc != null) return doc.formKey;
    if (docKey.startsWith('ticket.')) return docKey.substring('ticket.'.length);
    if (tokenFormsContain(docKey)) return docKey;
    return null;
  }

  static bool tokenFormsContain(String formKey) {
    for (final e in DocxTemplateService.tokenForms) {
      if (e.$1 == formKey) return true;
    }
    return false;
  }

  /// موتور رندر پیش‌فرض این سند در این فرمت —
  /// رسید پذیرش و برگشت‌ها موتور اختصاصی دارند؛ بقیه موتور توکن
  /// (A4/A5 با PrintFormService، فیش با ThermalTemplateRender از همان قالب).
  static DocRenderer defaultRenderer(JshDoc doc) {
    if (doc.kind == 'intake_receipt') return DocRenderer.receipt;
    if (doc.isReturn) return DocRenderer.returnDoc;
    return DocRenderer.token;
  }

  /// کاتالوگ توکن‌های سند — هر ۸ سند کاتالوگ کامل دارد
  /// (برگشت‌ها هم از فاز ۵ کاتالوگ توکن دارند تا در طراح قالب قابل طراحی باشند)
  static Map<String, String> tokenCatalogOf(JshDoc doc) =>
      PrintFormService.fieldCatalog[doc.formKey] ?? const {};

  /// همه ترکیب‌ها (۸×۴) — برای گارد کامل بودن پیش‌فرض‌ها
  static List<(JshDoc, PrintFormat)> allCombos() {
    final out = <(JshDoc, PrintFormat)>[];
    for (final d in docs) {
      for (final f in PrintFormat.values) {
        out.add((d, f));
      }
    }
    return out;
  }

  // ── به‌خاطرسپاری انتخاب قالب برای (سند × فرمت) ──
  /// 'default' | 'custom'
  static String _key(String docKey, PrintFormat f) =>
      'print_last.$docKey.${f.key}';

  static Future<String> rememberedTemplate(String docKey, PrintFormat f) async {
    final v = await SettingsRepo.get(_key(docKey, f), '');
    return v.isEmpty ? 'default' : v;
  }

  static Future<void> rememberTemplate(
          String docKey, PrintFormat f, String choice) =>
      SettingsRepo.set(_key(docKey, f), choice);

  /// گزینه‌های قالب قابل انتخاب برای سند — ارزان و بدون I/O فایل‌سیستم
  /// (پیش‌فرض همیشه؛ سفارشی اگر طراح ذخیره کرده باشد)
  /// v3.6.6 (آیتم ۹) — گزینه «فایل ورد ویرایش‌شده» با [templateChoicesWithDocx]
  /// جداگانه اضافه می‌شود تا دیالوگ چاپ هرگز روی I/O قفل نشود (رفتار تست‌ها حفظ).
  static Future<List<(String, String)>> templateChoices(String docKey) async {
    final doc = byKey(docKey);
    final choices = <(String, String)>[('default', 'پیش‌فرض برنامه')];
    if (doc != null && await PrintFormService.exists(doc.formKey)) {
      choices.add(('custom', 'قالب سفارشی طراح'));
    }
    return choices;
  }

  /// v3.6.6 (آیتم ۹) — همان گزینه‌ها + «فایل ورد ویرایش‌شده من» اگر کاربر
  /// فایل ورد آن قالب/کاغذ را ویرایش کرده باشد. (پروب I/O دارد — دیالوگ چاپ
  /// این را به‌صورت غیرمسدودکننده صدا می‌زند)
  static Future<List<(String, String)>> templateChoicesWithDocx(
      String docKey) async {
    final choices = await templateChoices(docKey);
    try {
      final fk = docxFormKeyOf(docKey);
      if (fk != null) {
        for (final f in PrintFormat.values) {
          if (await DocxTemplateService.isUserEdited(fk, f)) {
            choices.add(('docx', 'فایل ورد ویرایش‌شده من'));
            break;
          }
        }
      }
    } catch (_) {}
    return choices;
  }

  /// قالب مؤثر توکن برای سند — بر اساس انتخاب به‌خاطرسپاری‌شده:
  ///  - انتخاب «custom» → قالب سفارشی طراح (پشتیبان: پیش‌فرض)
  ///  - انتخاب «default» → همیشه پیش‌فرض داخلی
  ///  - بدون انتخاب (نوبت اول) → سفارشی در اولویت، پیش‌فرض پشتیبان
  ///    (همان قرارداد PrintFormService.resolve که همه چیز با آن کار می‌کند)
  static Future<PrintFormTemplate?> resolveTemplate(
      String docKey, PrintFormat f) async {
    final doc = byKey(docKey);
    if (doc == null) return null;
    final raw = await SettingsRepo.get(_key(docKey, f), '');
    final custom = await PrintFormService.load(doc.formKey);
    if (raw == 'default') return PrintFormService.defaultTemplate(doc.formKey);
    if (custom != null) return custom;
    return PrintFormService.defaultTemplate(doc.formKey);
  }
}
