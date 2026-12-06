/// دیالوگ «دریافت وجه از مشتری» — v2.2 (گزارش کاربر، مورد ۵)
/// - عنوان درست: «دریافت وجه از مشتری» (قبلا «دریافت پرداخت» بود)
/// - انتخاب دقیق مقصد واریز: صندوق نقدی کدام؟ / پوز بانکی کدام؟ / حواله به
///   کدام بانک؟ — با شماره فیش/مرجع و مبلغ پیش‌پر‌شده
/// - خروجی: ReceiveMoneyResult که با AccountingService.receiveFromCustomer
///   ثبت می‌شود (پست خودکار موجودی صندوق/بانک + دفتر مشتری + ردیف payments)
library;

import 'package:flutter/material.dart';

import '../../core/repos_accounting.dart';
import '../../core/utils.dart';

class ReceiveMoneyResult {
  final int amount;
  final String source; // cashbox | pos | bank
  final int? sourceId;
  final String sourceName;
  final String fishNo;
  const ReceiveMoneyResult(this.amount, this.source, this.sourceId,
      this.sourceName, this.fishNo);
}

class ReceiveMoneyDialog extends StatefulWidget {
  final String customerName;
  final int prefillAmount;
  final String titleSuffix; // «بیعانه» / «نهایی» / «تسویه کامل»
  const ReceiveMoneyDialog({
    super.key,
    required this.customerName,
    required this.prefillAmount,
    this.titleSuffix = '',
  });
  @override
  State<ReceiveMoneyDialog> createState() => _ReceiveMoneyDialogState();
}

class _ReceiveMoneyDialogState extends State<ReceiveMoneyDialog> {
  List<Map<String, Object?>> cashboxes = [];
  List<Map<String, Object?>> banks = [];
  bool loading = true;
  String source = 'cashbox'; // cashbox | pos | bank
  int? sourceId;
  final amountCtrl = TextEditingController();
  final fishCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    amountCtrl.text = widget.prefillAmount > 0 ? '${widget.prefillAmount}' : '';
    _load();
  }

  @override
  void dispose() {
    amountCtrl.dispose();
    fishCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final c = await AccountingRepo.cashboxes();
      final b = await AccountingRepo.bankAccounts();
      if (!mounted) return;
      setState(() {
        cashboxes = c;
        banks = b;
        loading = false;
        sourceId = cashboxes.isNotEmpty ? cashboxes.first['id'] as int : null;
      });
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  String get _sourceLabel {
    switch (source) {
      case 'cashbox':
        return 'صندوق نقدی';
      case 'pos':
        return 'پوز بانکی (کارتخوان)';
      default:
        return 'حواله بانکی';
    }
  }

  IconData get _sourceIcon {
    switch (source) {
      case 'cashbox':
        return Icons.payments_outlined;
      case 'pos':
        return Icons.point_of_sale;
      default:
        return Icons.account_balance;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        icon: Icon(_sourceIcon),
        title: Text('دریافت وجه از مشتری${widget.titleSuffix.isEmpty ? '' : ' — ${widget.titleSuffix}'}'),
        content: loading
            ? const SizedBox(
                width: 300,
                height: 80,
                child: Center(child: CircularProgressIndicator()))
            : SizedBox(
                width: 360,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(
                      '${widget.customerName} — موجودی منبع پس از ثبت، خودکار همگام می‌شود.',
                      style: const TextStyle(
                          fontSize: 11.5, height: 1.6, color: Colors.blueGrey)),
                  const SizedBox(height: 10),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'cashbox', label: Text('نقدی')),
                      ButtonSegment(value: 'pos', label: Text('پوز')),
                      ButtonSegment(value: 'bank', label: Text('حواله')),
                    ],
                    selected: {source},
                    onSelectionChanged: (v) => setState(() {
                      source = v.first;
                      final list =
                          source == 'bank' ? banks : cashboxes;
                      sourceId = list.isNotEmpty
                          ? list.first['id'] as int
                          : null;
                    }),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int?>(
                    initialValue: sourceId,
                    isExpanded: true,
                    decoration: InputDecoration(
                        labelText:
                            '$_sourceLabel — کدام؟ (دقیقاً وجه به همان‌جا واریز می‌شود)'),
                    items: [
                      for (final r in (source == 'bank' ? banks : cashboxes))
                        DropdownMenuItem(
                          value: r['id'] as int,
                          child: Text('${r['name']}',
                              overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => sourceId = v),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'مبلغ دریافتی (تومان) *'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: fishCtrl,
                    decoration: InputDecoration(
                        labelText: source == 'cashbox'
                            ? 'شماره رسید/فیش (اختیاری)'
                            : 'شماره پیگیری/فیش (اختیاری)'),
                  ),
                ]),
              ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('انصراف')),
          FilledButton.icon(
            icon: const Icon(Icons.savings, size: 18),
            label: const Text('ثبت دریافت وجه'),
            onPressed: () {
              final amt =
                  int.tryParse(toEnglishDigits(amountCtrl.text)) ?? 0;
              if (amt <= 0) return;
              final list = source == 'bank' ? banks : cashboxes;
              final srcName = list
                  .where((r) => r['id'] == sourceId)
                  .map((r) => '${r['name']}')
                  .firstOrNull;
              Navigator.pop(
                  context,
                  ReceiveMoneyResult(
                      amt, source, sourceId, srcName ?? _sourceLabel,
                      fishCtrl.text.trim()));
            },
          ),
        ],
      ),
    );
  }
}
