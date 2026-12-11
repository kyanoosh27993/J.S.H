/// نسخه ۴ — فاز ۱ + فاز ۵: دیالوگ «قالب و مقصد چاپ»
/// برای هر سند: انتخاب فرمت (A4 / A5 / فیش ۵۸ / فیش ۸۰) + قالب چاپ
/// (پیش‌فرض برنامه / سفارشی طراح — فاز ۵) + مقصد (چاپ مستقیم / ذخیره PDF /
/// پرینتر حرارتی ESC/POS — فاز ۵) + به‌خاطرسپاری انتخاب برای دفعه بعد.
/// این دیالوگ عمومی است و در همه دکمه‌های چاپ اسناد (فاز ۴) وصل می‌شود.
/// نکته: خواندن تنظیمات (قالب‌ها/خاطرماند) فقط وقتی [PrintTargetDialog.withTemplates]
/// روشن است انجام می‌شود — فراخوانی سادهٔ قدیمی بدون دیتابیس هم کار می‌کند.
library;

import 'package:flutter/material.dart';

import '../../core/repos.dart';
import '../../core/services/doc_registry.dart';
import '../../core/services/print_targets.dart';

/// مقصد خروجی سند — فاز ۵ سه مقصد دارد
enum PrintDestination {
  directPrint('چاپ مستقیم — پنجره چاپ سیستم'),
  savePdf('ذخیره PDF در مسیر دلخواه'),
  thermalDevice('ارسال به پرینتر حرارتی (ESC/POS)');

  const PrintDestination(this.label);
  final String label;
}

class PrintTargetDecision {
  const PrintTargetDecision({
    required this.format,
    required this.destination,
    this.template = 'default',
  });
  final PrintFormat format;
  final PrintDestination destination;

  /// قالب انتخابی — 'default' (پیش‌فرض برنامه) | 'custom' (سفارشی طراح)
  final String template;

  /// سازگاری فاز ۱ — true فقط مقصد چاپ مستقیم
  bool get directPrint => destination == PrintDestination.directPrint;
}

class PrintTargetDialog extends StatefulWidget {
  const PrintTargetDialog({
    super.key,
    required this.docKey,
    required this.docLabel,
    this.formats = PrintFormat.values,
    this.initialFormat,
    this.thermal = false,
    this.withTemplates = false,
  });

  /// کلید نوع سند برای به‌خاطرسپاری — مثل `intake_receipt`
  final String docKey;
  final String docLabel;
  final List<PrintFormat> formats;
  final PrintFormat? initialFormat;

  /// فاز ۵ — گزینه مقصد پرینتر حرارتی نشان داده شود؟
  /// (فقط وقتی سازندهٔ فیش ESC/POS برای این سند وصل است)
  final bool thermal;

  /// فاز ۵ — بخش انتخاب قالب (پیش‌فرض/سفارشی طراح) از رجیستری خوانده شود؟
  final bool withTemplates;

  /// باز کردن دیالوگ؛ خروجی null یعنی کاربر لغو کرد.
  static Future<PrintTargetDecision?> show(
    BuildContext context, {
    required String docKey,
    required String docLabel,
    List<PrintFormat> formats = PrintFormat.values,
    bool thermal = false,
    bool withTemplates = false,
    PrintFormat? initialFormat,
  }) {
    return showDialog<PrintTargetDecision>(
      context: context,
      builder: (_) => PrintTargetDialog(
        docKey: docKey,
        docLabel: docLabel,
        formats: formats,
        thermal: thermal,
        withTemplates: withTemplates,
        initialFormat: initialFormat,
      ),
    );
  }

  @override
  State<PrintTargetDialog> createState() => _PrintTargetDialogState();
}

class _PrintTargetDialogState extends State<PrintTargetDialog> {
  PrintFormat? _format;
  PrintDestination _destination = PrintDestination.directPrint;
  String _template = 'default';
  List<(String, String)> _templateChoices = const [('default', 'پیش‌فرض برنامه')];
  bool _remember = true;
  bool _loaded = false;
  // R9-PRN-005 (4.1.0) — کدپیج فیش حرارتی؛ پیش‌فرض از تنظیم ذخیره‌شده
  String _thermalCodepage = 'utf8';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final last = widget.initialFormat ?? await PrintTargets.last(widget.docKey);
    var fmt = (last != null && widget.formats.contains(last))
        ? last
        : widget.formats.first;
    // R9-PRN-005 (4.1.0) — کدپیج فیش حرارتی؛ فقط برای دیالوگ حرارتی خوانده
    // می‌شود (مثل بقیه تنظیمات، خواندن sqflite در زون fake-async تست‌های
    // ساده نباید رخ دهد — initialFormat هم مسیر خواندن را کوتاه می‌کند)
    if (widget.thermal) {
      try {
        _thermalCodepage = await SettingsRepo.get('thermal_codepage', 'utf8');
        if (_thermalCodepage != 'utf8' && _thermalCodepage != 'cp1256') {
          _thermalCodepage = 'utf8';
        }
      } catch (_) {
        _thermalCodepage = 'utf8'; // بدون دیتابیس — پیش‌فرض
      }
    }
    // فاز ۵ — قالب‌های به‌خاطرسپاری‌شده از رجیستری
    String rawT = '';
    if (widget.withTemplates) {
      try {
        _templateChoices = await DocTemplateRegistry.templateChoices(widget.docKey);
        // v3.6.6 (آیتم ۹) — انتخاب خام خوانده می‌شود تا «بدون انتخاب قبلی»
        // از «کاربر صریحاً پیش‌فرض را انتخاب کرده» تفکیک شود؛ گزینه ورد
        // بعداً با پروب غیرمسدودکننده اضافه می‌شود تا دیالوگ هرگز روی
        // I/O فایل‌سیستم قفل نشود.
        rawT = await SettingsRepo.get('print_last.${widget.docKey}.${fmt.key}', '');
        if (_templateChoices.any((c) => c.$1 == rawT)) {
          _template = rawT;
        }
      } catch (_) {
        // بدون دیتابیس (تست ساده) — فقط پیش‌فرض
        _templateChoices = const [('default', 'پیش‌فرض برنامه')];
        _template = 'default';
      }
    }
    if (!mounted) return;
    setState(() {
      _format = fmt;
      _loaded = true;
    });
    // آیتم ۹ — پروب ورد پس از باز شدن دیالوگ (بدون مسدود کردن نمایش)
    if (widget.withTemplates) {
      () async {
        try {
          final withDocx = await DocTemplateRegistry.templateChoicesWithDocx(
              widget.docKey);
          final hasDocx = withDocx.any((c) => c.$1 == 'docx');
          if (!mounted || !hasDocx) return;
          setState(() {
            // v3.7 بند ۵ — چاپ این قالب‌ها فقط و فقط بر اساس فایل ورد:
            // گزینه «پیش‌فرض برنامه» از انتخاب‌ها حذف می‌شود (حذف فایل ورد =
            // بازتولید خودکار همان قالب وردی؛ قالب داخلی جایگزین نمی‌شود)
            _templateChoices = withDocx
                .where((c) => c.$1 != 'default')
                .toList(growable: false);
            if (!_templateChoices.any((c) => c.$1 == _template)) {
              _template = 'docx';
            }
          });
        } catch (_) {}
      }();
    }
  }

  /// فاز ۵ — در مقصد حرارتی فقط فرمت‌های رول معنی دارند؛ A4/A5 غیرفعال می‌شوند
  bool _formatEnabled(PrintFormat f) =>
      _destination != PrintDestination.thermalDevice ||
      f == PrintFormat.t58 ||
      f == PrintFormat.t80;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text('چاپ ${widget.docLabel} — قالب و مقصد را انتخاب کنید',
            style: const TextStyle(fontSize: 15.5)),
        content: !_loaded
            ? const SizedBox(
                width: 320, height: 90,
                child: Center(child: CircularProgressIndicator()))
            : SizedBox(
                width: 380,
                // فاز ۵ — در ارتفاع کم (پنجره کوچک/اندروید) محتوا اسکرول می‌شود
                // تا بخش‌های فرمت/قالب/مقصد هرگز اورفلو ندهند
                child: SingleChildScrollView(
                  child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('فرمت کاغذ:',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12.5)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6, runSpacing: 6,
                      children: [
                        for (final f in widget.formats)
                          ChoiceChip(
                            label: Text(f.label,
                                style: TextStyle(
                                    fontSize: 11.5,
                                    color: _format == f
                                        ? Theme.of(context).colorScheme.onPrimary
                                        : null)),
                            selected: _format == f,
                            selectedColor:
                                Theme.of(context).colorScheme.primary,
                            onSelected: _formatEnabled(f)
                                ? (_) => setState(() => _format = f)
                                : null,
                          ),
                      ],
                    ),
                    // فاز ۵ — انتخاب قالب (فقط وقتی رجیستری چند گزینه دارد)
                    if (widget.withTemplates && _templateChoices.length > 1) ...[
                      const SizedBox(height: 10),
                      const Text('قالب چاپ:',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12.5)),
                      for (final (key, label) in _templateChoices)
                        RadioListTile<String>(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          title: Text(label, style: const TextStyle(fontSize: 12)),
                          value: key,
                          groupValue: _template,
                          onChanged: (v) => setState(() => _template = v ?? 'default'),
                        ),
                    ],
                    const SizedBox(height: 10),
                    const Text('مقصد:',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12.5)),
                    for (final d in PrintDestination.values)
                      if (d != PrintDestination.thermalDevice || widget.thermal)
                        RadioListTile<PrintDestination>(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          title: Text(d.label, style: const TextStyle(fontSize: 12)),
                          value: d,
                          groupValue: _destination,
                          onChanged: (v) {
                            setState(() {
                              if (v == null) return;
                              _destination = v;
                              // فیش حرارتی فقط روی رول — اگر A4/A5 بود فیش ۵۸
                              if (v == PrintDestination.thermalDevice &&
                                  _format != PrintFormat.t58 &&
                                  _format != PrintFormat.t80) {
                                _format = PrintFormat.t58;
                              }
                            });
                          },
                        ),
                    // R9-PRN-005 (4.1.0) — انتخابگر کدپیج فیش حرارتی
                    if (widget.thermal &&
                        _destination == PrintDestination.thermalDevice) ...[
                      const SizedBox(height: 4),
                      const Text('کدپیج پرینتر حرارتی:',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12.5)),
                      RadioListTile<String>(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        title: const Text('UTF-8 شکل‌یافته (پرینترهای مدرن)',
                            style: TextStyle(fontSize: 12)),
                        subtitle: const Text(
                            'حروف فارسی به‌صورت آماده-چاپ — پیشنهادی',
                            style: TextStyle(fontSize: 10.5)),
                        value: 'utf8',
                        groupValue: _thermalCodepage,
                        onChanged: (v) =>
                            setState(() => _thermalCodepage = v ?? 'utf8'),
                      ),
                      RadioListTile<String>(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        title: const Text('CP1256 سازگار (پرینترهای قدیمی)',
                            style: TextStyle(fontSize: 12)),
                        subtitle: const Text(
                            'اگر متن فیش جدا/مربعی چاپ شد این را انتخاب کنید',
                            style: TextStyle(fontSize: 10.5)),
                        value: 'cp1256',
                        groupValue: _thermalCodepage,
                        onChanged: (v) =>
                            setState(() => _thermalCodepage = v ?? 'utf8'),
                      ),
                    ],
                    CheckboxListTile(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text('به‌خاطرسپاری برای دفعه بعد',
                          style: TextStyle(fontSize: 12)),
                      value: _remember,
                      onChanged: (v) => setState(() => _remember = v ?? true),
                    ),
                  ],
                ),
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('لغو'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.print_rounded, size: 18),
            label: const Text('ادامه'),
            onPressed: (_loaded && _format != null)
                ? () {
                    // تایید کاربر هرگز روی I/O مسدود نمی‌شود — خروجی فوراً برمی‌گردد
                    // و ذخیره انتخاب در پس‌زمینه انجام می‌شود.
                    final decision = PrintTargetDecision(
                        format: _format!,
                        destination: _destination,
                        template: _template);
                    if (_remember) {
                      PrintTargets.remember(widget.docKey, _format!)
                          .catchError((_) {});
                      DocTemplateRegistry.rememberTemplate(
                              widget.docKey, _format!, _template)
                          .catchError((_) {});
                    }
                    // کدپیج حرارتی فقط وقتی ذخیره می‌شود که مقصد حرارتی
                    // انتخاب شده باشد (تنظیم سراسری فیش — R9-PRN-005)
                    if (widget.thermal &&
                        _destination == PrintDestination.thermalDevice) {
                      SettingsRepo.set(
                              'thermal_codepage', _thermalCodepage)
                          .catchError((_) {});
                    }
                    Navigator.pop(context, decision);
                  }
                : null,
          ),
        ],
      ),
    );
  }
}
