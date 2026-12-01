/// نسخه ۴ — فاز ۶: کارت داشبورد مدیریتی «خرید، فروش و برگشت‌ها» با مقایسه
/// بازه‌ای — نمایش هم‌زمان جدولی (بازه اول/بازه دوم/درصد تغییر) و نموداری
/// (میله‌ای دو دوره + خط روند روزانه فروش خالص بازه اول).
/// بازه اول از فیلتر تاریخ صفحه خانه می‌آید؛ بازه دوم اختیاری است و
/// کاربر با تقویم شمسی (قانون ۱۴) انتخاب می‌کند. همه اعداد از
/// ManagerStatsService (جدول‌های واقعی) می‌آید.
library;

import 'package:flutter/material.dart';

import '../../core/services/manager_stats_service.dart';
import '../../core/theme/theme_config.dart';
import '../../core/utils.dart';
import '../../shared/charts/modern_charts.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/shamsi_date_field.dart';

class ManagerStatsCard extends StatefulWidget {
  const ManagerStatsCard({
    super.key,
    required this.fromA,
    required this.toA,
    this.createdBy,
  });

  /// بازه اول — همان فیلتر بازه صفحه خانه (null = همه زمان‌ها)
  final DateTime? fromA;
  final DateTime? toA;

  /// فیلتر سازنده (قانون ۴)
  final int? createdBy;

  @override
  State<ManagerStatsCard> createState() => ManagerStatsCardState();
}

class ManagerStatsCardState extends State<ManagerStatsCard> {
  PeriodStats? statsA;
  PeriodStats? statsB;
  List<TrendPoint>? trend;
  bool compareOn = false;
  DateTime? fromB;
  DateTime? toB;
  bool loading = true;
  final fromBCtrl = TextEditingController();
  final toBCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ManagerStatsCard old) {
    super.didUpdateWidget(old);
    if (old.fromA != widget.fromA || old.toA != widget.toA ||
        old.createdBy != widget.createdBy) {
      _load();
    }
  }

  @override
  void dispose() {
    fromBCtrl.dispose();
    toBCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      final a = await ManagerStatsService.periodStats(widget.fromA, widget.toA,
          createdBy: widget.createdBy);
      final tr = await ManagerStatsService.salesTrend(widget.fromA, widget.toA,
          createdBy: widget.createdBy);
      PeriodStats? b;
      if (compareOn) {
        // بازه دوم بدون تاریخ = همه زمان‌ها
        b = await ManagerStatsService.periodStats(fromB, toB,
            createdBy: widget.createdBy);
      }
      if (!mounted) return;
      setState(() {
        statsA = a;
        statsB = b;
        trend = tr;
        loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => loading = false);
    }
  }

  String _periodLabel(DateTime? from, DateTime? to) {
    if (from == null && to == null) return 'همه زمان‌ها';
    final f = from == null ? '…' : shamsiDate(from);
    final t = to == null ? '…' : shamsiDate(to);
    return '$f تا $t';
  }

  String _pct(double v) {
    if (v == 0) return '—';
    final s = v.abs() >= 1000 ? v.round().toString() : v.toStringAsFixed(1);
    return '${v > 0 ? '+' : '−'}${toPersianDigits(s)}٪';
  }

  Color _pctColor(double v) =>
      v >= 0 ? Colors.green.shade700 : Colors.red.shade700;

  @override
  Widget build(BuildContext context) {
    final cfg = AppThemeScope.of(context);
    final p = cfg.palette;
    final a = statsA;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.storefront, size: 18, color: Colors.teal),
                const SizedBox(width: 8),
                Expanded(
                  child: AppText('مدیریت خرید، فروش و برگشت‌ها (مقایسه بازه‌ای)',
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: p.textSecondary)),
                ),
                if (loading)
                  const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2)),
              ]),
              const SizedBox(height: 10),
              if (a == null)
                AppText(loading ? 'در حال بارگذاری…' : 'داده‌ای برای نمایش نیست',
                    style: TextStyle(fontSize: 12, color: p.textSecondary))
              else ...[
                // ── کنترل مقایسه ──
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilterChip(
                      label: const Text('مقایسه با بازه دوم',
                          style: TextStyle(fontSize: 11.5)),
                      selected: compareOn,
                      onSelected: (v) {
                        setState(() {
                          compareOn = v;
                          if (!v) statsB = null;
                        });
                        _load();
                      },
                    ),
                    if (compareOn) ...[
                      SizedBox(
                        width: 170,
                        child: ShamsiDateField(
                          controller: fromBCtrl,
                          label: 'بازه دوم — از',
                          onChanged: (d) {
                            setState(() => fromB = d);
                            _load();
                          },
                        ),
                      ),
                      SizedBox(
                        width: 170,
                        child: ShamsiDateField(
                          controller: toBCtrl,
                          label: 'بازه دوم — تا',
                          onChanged: (d) {
                            setState(() => toB = d);
                            _load();
                          },
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                AppText('بازه اول: ${_periodLabel(widget.fromA, widget.toA)}'
                        '${compareOn && statsB != null ? '   |   بازه دوم: ${_periodLabel(fromB, toB)}' : ''}',
                    style: TextStyle(
                        fontSize: 11, color: p.textSecondary)),
                const SizedBox(height: 8),
                // ── جدول مقایسه — اسکرول افقی برای عرض باریک ──
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: _statsTable(a, statsB),
                ),
                const SizedBox(height: 12),
                // ── نمودار میله‌ای دو دوره ──
                Text('نمودار مقایسه دو بازه (فروش خالص / خرید خالص)',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: p.textSecondary)),
                const SizedBox(height: 6),
                BarChart(
                  bars: _comparisonBars(a, statsB),
                  height: 190,
                ),
                const SizedBox(height: 12),
                // ── خط روند روزانه فروش خالص بازه اول ──
                Text('روند روزانه فروش خالص (بازه اول)',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: p.textSecondary)),
                const SizedBox(height: 6),
                if (trend != null && trend!.isNotEmpty)
                  LineChart(
                    points: [
                      for (final t in trend!) ChartPoint(t.label, t.value.toDouble()),
                    ],
                    height: 180,
                  )
                else
                  AppText('فروشی در این بازه ثبت نشده است',
                      style: TextStyle(fontSize: 11, color: p.textSecondary)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ── جدول آمار ──
  static const _rowLabels = [
    'فروش ناخالص',
    'تخفیف فروش',
    'برگشت از فروش',
    'فروش خالص',
    'تعداد فاکتور فروش',
    'خرید ناخالص',
    'تخفیف خرید',
    'برگشت از خرید',
    'خرید خالص',
    'تعداد فاکتور خرید',
  ];

  List<int> _valuesOf(PeriodStats s) => [
        s.grossSales,
        s.salesDiscounts,
        s.salesReturns,
        s.netSales,
        s.salesDocs,
        s.purchases,
        s.purchaseDiscounts,
        s.purchaseReturns,
        s.netPurchases,
        s.purchaseDocs,
      ];

  Widget _statsTable(PeriodStats a, PeriodStats? b) {
    final cfg = AppThemeScope.of(context);
    final p = cfg.palette;
    final va = _valuesOf(a);
    final vb = b == null ? null : _valuesOf(b);
    Widget head(String t) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: AppText(t,
              style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: Colors.teal)),
        );
    Widget cell(int v, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: AppText(
              v == 0 ? '—' : toPersianDigits(v.toString()),
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                  fontFeatures: const [])),
        );
    return DataTable(
      columnSpacing: 18,
      headingRowHeight: 34,
      dataRowMinHeight: 30,
      dataRowMaxHeight: 30,
      columns: [
        DataColumn(label: head('شاخص')),
        DataColumn(label: head('بازه اول'), numeric: true),
        if (vb != null) DataColumn(label: head('بازه دوم'), numeric: true),
        if (vb != null) DataColumn(label: head('تغییر'), numeric: true),
      ],
      rows: [
        for (var i = 0; i < _rowLabels.length; i++)
          DataRow(cells: [
            DataCell(AppText(_rowLabels[i],
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: (i == 3 || i == 8)
                        ? FontWeight.bold
                        : FontWeight.normal,
                    color: (i == 3 || i == 8)
                        ? Colors.teal
                        : p.textPrimary))),
            DataCell(cell(va[i], bold: i == 3 || i == 8)),
            if (vb != null) DataCell(cell(vb![i], bold: i == 3 || i == 8)),
            if (vb != null)
              DataCell(
                AppText(
                  _pct(changePct(va[i], vb![i])),
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: _pctColor(changePct(va[i], vb![i]))),
                ),
              ),
          ]),
      ],
    );
  }

  List<ChartPoint> _comparisonBars(PeriodStats a, PeriodStats? b) {
    final lblA = _periodLabel(widget.fromA, widget.toA);
    final bars = <ChartPoint>[
      ChartPoint('فروش خالص — بازه اول', a.netSales.toDouble()),
      ChartPoint('خرید خالص — بازه اول', a.netPurchases.toDouble()),
      ChartPoint('برگشت فروش — بازه اول', a.salesReturns.toDouble()),
    ];
    if (b != null) {
      bars.addAll([
        ChartPoint('فروش خالص — بازه دوم', b.netSales.toDouble()),
        ChartPoint('خرید خالص — بازه دوم', b.netPurchases.toDouble()),
        ChartPoint('برگشت فروش — بازه دوم', b.salesReturns.toDouble()),
      ]);
    }
    return bars;
  }
}
