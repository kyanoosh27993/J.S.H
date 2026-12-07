/// نسخه ۳ — فاز ۳ (بند ۲۲ گزارش کاربر): انتخابگر جستجودار عمومی
/// دقیقاً با قابلیت‌های جستجوی مشتری: جستجوی هم‌زمان در همه فیلدها،
/// فهرست زنده، کلیک روی ردیف، بدون محدودیت تعداد.
library;

import 'package:flutter/material.dart';

import '../../core/db/db.dart';
import '../../core/repos_accounting.dart';
import '../../core/services/supervisor_service.dart' show AuditRepo;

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
/// v3.6.6 (آیتم ۷) — [manageScope] = دکمه «مدیریت برچسب‌ها» (ویرایش/حذف)
Future<List<String>?> showMultiPickDialog(
  BuildContext context, {
  required String title,
  required List<String> options,
  List<String> initial = const [],
  String searchHint = 'جستجوی برچسب…',
  Future<void> Function(String title)? onAddNew,
  String? manageScope,
}) {
  return showDialog<List<String>>(
    context: context,
    builder: (ctx) => _MultiPickDialog(
      title: title,
      options: options,
      initial: initial,
      searchHint: searchHint,
      onAddNew: onAddNew,
      manageScope: manageScope,
    ),
  );
}

class _MultiPickDialog extends StatefulWidget {
  final String title;
  final List<String> options;
  final List<String> initial;
  final String searchHint;
  final Future<void> Function(String title)? onAddNew;
  final String? manageScope; // v3.6.6 (آیتم ۷) — scope برچسب برای مدیریت
  const _MultiPickDialog({
    required this.title,
    required this.options,
    required this.initial,
    required this.searchHint,
    this.onAddNew,
    this.manageScope,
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
              // v3.6.6 (آیتم ۷) — مدیریت برچسب‌ها: ویرایش/حذف از همین‌جا
              if (widget.manageScope != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact),
                    icon: const Icon(Icons.tune, size: 16),
                    label: const Text('مدیریت برچسب‌ها (ویرایش/حذف)',
                        style: TextStyle(fontSize: 11.5)),
                    onPressed: () async {
                      await showLabelManagerDialog(
                        context,
                        scope: widget.manageScope!,
                        title: 'مدیریت برچسب‌ها',
                      );
                      // تازه‌سازی فهرست پس از ویرایش/حذف
                      try {
                        final fresh =
                            await AccountingRepo.labelTitles(widget.manageScope!);
                        setState(() => options = fresh);
                      } catch (_) {}
                    },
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

// ═══ v3.6.6 (آیتم ۷) — مدیریت برچسب‌ها: ویرایش/حذف از هر انتخابگر ═══
// پیش‌تر ویرایش/حذف فقط در تب «تعاریف پایه» بود و از داخل انتخابگرهای
// برچسب (مشتری/فروشنده/کالا/کاربر) هیچ مسیری برای ویرایش/حذف نبود.
// تغییر نام/حذف روی رکوردهای دارای برچسب هم اعمال می‌شود.

/// جدول رکوردهای هر scope برای انتشار تغییر نام/حذف برچسب
const Map<String, String> kLabelScopeTables = {
  'customer': 'customers',
  'vendor': 'vendors',
  'user': 'users',
  'part': 'parts',
};

/// بازکردن دیالوگ مدیریت برچسب‌ها — [scope] یکی از customer/vendor/user/part
/// v3.6.6 — [initialRows] اختیاری: فراخوان می‌تواند فهرست را قبل از باز کردن
/// دیالوگ پیش‌بارگذاری کند تا باز شدن دیالوگ هرگز روی I/O صبر نکند.
Future<void> showLabelManagerDialog(
  BuildContext context, {
  required String scope,
  required String title,
  List<Map<String, Object?>>? initialRows,
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _LabelManagerDialog(
        scope: scope, title: title, initialRows: initialRows),
  );
}

/// انتشار تغییر برچسب روی ستون tags رکوردها — [oldT] با [newT] جایگزین
/// می‌شود (برای حذف [newT] خالی است) — هم ستون tags، هم ستون قدیمی tag مشتری.
Future<void> propagateLabelChange(String scope, String oldT, String newT) async {
  final table = kLabelScopeTables[scope];
  if (table == null || oldT.isEmpty) return;
  final db = await Db.instance();
  try {
    final rows = await db
        .query(table, columns: ['id', 'tags'], where: "COALESCE(tags,'') <> ''");
    for (final r in rows) {
      final tags = '${r['tags']}'
          .split(RegExp('[،,]'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      final next = [for (final t in tags) t == oldT ? newT : t]
          .where((t) => t.isNotEmpty)
          .toList();
      final joined = next.toSet().join('، ');
      if (joined != '${r['tags']}') {
        await db.update(table, {'tags': joined},
            where: 'id = ?', whereArgs: [r['id']]);
      }
    }
    // ستون قدیمی تک‌مقداری مشتری (سازگاری بک‌آپ قدیمی)
    if (scope == 'customer') {
      await db.update('customers', {'tag': newT},
          where: "tag = ?", whereArgs: [oldT]);
    }
  } catch (_) {}
  await AuditRepo.log(
      'label_${newT.isEmpty ? 'delete' : 'rename'}',
      'برچسب [$scope] «$oldT» ${newT.isEmpty ? 'حذف شد' : 'به «$newT» تغییر یافت'}'
      ' — روی رکوردها اعمال شد');
}

class _LabelManagerDialog extends StatefulWidget {
  final String scope;
  final String title;
  final List<Map<String, Object?>>? initialRows;
  const _LabelManagerDialog(
      {required this.scope, required this.title, this.initialRows});
  @override
  State<_LabelManagerDialog> createState() => _LabelManagerDialogState();
}

class _LabelManagerDialogState extends State<_LabelManagerDialog> {
  late List<Map<String, Object?>> rows;
  String query = '';
  bool loading = false;

  @override
  void initState() {
    super.initState();
    final pre = widget.initialRows;
    // v3.6.6 — اگر فراخوان فهرست را پیش‌بارگذاری کرده باشد (حتی خالی)،
    // همان مرجع است و دیالوگ هرگز برای باز شدن روی I/O صبر نمی‌کند
    if (pre != null) {
      rows = List<Map<String, Object?>>.from(pre);
    } else {
      rows = [];
      loading = true;
      _reload();
    }
  }

  Future<void> _reload() async {
    setState(() => loading = true);
    try {
      rows = await AccountingRepo.labels(scope: widget.scope);
    } catch (_) {
      rows = [];
    }
    if (!mounted) return;
    setState(() => loading = false);
  }

  Future<void> _rename(Map<String, Object?> r) async {
    final c = TextEditingController(text: '${r['title']}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('ویرایش برچسب'),
          content: TextField(
            controller: c,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'عنوان جدید'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('ذخیره')),
          ],
        ),
      ),
    );
    final newT = c.text.trim();
    if (ok != true || newT.isEmpty || newT == '${r['title']}') return;
    try {
      await AccountingRepo.updateLabel(r['id'] as int, newT);
      await propagateLabelChange(widget.scope, '${r['title']}', newT);
    } catch (_) {}
    // v3.6.6 — به‌روزرسانی محلی (بدون خواندن مجدد I/O)
    if (mounted) {
      setState(() {
        final i = rows.indexWhere((x) => x['id'] == r['id']);
        if (i >= 0) rows[i] = {...rows[i], 'title': newT};
      });
    }
  }

  Future<void> _delete(Map<String, Object?> r) async {
    final title = '${r['title']}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف برچسب'),
          content: Text(
              'برچسب «$title» حذف شود؟ این برچسب از رکوردهایی که دارند هم برداشته می‌شود.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف')),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حذف')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await AccountingRepo.deleteLabel(r['id'] as int);
      await propagateLabelChange(widget.scope, title, '');
    } catch (_) {}
    // v3.6.6 — حذف محلی (بدون خواندن مجدد I/O)
    if (mounted) {
      setState(() => rows.removeWhere((x) => x['id'] == r['id']));
    }
  }

  Future<void> _add() async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('برچسب جدید'),
          content: TextField(
            controller: c,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'عنوان برچسب'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('ثبت')),
          ],
        ),
      ),
    );
    if (ok == true && c.text.trim().isNotEmpty) {
      int? newId;
      try {
        newId = await AccountingRepo.addLabel(c.text.trim(), widget.scope);
      } catch (_) {}
      // v3.6.6 — افزودن محلی (بدون خواندن مجدد I/O)
      if (mounted) {
        setState(() {
          rows = [
            ...rows,
            {
              'id': newId ?? 0,
              'title': c.text.trim(),
              'scope': widget.scope,
              'note': '',
            }
          ];
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = query.trim().toLowerCase();
    final list = q.isEmpty
        ? rows
        : rows
            .where((r) => '${r['title']}'.toLowerCase().contains(q))
            .toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text('${widget.title} — ${rows.length} برچسب'),
        content: SizedBox(
          width: 420,
          height: 420,
          child: Column(
            children: [
              Row(children: [
                Expanded(
                  child: TextField(
                    autofocus: false,
                    onChanged: (v) => setState(() => query = v),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search, size: 20),
                      hintText: 'جستجوی برچسب…',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _add,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('جدید'),
                ),
              ]),
              const SizedBox(height: 8),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : list.isEmpty
                        ? const Center(
                            child: Text('برچسبی ثبت نشده است',
                                style: TextStyle(color: Colors.grey)))
                        : ListView.builder(
                            itemCount: list.length,
                            itemBuilder: (c, i) {
                              final r = list[i];
                              return ListTile(
                                dense: true,
                                leading: const Icon(Icons.label_outline,
                                    size: 18),
                                title: Text('${r['title']}',
                                    style: const TextStyle(fontSize: 13.5)),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'ویرایش',
                                      icon: const Icon(Icons.edit_outlined,
                                          size: 18),
                                      onPressed: () => _rename(r),
                                    ),
                                    IconButton(
                                      tooltip: 'حذف',
                                      icon: Icon(Icons.delete_outline,
                                          size: 18,
                                          color: Colors.red.shade400),
                                      onPressed: () => _delete(r),
                                    ),
                                  ],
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
            child: const Text('بستن'),
          ),
        ],
      ),
    );
  }
}
