/// CRM مشتریان (F-07) — جستجو، افزودن/ویرایش، تاریخچه سفارش‌ها
/// v3.6.5 — آیتم ۲: برچسب‌های چندگانه از مدیریت برچسب‌ها + یادداشت |
/// آیتم ۳: دکمه‌های چاپ PDF و حذف در هر سطر (با کنترل دسترسی + هشدار دومرحله‌ای)
library;

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/repos.dart';
import '../../core/repos_accounting.dart';
import '../../core/services/app_session.dart';
import '../../core/services/list_print_service.dart';
import '../../core/services/xlsx_export_service.dart'; // v3.6.6 (آیتم ۵)
import '../../core/services/export_saver.dart';
import '../../shared/widgets/perm.dart';
import '../../shared/widgets/searchable_pick.dart';
import '../../core/utils.dart';
import '../../shared/widgets/data_table_pro.dart';
import '../tickets/ticket_detail.dart';

class CustomersPage extends StatefulWidget {
  const CustomersPage({super.key});

  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomerRow {
  final Customer c;
  _CustomerRow(this.c);
}

class _CustomersPageState extends State<CustomersPage> {
  List<_CustomerRow> list = [];
  String q = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await CustomerRepo.search(q);
    if (mounted) setState(() => list = l.map(_CustomerRow.new).toList());
  }

  Future<void> _openEditor([Customer? c]) async {
    if (!PermGuard.edit(context, AppSession.I, 'page.customers',
        sectionLabel: 'ثبت/ویرایش مشتری')) return;
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => _CustomerDialog(customer: c),
    );
    if (result == true) _load();
  }

  /// v3.6.5 (آیتم ۳) — حذف مشتری با هشدار دومرحله‌ای و کنترل دسترسی
  Future<void> _deleteCustomer(_CustomerRow r) async {
    if (!PermGuard.delete(context, AppSession.I, 'page.customers',
        sectionLabel: 'حذف مشتری')) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف مشتری'),
          content: Text(
              'مشتری «${r.c.name}» حذف شود؟\nاگر سفارش یا فاکتوری برای این مشتری ثبت شده باشد، حذف انجام نمی‌شود.'),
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
    if (ok != true || r.c.id == null) return;
    final done = await CustomerRepo.deleteIfNoDocs(r.c.id!);
    if (!mounted) return;
    if (done) {
      _load();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'این مشتری دارای سفارش/فاکتور ثبت‌شده است و حذف نشد — ابتدا اسناد را مدیریت کنید.'),
        backgroundColor: Colors.orange,
      ));
    }
  }

  /// v3.6.5 (آیتم ۳) — چاپ PDF مشخصات مشتری
  Future<void> _printCustomer(_CustomerRow r) async {
    await ListPrintService.printList(
      context,
      title: 'مشخصات مشتری — ${r.c.name}',
      fileName: 'customer_${r.c.id}',
      columns: ['مورد', 'مقدار'],
      rows: [
        ['نام و نام خانوادگی', r.c.name],
        ['نام پدر', r.c.fatherName],
        ['شماره ملی', toPersianDigits(r.c.nationalId)],
        ['تلفن', toPersianDigits(r.c.phone)],
        ['آدرس', r.c.address],
        ['برچسب‌ها', r.c.tags.isEmpty ? r.c.tag : r.c.tags],
        ['یادداشت', r.c.note],
        ['تاریخ ثبت', shamsiDate(DateTime.tryParse(r.c.createdAt) ?? DateTime.now())],
      ],
    );
  }

  /// v3.6.6 (آیتم ۵) — خروجی اکسل کامل مشتریان (پیش‌تر اصلاً وجود نداشت)
  Future<void> _exportExcel() async {
    try {
      final bytes = await XlsxExportService.buildAsync(
        'فهرست مشتریان',
        const [
          'ردیف', 'نام و نام خانوادگی', 'نام پدر', 'تلفن', 'کد/شناسه ملی',
          'آدرس', 'برچسب‌ها', 'یادداشت', 'تاریخ ثبت',
        ],
        [
          for (var i = 0; i < list.length; i++)
            [
              '${i + 1}',
              list[i].c.name,
              list[i].c.fatherName,
              list[i].c.phone,
              list[i].c.nationalId,
              list[i].c.address,
              list[i].c.tags.isEmpty ? list[i].c.tag : list[i].c.tags,
              list[i].c.note,
              shamsiDate(DateTime.tryParse(list[i].c.createdAt) ?? DateTime.now()),
            ]
        ],
      );
      final path = await ExportSaver.saveBytes(context, bytes, 'customers.xlsx');
      if (path != null && mounted) {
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

  @override
  Widget build(BuildContext context) {
    // v3.5 (فاز D) — گارد عمق مسیر: کاربر لاگین‌شده بدون مجوز view انکار می‌شود
    final _me = AppSession.I.currentUser;
    final _denied = _me != null &&
        !(_me.isAdmin || _me.canView('customers') || _me.can('page.customers'));
    if (_denied) {
      return const DeniedAccessPage(label: 'مشتریان');
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText:
                          'جستجو با نام، تلفن، کد ملی، برچسب یا یادداشت',
                    ),
                    onChanged: (v) {
                      q = v;
                      _load();
                    },
                  ),
                ),
                const SizedBox(width: 10),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _exportExcel,
                  icon: const Icon(Icons.table_view, size: 17),
                  label: const Text('خروجی اکسل'),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: () => _openEditor(),
                  icon: const Icon(Icons.person_add),
                  label: const Text('مشتری جدید'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: list.isEmpty
                  ? const Center(child: Text('مشتری‌ای ثبت نشده است'))
                  : SingleChildScrollView(
                      child: DataTablePro<_CustomerRow>(
                        rows: list,
                            tableId: 'customers',
                        searchIndex: (r) =>
                            '${r.c.name} ${r.c.phone} ${r.c.nationalId} ${r.c.tag} ${r.c.tags} ${r.c.note} ${r.c.address} ${r.c.fatherName}',
                        onRowTap: (r) {
                          Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => CustomerHistoryPage(customerId: r.c.id!),
                          ));
                        },
                        columns: [
                          ProColumn<_CustomerRow>(
                            label: 'نام',
                            display: (r) => r.c.name,
                            width: 180,
                          ),
                          ProColumn<_CustomerRow>(
                            label: 'تلفن',
                            display: (r) => toPersianDigits(r.c.phone),
                            width: 130,
                          ),
                          ProColumn<_CustomerRow>(
                            label: 'کد ملی',
                            display: (r) => toPersianDigits(r.c.nationalId),
                            width: 120,
                          ),
                          ProColumn<_CustomerRow>(
                            label: 'برچسب‌ها',
                            display: (r) =>
                                (r.c.tags.isEmpty ? r.c.tag : r.c.tags).isEmpty
                                    ? '—'
                                    : (r.c.tags.isEmpty ? r.c.tag : r.c.tags),
                            width: 150,
                            filterable: true,
                          ),
                          ProColumn<_CustomerRow>(
                            label: 'یادداشت',
                            display: (r) => r.c.note.isEmpty ? '—' : r.c.note,
                            width: 150,
                          ),
                        ],
                        // v3.6.5 (آیتم ۳) — سه دکمه استاندارد هر سطر: چاپ PDF، ویرایش، حذف
                        // (ستون‌های اکشن جدا — الگوی رسمی K-4 بدون سرریز)
                        actionColumns: [
                          ProActionColumn<_CustomerRow>(
                            label: 'چاپ',
                            width: 50,
                            builder: (r) => IconButton(
                              tooltip: 'چاپ PDF',
                              icon:
                                  const Icon(Icons.picture_as_pdf, size: 19),
                              onPressed: () => _printCustomer(r),
                            ),
                          ),
                          ProActionColumn<_CustomerRow>(
                            label: 'ویرایش',
                            width: 50,
                            builder: (r) => IconButton(
                              tooltip: 'ویرایش',
                              icon: const Icon(Icons.edit, size: 19),
                              onPressed: () => _openEditor(r.c),
                            ),
                          ),
                          ProActionColumn<_CustomerRow>(
                            label: 'حذف',
                            width: 50,
                            builder: (r) => IconButton(
                              tooltip: 'حذف',
                              icon:
                                  const Icon(Icons.delete_outline, size: 19),
                              onPressed: () => _deleteCustomer(r),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomerDialog extends StatefulWidget {
  final Customer? customer;
  const _CustomerDialog({this.customer});

  @override
  State<_CustomerDialog> createState() => _CustomerDialogState();
}

class _CustomerDialogState extends State<_CustomerDialog> {
  late final name = TextEditingController(text: widget.customer?.name ?? '');
  late final father = TextEditingController(text: widget.customer?.fatherName ?? '');
  late final nid = TextEditingController(text: widget.customer?.nationalId ?? '');
  late final phone = TextEditingController(text: widget.customer?.phone ?? '');
  late final address = TextEditingController(text: widget.customer?.address ?? '');
  late final note = TextEditingController(text: widget.customer?.note ?? '');
  // v3.6.5 — برچسب‌های چندگانه از فهرست مدیریت برچسب‌ها (سازگار با ستون tag قدیمی)
  List<String> cTags = <String>[];

  @override
  void initState() {
    super.initState();
    final c = widget.customer;
    final tagsRaw = (c?.tags ?? '').isNotEmpty ? c!.tags : (c?.tag ?? '');
    cTags = tagsRaw
        .split(RegExp(r'[,،]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  @override
  void dispose() {
    for (final c in [name, father, nid, phone, address, note]) {
      c.dispose();
    }
    super.dispose();
  }

  /// باز کردن انتخابگر چندگانه برچسب‌ها — گزینه‌ها از جدول labels + افزودن در لحظه
  /// v3.6.6 (آیتم ۷) — دکمه «مدیریت برچسب‌ها» (ویرایش/حذف) داخل همین دیالوگ
  Future<void> _pickTags() async {
    var opts = await AccountingRepo.labelTitles('customer');
    if (!mounted) return;
    final sel = await showMultiPickDialog(
      context,
      title: 'انتخاب برچسب مشتری',
      options: opts,
      initial: cTags,
      onAddNew: (t) async => AccountingRepo.addLabel(t, 'customer'),
      manageScope: 'customer',
    );
    if (sel != null) setState(() => cTags = sel);
  }

  @override
  Widget build(BuildContext context) {
    // v3.5 (فاز D) — گارد عمق مسیر: کاربر لاگین‌شده بدون مجوز view انکار می‌شود
    final _me = AppSession.I.currentUser;
    final _denied = _me != null &&
        !(_me.isAdmin || _me.canView('customers') || _me.can('page.customers'));
    if (_denied) {
      return const DeniedAccessPage(label: 'تاریخچه مشتری');
    }
    return AlertDialog(
      title: Text(widget.customer == null ? 'مشتری جدید' : 'ویرایش مشتری'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _f(name, 'نام و نام خانوادگی *'),
              _f(father, 'نام پدر'),
              _f(nid, 'شماره ملی'),
              _f(phone, 'تلفن همراه'),
              _f(address, 'آدرس'),
              const SizedBox(height: 4),
              LabelsPickField(
                label: 'برچسب‌ها (از مدیریت برچسب‌ها)',
                selected: cTags,
                onPick: _pickTags,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: note,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'یادداشت'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('انصراف'),
        ),
        FilledButton(
          onPressed: () async {
            if (name.text.trim().isEmpty) return;
            // PROD-006 (v3.6.1) — تلفن اختیاری؛ ولی در صورت ورود باید معتبر باشد
            if (!isValidPhone(phone.text)) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('شماره تلفن معتبر نیست — خالی یا ۷ تا ۱۵ رقم'),
                backgroundColor: Colors.red,
              ));
              return;
            }
            final c = widget.customer ?? Customer(name: name.text.trim());
            c
              ..name = name.text.trim()
              ..fatherName = father.text.trim()
              ..nationalId = nid.text.trim()
              ..phone = phone.text.trim()
              ..address = address.text.trim()
              // سازگاری: ستون tag قدیمی با اولین برچسب هم‌گام می‌ماند
              // (توکن چاپ {tag} و خروجی اکسل نسخه‌های قبلی دست‌نخورده)
              ..tag = cTags.isEmpty ? '' : cTags.first
              ..tags = cTags.join('، ')
              ..note = note.text.trim();
            if (c.id == null) {
              await CustomerRepo.insert(c);
            } else {
              await CustomerRepo.update(c);
            }
            if (context.mounted) Navigator.pop(context, true);
          },
          child: const Text('ذخیره'),
        ),
      ],
    );
  }

  Widget _f(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(controller: c, decoration: InputDecoration(labelText: label)),
      );
}

/// تاریخچه مشتری — بخشی از CRM کامل
class CustomerHistoryPage extends StatelessWidget {
  final int customerId;
  const CustomerHistoryPage({super.key, required this.customerId});

  @override
  Widget build(BuildContext context) {
    // RBAC-003 (v3.6.1) — گارد عمق مسیر fail-closed: این صفحه از تاریخچه
    // مشتریان و پیوندهای داخلی باز می‌شود؛ بدون نشست/بدون دسترسی انکار است.
    return PermGuard.gate(
      user: AppSession.I.currentUser,
      pageKey: 'customers',
      sectionLabel: 'تاریخچه مشتری',
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('تاریخچه مشتری')),
        body: FutureBuilder<List<dynamic>>(
          future: _load(),
          builder: (context, snap) {
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final customer = snap.data![0] as Customer?;
            final tickets = snap.data![1] as List<Ticket>;
            if (customer == null) return const Center(child: Text('یافت نشد'));
            final countFa = toPersianDigits('${tickets.length}');
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(customer.name, style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 6),
                Text('تلفن: ${toPersianDigits(customer.phone)} — کد ملی: ${toPersianDigits(customer.nationalId)}'),
                Text('آدرس: ${customer.address}'),
                const Divider(height: 24),
                Text('سفارش‌ها ($countFa)',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                ...tickets.map((t) => ListTile(
                      title: Text('${t.code} — ${statusLabel(t.status)}'),
                      subtitle: Text('موعد تحویل: ${shamsiDate(t.dueDate)} — بیعانه: ${moneyToman(t.depositAmount)}'),
                      onTap: () {
                        Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => TicketDetailPage(ticketId: t.id!),
                        ));
                      },
                    )),
                if (tickets.isEmpty) const Text('هنوز سفارشی ثبت نشده است'),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<List<dynamic>> _load() async {
    final c = await CustomerRepo.byId(customerId);
    final dbTickets = await TicketRepo.all();
    final t = dbTickets.where((x) => x.customerId == customerId).toList();
    return [c, t];
  }
}
