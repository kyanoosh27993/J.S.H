/// لیست پذیرش‌ها (نسخه ۰.۱۵ — فاز ۵) — الگوی استاندارد همه لیست‌ها:
/// بازه تاریخی + جستجو/فیلتر/سورت/جمع + خروجی اکسل + چاپ + ویرایش/حذف
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/db/db.dart';
import '../../core/models.dart';
import '../../core/repos.dart';
import '../../core/services/app_session.dart';
import '../../shared/widgets/perm.dart';
import '../../core/utils.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/data_table_pro.dart';
import '../../shared/widgets/list_page_pro.dart';
import '../orders/orders_page.dart' show printTicketReceipt;
import '../intake/intake.dart';
import '../tickets/ticket_detail.dart';

// v2.1 — [onOpenForm] روی ویندوز: فرم پذیرش داخل شل رندر می‌شود تا
// سایدبار/منو باقی بمانند (گزارش کاربر: فرم فول‌اسکرین منو را می‌پوشاند).
class IntakeListPage extends StatefulWidget {
  final VoidCallback? onOpenForm;
  const IntakeListPage({super.key, this.onOpenForm});
  @override
  State<IntakeListPage> createState() => _IntakeListPageState();
}

class _IntakeListPageState extends State<IntakeListPage> {
  bool loading = true;
  List<Map<String, Object?>> rows = [];
  DateTime? from;
  DateTime? to;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      final db = await Db.instance();
      final where = <String>[];
      final args = <Object?>[];
      if (from != null) {
        where.add('t.intake_date >= ?');
        args.add(from!.toIso8601String());
      }
      if (to != null) {
        where.add('t.intake_date < ?');
        args.add(to!.add(const Duration(days: 1)).toIso8601String());
      }
      final list = await db.rawQuery('''
SELECT t.*, c.name customer_name, c.phone customer_phone, c.national_id customer_nid,
       c.tag customer_tag, d.model device_model, d.serial device_serial, d.category device_category,
       u.username assigned_name
FROM tickets t
LEFT JOIN customers c ON c.id = t.customer_id
LEFT JOIN devices d ON d.id = t.device_id
LEFT JOIN users u ON u.id = t.assigned_to
${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
ORDER BY t.intake_date DESC, t.id DESC''', args);
      if (!mounted) return;
      setState(() {
        rows = list;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => loading = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('خطا: $e')));
    }
  }

  Ticket _ticket(Map<String, Object?> r) => Ticket.fromMap(r);

  String _searchIdx(Map<String, Object?> r) =>
      '${r['code']} ${r['customer_name']} ${r['device_model']} ${r['defect']} ${r['status']}';

  static const Map<String, String> _statusFa = {
    'intake': 'پذیرش‌شده',
    'diagnosis': 'در حال بررسی',
    'waiting_parts': 'انتظار قطعه',
    'repair': 'در حال تعمیر',
    'ready': 'آماده تحویل',
    'delivered': 'تحویل‌شده',
  };

  Future<void> _delete(Map<String, Object?> r) async {
    if (!PermGuard.delete(context, AppSession.I, 'page.orders',
        sectionLabel: 'حذف پذیرش')) return;
    final id = r['id'] as int;
    final db = await Db.instance();
    final inv = await db.query('invoices',
        where: 'ticket_id=?', whereArgs: [id], limit: 1);
    final pay = await db.query('payments',
        where: 'ticket_id=?', whereArgs: [id], limit: 1);
    if (inv.isNotEmpty || pay.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'این سفارش فاکتور یا پرداخت دارد؛ برای حفظ صحت حسابداری حذف مستقیم مجاز نیست')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف پذیرش', style: TextStyle(fontSize: 15)),
          content:
              Text('سفارش «${r['code']}» و اقلام آن حذف شود؟ این کار بازگشت‌ناپذیر است.'),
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
    await db.delete('ticket_items', where: 'ticket_id=?', whereArgs: [id]);
    await db
        .delete('ticket_status_log', where: 'ticket_id=?', whereArgs: [id]);
    await db.delete('tickets', where: 'id=?', whereArgs: [id]);
    _load();
  }

  Future<void> _openDetail(Map<String, Object?> r) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => TicketDetailPage(ticketId: r['id'] as int)),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.reorder_rounded, size: 20),
          const SizedBox(width: 8),
          AppText('لیست پذیرش‌ها',
              style: Theme.of(context).textTheme.titleLarge),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: ListPagePro<Map<String, Object?>>(
            rows: rows,
            tableId: 'intake_list',
            searchIndex: _searchIdx,
            from: from,
            to: to,
            onRangeChanged: (f, t) {
              setState(() {
                from = f;
                to = t;
              });
              _load();
            },
            excelTitle: 'لیست پذیرش‌ها',
            excelBaseName: 'intake-list',
            // v3.6.6 (آیتم ۵) — خروجی اکسل کامل: همه اطلاعات مشتری/دستگاه/سفارش
            // (پیش‌تر فقط ۸ ستون مقدماتی بود و اکثر داده‌ها در اکسل نمی‌آمد)
            excelRows: (rs) => excelTable(
              const [
                'ردیف', 'کد سفارش', 'تاریخ پذیرش', 'تاریخ تحویل', 'ساعت تحویل',
                'مشتری', 'تلفن', 'کد/شناسه ملی', 'برچسب مشتری',
                'دستگاه', 'دسته', 'شماره سریال', 'عیب اعلامی', 'وضعیت ظاهری',
                'الگوی قفل', 'لوازم همراه', 'وضعیت سفارش', 'مسئول',
                'بیعانه', 'قیمت احتمالی',
              ],
              [
                for (var ri = 0; ri < rs.length; ri++)
                  [
                    '${ri + 1}',
                    '${rs[ri]['code']}',
                    shamsiDate(DateTime.tryParse('${rs[ri]['intake_date']}') ?? DateTime.now()),
                    ('${rs[ri]['due_date']}'.isEmpty)
                        ? 'اعلام می‌گردد'
                        : shamsiDate(DateTime.tryParse('${rs[ri]['due_date']}') ?? DateTime.now()),
                    '${rs[ri]['due_time'] ?? ''}',
                    '${rs[ri]['customer_name'] ?? ''}',
                    '${rs[ri]['customer_phone'] ?? ''}',
                    '${rs[ri]['customer_nid'] ?? ''}',
                    '${rs[ri]['customer_tag'] ?? ''}',
                    '${rs[ri]['device_model'] ?? ''}',
                    '${rs[ri]['device_category'] ?? ''}',
                    '${rs[ri]['device_serial'] ?? ''}',
                    '${rs[ri]['defect'] ?? ''}',
                    '${rs[ri]['phone_state'] ?? ''}',
                    '${rs[ri]['lock_pattern'] ?? ''}',
                    '${rs[ri]['accessories'] ?? ''}',
                    _statusFa['${rs[ri]['status']}'] ?? '${rs[ri]['status']}',
                    '${rs[ri]['assigned_name'] ?? ''}',
                    '${(rs[ri]['deposit_amount'] ?? 0)}',
                    '${(rs[ri]['estimate_amount'] ?? 0)}',
                  ],
              ],
              [
                'جمع', '', '', '', '', '', '', '', '', '', '', '', '', '', '', '', '', '',
                '${rs.fold<int>(0, (s, r) => s + ((r['deposit_amount'] ?? 0) as num).toInt())}',
                '${rs.fold<int>(0, (s, r) => s + ((r['estimate_amount'] ?? 0) as num).toInt())}',
              ],
            ),
            actions: [
              FilledButton.icon(
                icon: const Icon(Icons.add, size: 17),
                label: const Text('ثبت پذیرش جدید'),
                onPressed: () async {
                  if (!PermGuard.edit(context, AppSession.I, 'page.orders',
                      sectionLabel: 'ثبت پذیرش جدید')) return;
                  final open = widget.onOpenForm;
                  if (open != null &&
                      defaultTargetPlatform == TargetPlatform.windows) {
                    // ویندوز: داخل شل — سایدبار باقی می‌ماند
                    open();
                  } else {
                    // موبایل/تست: مسیر تمام‌صفحه (رفتار موبایل دست‌نخورده)
                    await Navigator.push(context,
                        MaterialPageRoute(builder: (_) => const IntakePage()));
                  }
                  _load();
                },
              ),
            ],
            columns: [
              ProColumn(label: 'کد سفارش',
                  display: (r) => '${r['code']}', width: 110),
              ProColumn(label: 'مشتری',
                  display: (r) => '${r['customer_name']}', width: 140),
              ProColumn(label: 'دستگاه',
                  display: (r) => '${r['device_model']}', width: 130),
              ProColumn(label: 'تاریخ پذیرش',
                  display: (r) =>
                      shamsiDate(DateTime.tryParse('${r['intake_date']}') ?? DateTime.now()),
                  width: 110),
              ProColumn(label: 'مرحله',
                  display: (r) => _statusFa['${r['status']}'] ?? '${r['status']}',
                  filterable: true, width: 120),
              ProColumn(label: 'مسئول',
                  display: (r) => '${r['assigned_name'] ?? '—'}', width: 110),
              ProColumn(label: 'بیعانه',
                  display: (r) => moneyToman((r['deposit_amount'] ?? 0) as num),
                  numeric: (r) => ((r['deposit_amount'] ?? 0) as num).toInt(), width: 110),
              ProColumn(label: 'قیمت احتمالی',
                  display: (r) => moneyToman((r['estimate_amount'] ?? 0) as num),
                  numeric: (r) => ((r['estimate_amount'] ?? 0) as num).toInt(), width: 120),
            ],
            rowAction: (r) => Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: 'چاپ رسید / PDF',
                icon: const Icon(Icons.picture_as_pdf, size: 19),
                onPressed: () => printTicketReceipt(context, _ticket(r)),
              ),
              IconButton(
                tooltip: 'جزئیات و ویرایش',
                icon: const Icon(Icons.edit_note, size: 19),
                onPressed: () => _openDetail(r),
              ),
              IconButton(
                tooltip: 'حذف',
                icon: Icon(Icons.delete_outline,
                    size: 19, color: Colors.red.shade400),
                onPressed: () => _delete(r),
              ),
            ]),
            onRowTap: _openDetail,
          ),
        ),
      ]),
    );
  }
}
