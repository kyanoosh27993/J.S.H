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
