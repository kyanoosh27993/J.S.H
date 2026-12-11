/// نسخه ۴ — فاز ۵: ساخت بایت ESC/POS واقعی هر ۸ سند از داده واقعی برنامه —
/// همان نقشه‌های داده موتور PDF (PrintFormService.intakeData/invoiceData/
/// purchaseData و سندهای برگشت) مستقیماً به فیش حرارتی تبدیل می‌شوند تا
/// محتوای فیش دقیقاً همان چیزی باشد که در چاپ کاغذی می‌آید.
library;

import 'dart:typed_data';

import '../../models.dart';
import '../../repos.dart';
import '../../utils.dart';
import '../print_form_service.dart';
import '../print_targets.dart';
import '../return_print_service.dart';
import '../shop_settings_service.dart';
import 'escpos_engine.dart';

/// سازنده فیش ESC/POS همه اسناد
class EscPosDocService {
  EscPosDocService._();

  /// اطلاعات فروشگاه از تنظیمات — سربرگ فیش
  static Future<Map<String, String>> shopMap() async {
    final all = await SettingsRepo.all();
    final m = await ShopSettingsService.applyLetterhead(all);
    return {
      'name': m['name'] ?? '',
      'phone': m['phone'] ?? '',
      'mobile': m['mobile'] ?? '',
      'address': m['address'] ?? '',
      'ein': await SettingsRepo.get('shop_ein', ''),
    };
  }

  static Future<Uint8List> build({
    required String docKey,
    required PrintFormat format,
    required String title,
    required String number,
    required String date,
    List<(String, String)> fields = const [],
    List<List<String>> items = const [],
    String? itemsTitle,
    List<(String, String)> summary = const [],
  }) async {
    final shop = await shopMap();
    final widthMm = format == PrintFormat.t80 ? 80 : 58;
    // R9-PRN-005 (4.1.0) — کدپیج فیش حرارتی از تنظیم کاربر؛ پیش‌فرض
    // UTF-8 شکل‌یافته (پرینترهای مدرن)، گزینه سازگاری CP1256 برای
    // پرینترهای قدیمی که خودشان شکل‌دهی می‌کنند
    final cpRaw = await SettingsRepo.get('thermal_codepage', 'utf8');
    final codepage = cpRaw == 'cp1256' ? EscCodepage.cp1256 : EscCodepage.utf8;
    return EscPosDoc.build(
      widthMm: widthMm,
      title: title,
      number: number,
      date: date,
      shop: shop,
      fields: fields,
      items: items,
      itemsTitle: itemsTitle,
      summary: summary,
      qrData: 'JSH-DOC|$docKey|$number',
      codepage: codepage,
    );
  }

  // ── فرم‌های سفارش (رسید تعهد/تحویل/سپردن/فرم تست) ──
  static Future<Uint8List> fromTicketForm({
    required String formKey,
    required Ticket ticket,
    required Customer customer,
    required Device device,
    required PrintFormat format,
  }) async {
    final label = PrintFormService.forms[formKey] ?? formKey;
    final data = await PrintFormService.intakeData(
        ticket: ticket, customer: customer, device: device);
    final f = (String token) => data[token] ?? '';
    final items = formKey == 'intake' && ticket.id != null
        ? await PrintFormService.invoiceItemsRows(ticket.id!)
        : const <List<String>>[];
    return build(
      docKey: 'ticket.$formKey',
      format: format,
      title: label,
      number: ticket.code,
      date: f('{intake_date}'),
      fields: [
        ('مشتری', f('{customer_name}')),
        ('تلفن', f('{phone}')),
        ('مدل', f('{device_model}')),
        ('سریال', f('{serial}')),
        ('عیب', f('{defect}')),
        ('وضعیت ظاهری', f('{device_state}')),
        ('تحویل', f('{due_datetime}')),
        ('بیعانه', f('{deposit}')),
        ('هزینه احتمالی', f('{estimate}')),
        ('لوازم همراه', f('{accessories}')),
      ],
      items: items,
      itemsTitle: 'اقلام سفارش',
    );
  }

  // ── رسید پذیرش ──
  static Future<Uint8List> fromIntakeReceipt({
    required Ticket ticket,
    required Customer customer,
    required Device device,
    required List<TicketItem> items,
    required PrintFormat format,
  }) async {
    final data = await PrintFormService.intakeData(
        ticket: ticket, customer: customer, device: device);
    final f = (String token) => data[token] ?? '';
    final rows = [
      for (final it in items)
        [
          it.description,
          '${it.qty}',
          '${it.price}',
          '${it.qty * it.price}',
        ],
    ];
    return build(
      docKey: 'intake_receipt',
      format: format,
      title: 'رسید پذیرش',
      number: ticket.code,
      date: f('{intake_date}'),
      fields: [
        ('مشتری', f('{customer_name}')),
        ('تلفن', f('{phone}')),
        ('مدل', f('{device_model}')),
        ('سریال', f('{serial}')),
        ('عیب', f('{defect}')),
        ('تحویل', f('{due_datetime}')),
        ('لوازم همراه', f('{accessories}')),
      ],
      items: rows,
      itemsTitle: 'اقلام پذیرش',
    );
  }

  // ── فاکتور فروش/پیش‌فاکتور ──
  static Future<Uint8List> fromSalesInvoice({
    required Map<String, Object?> inv,
    required Ticket ticket,
    required Customer customer,
    required Device device,
    required String formKey, // invoice_pre | invoice_final
    required PrintFormat format,
  }) async {
    final label = PrintFormService.forms[formKey] ?? formKey;
    final data = await PrintFormService.invoiceData(
        inv: inv, ticket: ticket, customer: customer, device: device);
    final f = (String token) => data[token] ?? '';
    final items = ticket.id != null
        ? await PrintFormService.invoiceItemsRows(ticket.id!)
        : const <List<String>>[];
    final summary = <(String, String)>[
      ('مبلغ کل', f('{total}')),
      if ((f('{discount}')).isNotEmpty && f('{discount}') != '—')
        ('تخفیف', f('{discount}')),
      if (f('{tax}').isNotEmpty) ('مالیات', f('{tax}')),
      if (f('{paid}').isNotEmpty) ('پرداخت‌شده', f('{paid}')),
      ('مانده', f('{remaining}')),
    ];
    return build(
      docKey: formKey,
      format: format,
      title: label,
      number: f('{invoice_number}'),
      date: f('{invoice_date}'),
      fields: [
        ('مشتری', f('{customer_name}')),
        ('تلفن', f('{phone}')),
        ('کد سفارش', f('{code}')),
        ('مدل', f('{device_model}')),
        ('سریال', f('{serial}')),
        // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل کالا
        ('تحویل', f('{due_datetime}')),
      ],
      items: items,
      itemsTitle: 'اقلام فاکتور',
      summary: summary,
    );
  }

  // ── فاکتور خرید/پیش‌فاکتور خرید ──
  static Future<Uint8List> fromPurchaseInvoice({
    required Map<String, Object?> inv,
    required List<Map<String, Object?>> items,
    List<Map<String, Object?>> overheads = const [],
    required bool settled,
    required PrintFormat format,
  }) async {
    final formKey = settled ? 'purchase_invoice' : 'purchase_pre';
    final label = PrintFormService.forms[formKey] ?? formKey;
    final data = await PrintFormService.purchaseData(
        inv: inv, items: items, overheads: overheads);
    final f = (String token) => data[token] ?? '';
    final rows = PrintFormService.purchaseItemsRows(items);
    return build(
      docKey: formKey,
      format: format,
      title: label,
      number: f('{p_number}'),
      date: f('{p_date}'),
      fields: [
        ('فروشنده', f('{vendor_name}')),
        // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل کالا
        ('تحویل', f('{p_datetime}')),
      ],
      items: rows,
      itemsTitle: 'اقلام خرید',
      summary: [
        ('مبلغ کل', f('{p_total}')),
        if (f('{p_discount}') != '—' && f('{p_discount}').isNotEmpty)
          ('تخفیف', f('{p_discount}')),
        if (f('{p_overhead}') != '—' && f('{p_overhead}').isNotEmpty)
          ('سربار', f('{p_overhead}')),
        ('پرداخت‌شده', f('{p_paid}')),
        ('مانده', f('{p_remaining}')),
        if (f('{p_note}').isNotEmpty) ('یادداشت', f('{p_note}')),
      ],
    );
  }

  // ── برگشت از فروش ──
  static Future<Uint8List> fromSalesReturn(SalesReturnDoc doc,
      {required PrintFormat format}) async {
    final r = doc.row;
    final number = '${r['number'] ?? ''}';
    final date = shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now());
    final reason = '${r['reason'] ?? ''}';
    final kind = refundKindFa('${r['refund_kind'] ?? 'credit'}');
    final source = '${r['refund_source'] ?? ''}';
    final fish = '${r['fish_no'] ?? ''}';
    final items = [
      for (final it in doc.items)
        [
          '${it['name'] ?? ''}',
          '${it['qty'] ?? 0}',
          '${((it['price'] ?? 0) as num).toInt()}',
          '${(((it['price'] ?? 0) as num).toInt() * ((it['qty'] ?? 0) as num).toInt())}',
        ],
    ];
    final amount = ((r['goods_amount'] ?? 0) as num).toInt();
    final refund = ((r['refund_amount'] ?? 0) as num).toInt();
    return build(
      docKey: 'sales_return',
      format: format,
      title: 'برگشت از فروش',
      number: number,
      date: date,
      fields: [
        ('مشتری', doc.customer?.name ?? ''),
        ('تلفن', doc.customer?.phone ?? ''),
        ('فاکتور مرجع', doc.invoiceNumber),
        ('کد سفارش', doc.ticket?.code ?? ''),
        // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل کالا (سفارش مرجع)
        if (doc.ticket != null) ('تحویل', _dueDateTimeOf(doc.ticket!)),
        ('دلیل', reason),
        ('روش بازگشت', kind),
        if (kind.contains('نقدی'))
          ('مقصد وجه', '${refundSourceFa(source)}${fish.isNotEmpty ? ' — فیش $fish' : ''}'),
      ],
      items: items,
      itemsTitle: 'اقلام برگشتی',
      summary: [
        ('جمع برگشت', moneyToman(amount)),
        ('وجه بازگشتی', moneyToman(refund)),
        if ('${r['status'] ?? ''}' == 'cancelled') ('وضعیت', 'ابطال‌شده'),
      ],
    );
  }

  // ── برگشت از خرید ──
  static Future<Uint8List> fromPurchaseReturn(PurchaseReturnDoc doc,
      {required PrintFormat format}) async {
    final r = doc.row;
    final number = '${r['number'] ?? ''}';
    final date = shamsiDate(DateTime.tryParse('${r['date']}') ?? DateTime.now());
    final reason = '${r['reason'] ?? ''}';
    final kind = refundKindFa('${r['refund_kind'] ?? 'credit'}', purchase: true);
    final source = '${r['refund_source'] ?? ''}';
    final fish = '${r['fish_no'] ?? ''}';
    final vendor = '${r['vendor_name'] ?? ''}';
    final items = [
      for (final it in doc.items)
        [
          '${it['name'] ?? ''}',
          '${it['qty'] ?? 0}',
          '${((it['price'] ?? 0) as num).toInt()}',
          '${(((it['price'] ?? 0) as num).toInt() * ((it['qty'] ?? 0) as num).toInt())}',
        ],
    ];
    final amount = ((r['goods_amount'] ?? 0) as num).toInt();
    final refund = ((r['refund_amount'] ?? 0) as num).toInt();
    return build(
      docKey: 'purchase_return',
      format: format,
      title: 'برگشت از خرید',
      number: number,
      date: date,
      fields: [
        ('فروشنده', vendor),
        ('فاکتور مرجع', doc.invoiceNumber),
        // v3.6.5 (آیتم ۵) — تاریخ و ساعت تحویل/بازگشت کالا
        ('تحویل', '${date} ${toPersianDigits(_timeOf(r))}'),
        ('دلیل', reason),
        ('روش بازگشت', kind),
        if (kind.contains('نقدی'))
          ('مقصد وجه', '${refundSourceFa(source)}${fish.isNotEmpty ? ' — فیش $fish' : ''}'),
      ],
      items: items,
      itemsTitle: 'اقلام برگشتی',
      summary: [
        ('جمع برگشت', moneyToman(amount)),
        ('وجه دریافتی', moneyToman(refund)),
        if ('${r['status'] ?? ''}' == 'cancelled') ('وضعیت', 'ابطال‌شده'),
      ],
    );
  }

  // v3.6.5 (آیتم ۵) — متن تاریخ و ساعت تحویل از سفارش مرجع
  static String _dueDateTimeOf(Ticket t) => t.dueUnknown
      ? 'پس از بررسی اعلام می‌شود'
      : '${shamsiDate(t.dueDate)} ${toPersianDigits(t.dueTime)}';

  // v3.6.5 (آیتم ۵) — ساعت HH:MM از زمان ثبت ردیف سند
  static String _timeOf(Map<String, Object?> r) {
    final d = DateTime.tryParse('${r['created_at'] ?? ''}');
    if (d == null) return '';
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
}
