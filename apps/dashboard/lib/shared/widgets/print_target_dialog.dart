/// نسخه ۴ — فاز ۱: دیالوگ «قالب و مقصد چاپ»
/// برای هر سند: انتخاب فرمت (A4 / A5 / فیش ۵۸ / فیش ۸۰) + مقصد
/// (چاپ مستقیم / ذخیره PDF) + به‌خاطرسپاری انتخاب برای دفعه بعد.
/// این دیالوگ عمومی است و در همه دکمه‌های چاپ اسناد (فاز ۴) وصل می‌شود.
library;

import 'package:flutter/material.dart';

import '../../core/services/print_targets.dart';

class PrintTargetDecision {
  const PrintTargetDecision({required this.format, required this.directPrint});
  final PrintFormat format;
  final bool directPrint;
}

class PrintTargetDialog extends StatefulWidget {
  const PrintTargetDialog({
    super.key,
    required this.docKey,
    required this.docLabel,
    this.formats = PrintFormat.values,
    this.initialFormat,
  });

  /// کلید نوع سند برای به‌خاطرسپاری — مثل `intake_receipt`
  final String docKey;
  final String docLabel;
  final List<PrintFormat> formats;
  final PrintFormat? initialFormat;

  /// باز کردن دیالوگ؛ خروجی null یعنی کاربر لغو کرد.
  static Future<PrintTargetDecision?> show(
    BuildContext context, {
    required String docKey,
    required String docLabel,
    List<PrintFormat> formats = PrintFormat.values,
  }) {
    return showDialog<PrintTargetDecision>(
      context: context,
      builder: (_) => PrintTargetDialog(
        docKey: docKey,
        docLabel: docLabel,
        formats: formats,
      ),
    );
  }

  @override
  State<PrintTargetDialog> createState() => _PrintTargetDialogState();
}

class _PrintTargetDialogState extends State<PrintTargetDialog> {
  PrintFormat? _format;
  bool _directPrint = true;
  bool _remember = true;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final last = widget.initialFormat ?? await PrintTargets.last(widget.docKey);
    if (!mounted) return;
    setState(() {
      _format = (last != null && widget.formats.contains(last))
          ? last
          : widget.formats.first;
      _loaded = true;
    });
  }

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
                            onSelected: (_) => setState(() => _format = f),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text('مقصد:',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12.5)),
                    RadioListTile<bool>(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      title: const Text('چاپ مستقیم — پنجره چاپ سیستم',
                          style: TextStyle(fontSize: 12)),
                      value: true,
                      groupValue: _directPrint,
                      onChanged: (v) => setState(() => _directPrint = v ?? true),
                    ),
                    RadioListTile<bool>(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      title: const Text('ذخیره PDF در مسیر دلخواه',
                          style: TextStyle(fontSize: 12)),
                      value: false,
                      groupValue: _directPrint,
                      onChanged: (v) => setState(() => _directPrint = v ?? false),
                    ),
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
                        format: _format!, directPrint: _directPrint);
                    if (_remember) {
                      PrintTargets.remember(widget.docKey, _format!)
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
