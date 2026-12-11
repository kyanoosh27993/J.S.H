/// پرامپت 3.5 — فاز F: تست موتور «نزدیک‌ترین شماره» دستیار
/// تشخیص هدف از فرمان ناقص + رتبه‌بندی + تصمیم مستقیم/لیست/پیشنهاد
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/assistant_resolve.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_f_resolve');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    final db = await Db.instance();
    // فیکسچر اسناد با شماره‌های مشابه
    final now = DateTime.now().toIso8601String();
    final c = await db
        .insert('customers', {'name': 'مشتری F', 'phone': '0913', 'created_at': now});
    final d = await db
        .insert('devices', {'customer_id': c, 'model': 'مدل', 'serial': 'SN'});
    for (final code in [
      'RCP-20260101-1024',
      'RCP-20260101-1025',
      'RCP-20260101-1031'
    ]) {
      await db.insert('tickets', {
        'customer_id': c,
        'device_id': d,
        'code': code,
        'defect': 'عیب تست',
        'intake_date': now,
        'due_date': now,
        'status': 'intake',
        'created_at': now,
        'updated_at': now,
      });
    }
    // PKG-P1 (فاز ۱) — قید یکتای فاکتور فعال: هر (ticket, kind) فقط یک
    // فعال — فیکسچر قدیمی دو فعال روی یک ticket می‌کاشت؛ اکنون روی دو
    // ticket جدا (سه ticket در بالا ساخته می‌شود)
    var tidIdx = 0;
    for (final no in ['20260101-1400', '20260101-1402']) {
      tidIdx++;
      await db.insert('invoices', {
        'ticket_id': tidIdx,
        'number': no,
        'total': 500000,
        'paid': 0,
        'remaining': 500000,
        'discount': 0,
        'kind': 'final',
        'status': 'active',
        'cancelled_at': '',
        'cancel_reason': '',
        'note': '',
        'cost': 0,
        'damage': 0,
        'profit_note': '',
        'pdf_path': '',
        'issued_at': now,
        'updated_at': now,
      });
    }
    await db.insert('sales_returns', {
      'ticket_id': 1,
      'invoice_id': 1,
      'customer_id': c,
      'customer_name': 'مشتری F',
      'reason': 'خرابی',
      'goods_amount': 100000,
      'refund_kind': 'credit',
      'refund_amount': 0,
      'status': 'active',
      'number': 'RTR-1405-0001',
      'date': now,
      'created_at': now,
    });
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('استخراج عدد از فرمان فارسی با ارقام فارسی', () {
    expect(AssistantResolver.extractNumberQuery('چاپ رسید شماره ۱۰۲۴'), '1024');
    expect(AssistantResolver.extractNumberQuery('فاکتور فروش 1400 خلاصه بده'),
        '1400');
    expect(AssistantResolver.extractNumberQuery('بدون شماره'), '');
  });

  test('شماره ناقص ۱۰۲ → نزدیک‌ترین‌ها با رتبه درست', () async {
    final cands = await AssistantResolver.resolve('102');
    final tickets = cands.where((c) => c.type == DocType.ticket).toList();
    expect(tickets.length, greaterThanOrEqualTo(2),
        reason: '۱۰۲۴ و ۱۰۲۵ هر دو باید بیایند');
    expect(tickets.first.score, greaterThanOrEqualTo(tickets.last.score));
    expect(tickets.map((t) => t.number).contains('RCP-20260101-1024'), true);
    expect(tickets.map((t) => t.number).contains('RCP-20260101-1031'), false,
        reason: '۱۰۳۱ تطبیقی با ۱۰۲ ندارد');
  });

  test('تک تطبیق قوی → حالت direct برای چاپ مستقیم', () async {
    final cands = await AssistantResolver.resolve('1024');
    final decision = AssistantResolver.decide(cands);
    expect(decision.mode, 'direct',
        reason: 'تنها یک سفارش با پسوند ۱۰۲۴ → مستقیم چاپ');
    expect(decision.candidates.single.type, DocType.ticket);
  });

  test('چند تطبیق → حالت list برای انتخاب کاربر', () async {
    final cands = await AssistantResolver.resolve('102');
    final decision = AssistantResolver.decide(cands);
    expect(decision.mode, 'list');
    expect(decision.candidates.length, greaterThanOrEqualTo(2));
  });

  test('صفر تطبیق → حالت suggest', () async {
    final cands = await AssistantResolver.resolve('9999');
    final decision = AssistantResolver.decide(cands);
    expect(decision.mode, 'suggest');
    expect(decision.candidates, isEmpty);
  });

  test('برگشت از فروش هم در resolve پوشش داده می‌شود', () async {
    final cands = await AssistantResolver.resolve('0001');
    expect(cands.any((c) => c.type == DocType.salesReturn), true,
        reason: 'RTR-1405-0001 با پسوند ۰۰۰۱ تطبیق دارد');
  });

  test('پیش‌فاکتور جدا از فاکتور فروش resolves می‌شود', () async {
    final db = await Db.instance();
    final now = DateTime.now().toIso8601String();
    await db.insert('invoices', {
      'ticket_id': 1,
      'number': '20260101-1410',
      'total': 300000,
      'paid': 0,
      'remaining': 300000,
      'discount': 0,
      'kind': 'pre',
      'status': 'active',
      'cancelled_at': '',
      'cancel_reason': '',
      'note': '',
      'cost': 0,
      'damage': 0,
      'profit_note': '',
      'pdf_path': '',
      'issued_at': now,
      'updated_at': now,
    });
    final cands = await AssistantResolver.resolve('1410');
    expect(cands.any((c) => c.type == DocType.preInvoice), true);
    expect(cands.any((c) => c.type == DocType.saleInvoice), false,
        reason: '۱۴۱۰ فقط پیش‌فاکتور است');
  });
}
