/// تعاریف پایه (نسخه ۰.۱۵) — انبارها، صندوق‌ها، حساب‌های بانکی، واحدها، فروشندگان
/// v3.6.5 — تب «برچسب‌ها» (مدیریت متمرکز برچسب‌ها — آیتم ۲) + ارتقای تب فروشندگان
/// (نمایش/جستجوی یادداشت و برچسب‌ها + چاپ PDF لیست — آیتم‌های ۱، ۲، ۳)
library;

import 'package:flutter/material.dart';

import '../../core/repos_accounting.dart';
import '../../core/services/app_session.dart';
import '../../core/services/list_print_service.dart';
import '../../core/services/xlsx_export_service.dart'; // v3.6.6 (آیتم ۵)
import '../../core/services/export_saver.dart';
import '../../shared/widgets/perm.dart';
import '../../core/utils.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/searchable_pick.dart';

class DefinitionsPage extends StatefulWidget {
  const DefinitionsPage({super.key});
  @override
  State<DefinitionsPage> createState() => _DefinitionsPageState();
}

class _DefinitionsPageState extends State<DefinitionsPage> {
  int tab = 0;
  bool loading = true;
  List<Map<String, Object?>> units = [];
  List<Map<String, Object?>> vendors = [];
  List<Map<String, Object?>> warehouses = [];
  List<Map<String, Object?>> cashboxes = [];
  List<Map<String, Object?>> banks = [];
  List<Map<String, Object?>> labelRows = [];
  String vendorQuery = '';
  int labelScope = 0;
  static const labelScopes = ['customer', 'vendor', 'user', 'part'];
  static const labelScopeLabels = {
    'customer': 'مشتریان',
    'vendor': 'فروشندگان',
    'user': 'کاربران و همکاران',
    'part': 'کالاها',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      final u = await AccountingRepo.units();
      final v = await AccountingRepo.vendors(q: vendorQuery);
      final w = await AccountingRepo.warehouses();
      final c = await AccountingRepo.cashboxes();
      final b = await AccountingRepo.bankAccounts();
      final l = await AccountingRepo.labels();
      if (!mounted) return;
      setState(() {
        units = u;
        vendors = v;
        warehouses = w;
        cashboxes = c;
        banks = b;
        labelRows = l;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => loading = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  Future<void> _textDialog(String title, String label, String initial,
      Future<void> Function(String) onSave) async {
    if (!PermGuard.edit(context, AppSession.I, 'page.settings',
        sectionLabel: 'ثبت/ویرایش تعاریف پایه')) return;
    final ctrl = TextEditingController(text: initial);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title, style: const TextStyle(fontSize: 15)),
          content: TextField(
              controller: ctrl,
              decoration: InputDecoration(labelText: label)),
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
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      await onSave(ctrl.text.trim());
      _load();
    }
  }

  // ── سربرگ انبارها ──
  Widget _warehousesTab() {
    const kinds = {
      'central': 'مرکزی',
      'side': 'جانبی',
      'scrap': 'ضایعات',
    };
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(8),
        child: Wrap(children: [
          for (final e in kinds.entries)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.add, size: 16),
                label: Text('انبار ${e.value}'),
                onPressed: () => _textDialog(
                    'تعریف انبار ${e.value}', 'نام انبار', '', (v) async {
                  await AccountingRepo.addWarehouse(v, e.key);
                }),
              ),
            ),
        ]),
      ),
      Expanded(
        child: ListView(children: [
          for (final w in warehouses)
            ListTile(
              leading: Icon(
                w['kind'] == 'central'
                    ? Icons.warehouse
                    : w['kind'] == 'scrap'
                        ? Icons.delete_outline
                        : Icons.call_split,
                size: 20,
              ),
              title: Text('${w['name']}'),
              subtitle: Text('نوع: ${kinds[w['kind']] ?? w['kind']}',
                  style: const TextStyle(fontSize: 12)),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline, size: 19),
                onPressed: () async {
                  if (!PermGuard.delete(context, AppSession.I, 'page.settings',
                      sectionLabel: 'حذف انبار')) return;
                  await AccountingRepo.deleteWarehouse(w['id'] as int);
                  _load();
                },
              ),
            ),
        ]),
      ),
    ]);
  }

  // ── سربرگ صندوق‌ها ──
  Widget _cashboxesTab() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(8),
        child: OutlinedButton.icon(
          icon: const Icon(Icons.add, size: 16),
          label: const Text('تعریف صندوق جدید'),
          onPressed: () => _textDialog('تعریف صندوق', 'نام صندوق', '',
              (v) async => AccountingRepo.addCashbox(v, 0)),
        ),
      ),
      Expanded(
        child: ListView(children: [
          for (final c in cashboxes)
            ListTile(
              leading: const Icon(Icons.payments, size: 20),
              title: Text('${c['name']}'),
              subtitle: Text(
                  'موجودی فعلی: ${moneyToman((c['balance'] ?? 0) as num)} — موجودی اول دوره: ${moneyToman((c['opening_balance'] ?? 0) as num)}',
                  style: const TextStyle(fontSize: 12)),
              trailing: Wrap(children: [
                IconButton(
                  tooltip: 'اصلاح موجودی اول دوره',
                  icon: const Icon(Icons.edit, size: 18),
                  onPressed: () => _textDialog('موجودی اول دوره', 'مبلغ (تومان)',
                      '${c['opening_balance']}', (v) async {
                    final n = int.tryParse(toEnglishDigits(v)) ?? 0;
                    final diff = n - ((c['opening_balance'] ?? 0) as num).toInt();
                    await AccountingRepo.updateCashbox(c['id'] as int, {
                      'opening_balance': n,
                      'balance':
                          ((c['balance'] ?? 0) as num).toInt() + diff,
                    });
                  }),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 19),
                  onPressed: () async {
                    if (!PermGuard.delete(context, AppSession.I, 'page.settings',
                        sectionLabel: 'حذف صندوق')) return;
                    await AccountingRepo.deleteCashbox(c['id'] as int);
                    _load();
                  },
                ),
              ]),
            ),
        ]),
      ),
    ]);
  }

  // ── سربرگ حساب‌های بانکی ──
  Future<void> _bankDialog([Map<String, Object?>? edit]) async {
    if (!PermGuard.edit(context, AppSession.I, 'page.settings',
        sectionLabel: 'ثبت/ویرایش حساب بانکی')) return;
    final name = TextEditingController(text: '${edit?['name'] ?? ''}');
    final owner = TextEditingController(text: '${edit?['owner'] ?? ''}');
    final acc = TextEditingController(text: '${edit?['account_no'] ?? ''}');
    final sheba = TextEditingController(text: '${edit?['sheba'] ?? ''}');
    final card = TextEditingController(text: '${edit?['card_no'] ?? ''}');
    final open = TextEditingController(text: '${edit?['opening_balance'] ?? 0}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(edit == null ? 'حساب بانکی جدید' : 'ویرایش حساب بانکی',
              style: const TextStyle(fontSize: 15)),
          content: SizedBox(
            width: 360,
            child: ListView(shrinkWrap: true, children: [
              TextField(controller: name,
                  decoration: const InputDecoration(labelText: 'نام بانک')),
              TextField(controller: owner,
                  decoration: const InputDecoration(labelText: 'صاحب حساب')),
              TextField(controller: acc,
                  decoration: const InputDecoration(labelText: 'شماره حساب')),
              TextField(controller: sheba,
                  decoration: const InputDecoration(labelText: 'شماره شبا')),
              TextField(controller: card,
                  decoration: const InputDecoration(labelText: 'شماره کارت')),
              TextField(controller: open,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'موجودی اول دوره (تومان)')),
            ]),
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
    if (ok != true) return;
    final opening = int.tryParse(toEnglishDigits(open.text)) ?? 0;
    if (edit == null) {
      await AccountingRepo.addBankAccount({
        'name': name.text.trim(),
        'owner': owner.text.trim(),
        'account_no': acc.text.trim(),
        'sheba': sheba.text.trim(),
        'card_no': card.text.trim(),
        'opening_balance': opening,
      });
    } else {
      final old = ((edit['opening_balance'] ?? 0) as num).toInt();
      final diff = opening - old;
      await AccountingRepo.updateBank(edit['id'] as int, {
        'name': name.text.trim(),
        'owner': owner.text.trim(),
        'account_no': acc.text.trim(),
        'sheba': sheba.text.trim(),
        'card_no': card.text.trim(),
        'opening_balance': opening,
        'balance': ((edit['balance'] ?? 0) as num).toInt() + diff,
      });
    }
    _load();
  }

  Widget _banksTab() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(8),
        child: OutlinedButton.icon(
          icon: const Icon(Icons.add, size: 16),
          label: const Text('حساب بانکی جدید'),
          onPressed: () => _bankDialog(),
        ),
      ),
      Expanded(
        child: ListView(children: [
          for (final b in banks)
            ListTile(
              leading: const Icon(Icons.account_balance, size: 20),
              title: Text('${b['name']} — ${b['owner']}'),
              subtitle: Text(
                  'حساب: ${b['account_no']} | شبا: ${b['sheba']} | کارت: ${b['card_no']}\n'
                  'موجودی: ${moneyToman((b['balance'] ?? 0) as num)}',
                  style: const TextStyle(fontSize: 11.5, height: 1.6)),
              isThreeLine: true,
              trailing: Wrap(children: [
                IconButton(
                  icon: const Icon(Icons.edit, size: 18),
                  onPressed: () => _bankDialog(b),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 19),
                  onPressed: () async {
                    if (!PermGuard.delete(context, AppSession.I, 'page.settings',
                        sectionLabel: 'حذف حساب بانکی')) return;
                    await AccountingRepo.deleteBank(b['id'] as int);
                    _load();
                  },
                ),
              ]),
            ),
        ]),
      ),
    ]);
  }

  // ── سربرگ واحدها ──
  Widget _unitsTab() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(8),
        child: OutlinedButton.icon(
          icon: const Icon(Icons.add, size: 16),
          label: const Text('تعریف واحد جدید'),
          onPressed: () => _textDialog('تعریف واحد', 'نام واحد (عدد، کیلو، جعبه…)',
              '', (v) async => AccountingRepo.addUnit(v)),
        ),
      ),
      Expanded(
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final u in units)
              InputChip(
                label: Text('${u['name']}'),
                onDeleted: () async {
                  await AccountingRepo.deleteUnit(u['id'] as int);
                  _load();
                },
                onPressed: null,
              ),
          ],
        ),
      ),
    ]);
  }

  // ── سربرگ فروشندگان — v3.6.5: برچسب‌ها + یادداشت در فرم و لیست ──
  Future<void> _vendorDialog([Map<String, Object?>? edit]) async {
    if (!PermGuard.edit(context, AppSession.I, 'page.settings',
        sectionLabel: 'ثبت/ویرایش فروشنده')) return;
    final name = TextEditingController(text: '${edit?['name'] ?? ''}');
    final phone = TextEditingController(text: '${edit?['phone'] ?? ''}');
    final nid = TextEditingController(text: '${edit?['national_id'] ?? ''}');
    final note = TextEditingController(text: '${edit?['note'] ?? ''}');
    List<String> vTags =
        '${edit?['tags'] ?? ''}'.split(RegExp(r'[,،]')).where((s) => s.trim().isNotEmpty).map((s) => s.trim()).toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx2, setD) => AlertDialog(
            title: Text(edit == null ? 'فروشنده جدید' : 'ویرایش فروشنده',
                style: const TextStyle(fontSize: 15)),
            content: SizedBox(
              width: 400,
              child: ListView(shrinkWrap: true, children: [
                TextField(controller: name,
                    decoration: const InputDecoration(labelText: 'نام فروشنده')),
                TextField(controller: phone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'تلفن')),
                TextField(controller: nid,
                    decoration: const InputDecoration(
                        labelText: 'کد ملی / شناسه')),
                const SizedBox(height: 8),
                LabelsPickField(
                  label: 'برچسب‌ها (از مدیریت برچسب‌ها)',
                  selected: vTags,
                  onPick: () async {
                    final opts = await AccountingRepo.labelTitles('vendor');
                    final sel = await showMultiPickDialog(
                      ctx2,
                      title: 'انتخاب برچسب فروشنده',
                      options: opts,
                      initial: vTags,
                      onAddNew: (t) async =>
                          AccountingRepo.addLabel(t, 'vendor'),
                      manageScope: 'vendor', // v3.6.6 (آیتم ۷)
                    );
                    if (sel != null) setD(() => vTags = sel);
                  },
                ),
                const SizedBox(height: 8),
                TextField(controller: note, maxLines: 2,
                    decoration: const InputDecoration(labelText: 'یادداشت')),
              ]),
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
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    final m = {
      'name': name.text.trim(),
      'phone': phone.text.trim(),
      'national_id': nid.text.trim(),
      'tags': vTags.join('، '),
      'note': note.text.trim(),
    };
    if (edit == null) {
      await AccountingRepo.addVendor(m);
    } else {
      await AccountingRepo.updateVendor(edit['id'] as int, m);
    }
    _load();
  }

  /// چاپ PDF لیست فروشندگان (آیتم ۳)
  Future<void> _printVendors() async {
    if (!mounted) return;
    await ListPrintService.printList(
      context,
      title: 'فهرست فروشندگان',
      fileName: 'vendors',
      subtitle: vendorQuery.isEmpty ? null : 'جستجو: $vendorQuery',
      columns: ['نام', 'تلفن', 'کد ملی / شناسه', 'برچسب‌ها', 'یادداشت'],
      rows: [
        for (final v in vendors)
          [
            '${v['name']}',
            '${v['phone']}',
            '${v['national_id']}',
            '${v['tags'] ?? ''}',
            '${v['note'] ?? ''}',
          ],
      ],
    );
  }

  /// v3.6.6 (آیتم ۵) — خروجی اکسل کامل فروشندگان
  Future<void> _exportVendorsExcel() async {
    try {
      final bytes = await XlsxExportService.buildAsync(
        'فهرست فروشندگان',
        const [
          'ردیف', 'نام فروشنده', 'تلفن', 'کد ملی / شناسه',
          'برچسب‌ها', 'یادداشت', 'تاریخ ثبت',
        ],
        [
          for (var i = 0; i < vendors.length; i++)
            [
              '${i + 1}',
              '${vendors[i]['name']}',
              '${vendors[i]['phone'] ?? ''}',
              '${vendors[i]['national_id'] ?? ''}',
              '${vendors[i]['tags'] ?? ''}',
              '${vendors[i]['note'] ?? ''}',
              '${vendors[i]['created_at'] ?? ''}',
            ]
        ],
      );
      final path = await ExportSaver.saveBytes(context, bytes, 'vendors.xlsx');
      if (!mounted) return;
      if (path != null) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('اکسل ذخیره شد: $path')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('خطا در ساخت اکسل: $e'),
        backgroundColor: Colors.red,
      ));
    }
  }

  Widget _vendorsTab() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(8),
        child: Wrap(spacing: 8, children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.add, size: 16),
            label: const Text('فروشنده جدید'),
            onPressed: () => _vendorDialog(),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.print, size: 16),
            label: const Text('چاپ PDF لیست'),
            onPressed: _printVendors,
          ),
          // v3.6.6 (آیتم ۵) — خروجی اکسل فروشندگان (پیش‌تر اصلاً وجود نداشت)
          OutlinedButton.icon(
            icon: const Icon(Icons.table_view, size: 16),
            label: const Text('خروجی اکسل'),
            onPressed: _exportVendorsExcel,
          ),
          SizedBox(
            width: 220,
            child: TextField(
              decoration: const InputDecoration(
                  labelText: 'جستجو (نام، تلفن، کد ملی، برچسب، یادداشت)',
                  isDense: true,
                  prefixIcon: Icon(Icons.search, size: 18)),
              onSubmitted: (v) {
                vendorQuery = v;
                _load();
              },
            ),
          ),
        ]),
      ),
      Expanded(
        child: ListView(children: [
          for (final v in vendors)
            ListTile(
              leading: const Icon(Icons.store, size: 20),
              title: Text('${v['name']}'),
              subtitle: Text(
                'تلفن: ${v['phone']} | کد ملی: ${v['national_id']}'
                '${'${v['tags'] ?? ''}'.trim().isEmpty ? '' : ' | برچسب‌ها: ${v['tags']}'}'
                '${'${v['note'] ?? ''}'.trim().isEmpty ? '' : '\nیادداشت: ${v['note']}'}',
                style: const TextStyle(fontSize: 12, height: 1.5),
              ),
              isThreeLine:
                  '${v['note'] ?? ''}'.trim().isNotEmpty ||
                      '${v['tags'] ?? ''}'.trim().isNotEmpty,
              trailing: Wrap(children: [
                IconButton(
                  tooltip: 'چاپ PDF',
                  icon: const Icon(Icons.picture_as_pdf, size: 19),
                  onPressed: () async {
                    await ListPrintService.printList(
                      context,
                      title: 'مشخصات فروشنده — ${v['name']}',
                      fileName: 'vendor_${v['id']}',
                      columns: ['مورد', 'مقدار'],
                      rows: [
                        ['نام', '${v['name']}'],
                        ['تلفن', '${v['phone']}'],
                        ['کد ملی / شناسه', '${v['national_id']}'],
                        ['برچسب‌ها', '${v['tags'] ?? ''}'],
                        ['یادداشت', '${v['note'] ?? ''}'],
                      ],
                    );
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.edit, size: 18),
                  onPressed: () => _vendorDialog(v),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 19),
                  onPressed: () async {
                    if (!PermGuard.delete(context, AppSession.I, 'page.settings',
                        sectionLabel: 'حذف فروشنده')) return;
                    // هشدار دومرحله‌ای (قاعده ۹)
                    final okc = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => Directionality(
                        textDirection: TextDirection.rtl,
                        child: AlertDialog(
                          title: const Text('حذف فروشنده'),
                          content: Text(
                              '«${v['name']}» حذف شود؟ این عمل قابل بازگشت نیست.'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('انصراف')),
                            FilledButton(
                                style: FilledButton.styleFrom(
                                    backgroundColor: Colors.red),
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('حذف')),
                          ],
                        ),
                      ),
                    );
                    if (okc != true) return;
                    final done =
                        await AccountingRepo.deleteVendorIfNoDocs(v['id'] as int);
                    if (!mounted) return;
                    if (!done) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text(
                              'این فروشنده دارای فاکتور خرید است و حذف نشد.'),
                          backgroundColor: Colors.orange));
                    } else {
                      _load();
                    }
                  },
                ),
              ]),
            ),
        ]),
      ),
    ]);
  }

  // ── سربرگ برچسب‌ها (v3.6.5 — آیتم ۲) ──
  Widget _labelsTab() {
    final scope = labelScopes[labelScope];
    final rows =
        labelRows.where((r) => r['scope'] == scope).toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(8),
        child: Wrap(spacing: 6, children: [
          for (var i = 0; i < labelScopes.length; i++)
            ChoiceChip(
              label: Text(labelScopeLabels[labelScopes[i]]!),
              selected: labelScope == i,
              onSelected: (_) => setState(() => labelScope = i),
            ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.add, size: 16),
            label: Text(
                'برچسب جدید برای ${labelScopeLabels[scope]}'),
            onPressed: () => _textDialog(
                'برچسب جدید — ${labelScopeLabels[scope]}',
                'عنوان برچسب', '', (v) async {
              await AccountingRepo.addLabel(v, scope);
            }),
          ),
        ]),
      ),
      Expanded(
        child: rows.isEmpty
            ? const Center(
                child: Text('برچسبی ثبت نشده — دکمه «برچسب جدید» را بزنید',
                    style: TextStyle(color: Colors.grey)))
            : ListView(children: [
                for (final r in rows)
                  ListTile(
                    leading: const Icon(Icons.label_outline, size: 20),
                    title: Text('${r['title']}'),
                    trailing: Wrap(children: [
                      IconButton(
                        tooltip: 'ویرایش',
                        icon: const Icon(Icons.edit, size: 18),
                        onPressed: () => _textDialog(
                            'ویرایش برچسب', 'عنوان برچسب', '${r['title']}',
                            (v) async =>
                                AccountingRepo.updateLabel(r['id'] as int, v)),
                      ),
                      IconButton(
                        tooltip: 'حذف',
                        icon: const Icon(Icons.delete_outline, size: 19),
                        onPressed: () async {
                          if (!PermGuard.delete(
                              context, AppSession.I, 'page.settings',
                              sectionLabel: 'حذف برچسب')) return;
                          // هشدار دومرحله‌ای — حذف برچسب از اسناد حذف نمی‌شود،
                          // فقط از فهرست مدیریت؛ روی متن ثبت‌شده اثری ندارد
                          final okc = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => Directionality(
                              textDirection: TextDirection.rtl,
                              child: AlertDialog(
                                title: const Text('حذف برچسب'),
                                content: Text(
                                    'برچسب «${r['title']}» از فهرست مدیریت حذف شود؟\n'
                                    'متن برچسبِ ثبت‌شده روی رکوردها دست‌نخورده می‌ماند.'),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.pop(ctx, false),
                                      child: const Text('انصراف')),
                                  FilledButton(
                                      style: FilledButton.styleFrom(
                                          backgroundColor: Colors.red),
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('حذف')),
                                ],
                              ),
                            ),
                          );
                          if (okc != true) return;
                          await AccountingRepo.deleteLabel(r['id'] as int);
                          _load();
                        },
                      ),
                    ]),
                  ),
              ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    const tabs = [
      'انبارها',
      'صندوق‌ها',
      'حساب‌های بانکی',
      'واحدها',
      'فروشندگان',
      'برچسب‌ها',
    ];
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.category, size: 20),
          const SizedBox(width: 8),
          AppText('تعاریف پایه',
              style: Theme.of(context).textTheme.titleLarge),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 6, children: [
          for (var i = 0; i < tabs.length; i++)
            ChoiceChip(
              label: Text(tabs[i]),
              selected: tab == i,
              onSelected: (_) => setState(() => tab = i),
            ),
        ]),
        const SizedBox(height: 8),
        Expanded(child: [
          _warehousesTab(),
          _cashboxesTab(),
          _banksTab(),
          _unitsTab(),
          _vendorsTab(),
          _labelsTab(),
        ][tab]),
      ]),
    );
  }
}
