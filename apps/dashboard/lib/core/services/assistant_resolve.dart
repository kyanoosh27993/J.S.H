/// v3.5 (فاز F) — موتور «نزدیک‌ترین شماره» دستیار هوشمند
/// کاربر بخشی از شماره می‌گوید («چاپ رسید ۱۰۲») → همه اسناد تطبیقی:
/// exact → پیشوند/پسوند → includes → fuzzy (لیونشتاین) → رتبه‌بندی.
/// تک تطبیق قوی → اجرای مستقیم (چاپ/PDF)؛ چند تطبیق → لیست انتخاب؛ صفر → پیشنهاد نزدیک‌ترین‌ها.
library;

import 'dart:math';

import '../db/db.dart';
import '../utils.dart' show toEnglishDigits;

enum DocType {
  ticket('رسید پذیرش سفارش'),
  saleInvoice('فاکتور فروش'),
  preInvoice('پیش‌فاکتور'),
  purchaseInvoice('فاکتور خرید'),
  salesReturn('برگشت از فروش'),
  purchaseReturn('برگشت از خرید'),
  warranty('گارانتی');

  final String labelFa;
  const DocType(this.labelFa);
}

class DocCandidate {
  final DocType type;
  final int id;
  final String number; // شماره/کد سند
  final String subtitle; // توضیح مکمل (مشتری/تاریخ)
  final int score; // 100 = exact
  const DocCandidate(this.type, this.id, this.number, this.subtitle,
      {this.score = 0});
}

class AssistantResolver {
  /// استخراج بخش عددی از فرمان فارسی («چاپ رسید شماره ۱۰۲۴»)
  static String extractNumberQuery(String text) {
    final t = toEnglishDigits(text).replaceAll(RegExp(r'[\u066B\u066C,]'), '');
    final m = RegExp(r'(\d[\d/\-]{1,})')
        .allMatches(t)
        .toList();
    if (m.isEmpty) return '';
    // بلندترین توکن عددی
    return m.map((x) => x.group(0)!).reduce((a, b) => a.length >= b.length ? a : b);
  }

  static int _levenshtein(String a, String b) {
    final n = a.length, m = b.length;
    if (n == 0) return m;
    if (m == 0) return n;
    final dp = List.generate(n + 1, (i) => List.filled(m + 1, 0));
    for (var i = 0; i <= n; i++) {
      dp[i][0] = i;
    }
    for (var j = 0; j <= m; j++) {
      dp[0][j] = j;
    }
    for (var i = 1; i <= n; i++) {
      for (var j = 1; j <= m; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        dp[i][j] = min(min(dp[i - 1][j] + 1, dp[i][j - 1] + 1),
            dp[i - 1][j - 1] + cost);
      }
    }
    return dp[n][m];
  }

  static int _scoreOf(String query, String docNo) {
    final q = query.trim();
    final d = docNo.trim();
    if (d == q) return 100;
    if (d.endsWith(q)) return 92; // پسوند (رایج‌ترین حالت ناقص)
    if (d.startsWith(q)) return 90;
    if (d.contains(q)) return 85;
    final dist = _levenshtein(q, d);
    if (dist <= max(1, d.length - q.length) && dist <= 3) return 80 - dist * 5;
    if (dist <= 4) return 60 - dist * 5;
    return 0;
  }

  /// همه اسناد تطبیقی با شماره/کد ناقص — برای هر نوع سند
  static Future<List<DocCandidate>> resolve(String rawQuery,
      {int limitPerType = 5}) async {
    final q = toEnglishDigits(rawQuery).trim();
    if (q.isEmpty) return [];
    final db = await Db.instance();
    final like = '%$q%';
    final out = <DocCandidate>[];

    void add(DocType type, List<Map<String, Object?>> rows, String noKey,
        String subKey, {String? sub2}) {
      for (final r in rows) {
        final no = '${r[noKey] ?? ''}'.trim();
        final sc = _scoreOf(q, no);
        if (sc <= 0) continue;
        final sub =
            '${r[subKey] ?? ''}${sub2 != null ? ' — ${r[sub2] ?? ''}' : ''}';
        out.add(DocCandidate(type, r['id'] as int, no, sub, score: sc));
      }
    }

    // سفارش/رسید پذیرش (کد RCP-...)
    add(DocType.ticket, await db.query('tickets',
        where: 'code LIKE ?', whereArgs: [like], limit: limitPerType * 2),
        'code', 'defect');
    // فاکتور فروش نهایی
    add(DocType.saleInvoice, await db.query('invoices',
        where: "kind='final' AND number LIKE ? AND (status IS NULL OR status!='cancelled')",
        whereArgs: [like], limit: limitPerType * 2), 'number', 'total');
    // پیش‌فاکتور
    add(DocType.preInvoice, await db.query('invoices',
        where: "kind='pre' AND number LIKE ? AND (status IS NULL OR status!='cancelled')",
        whereArgs: [like], limit: limitPerType), 'number', 'total');
    // فاکتور خرید
    add(DocType.purchaseInvoice, await db.query('purchase_invoices',
        where: 'number LIKE ?', whereArgs: [like], limit: limitPerType),
        'number', 'vendor_name');
    // برگشت از فروش
    add(DocType.salesReturn, await db.query('sales_returns',
        where: 'number LIKE ?', whereArgs: [like], limit: limitPerType),
        'number', 'reason');
    // برگشت از خرید
    add(DocType.purchaseReturn, await db.query('purchase_returns',
        where: 'number LIKE ?', whereArgs: [like], limit: limitPerType),
        'number', 'reason');
    // گارانتی — با کد سفارش مرتبط
    try {
      final wrows = await db.rawQuery('''
        SELECT w.id, t.code AS code, w.end_date FROM warranties w
        JOIN tickets t ON t.id = w.ticket_id
        WHERE t.code LIKE ? LIMIT ?''', [like, limitPerType]);
      for (final r in wrows) {
        final no = '${r['code'] ?? ''}'.trim();
        final sc = _scoreOf(q, no);
        if (sc <= 0) continue;
        out.add(DocCandidate(
            DocType.warranty, r['id'] as int, no, 'گارانتی تا ${r['end_date'] ?? '—'}',
            score: sc));
      }
    } catch (_) {}

    out.sort((a, b) => b.score.compareTo(a.score));
    return out;
  }

  /// تصمیم نهایی: تک تطبیق قوی → مستقیم اجرا؛ چند تطبیق → لیست؛ صفر → پیشنهاد
  static ({
    String mode, // direct | list | suggest
    List<DocCandidate> candidates,
  }) decide(List<DocCandidate> sorted) {
    if (sorted.isEmpty) return (mode: 'suggest', candidates: const []);
    final best = sorted.first;
    final strong = sorted.where((c) => c.score >= 85).toList();
    if (best.score >= 90 && strong.length == 1) {
      return (mode: 'direct', candidates: [best]);
    }
    return (mode: 'list', candidates: sorted.take(6).toList());
  }
}
