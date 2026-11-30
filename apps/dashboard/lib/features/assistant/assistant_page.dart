/// صفحه دستیار هوشمند داخلی — قاعده ۸
library;

import 'package:flutter/material.dart';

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
                            _send();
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
