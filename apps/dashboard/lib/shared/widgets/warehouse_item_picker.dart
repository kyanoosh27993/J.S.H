/// پیکر کالا از انبار — v2.2 (گزارش کاربر، موارد ۴ و ۹)
/// جریان درست ثبت قطعه برای سفارش:
///   ۱) انتخاب انبار موردنظر  ۲) جستجو در اقلام «موجود در همان انبار»
///   ۳) انتخاب کالا با قیمت فروش ثبت‌شده برای آن کالا در آن انبار
///   ۴) امکان اصلاح دستی قیمت فروش — اما هرگز کمتر از قیمت خرید آن قطعه
///   ۵) درج تخفیف برای همان قلم (کسر از قیمت فروش، حداقل = قیمت خرید)
library;

import 'package:flutter/material.dart';

import '../../core/db/db.dart';
import '../../core/repos_accounting.dart';
import '../../core/utils.dart';

class WarehouseItemPick {
  final int? partId;
  final String name;
  final int qty;
  final int unitPrice; // قیمت فروش نهایی هر واحد (بعد از تخفیف)
  final int buyPrice;
  final int discount; // تخفیف کل قلم
  final int warehouseId;
  const WarehouseItemPick({
    required this.partId,
    required this.name,
    required this.qty,
    required this.unitPrice,
    required this.buyPrice,
    required this.discount,
    required this.warehouseId,
  });
  int get lineTotal => unitPrice * qty - discount;
}

class _StockRow {
  final int? partId;
  final String name;
  final int stock;
  final int sellPrice;
  final int buyPrice;
  const _StockRow(this.partId, this.name, this.stock, this.sellPrice,
      this.buyPrice);
}

/// موجودی هر قطعه در یک انبار خاص: جمع ورود − جمع خروج از inventory_moves
Future<List<_StockRow>> stockOfWarehouse(int warehouseId) async {
  final db = await Db.instance();
  final rows = await db.rawQuery('''
    SELECT im.part_id, im.item_name,
           SUM(CASE WHEN im.kind = 'in' THEN im.qty ELSE -im.qty END) AS stock
    FROM inventory_moves im
    WHERE im.warehouse_id = ? AND COALESCE(im.is_deleted, 0) = 0
      AND COALESCE(im.part_id, 0) > 0
    GROUP BY im.part_id, im.item_name
    HAVING stock > 0
  ''', [warehouseId]);
  final out = <_StockRow>[];
  for (final r in rows) {
    final pid = r['part_id'] as int?;
    int sell = 0, buy = 0;
    if (pid != null) {
      final p = await db.query('parts',
          where: 'id = ?', whereArgs: [pid], limit: 1);
      if (p.isNotEmpty) {
        sell = ((p.first['sell_price'] ?? 0) as num).toInt();
        buy = ((p.first['buy_price'] ?? 0) as num).toInt();
      }
    }
    out.add(_StockRow(
      pid,
      '${r['item_name'] ?? ''}',
      ((r['stock'] ?? 0) as num).toInt(),
      sell,
      buy,
    ));
  }
  out.sort((a, b) => a.name.compareTo(b.name));
  return out;
}

class WarehouseItemPicker extends StatefulWidget {
  const WarehouseItemPicker({super.key});
  @override
  State<WarehouseItemPicker> createState() => _WarehouseItemPickerState();
}

class _WarehouseItemPickerState extends State<WarehouseItemPicker> {
  List<Map<String, Object?>> warehouses = [];
  List<_StockRow> stock = [];
  int? whId;
  String query = '';
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final ws = await AccountingRepo.warehouses();
      int id = ws.isNotEmpty ? (ws.first['id'] as int) : 0;
      if (ws.isEmpty) id = await AccountingRepo.defaultCentralWarehouse();
      if (!mounted) return;
      setState(() {
        warehouses = ws;
        whId = id;
      });
      await _loadStock();
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _loadStock() async {
    final id = whId;
    if (id == null) return;
    setState(() => loading = true);
    try {
      final rows = await stockOfWarehouse(id);
      if (!mounted) return;
      setState(() {
        stock = rows;
        loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final filtered = query.isEmpty
        ? stock
        : stock
            .where((r) => r.name.toLowerCase().contains(query.toLowerCase()))
            .toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        icon: const Icon(Icons.warehouse_outlined),
        title: const Text('افزودن قطعه از انبار'),
        content: SizedBox(
          width: 430,
          // v2.2 — اسکرول‌پذیر تا روی صفحه‌های کوتاه (موبایل/تست) سرریز نکند
          child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<int?>(
                  initialValue: whId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                      labelText: '۱) ابتدا انبار موردنظر را انتخاب کنید'),
                  items: [
                    for (final w in warehouses)
                      DropdownMenuItem(
                        value: w['id'] as int,
                        child: Text('${w['name']}',
                            overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) {
                    setState(() => whId = v);
                    _loadStock();
                  },
                ),
              ),
            ]),
            const SizedBox(height: 8),
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: '۲) جستجو در اقلام موجود در این انبار',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => query = v),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 240,
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                      ? Center(
                          child: Text(
                          warehouses.isEmpty
                              ? 'هنوز انباری تعریف نشده — از «تعاریف پایه» انبار بسازید'
                              : 'قلمی موجود در این انبار نیست',
                          style: TextStyle(fontSize: 12, color: cs.outline),
                        ))
                      : ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (_, i) {
                            final r = filtered[i];
                            return ListTile(
                              dense: true,
                              leading: Icon(Icons.inventory_2_outlined,
                                  size: 18, color: cs.primary),
                              title: Text(r.name,
                                  style: const TextStyle(fontSize: 13)),
                              subtitle: Text(
                                'موجود: ${toPersianDigits('${r.stock}')} — '
                                'قیمت فروش: ${moneyToman(r.sellPrice)} تومان',
                                style: const TextStyle(fontSize: 11),
                              ),
                              onTap: () => _openPriceStep(r),
                            );
                          },
                        ),
            ),
          ]),
        ),
      ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('انصراف')),
        ],
      ),
    );
  }

  /// مرحله ۳ — قیمت فروش (حداقل = قیمت خرید) + تعداد + تخفیف
  Future<void> _openPriceStep(_StockRow r) async {
    final priceCtrl = TextEditingController(text: '${r.sellPrice}');
    final qtyCtrl = TextEditingController(text: '1');
    final discCtrl = TextEditingController(text: '0');
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: Text('قیمت فروش «${r.name}»'),
            content: SizedBox(
              width: 340,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(
                  'قیمت خرید ثبت‌شده این قطعه: ${moneyToman(r.buyPrice)} تومان — '
                  'قیمت فروش نمی‌تواند کمتر از قیمت خرید باشد.',
                  style: const TextStyle(
                      fontSize: 11.5, height: 1.7, color: Colors.blueGrey),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: priceCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'قیمت فروش (تومان) *',
                    helperText: r.buyPrice > 0
                        ? 'حداقل مجاز: ${moneyToman(r.buyPrice)}'
                        : null,
                    errorText: err,
                  ),
                  onChanged: (_) => setD(() => err = null),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: qtyCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'تعداد'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: discCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'تخفیف این قلم (تومان) — اختیاری'),
                ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('انصراف')),
              FilledButton(
                onPressed: () {
                  final unit =
                      int.tryParse(toEnglishDigits(priceCtrl.text)) ?? 0;
                  final qty =
                      int.tryParse(toEnglishDigits(qtyCtrl.text)) ?? 1;
                  final disc =
                      int.tryParse(toEnglishDigits(discCtrl.text)) ?? 0;
                  if (r.buyPrice > 0 && unit < r.buyPrice) {
                    setD(() => err =
                        'قیمت فروش نمی‌تواند کمتر از قیمت خرید (${moneyToman(r.buyPrice)}) باشد');
                    return;
                  }
                  if (unit <= 0 || qty <= 0) {
                    setD(() => err = 'قیمت و تعداد را درست وارد کنید');
                    return;
                  }
                  if (disc < 0 || disc >= unit * qty) {
                    setD(() =>
                        err = 'تخفیف باید کمتر از جمع قیمت فروش باشد');
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                child: const Text('افزودن به سفارش'),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    final unit = int.tryParse(toEnglishDigits(priceCtrl.text)) ?? 0;
    final qty = int.tryParse(toEnglishDigits(qtyCtrl.text)) ?? 1;
    final disc = int.tryParse(toEnglishDigits(discCtrl.text)) ?? 0;
    final wh = whId;
    if (wh == null) return;
    Navigator.pop(
        context,
        WarehouseItemPick(
          partId: r.partId,
          name: r.name,
          qty: qty,
          unitPrice: unit,
          buyPrice: r.buyPrice,
          discount: disc,
          warehouseId: wh,
        ));
  }
}
