/// نسخه ۳ — فاز ۳ (بند ۲۲ گزارش کاربر): انتخابگر جستجودار عمومی
/// دقیقاً با قابلیت‌های جستجوی مشتری: جستجوی هم‌زمان در همه فیلدها،
/// فهرست زنده، کلیک روی ردیف، بدون محدودیت تعداد.
library;

import 'package:flutter/material.dart';

/// یک گزینه انتخابگر — [search] کلیدواژه‌هایی که جستجو در آنها انجام می‌شود
class PickOption {
  final String value; // مقدار ذخیره (معمولاً شناسه یا نام)
  final String title; // عنوان ردیف
  final String? subtitle; // زیرعنوان
  final String search; // متن جستجو (پیش‌فرض: عنوان + زیرعنوان)
  const PickOption(
      {required this.value,
      required this.title,
      this.subtitle,
      String? search})
      : search = search ?? '';
}

/// دیالوگ انتخاب با جستجو — خروجی: PickOption انتخاب‌شده یا null (انصراف)
Future<PickOption?> showSearchablePickDialog(
  BuildContext context, {
  required String title,
  required List<PickOption> options,
  String searchHint = 'جستجو…',
  PickOption? initial,
}) {
  return showDialog<PickOption>(
    context: context,
    builder: (ctx) => _SearchablePickDialog(
      title: title,
      options: options,
      searchHint: searchHint,
      initial: initial,
    ),
  );
}

class _SearchablePickDialog extends StatefulWidget {
  final String title;
  final List<PickOption> options;
  final String searchHint;
  final PickOption? initial;
  const _SearchablePickDialog({
    required this.title,
    required this.options,
    required this.searchHint,
    this.initial,
  });
  @override
  State<_SearchablePickDialog> createState() => _SearchablePickDialogState();
}

class _SearchablePickDialogState extends State<_SearchablePickDialog> {
  String query = '';

  List<PickOption> get _filtered {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return widget.options;
    return widget.options.where((o) {
      final hay = [
        o.title,
        o.subtitle ?? '',
        o.search,
        o.value,
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 420,
          height: 420,
          child: Column(
            children: [
              TextField(
                autofocus: true,
                onChanged: (v) => setState(() => query = v),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, size: 20),
                  hintText: widget.searchHint,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: list.isEmpty
                    ? const Center(
                        child: Text('موردی یافت نشد',
                            style: TextStyle(color: Colors.grey)))
                    : ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (c, i) {
                          final o = list[i];
                          final sel = widget.initial?.value == o.value;
                          return Card(
                            color: sel
                                ? Theme.of(context)
                                    .colorScheme
                                    .primaryContainer
                                : null,
                            child: ListTile(
                              dense: true,
                              leading: Icon(
                                  sel
                                      ? Icons.check_circle
                                      : Icons.radio_button_unchecked,
                                  size: 20,
                                  color: sel
                                      ? Theme.of(context).colorScheme.primary
                                      : Colors.grey),
                              title: Text(o.title),
                              subtitle: (o.subtitle ?? '').isEmpty
                                  ? null
                                  : Text(o.subtitle!,
                                      style: const TextStyle(fontSize: 11.5)),
                              onTap: () => Navigator.pop(c, o),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('انصراف'),
          ),
        ],
      ),
    );
  }
}

/// فیلد فرم با جستجو — ظاهر DropDownButtonFormField، رفتار جستجوی مشتری
/// [display] متن نمایشی مقدار فعلی؛ [onPick] باز کردن دیالوگ انتخاب
class SearchablePickField extends StatelessWidget {
  final String label;
  final String display;
  final VoidCallback onPick;
  final Widget? icon;
  const SearchablePickField({
    super.key,
    required this.label,
    required this.display,
    required this.onPick,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPick,
      borderRadius: BorderRadius.circular(8),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
          suffixIcon: icon ?? const Icon(Icons.search, size: 20),
        ),
        child: Text(
          display.isEmpty ? '— انتخاب کنید —' : display,
          style: TextStyle(
            fontSize: 13,
            color: display.isEmpty
                ? Theme.of(context).hintColor
                : Theme.of(context).textTheme.bodyLarge?.color,
          ),
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

// ═══ v3.6.5 — انتخابگر چندگانه برچسب‌ها (آیتم ۲) ═══

/// دیالوگ انتخاب چندگانه با جستجو + افزودن برچسب جدید در لحظه
/// خروجی: فهرست مقادیر انتخاب‌شده یا null (انصراف)
Future<List<String>?> showMultiPickDialog(
  BuildContext context, {
  required String title,
  required List<String> options,
  List<String> initial = const [],
  String searchHint = 'جستجوی برچسب…',
  Future<void> Function(String title)? onAddNew,
}) {
  return showDialog<List<String>>(
    context: context,
    builder: (ctx) => _MultiPickDialog(
      title: title,
      options: options,
      initial: initial,
      searchHint: searchHint,
      onAddNew: onAddNew,
    ),
  );
}

class _MultiPickDialog extends StatefulWidget {
  final String title;
  final List<String> options;
  final List<String> initial;
  final String searchHint;
  final Future<void> Function(String title)? onAddNew;
  const _MultiPickDialog({
    required this.title,
    required this.options,
    required this.initial,
    required this.searchHint,
    this.onAddNew,
  });
  @override
  State<_MultiPickDialog> createState() => _MultiPickDialogState();
}

class _MultiPickDialogState extends State<_MultiPickDialog> {
  String query = '';
  late List<String> selected;
  late List<String> options;

  @override
  void initState() {
    super.initState();
    options = [...widget.options];
    selected = [...widget.initial];
  }

  List<String> get _filtered {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return options;
    return options.where((o) => o.toLowerCase().contains(q)).toList();
  }

  Future<void> _addNew() async {
    final t = query.trim();
    if (t.isEmpty) return;
    setState(() {
      if (!options.contains(t)) options.add(t);
      if (!selected.contains(t)) selected.add(t);
      query = '';
    });
    if (widget.onAddNew != null) {
      try {
        await widget.onAddNew!(t);
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 440,
          height: 440,
          child: Column(
            children: [
              TextField(
                autofocus: true,
                onChanged: (v) => setState(() => query = v),
                onSubmitted: (_) => _addNew(),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, size: 20),
                  hintText: widget.searchHint,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in selected)
                      InputChip(
                        label: Text(s, style: const TextStyle(fontSize: 12)),
                        deleteIcon: const Icon(Icons.close, size: 16),
                        onDeleted: () =>
                            setState(() => selected.remove(s)),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: list.isEmpty
                    ? Center(
                        child: Text(
                            query.trim().isEmpty
                                ? 'برچسبی ثبت نشده — در کادر بالا بنویسید و Enter بزنید'
                                : 'برچسبی یافت نشد — برای افزودن Enter بزنید',
                            style: const TextStyle(color: Colors.grey)),
                      )
                    : ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (c, i) {
                          final o = list[i];
                          final sel = selected.contains(o);
                          return CheckboxListTile(
                            dense: true,
                            value: sel,
                            title: Text(o, style: const TextStyle(fontSize: 13.5)),
                            onChanged: (v) => setState(() {
                              if (v == true) {
                                selected.add(o);
                              } else {
                                selected.remove(o);
                              }
                            }),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, selected),
            child: const Text('تایید'),
          ),
        ],
      ),
    );
  }
}

/// فیلد فرم برچسب‌های چندگانه — نمایش چیپ‌ها + باز کردن دیالوگ انتخاب
class LabelsPickField extends StatelessWidget {
  final String label;
  final List<String> selected;
  final VoidCallback onPick;
  const LabelsPickField({
    super.key,
    required this.label,
    required this.selected,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPick,
      borderRadius: BorderRadius.circular(8),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
          suffixIcon: const Icon(Icons.label_outline, size: 20),
        ),
        child: selected.isEmpty
            ? Text(
                '— انتخاب برچسب‌ها (اختیاری) —',
                style: TextStyle(
                    fontSize: 13, color: Theme.of(context).hintColor),
              )
            : Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in selected)
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .primaryContainer
                            .withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(s, style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
      ),
    );
  }
}
