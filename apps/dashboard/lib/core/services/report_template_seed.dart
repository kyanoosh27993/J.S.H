/// نسخه ۳ — فاز ۸ (بند ۱۵ گزارش کاربر ۱۴۰۵/۰۹/۰۹):
/// قالب‌های پیش‌فرض آمادهٔ گزارش‌ساز (ساختار قالب‌محور مشابه کریستال‌ریپورت).
/// این قالب‌ها فقط در نخستین اجرا (وقتی جدول report_templates خالی است) ثبت
/// می‌شوند؛ کاربر می‌تواند آنها را ویرایش یا حذف کند و قالب دلخواه بسازد.
library;

import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class ReportTemplateSeed {
  /// پیکربندی هر قالب دقیقاً با ساختار ReportBuilderPage._config:
  /// source + fields (این‌دکس گروه/جمع نسبت به همین فهرست) + بازه + فیلتر + سورت
  static const List<Map<String, Object?>> defaults = [
    {
      'name': 'پیش‌فرض: سفارش‌های ثبت‌شده',
      'config': {
        'source': 'tickets',
        'fields': ['code', 'customer', 'status', 'estimate_amount', 'created_at'],
        'from': null,
        'to': null,
        'filterCol': '',
        'filterText': '',
        'sortCol': 'created_at',
        'sortAsc': false,
        'groupIdx': -1,
        'sumIdx': -1,
      },
    },
    {
      'name': 'پیش‌فرض: مانده فاکتورها (بدهی مشتری‌ها)',
      'config': {
        'source': 'invoices',
        'fields': ['number', 'kind', 'total', 'discount', 'paid', 'remaining', 'issued_at'],
        'from': null,
        'to': null,
        'filterCol': '',
        'filterText': '',
        'sortCol': 'remaining',
        'sortAsc': false,
        'groupIdx': -1,
        'sumIdx': 5, // جمع ستون «مانده»
      },
    },
    {
      'name': 'پیش‌فرض: فروش به تفکیک مشتری',
      'config': {
        'source': 'tickets',
        'fields': ['customer', 'code', 'estimate_amount', 'status', 'created_at'],
        'from': null,
        'to': null,
        'filterCol': '',
        'filterText': '',
        'sortCol': 'customer',
        'sortAsc': true,
        'groupIdx': 0, // گروه: مشتری
        'sumIdx': 2, // جمع: برآورد
      },
    },
    {
      'name': 'پیش‌فرض: دریافت‌های وجه',
      'config': {
        'source': 'payments',
        'fields': ['created_at', 'amount', 'kind', 'dest_name', 'fish_no', 't.code'],
        'from': null,
        'to': null,
        'filterCol': '',
        'filterText': '',
        'sortCol': 'created_at',
        'sortAsc': false,
        'groupIdx': -1,
        'sumIdx': 1, // جمع: مبلغ
      },
    },
    {
      'name': 'پیش‌فرض: اقلام و خدمات سفارش‌ها',
      'config': {
        'source': 'ticket_items',
        'fields': ['t.code', 'description', 'type', 'qty', 'price', 'created_at'],
        'from': null,
        'to': null,
        'filterCol': '',
        'filterText': '',
        'sortCol': 'created_at',
        'sortAsc': false,
        'groupIdx': 2, // گروه: نوع قلم
        'sumIdx': 4, // جمع: قیمت واحد
      },
    },
    {
      'name': 'پیش‌فرض: گزارش‌ساز خالی (نقطه شروع شخصی‌سازی)',
      'config': {
        'source': 'invoices',
        'fields': ['number', 'kind', 'total', 'remaining', 'issued_at'],
        'from': null,
        'to': null,
        'filterCol': '',
        'filterText': '',
        'sortCol': 'issued_at',
        'sortAsc': false,
        'groupIdx': -1,
        'sumIdx': 3,
      },
    },
  ];

  /// بذر تنها وقتی جدول خالی است (نخستین اجرا) — حذف قالب توسط کاربر حفظ می‌شود
  static Future<void> ensure(Database db) async {
    try {
      final r = await db.rawQuery('SELECT COUNT(*) AS n FROM report_templates');
      final n = ((r.first['n'] ?? 0) as num).toInt();
      if (n > 0) return;
      for (final t in defaults) {
        await db.insert('report_templates', {
          'name': t['name'],
          'config': jsonEncode(t['config']),
          'created_by': null,
          'created_at': DateTime.now().toIso8601String(),
        });
      }
    } catch (_) {
      // بذر حیاتی نیست — نباید اجرای برنامه را بشکند
    }
  }
}
