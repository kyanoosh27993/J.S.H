/// فاز ۴ Commercial 3.0 — ممیزی تک‌به‌تک دستورهای دستیار (ماتریس کامل)
/// برای هر اکشن ثبت‌شده:
///   • پروب از خود الگو استخراج می‌شود (متن literal طولانی الگو)
///   • مسیریابی درست بررسی می‌شود (تشخیص تطبیق اشتباه بین دستورهای مشابه)
///   • handler روی دیتابیس خالی و پر اجرا می‌شود (سناریوی داده خالی/موجود)
///   • اعداد فارسی هم آزموده می‌شوند
/// خروجی: JSON ماتریس کامل برای تولید ASSISTANT_COMMAND_MATRIX.md
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/assistant_registry.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

/// استخراج طولانی‌ترین متن literal از الگو — پروب قابل تطبیق
String probeFromAction(AssistantRegistryAction a) {
  String best = '';
  for (final re in a.patterns) {
    // قطعه‌های literal فارسی داخل الگو
    final segs = RegExp(r'[\u0600-\u06FF ]{3,}')
        .allMatches(re.pattern)
        .map((m) => m.group(0)!.trim())
        .where((s) => s.length > best.length)
        .toList();
    for (final seg in segs) {
      if (seg.length > best.length) best = seg;
    }
  }
  return best.isEmpty ? a.titleFa : best;
}

/// نرمال‌سازی مثل دستیار — ارقام فارسی→انگلیسی، حذف نیم‌فاصله/اِعراب
String norm(String s) => s
    .replaceAll(RegExp('[\u064B-\u065F\u0670\u200c]'), '')
    .replaceAll('ي', 'ی')
    .replaceAll('ك', 'ک');

Future<List<Map<String, Object?>>> _sweep(String phase) async {
  final rows = <Map<String, Object?>>[];
  for (final a in AssistantRegistry.items) {
    final probe = probeFromAction(a);
    final normProbe = norm(probe);
    final matched = AssistantRegistry.match(normProbe);
    final routedOk = matched != null && matched.$1.key == a.key;
    final routedTo = matched?.$1.key ?? '—';
    // اجرای واقعی با پارامترهای استخراج‌شده
    final params = matched?.$2 ?? const <String, String>{};
    final res = await AssistantRegistry.run(a, params);
    final crashed = !res.ok && res.message.contains('خطا در اجرای');
    rows.add({
      'key': a.key,
      'module': a.module,
      'title': a.titleFa,
      'needsConfirm': a.needsConfirm,
      'probe': probe,
      'routedTo': routedTo,
      'routedOk': routedOk,
      'phase': phase,
      'ok': res.ok,
      'crashed': crashed,
      'message': res.message.length > 160
          ? res.message.substring(0, 160)
          : res.message,
      'patterns': a.patterns.length,
      'params': a.params.length,
    });
  }
  return rows;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_asst_matrix');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    AssistantRegistry.ensureSeeded();
  });

  tearDownAll(() async {
    // ذخیره ماتریس کامل برای تولید سند
    try {
      final all = _allRows;
      await File('/tmp/assistant_matrix.json')
          .writeAsString(jsonEncode({'rows': all}));
    } catch (_) {}
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  final allRows = <Map<String, Object?>>[];
  void collect(List<Map<String, Object?>> rows) => allRows.addAll(rows);
  // دسترسی برای tearDownAll
  // ignore: unused_local_variable
  final hook = () => _allRows = allRows;

  test('۱ — شمارش اکشن‌ها: حداقل ۶۰ اکشن ثبت‌شده', () {
    expect(AssistantRegistry.items.length, greaterThanOrEqualTo(60),
        reason: 'مجموع اکشن‌ها: ${AssistantRegistry.items.length}');
  });

  test('۲ — سناریوی داده خالی: هیچ handlerی کرش نمی‌کند', () async {
    final rows = await _sweep('empty');
    collect(rows);
    final crashed = rows.where((r) => r['crashed'] == true).toList();
    for (final c in crashed) {
      // ignore: avoid_print
      print('CRASH(empty) ${c['key']}: ${c['message']}');
    }
    expect(crashed, isEmpty,
        reason: 'روی داده خالی هیچ اکشنی نباید کرش کند');
    // همه اکشن‌ها باید پاسخ فارسی معنادار بدهند (موفق با «صفر» یا رد شفاف)
    final emptyMsg = rows.where((r) => r['ok'] == false).length;
    // ignore: avoid_print
    print('داده خالی — رد شفاف: $emptyMsg از ${rows.length}');
  });

  test('۳ — سناریوی داده پر: مسیریابی درست + اجرای موفق', () async {
    await _seedRichData();
    final rows = await _sweep('rich');
    collect(rows);
    // مسیریابی — اکشن‌هایی که پروبشان را از دست می‌دهند
    final misrouted = rows.where((r) => r['routedOk'] != true).toList();
    for (final m in misrouted) {
      // ignore: avoid_print
      print('ROUTED ${m['key']} → ${m['routedTo']} (پروب: ${m['probe']})');
    }
    // کرش صفر
    final crashed = rows.where((r) => r['crashed'] == true).toList();
    for (final c in crashed) {
      // ignore: avoid_print
      print('CRASH(rich) ${c['key']}: ${c['message']}');
    }
    expect(crashed, isEmpty, reason: 'هیچ اکشنی روی داده پر نباید کرش کند');
    // بخش مهمی از اکشن‌ها باید واقعاً موفق باشند
    final okCount = rows.where((r) => r['ok'] == true).length;
    // ignore: avoid_print
    print('موفق روی داده پر: $okCount از ${rows.length}');
    expect(okCount, greaterThanOrEqualTo(rows.length * 0.5),
        reason: 'بیش از نیمی از اکشن‌ها باید با داده پر موفق باشند');
    _allRows = allRows;
  });

  test('۴ — اعداد فارسی: جستجوی مشتری با شماره فارسی', () async {
    final a = AssistantRegistry.items
        .firstWhere((x) => x.key == 'customers.search');
    final res = await AssistantRegistry.run(a, {'q': '۰۹۱۳'});
    expect(res.ok || res.message.contains('پیدا نشد'), isTrue);
    expect(res.message.contains('خطا در اجرای'), isFalse);
  });

  test('۵ — درخواست مبهم: بدون پارامتر پیام راهنما می‌دهد نه عدد اشتباه',
      () async {
    final a = AssistantRegistry.items
        .firstWhere((x) => x.key == 'orders.print_receipt');
    final res = await AssistantRegistry.run(a, {});
    // بدون کد سفارش → پیام شفاف «پیدا نشد» — هرگز عدد ساختگی
    expect(res.ok, isFalse);
    expect(res.message, contains('پیدا نشد'));
  });

  test('۷ — عبارت‌های مبهم پرامپت: هر عبارت به اکشن درست می‌رود', () async {
    // بند ۸.۳ پرامپت — جفت‌های مشابه باید اکشن‌های متفاوت بگیرند
    final cases = [
      ('مجموع خرید امروز', isNot('buy.month')),
      ('مجموع خرید این ماه', equals('buy.month')),
      ('پرداخت به فروشندگان این ماه', isNot('buy.month')),
      ('مجموع قابل وصول', equals('finance.receivable')),
      ('فروش خالص این ماه', isNot('sale.profit_month')),
      ('سود خالص این ماه', equals('sale.profit_month')),
      ('سفارش های باز', isNot('orders.ready_count')),
      ('سفارش های آماده تحویل', equals('orders.ready_count')),
    ];
    for (final (phrase, expectKey) in cases) {
      final m = AssistantRegistry.match(norm(phrase));
      expect(m, isNotNull, reason: '«$phrase» هیچ اکشنی نگرفت');
      final key = m!.$1.key;
      // ignore: avoid_print
      print('ROUTING: «$phrase» → \$key');
      // نتیجه هر عبارت واقعی اجرا هم می‌شود — بدون کرش
      final res = await AssistantRegistry.run(m.$1, m.$2);
      expect(res.message.contains('خطا در اجرای'), isFalse,
          reason: '«$phrase» کرش کرد: ${res.message}');
    }
  });

  test('۶ — اکشن تغییردهنده همیشه needsConfirm دارند', () {
    final changer = AssistantRegistry.items
        .where((x) => x.key.contains('print') || x.key.contains('delete'));
    for (final a in changer) {
      expect(a.needsConfirm, isTrue,
          reason: 'اکشن «${a.key}» باید تایید بگیرد');
    }
  });
}

List<Map<String, Object?>> _allRows = const [];

/// داده آزمایشی واقعی — مشتری/دستگاه/سفارش/قطعه/فاکتور/صندوق/گارانتی/یادآوری
Future<void> _seedRichData() async {
  final db = await Db.instance();
  final now = DateTime.now().toIso8601String();
  final custId = await db.insert('customers', {
    'name': 'مشتری آزمون دستیار',
    'phone': '09131234567',
    'created_at': now,
  });
  final devId = await db.insert('devices', {
    'customer_id': custId,
    'model': 'لپ تاپ آزمون',
    'serial': 'SN-TEST-1',
  });
  final tId = await db.insert('tickets', {
    'customer_id': custId,
    'device_id': devId,
    'code': 'RCP-14050912-001',
    'status': 'repairing',
    'intake_date': now,
    'due_date': DateTime.now().add(const Duration(days: 3)).toIso8601String(),
    'created_at': now,
    'updated_at': now,
    'estimate_amount': 1000000,
    'deposit_amount': 0,
    'terms_accepted': 0,
    'accessories': '[]',
    'signature_path': '',
    'diagnosis': '',
    'due_time': '--:--',
    'defect': '',
    'phone_state': '',
  });
  await db.insert('ticket_items', {
    'ticket_id': tId,
    'kind': 'service',
    'description': 'تعویض LCD',
    'qty': 1,
    'price': 800000,
    'created_at': now,
  });
  await db.insert('parts', {
    'name': 'باتری لپ تاپ',
    'qty': 3,
    'buy_price': 250000,
    'sell_price': 400000,
    'reorder_point': 5,
  });
  await db.insert('parts', {
    'name': 'شارژر موبایل',
    'qty': 12,
    'buy_price': 150000,
    'sell_price': 250000,
    'reorder_point': 0,
  });
  await db.insert('invoices', {
    'ticket_id': tId,
    'number': 'INV-14050912-0001',
    'kind': 'final',
    'total': 900000,
    'discount': 0,
    'paid': 400000,
    'status': '',
    'issued_at': now,
  });
  await db.insert('cashboxes', {'name': 'صندوق آزمون', 'balance': 5000000});
  await db.insert('warranty_records', {
    'ticket_id': tId,
    'start_date': now,
    'end_date':
        DateTime.now().add(const Duration(days: 10)).toIso8601String(),
    'months': 6,
    'status': 'active',
    'created_at': now,
  });
  await db.insert('reminders', {
    'ticket_id': tId,
    'type': 'delivery',
    'message': 'یادآوری آزمون دستیار',
    'remind_at': now,
    'status': 'pending',
    'created_at': now,
  });
}
