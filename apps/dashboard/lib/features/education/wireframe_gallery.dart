/// v3.8 (فاز ۳) — گالری شماتیک فرم‌ها («اسکرین‌شات» زنده)
///
/// به‌جای تصویر بیت‌مپی (که با هر تغییر تم/فرم کهنه می‌شود)، هر فرم به‌صورت
/// شماتیک با ویجت‌های Flutter رندر می‌شود: نمای کلی فرم + شماره‌گذاری
/// اجزای مهم + راهنمای شماره‌ها. مزیت: همیشه هم‌راستا با تم و RTL برنامه
/// است و هرگز کهنه نمی‌شود.
library;

import 'package:flutter/material.dart';

import '../../core/theme/theme_config.dart';
import '../../shared/widgets/app_text.dart';
import 'education_content.dart';

/// رندر شماتیک یک فرم بر اساس شناسه — کلیدهای آموزشی با شماره
class WireframeGallery extends StatelessWidget {
  final String wireframeId;
  const WireframeGallery({super.key, required this.wireframeId});

  @override
  Widget build(BuildContext context) {
    final cfg = AppThemeScope.of(context);
    final p = cfg.palette;
    final wf = _wireframeOf(wireframeId);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(cfg.baseRadius),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.schema_rounded, size: 17, color: p.primary),
            const SizedBox(width: 6),
            AppText('نمای کلی فرم «${wf.title}»',
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.bold, color: p.textPrimary)),
            const Spacer(),
            AppText('شماتیک — مطابق تم شما',
                style: TextStyle(fontSize: 10.5, color: p.textSecondary)),
          ]),
          const SizedBox(height: 10),
          // قاب فرم شماتیک
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.background,
              borderRadius: BorderRadius.circular(cfg.baseRadius * 0.8),
              border: Border.all(color: p.border, width: 1.2),
            ),
            child: wf.builder(context, p),
          ),
          const SizedBox(height: 10),
          // راهنمای شماره‌ها
          Wrap(
            spacing: 10,
            runSpacing: 6,
            children: [
              for (var i = 0; i < wf.legends.length; i++)
                _legend(context, p, i + 1, wf.legends[i]),
            ],
          ),
        ],
      ),
    );
  }

  Widget _legend(BuildContext context, ThemePalette p, int n, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: p.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 18,
          height: 18,
          alignment: Alignment.center,
          decoration:
              BoxDecoration(color: p.primary, shape: BoxShape.circle),
          child: Text('$n',
              style: const TextStyle(
                  fontSize: 10.5,
                  color: Colors.white,
                  fontWeight: FontWeight.bold)),
        ),
        const SizedBox(width: 6),
        AppText(text, style: TextStyle(fontSize: 11, color: p.textPrimary)),
      ]),
    );
  }
}

/// شماره گرد روی اجزای شماتیک
class _Pin extends StatelessWidget {
  final int n;
  const _Pin(this.n);
  @override
  Widget build(BuildContext context) {
    final p = AppThemeScope.of(context).palette;
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: p.primary, shape: BoxShape.circle),
      child: Text('$n',
          style: const TextStyle(
              fontSize: 11, color: Colors.white, fontWeight: FontWeight.bold)),
    );
  }
}

/// یک فیلد شماتیک (برچسب + کادر)
class _Field extends StatelessWidget {
  final String label;
  final int? pin;
  final double? width;
  const _Field(this.label, {this.pin, this.width});
  @override
  Widget build(BuildContext context) {
    final p = AppThemeScope.of(context).palette;
    return SizedBox(
      width: width,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (pin != null) ...[_Pin(pin!), const SizedBox(width: 4)],
          Expanded(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: TextDirection.rtl,
                style: TextStyle(fontSize: 10.5, color: p.textSecondary)),
          ),
        ]),
        const SizedBox(height: 3),
        Container(
          height: 26,
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: p.border),
          ),
        ),
      ]),
    );
  }
}

/// دکمه شماتیک
class _Btn extends StatelessWidget {
  final String label;
  final int? pin;
  final bool primary;
  const _Btn(this.label, {this.pin, this.primary = false});
  @override
  Widget build(BuildContext context) {
    final p = AppThemeScope.of(context).palette;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (pin != null) ...[_Pin(pin!), const SizedBox(width: 4)],
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: primary ? p.primary : p.surface,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: primary ? p.primary : p.border),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 11,
                color: primary ? p.onPrimary : p.textPrimary,
                fontWeight: FontWeight.w600)),
      ),
    ]);
  }
}

/// نوار عنوان فرم شماتیک
class _FormTitle extends StatelessWidget {
  final String title;
  const _FormTitle(this.title);
  @override
  Widget build(BuildContext context) {
    final cfg = AppThemeScope.of(context);
    final p = cfg.palette;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: p.sidebarGradient),
        borderRadius: BorderRadius.circular(6),
      ),
      child: AppText(title,
          style: TextStyle(
              fontSize: 12, fontWeight: FontWeight.bold, color: p.onPrimary)),
    );
  }
}

class _Wf {
  final String title;
  final List<String> legends;
  final Widget Function(BuildContext, ThemePalette) builder;
  const _Wf(this.title, this.legends, this.builder);
}

_Wf _wireframeOf(String id) => switch (id) {
      'home' => _wfHome(),
      'intake' => _wfIntake(),
      'orders' => _wfOrders(),
      'board' => _wfBoard(),
      'customers' => _wfCustomers(),
      'invoices' => _wfInvoices(),
      'purchase' => _wfPurchase(),
      'cashbox' => _wfCashbox(),
      'calendar' => _wfCalendar(),
      'reminders' => _wfReminders(),
      'assistant' => _wfAssistant(),
      'warranty' => _wfWarranty(),
      'parts' => _wfParts(),
      'stock' => _wfStock(),
      'definitions' => _wfDefinitions(),
      'ledger' => _wfLedger(),
      'pnl' => _wfPnl(),
      'reportbuilder' => _wfReportBuilder(),
      'logfile' => _wfLogfile(),
      'activity' => _wfLogfile(),
      'dbmanager' => _wfDbManager(),
      'users' => _wfUsers(),
      'settings' => _wfSettings(),
      'theme' => _wfTheme(),
      'printforms' => _wfPrintForms(),
      'mobilelink' => _wfMobileLink(),
      'support' => _wfSupport(),
      'windows' => _wfWindows(),
      'shortcuts' => _wfShortcuts(),
      _ => _wfGeneric(),
    };

// ── شماتیک‌ها ──

_Wf _wfGeneric() => _Wf('فرم', ['اجزای اصلی فرم'], (c, p) => Column(
      children: [
        const _FormTitle('عنوان فرم'),
        const SizedBox(height: 8),
        Wrap(spacing: 10, runSpacing: 8, children: const [
          _Field('فیلد ۱', pin: 1, width: 160),
          _Field('فیلد ۲', width: 160),
          _Field('فیلد ۳', width: 160),
        ]),
        const SizedBox(height: 10),
        Row(children: const [_Btn('ثبت', pin: 2, primary: true), SizedBox(width: 8), _Btn('انصراف')]),
      ],
    ));

_Wf _wfHome() => _Wf('خانه', [
      'کارت‌های آمار امروز',
      'فیلتر بازه تاریخ',
      'نمودارها',
      'میان‌برهای پرکاربرد',
    ], (c, p) => Column(
      children: [
        Row(children: [
          const Expanded(child: _Field('از تاریخ', pin: 2, width: 120)),
          const SizedBox(width: 6),
          const Expanded(child: _Field('تا تاریخ', width: 120)),
          const Spacer(),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in ['سفارش‌های باز', 'آماده تحویل', 'قابل وصول', 'گارانتی هشدار'])
            Container(
              width: 108, height: 54,
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.border),
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const _Pin(1),
                const SizedBox(height: 3),
                Text(t, style: TextStyle(fontSize: 9, color: p.textSecondary)),
              ]),
            ),
        ]),
        const SizedBox(height: 8),
        Container(
          height: 64,
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
          ),
          child: Center(child: Text('نمودار درآمد و وضعیت سفارش‌ها', style: TextStyle(fontSize: 10, color: p.textSecondary))),
        ),
        const SizedBox(height: 8),
        Row(children: const [
          _Btn('پذیرش دستگاه جدید', pin: 4, primary: true),
          SizedBox(width: 6), _Btn('تقویم سفارشات'),
          SizedBox(width: 6), _Btn('دستیار هوشمند'),
        ]),
      ],
    ));

_Wf _wfIntake() => _Wf('پذیرش دستگاه', [
      'انتخاب/ثبت مشتری',
      'اطلاعات دستگاه و عیب',
      'چک‌لیست لوازم همراه',
      'پترن قفل / کد دستگاه',
      'تاریخ تحویل و بیعانه',
      'تایید اقرارنامه و ثبت',
    ], (c, p) => Column(
      children: [
        const _FormTitle('فرم پذیرش دستگاه جدید'),
        const SizedBox(height: 8),
        Wrap(spacing: 10, runSpacing: 8, children: const [
          _Field('انتخاب مشتری', pin: 1, width: 220),
          _Field('مدل دستگاه', pin: 2, width: 160),
          _Field('شماره سریال', width: 130),
          _Field('عیب اعلامی', width: 220),
          _Field('کد/رمز دستگاه', pin: 4, width: 130),
          _Field('تاریخ تحویل', pin: 5, width: 130),
          _Field('ساعت تحویل', width: 90),
          _Field('بیعانه (ریال)', pin: 5, width: 130),
        ]),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: const [_Pin(3), SizedBox(width: 4), Text('لوازم همراه', style: TextStyle(fontSize: 10.5))]),
            const SizedBox(height: 4),
            Wrap(spacing: 6, children: [
              for (final a in ['شارژر', 'قاب', 'حافظه', 'کابل', 'هندزفری'])
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: p.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text('✓ $a', style: TextStyle(fontSize: 9.5, color: p.textPrimary)),
                ),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              const _Pin(4),
              const SizedBox(width: 4),
              Container(
                width: 84, height: 84,
                decoration: BoxDecoration(
                  color: p.background,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.border),
                ),
                child: const Center(child: Text('شبکه ۳×۳\nپترن قفل', textAlign: TextAlign.center, style: TextStyle(fontSize: 9))),
              ),
            ]),
          ]),
        ),
        const SizedBox(height: 8),
        Row(children: const [
          _Pin(6), SizedBox(width: 4), Text('تایید متن اقرارنامه', style: TextStyle(fontSize: 10.5)),
          Spacer(),
          _Btn('ثبت پذیرش', pin: 6, primary: true),
          SizedBox(width: 6), _Btn('چاپ رسید'),
        ]),
      ],
    ));

_Wf _wfOrders() => _Wf('سفارشات', [
      'جستجوی سفارش',
      'ردیف سفارش + وضعیت',
      'دکمه‌های گذار وضعیت',
      'صدور فاکتور',
    ], (c, p) => Column(
      children: [
        const _Field('جستجو: شماره رسید / مشتری / مدل', pin: 1),
        const SizedBox(height: 8),
        for (var i = 0; i < 3; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: p.surface, borderRadius: BorderRadius.circular(8),
              border: Border.all(color: p.border),
            ),
            child: Row(children: [
              const _Pin(2),
              const SizedBox(width: 6),
              Expanded(child: Text('رسید ۱۰۰${i + 1} — گوشی … — مشتری …', style: TextStyle(fontSize: 10, color: p.textPrimary))),
              _chip(p, i == 0 ? 'در تشخیص' : (i == 1 ? 'انتظار قطعه' : 'آماده تحویل')),
            ]),
          ),
        Row(children: const [
          _Btn('شروع تعمیر', pin: 3),
          SizedBox(width: 6), _Btn('صدور فاکتور', pin: 4, primary: true),
          SizedBox(width: 6), _Btn('QR سند'),
        ]),
      ],
    ));

Widget _chip(ThemePalette p, String t) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: p.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(t, style: TextStyle(fontSize: 9.5, color: p.primary)),
    );

_Wf _wfBoard() => _Wf('کارتابل', [
      'ستون‌های مراحل',
      'کارت سفارش (قابل کشیدن)',
    ], (c, p) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final col in ['در صف', 'تشخیص', 'انتظار قطعه', 'آماده تحویل'])
          Expanded(child: Container(
            margin: const EdgeInsets.only(left: 6),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: p.background,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: p.border),
            ),
            child: Column(children: [
              Text(col, style: TextStyle(fontSize: 9.5, color: p.textSecondary)),
              const SizedBox(height: 4),
              for (var i = 0; i < 2; i++)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: p.border),
                  ),
                  child: const Column(children: [
                    _Pin(2),
                    SizedBox(height: 2),
                    Text('رسید …', style: TextStyle(fontSize: 8.5)),
                  ]),
                ),
            ]),
          )),
      ],
    ));

_Wf _wfCustomers() => _Wf('مشتریان', [
      'جستجو و برچسب',
      'فهرست مشتریان + مانده',
      'مشتری جدید / ویرایش / چاپ',
    ], (c, p) => Column(children: [
      Row(children: const [
        Expanded(child: _Field('جستجو: نام / تلفن / برچسب', pin: 1)),
        SizedBox(width: 6),
        _Btn('مشتری جدید', pin: 3, primary: true),
      ]),
      const SizedBox(height: 8),
      for (var i = 0; i < 3; i++)
        Container(
          margin: const EdgeInsets.only(bottom: 5),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
          ),
          child: Row(children: [
            const _Pin(2),
            const SizedBox(width: 6),
            const Expanded(child: Text('مشتری … — ۰۹۱۲… — مانده: …', style: TextStyle(fontSize: 10))),
            _chip(p, 'VIP'),
            const SizedBox(width: 4),
            _chip(p, 'چاپ'),
          ]),
        ),
    ]));

_Wf _wfInvoices() => _Wf('فاکتور فروش', [
      'مشتری و اقلام فاکتور',
      'تخفیف و جمع‌ها (خودکار)',
      'ثبت دریافت',
      'چاپ فاکتور',
    ], (c, p) => Column(children: [
      const _FormTitle('فاکتور فروش جدید'),
      const SizedBox(height: 8),
      Wrap(spacing: 10, children: const [
        _Field('مشتری', pin: 1, width: 200),
        _Field('شرح کالا/خدمت', width: 200),
        _Field('تعداد', width: 70),
        _Field('مبلغ واحد', width: 110),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        const _Field('تخفیف', pin: 2, width: 130),
        const SizedBox(width: 8),
        Text('جمع کل و مانده: خودکار', style: TextStyle(fontSize: 10, color: p.textSecondary)),
      ]),
      const SizedBox(height: 8),
      Row(children: const [
        _Btn('ثبت فاکتور', primary: true),
        SizedBox(width: 6), _Btn('ثبت دریافت', pin: 3),
        SizedBox(width: 6), _Btn('چاپ', pin: 4),
      ]),
    ]));

_Wf _wfPurchase() => _Wf('فاکتور خرید', [
      'فروشنده و انبار مقصد',
      'اقلام خرید + سربار',
      'ثبت و به‌روزرسانی موجودی',
    ], (c, p) => Column(children: [
      const _FormTitle('فاکتور خرید جدید'),
      const SizedBox(height: 8),
      Wrap(spacing: 10, children: const [
        _Field('فروشنده', pin: 1, width: 200),
        _Field('انبار مقصد', pin: 2, width: 140),
        _Field('شرح کالا', width: 180),
        _Field('تعداد', width: 70),
        _Field('قیمت خرید', width: 110),
        _Field('هزینه سربار', pin: 3, width: 120),
      ]),
      const SizedBox(height: 8),
      Row(children: const [_Btn('ثبت فاکتور خرید', pin: 4, primary: true)]),
    ]));

_Wf _wfCashbox() => _Wf('صندوق', [
      'مانده صندوق‌ها',
      'سند مالی + وضعیت تسویه',
      'ثبت عملیات جدید',
    ], (c, p) => Column(children: [
      Row(children: [
        for (final m in ['صندوق اصلی: …', 'کارت‌خوان: …'])
          Container(
            margin: const EdgeInsets.only(left: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: p.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(children: [
              const _Pin(1),
              const SizedBox(width: 4),
              Text(m, style: TextStyle(fontSize: 10, color: p.textPrimary)),
            ]),
          ),
        const Spacer(),
        const _Btn('ثبت عملیات', pin: 3, primary: true),
      ]),
      const SizedBox(height: 8),
      for (var i = 0; i < 3; i++)
        Container(
          margin: const EdgeInsets.only(bottom: 5),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
          ),
          child: Row(children: [
            const _Pin(2),
            const SizedBox(width: 6),
            const Expanded(child: Text('سند … — دریافت از مشتری — … ریال', style: TextStyle(fontSize: 10))),
            _chip(p, i == 2 ? 'تسویه‌نشده' : 'تسویه‌شده'),
          ]),
        ),
    ]));

_Wf _wfCalendar() => _Wf('تقویم', [
      'تقویم شمسی ماهانه',
      'روزهای دارای سررسید',
      'سفارش‌های روز انتخابی',
    ], (c, p) => Column(children: [
      Row(children: [
        const Text('دی ۱۴۰۵', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
        const Spacer(),
        _chip(p, 'امروز'),
      ]),
      const SizedBox(height: 6),
      GridView.count(
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        childAspectRatio: 1.6,
        children: [
          for (var i = 1; i <= 14; i++)
            Container(
              margin: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: i == 5 || i == 9 ? p.primary.withValues(alpha: 0.14) : p.surface,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: p.border),
              ),
              child: Center(child: Text('$i', style: TextStyle(fontSize: 9, color: p.textPrimary))),
            ),
        ],
      ),
      Row(children: const [_Pin(2), SizedBox(width: 4), Text('روزهای پررنگ = دارای سفارش سررسید', style: TextStyle(fontSize: 10))]),
    ]));

_Wf _wfReminders() => _Wf('یادآوری‌ها', [
      'یادآوری جدید',
      'فهرست در انتظار',
      'انجام شد / تعویق',
    ], (c, p) => Column(children: [
      Row(children: const [
        _Field('عنوان یادآوری', pin: 1, width: 200),
        _Field('تاریخ و ساعت', width: 140),
        _Btn('افزودن', primary: true),
      ]),
      const SizedBox(height: 8),
      for (final t in ['تماس به مشتری رسید ۱۰۰۳', 'پیگیری قطعه نمایشگر'])
        Container(
          margin: const EdgeInsets.only(bottom: 5),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
          ),
          child: Row(children: [
            const _Pin(2), const SizedBox(width: 6),
            Expanded(child: Text(t, style: const TextStyle(fontSize: 10))),
            _chip(p, 'انجام شد'),
            const SizedBox(width: 4),
            _chip(p, 'تعویق'),
          ]),
        ),
    ]));

_Wf _wfAssistant() => _Wf('دستیار', [
      'پیشنهادهای هوشمند',
      'اجرا با یک کلیک',
    ], (c, p) => Column(children: [
      for (final s in ['۳ سفارش از موعد تحویل عقب است', '۲ گارانتی این هفته تمام می‌شود', 'فیش ۵۸ آماده چاپ دارد'])
        Container(
          margin: const EdgeInsets.only(bottom: 5),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
          ),
          child: Row(children: [
            const _Pin(1), const SizedBox(width: 6),
            Expanded(child: Text(s, style: const TextStyle(fontSize: 10))),
            _chip(p, 'اجرا ▸'),
          ]),
        ),
    ]));

_Wf _wfWarranty() => _Wf('گارانتی', [
      'تب‌های وضعیت',
      'فهرست گارانتی‌ها',
      'چاپ برگه',
    ], (c, p) => Column(children: [
      Row(children: [
        for (final t in ['فعال', 'نزدیک انقضا', 'منقضی'])
          Container(
            margin: const EdgeInsets.only(left: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: t == 'فعال' ? p.primary.withValues(alpha: 0.14) : p.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: p.border),
            ),
            child: Text(t, style: TextStyle(fontSize: 10, color: p.textPrimary)),
          ),
      ]),
      const SizedBox(height: 8),
      for (var i = 0; i < 2; i++)
        Container(
          margin: const EdgeInsets.only(bottom: 5),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
          ),
          child: Row(children: [
            const _Pin(2), const SizedBox(width: 6),
            const Expanded(child: Text('رسید … — پایان گارانتی: …', style: TextStyle(fontSize: 10))),
            _chip(p, 'چاپ برگه'),
          ]),
        ),
    ]));

_Wf _wfParts() => _Wf('کالاها', [
      'تعریف کالا',
      'فهرست با موجودی',
      'ویرایش/حذف/اکسل',
    ], (c, p) => Column(children: [
      Row(children: const [
        _Field('نام کالا', pin: 1, width: 180),
        _Field('واحد', width: 90),
        _Field('قیمت فروش', width: 120),
        _Btn('ثبت کالا', primary: true),
      ]),
      const SizedBox(height: 8),
      for (var i = 0; i < 3; i++)
        Container(
          margin: const EdgeInsets.only(bottom: 5),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
          ),
          child: Row(children: [
            const _Pin(2), const SizedBox(width: 6),
            const Expanded(child: Text('کد … — نام کالا — موجودی: …', style: TextStyle(fontSize: 10))),
            _chip(p, 'ویرایش'),
            const SizedBox(width: 4),
            _chip(p, 'حذف'),
          ]),
        ),
      Row(children: const [_Btn('خروجی اکسل', pin: 3)]),
    ]));

_Wf _wfStock() => _Wf('موجودی انبار', [
      'فیلتر انبار',
      'موجودی تعدادی/ریالی',
      'چاپ/اکسل',
    ], (c, p) => Column(children: [
      Row(children: const [
        _Field('انبار: همه', pin: 1, width: 160),
        Spacer(),
        _Btn('چاپ/اکسل', pin: 3),
      ]),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: p.surface, borderRadius: BorderRadius.circular(8),
          border: Border.all(color: p.border),
        ),
        child: Column(children: [
          Row(children: [
            const Expanded(flex: 3, child: Text('کالا', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold))),
            Expanded(flex: 2, child: Text('تعداد', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold))),
            Expanded(flex: 3, child: Text('ارزش ریالی', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold))),
          ]),
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: const [
                _Pin(2), SizedBox(width: 4),
                Expanded(flex: 3, child: Text('کالای …', style: TextStyle(fontSize: 9.5))),
                Expanded(flex: 2, child: Text('…', style: TextStyle(fontSize: 9.5))),
                Expanded(flex: 3, child: Text('… ریال', style: TextStyle(fontSize: 9.5))),
              ]),
            ),
        ]),
      ),
    ]));

_Wf _wfDefinitions() => _Wf('تعاریف پایه', [
      'تب‌های دسته‌ها',
      'فهرست تعاریف',
      'افزودن',
    ], (c, p) => Column(children: [
      Wrap(spacing: 6, children: [
        for (final t in ['انبارها', 'صندوق‌ها', 'بانک‌ها', 'واحدها', 'فروشندگان', 'برچسب‌ها'])
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: t == 'انبارها' ? p.primary.withValues(alpha: 0.14) : p.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: p.border),
            ),
            child: Text(t, style: TextStyle(fontSize: 10, color: p.textPrimary)),
          ),
      ]),
      const SizedBox(height: 8),
      for (var i = 0; i < 2; i++)
        Container(
          margin: const EdgeInsets.only(bottom: 5),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
          ),
          child: Row(children: [
            const _Pin(2), const SizedBox(width: 6),
            const Expanded(child: Text('انبار اصلی / شعبه …', style: TextStyle(fontSize: 10))),
            _chip(p, 'ویرایش'),
          ]),
        ),
      Row(children: const [_Btn('افزودن', pin: 3, primary: true)]),
    ]));

_Wf _wfLedger() => _Wf('دفتر حساب', [
      'انتخاب شخص',
      'ریز اقلام + مانده تجمعی',
      'چاپ/اکسل',
    ], (c, p) => Column(children: [
      Row(children: const [
        Expanded(child: _Field('جستجوی شخص', pin: 1)),
        SizedBox(width: 6),
        _Btn('چاپ PDF', pin: 3),
      ]),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: p.surface, borderRadius: BorderRadius.circular(8),
          border: Border.all(color: p.border),
        ),
        child: Column(children: [
          for (final r in ['فاکتور ۳۰۱ — بدهکار …', 'دریافت نقدی — بستانکار …'])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                const _Pin(2), const SizedBox(width: 4),
                Expanded(child: Text(r, style: const TextStyle(fontSize: 9.5))),
                const Text('مانده: …', style: TextStyle(fontSize: 9.5)),
              ]),
            ),
        ]),
      ),
    ]));

_Wf _wfPnl() => _Wf('سود و زیان', [
      'انتخاب بازه',
      'اجزای سود',
      'سهم کاربران / نمودار',
    ], (c, p) => Column(children: [
      Row(children: const [
        _Field('بازه: این ماه', pin: 1, width: 150),
        Spacer(),
        _Btn('مقایسه دوره‌ها'),
      ]),
      const SizedBox(height: 8),
      for (final r in ['درآمد ناخالص …', 'تخفیف‌ها (−…) ', 'بهای تمام‌شده (−…)', 'سود خالص …'])
        Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
          ),
          child: Row(children: [
            const _Pin(2), const SizedBox(width: 6),
            Expanded(child: Text(r, style: const TextStyle(fontSize: 10))),
          ]),
        ),
    ]));

_Wf _wfReportBuilder() => _Wf('گزارش‌ساز', [
      'منبع داده',
      'فیلدها/فیلتر/گروه',
      'اجرا و خروجی',
    ], (c, p) => Column(children: [
      Row(children: const [
        _Field('منبع: فاکتورهای فروش', pin: 1, width: 200),
        _Field('گروه: مشتری', width: 130),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: const [
        _Field('فیلد: تاریخ', pin: 2, width: 110),
        _Field('فیلد: مبلغ', width: 110),
        _Field('فیلتر: بازه تاریخ', width: 140),
      ]),
      const SizedBox(height: 8),
      Row(children: const [
        _Btn('اجرا', pin: 3, primary: true),
        SizedBox(width: 6), _Btn('PDF'),
        SizedBox(width: 6), _Btn('اکسل'),
      ]),
    ]));

_Wf _wfLogfile() => _Wf('گزارش لاگ', [
      'فیلتر کاربر/بازه',
      'رویدادها با زمان',
      'خروجی',
    ], (c, p) => Column(children: [
      Row(children: const [
        _Field('کاربر: همه', pin: 1, width: 130),
        _Field('بازه شمسی', width: 140),
        _Btn('خروجی', pin: 3),
      ]),
      const SizedBox(height: 8),
      for (final r in ['۱۲:۰۳ — ثبت فاکتور …', '۱۲:۱۵ — تغییر وضعیت …'])
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(children: [
            const _Pin(2), const SizedBox(width: 6),
            Text(r, style: const TextStyle(fontSize: 9.5)),
          ]),
        ),
    ]));

_Wf _wfDbManager() => _Wf('پشتیبان‌گیری', [
      'بک‌آپ دستی',
      'بک‌آپ خودکار + پوشه',
      'بازیابی',
      'منطقه خطر',
    ], (c, p) => Column(children: [
      Row(children: const [
        _Btn('بک‌آپ دستی', pin: 1, primary: true),
        SizedBox(width: 6), _Btn('بازیابی', pin: 3),
        SizedBox(width: 6), _Btn('منطقه خطر', pin: 4),
      ]),
      const SizedBox(height: 8),
      Row(children: const [
        _Field('بک‌آپ خودکار: هر روز', pin: 2, width: 190),
        _Field('پوشه بک‌آپ', width: 190),
      ]),
    ]));

_Wf _wfUsers() => _Wf('کاربران', [
      'فهرست کاربران',
      'نقش و دسترسی‌ها',
      'افزودن کاربر',
    ], (c, p) => Column(children: [
      Row(children: const [
        _Btn('افزودن کاربر', pin: 3, primary: true),
        Spacer(),
        _Btn('عملکرد کاربران'),
      ]),
      const SizedBox(height: 8),
      for (var i = 0; i < 2; i++)
        Container(
          margin: const EdgeInsets.only(bottom: 5),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
          ),
          child: Row(children: [
            const _Pin(2), const SizedBox(width: 6),
            const Expanded(child: Text('کاربر … — نقش: …', style: TextStyle(fontSize: 10))),
            _chip(p, 'دسترسی‌ها'),
          ]),
        ),
    ]));

_Wf _wfSettings() => _Wf('تنظیمات', [
      'پروفایل فروشگاه',
      'لوگو/مهر/امضا',
      'شماره‌گذاری سند',
    ], (c, p) => Column(children: [
      Wrap(spacing: 10, children: const [
        _Field('نام فروشگاه', pin: 1, width: 180),
        _Field('تلفن', width: 120),
        _Field('نشانی', width: 220),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        for (final img in ['لوگو', 'مهر', 'امضا'])
          Container(
            width: 64, height: 48,
            margin: const EdgeInsets.only(left: 8),
            decoration: BoxDecoration(
              color: p.background, borderRadius: BorderRadius.circular(8),
              border: Border.all(color: p.border),
            ),
            child: Center(child: Text('بارگذاری\n$img', textAlign: TextAlign.center, style: TextStyle(fontSize: 8.5, color: p.textSecondary))),
          ),
        const Spacer(),
        const _Btn('ذخیره', primary: true),
      ]),
    ]));

_Wf _wfTheme() => _Wf('تم و ظاهر', [
      'انتخاب تم',
      'فونت متن/اعداد',
      'کلیدهای حرکت',
    ], (c, p) => Column(children: [
      Row(children: [
        for (var i = 0; i < 4; i++)
          Container(
            width: 40, height: 40,
            margin: const EdgeInsets.only(left: 8),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [p.primary, p.accent]),
              shape: BoxShape.circle,
              border: Border.all(color: i == 0 ? p.primary : p.border, width: i == 0 ? 2.5 : 1),
            ),
          ),
        const SizedBox(width: 6),
        const _Pin(1),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 10, children: const [
        _Field('فونت متن', pin: 2, width: 160),
        _Field('فونت اعداد', width: 160),
      ]),
    ]));

_Wf _wfPrintForms() => _Wf('فرم‌ها و چاپ', [
      'فهرست قالب‌های ورد',
      'بازخوانی از ورد',
      'چاپ آزمایشی',
      'ساخت دوباره فایل‌ها',
    ], (c, p) => Column(children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: p.surface, borderRadius: BorderRadius.circular(8),
          border: Border.all(color: p.border),
        ),
        child: Column(children: [
          for (final t in ['۰۱_رسید-سپردن', '۰۶_فاکتور-فروش-قطعی', '۱۰_برگشت-از-خرید'])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                const _Pin(1), const SizedBox(width: 6),
                Expanded(child: Text('$t — A4/A5/58/80.docx', style: const TextStyle(fontSize: 9.5))),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      Row(children: const [
        _Btn('بازخوانی از ورد', pin: 2),
        SizedBox(width: 6), _Btn('چاپ آزمایشی', pin: 3, primary: true),
        SizedBox(width: 6), _Btn('ساخت دوباره', pin: 4),
      ]),
    ]));

_Wf _wfMobileLink() => _Wf('اتصال موبایل', [
      'کد جفت‌سازی ۵ دقیقه‌ای',
      'QR آدرس',
      'گوشی‌های متصل',
    ], (c, p) => Column(children: [
      Row(children: [
        Container(
          width: 90, height: 90,
          decoration: BoxDecoration(
            color: p.background, borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
          ),
          child: const Center(child: Text('QR', style: TextStyle(fontSize: 12))),
        ),
        const SizedBox(width: 10),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: const [_Pin(1), SizedBox(width: 4), Text('کد: ۴۸۲۹۱', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold))]),
          const SizedBox(height: 4),
          _chip(p, 'کد تازه'),
          const SizedBox(height: 4),
          const Text('هر ۵ دقیقه خودکار عوض می‌شود', style: TextStyle(fontSize: 9)),
        ]),
        const Spacer(),
        Column(children: [
          const _Pin(3),
          const SizedBox(height: 4),
          _chip(p, 'گوشی سامسونگ … متصل'),
        ]),
      ]),
    ]));

_Wf _wfSupport() => _Wf('پشتیبانی', [
      'اطلاعات سازنده',
      'وضعیت لایسنس',
      'شماره تماس',
    ], (c, p) => Column(children: [
      Row(children: const [
        _Pin(1), SizedBox(width: 4), Text('شرکت سازنده: …', style: TextStyle(fontSize: 10.5)),
      ]),
      const SizedBox(height: 6),
      Row(children: const [
        _Pin(2), SizedBox(width: 4), Text('لایسنس: فعال — … نصب', style: TextStyle(fontSize: 10.5)),
      ]),
      const SizedBox(height: 6),
      Row(children: const [
        _Pin(3), SizedBox(width: 4), Text('پشتیبانی: ۰۹۱۳…', style: TextStyle(fontSize: 10.5)),
      ]),
    ]));

_Wf _wfWindows() => _Wf('پنجره‌های باز', [
      'پنجره با نوار عنوان و ×',
      'پنجره هم‌زمان دوم',
      'لیست مدیریت',
    ], (c, p) => SizedBox(
      height: 150,
      child: Stack(children: [
        // پنجره پس‌زمینه
        Positioned(
          left: 30, top: 6, width: 190, height: 96,
          child: Container(
            decoration: BoxDecoration(
              color: p.surface, borderRadius: BorderRadius.circular(8),
              border: Border.all(color: p.border),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 6)],
            ),
            child: Column(children: [
              Container(
                height: 18,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: p.sidebarGradient),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                ),
                child: const Center(child: Text('مشتریان', style: TextStyle(fontSize: 9, color: Colors.white))),
              ),
            ]),
          ),
        ),
        // پنجره فعال
        Positioned(
          right: 16, top: 30, width: 210, height: 104,
          child: Container(
            decoration: BoxDecoration(
              color: p.surface, borderRadius: BorderRadius.circular(8),
              border: Border.all(color: p.primary, width: 1.6),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 8)],
            ),
            child: Column(children: [
              Container(
                height: 20,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: p.sidebarGradient),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                ),
                child: Row(children: [
                  const SizedBox(width: 6),
                  const Text('فاکتور خرید', style: TextStyle(fontSize: 9.5, color: Colors.white)),
                  const Spacer(),
                  const _Pin(2),
                  const SizedBox(width: 2),
                  const Icon(Icons.close, size: 11, color: Colors.white),
                  const SizedBox(width: 4),
                ]),
              ),
              const SizedBox(height: 4),
              const _Pin(1),
            ]),
          ),
        ),
        // لیست مدیریت
        Positioned(
          right: 30, bottom: 4,
          child: Row(children: [
            const _Pin(3),
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: p.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Text('مدیریت پنجره‌های باز: لیست/نمایش/بستن همه', style: TextStyle(fontSize: 9)),
            ),
          ]),
        ),
      ]),
    ));

_Wf _wfShortcuts() => _Wf('کلیدهای میانبر', [
      'فهرست منوها',
      'کلید تعریف‌شده',
      'دکمه تعریف/حذف',
    ], (c, p) => Column(children: [
      for (final r in ['فاکتور خرید — Ctrl+F10', 'برگشت از خرید — Ctrl+Alt+F10', 'پذیرش — Ctrl+N'])
        Container(
          margin: const EdgeInsets.only(bottom: 5),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: p.surface, borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.border),
          ),
          child: Row(children: [
            const _Pin(1), const SizedBox(width: 6),
            Expanded(child: Text(r.split(' — ')[0], style: const TextStyle(fontSize: 10))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: p.background,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: p.border),
              ),
              child: Text(r.split(' — ')[1], style: TextStyle(fontSize: 9.5, color: p.primary, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 6),
            _chip(p, 'تعریف'),
            const SizedBox(width: 4),
            _chip(p, 'حذف'),
          ]),
        ),
    ]));
