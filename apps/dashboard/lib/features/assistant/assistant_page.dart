/// صفحه دستیار هوشمند داخلی — قاعده ۸
library;

import 'package:flutter/material.dart';

import '../../core/db/db.dart';
import '../../core/repos.dart';
import '../../core/repos_accounting.dart';
import '../../core/services/assistant_resolve.dart';
import '../../core/services/doc_print_service.dart';
import '../../core/services/return_print_service.dart';
import '../../core/services/return_print_service.dart' show SalesReturnDoc, PurchaseReturnDoc;
import '../../core/services/assistant_registry.dart';
import '../../core/services/assistant_service.dart';
import '../../core/utils.dart';

class AssistantPage extends StatefulWidget {
  const AssistantPage({super.key});

  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  final List<_Msg> messages = [
    const _Msg(
      isUser: false,
      text: 'سلام! من دستیار داخلی برنامه هستم و کاملاً آفلاین کار می‌کنم.\n'
          'می‌توانید کارهای روتین را به من بسپارید؛ مثلاً بنویسید:\n'
          '«پرینت فیش شماره RCP-14050904-001» یا «بک‌آپ بگیر» یا «فروش این ماه»',
    ),
  ];
  final inputCtrl = TextEditingController();
  bool busy = false;
  final scrollCtrl = ScrollController();
  // v2.3 (مورد ۱۲) — فهرست سریع دستورها با جستجو
  bool _commandsOpen = false;
  String _cmdQuery = '';

  @override
  void initState() {
    super.initState();
    // v3.5 (فاز F) — چاپ/PDF مستقیم از دستیار برای تک تطبیق قوی
    AssistantService.onDirectDoc = (c) async {
      try {
        final ctx = context;
        switch (c.type) {
          case DocType.ticket:
          case DocType.warranty:
            final t = await TicketRepo.byId(c.id);
            if (t != null && ctx.mounted) {
              await DocPrintService.printIntakeReceipt(ctx, t);
            }
            break;
          case DocType.saleInvoice:
          case DocType.preInvoice:
            final db = await Db.instance();
            final inv = (await db.query('invoices',
                    where: 'id=?', whereArgs: [c.id], limit: 1))
                .first;
            final tid = inv['ticket_id'] as int?;
            final t = tid == null ? null : await TicketRepo.byId(tid);
            if (t != null && ctx.mounted) {
              await DocPrintService.printSalesInvoice(ctx,
                  inv: inv,
                  t: t,
                  formKey: c.type == DocType.preInvoice
                      ? 'invoice_pre'
                      : 'invoice_final');
            }
            break;
          case DocType.purchaseInvoice:
            final db = await Db.instance();
            final inv = (await db.query('purchase_invoices',
                    where: 'id=?', whereArgs: [c.id], limit: 1))
                .first;
            final items = await AccountingRepo.purchaseItems(c.id);
            final paid = ((inv['paid'] ?? 0) as num).toInt();
            final total = ((inv['total'] ?? 0) as num).toInt();
            final disc = ((inv['discount'] ?? 0) as num).toInt();
            final ret = ((inv['returned'] ?? 0) as num).toInt();
            if (ctx.mounted) {
              await DocPrintService.printPurchaseInvoice(ctx,
                  inv: inv,
                  items: items,
                  settled: (total - disc - ret) - paid <= 0);
            }
            break;
          case DocType.salesReturn:
          case DocType.purchaseReturn:
            final isSales = c.type == DocType.salesReturn;
            if (ctx.mounted) {
              await DocPrintService.printDoc(
                ctx,
                docKey: isSales ? 'sales_return' : 'purchase_return',
                docLabel: c.type.labelFa,
                suggestedName: '${c.number}.pdf',
                build: (format, template) async {
                  final bytes = isSales
                      ? await ReturnPrintService.buildSalesBytes(
                          doc: await SalesReturnDoc.load(
                              c.id),
                          format: format)
                      : await ReturnPrintService.buildPurchaseBytes(
                          doc: await PurchaseReturnDoc.load(
                              c.id),
                          format: format);
                  return DocPrintResult(bytes: bytes);
                },
              );
            }
            break;
        }
      } catch (_) {}
    };
  }

  List<AssistantRegistryAction> get _allCommands {
    AssistantRegistry.ensureSeeded();
    return AssistantRegistry.items;
  }

  List<AssistantRegistryAction> get _filteredCommands {
    final q = _cmdQuery.trim().toLowerCase();
    if (q.isEmpty) return _allCommands;
    return _allCommands
        .where((a) =>
            a.titleFa.toLowerCase().contains(q) ||
            a.module.toLowerCase().contains(q))
        .toList();
  }

  IconData _moduleIcon(String m) {
    switch (m) {
      case 'خرید':
        return Icons.shopping_cart_outlined;
      case 'فروش':
        return Icons.sell_outlined;
      case 'انبار':
        return Icons.inventory_2_outlined;
      case 'مشتریان':
        return Icons.people_outline;
      case 'مالی و صندوق':
        return Icons.account_balance_outlined;
      case 'سفارش‌ها':
        return Icons.reorder;
      case 'گارانتی':
        return Icons.verified_user_outlined;
      case 'یادآوری‌ها':
        return Icons.alarm;
      case 'تقویم':
        return Icons.calendar_month;
      case 'سیستم':
        return Icons.settings_outlined;
      default:
        return Icons.auto_awesome;
    }
  }

  @override
  void dispose() {
    inputCtrl.dispose();
    scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = inputCtrl.text.trim();
    if (text.isEmpty || busy) return;
    inputCtrl.clear();
    setState(() {
      messages.add(_Msg(isUser: true, text: text));
      busy = true;
    });
    _scrollDown();
    try {
      final reply = await AssistantService.handle(text);
      if (!mounted) return;
      setState(() {
        messages.add(_Msg(isUser: false, text: reply.text));
        busy = false;
      });
      _scrollDown();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        messages.add(_Msg(isUser: false, text: 'خطا در اجرای دستور: $e'));
        busy = false;
      });
    }
  }

  /// v3.6.6 (آیتم ۱۱) — اجرای مستقیم اکشن از فهرست دستورهای سریع.
  /// پیش‌تر عنوان اکشن به‌عنوان متن به موتور تطبیق داده می‌شد و با الگوهای
  /// اکشن‌های دیگر تصادم می‌کرد (گزارش یکسان برای دستورهای متفاوت).
  /// اکنون اکشن با کلید یکتای خودش اجرا می‌شود — بدون واسطه NLP.
  Future<void> _runDirect(AssistantRegistryAction a) async {
    if (busy) return;
    setState(() {
      messages.add(_Msg(isUser: true, text: a.titleFa));
      busy = true;
    });
    _scrollDown();
    try {
      final reply = await AssistantService.runByKey(a.key);
      if (!mounted) return;
      setState(() {
        messages.add(_Msg(isUser: false, text: reply.text));
        busy = false;
      });
      _scrollDown();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        messages.add(_Msg(isUser: false, text: 'خطا در اجرای دستور: $e'));
        busy = false;
      });
    }
  }

  void _scrollDown() {
    Future.delayed(const Duration(milliseconds: 80), () {
      if (scrollCtrl.hasClients) {
        scrollCtrl.animateTo(
          scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                Text('دستیار هوشمند داخلی', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(width: 8),
                Chip(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: Colors.green.shade100,
                  label: const Text('آفلاین و بدون نیاز به اینترنت', style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                controller: scrollCtrl,
                itemCount: messages.length,
                itemBuilder: (_, i) => _bubble(messages[i]),
              ),
            ),
            if (busy) const LinearProgressIndicator(minHeight: 2),
            // v2.3 (مورد ۱۲) — لیست سریع ۸۰+ دستور با جستجو؛ با کلیک، دستیار
            // همان دستور را اجرا می‌کند تا کاربر کمتر تایپ کند
            TextButton.icon(
              icon: Icon(_commandsOpen
                  ? Icons.expand_less
                  : Icons.format_list_bulleted),
              label: Text(_commandsOpen
                  ? 'بستن فهرست ${toPersianDigits('${_allCommands.length}')} دستور'
                  : 'فهرست ${toPersianDigits('${_allCommands.length}')} دستور سریع (با جستجو)'),
              onPressed: () => setState(() => _commandsOpen = !_commandsOpen),
            ),
            if (_commandsOpen)
              Container(
                height: 210,
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  border: Border.all(
                      color: Theme.of(context).colorScheme.outline, width: 0.6),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(children: [
                  Padding(
                    padding: const EdgeInsets.all(6),
                    child: TextField(
                      onChanged: (v) => setState(() => _cmdQuery = v),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search, size: 18),
                        hintText: 'جستجو در دستورها...',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: _filteredCommands.length,
                      itemBuilder: (_, i) {
                        final a = _filteredCommands[i];
                        return ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          leading: Icon(_moduleIcon(a.module), size: 17),
                          title: Text(a.titleFa,
                              style: const TextStyle(fontSize: 12.5)),
                          subtitle: Text(a.module,
                              style: const TextStyle(fontSize: 10)),
                          trailing: const Icon(Icons.play_arrow, size: 16),
                          onTap: () {
                            inputCtrl.text = a.titleFa;
                            // v3.6.6 (آیتم ۱۱) — اجرای مستقیم با کلید اکشن
                            _runDirect(a);
                          },
                        );
                      },
                    ),
                  ),
                ]),
              ),
            // دکمه‌های سریع — کارهای روتین پرکاربرد
            Wrap(
              spacing: 6,
              children: [
                for (final q in const [
                  'بک‌آپ بگیر',
                  'یادآوری‌های امروز',
                  'چقدر قابل وصول داریم؟',
                  'فروش این ماه',
                  'سود خالص این ماه',
                  'گزارش کامل امروز',
                ])
                  ActionChip(
                    label: Text(q, style: const TextStyle(fontSize: 11.5)),
                    onPressed: () {
                      inputCtrl.text = q;
                      _send();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: inputCtrl,
                    decoration: const InputDecoration(
                      hintText: 'دستور خود را بنویسید... مثال: پرینت فیش شماره RCP-14050904-001',
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: busy ? null : _send,
                  // بند ۱۴.۸۶ — آیکن ارسال جهت‌دار است؛ در چیدمان راست‌به‌چپ
                  // باید آینه شود تا به سمت جریان متن (چپ) اشاره کند
                  icon: Transform.flip(
                    flipX: true,
                    child: const Icon(Icons.send, size: 18),
                  ),
                  label: const Text('اجرا'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _bubble(_Msg m) {
    final isUser = m.isUser;
    return Align(
      alignment: isUser ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        constraints: const BoxConstraints(maxWidth: 560),
        decoration: BoxDecoration(
          color: isUser
              ? Theme.of(context).colorScheme.primaryContainer
              : Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          m.text,
          style: TextStyle(
              fontSize: 13,
              height: 1.8,
              // بند ۹ — خوانایی در تم تاریک: رنگ متن هماهنگ تم
              // ارزیابی E-5 (B2) — حباب کاربر با onPrimaryContainer (کنتراست AA در همه تم‌ها)
              color: isUser
                  ? Theme.of(context).colorScheme.onPrimaryContainer
                  : Theme.of(context).colorScheme.onSurface),
        ),
      ),
    );
  }
}

class _Msg {
  final bool isUser;
  final String text;
  const _Msg({required this.isUser, required this.text});
}
