/// گارد پست مالی سینک موبایل — R1-FIN-003 (نسخه ۴.۰.۱)
/// pushRows موبایل قبلاً فاکتور/پرداخت را «خام» درج می‌کرد (بدون دفتر) —
/// اکنون: فاکتور قطعی فعال → بدهکاری دفتر؛ پرداخت → credit دفتر؛
/// پوش تکراری → بدون ردیف دوبله (ایده‌مپوتنت).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'dart:io';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/mobile_link_service.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_r1_fin003');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('R1-FIN-003 — پوش فاکتور قطعی + پرداخت → دفتر پست می‌شود و دوبله ممنوع',
      () async {
    final db = await Db.instance();
    final now = DateTime.now().toIso8601String();
    final custId = await db.insert(
        'customers', {'name': 'مشتری سینک مالی', 'created_at': now});
    final devId = await db.insert('devices',
        {'customer_id': custId, 'model': 'مدل', 'serial': 'SN-R1'});
    final tid = await db.insert('tickets', {
      'code': 'RCP-R1FIN-001',
      'customer_id': custId,
      'device_id': devId,
      'defect': 'عیب',
      'intake_date': now,
      'due_date': now,
      'status': 'intake',
      'created_at': now,
      'updated_at': now,
    });
    // پوش: فاکتور قطعی ۵۰۰,۰۰۰ با تخفیف ۵۰,۰۰۰ + پرداخت ۲۰۰,۰۰۰
    final payload = {
      'invoices': [
        {
          'temp_id': 1,
          'table': 'invoices',
          'client_uuid': 'm-r1-inv',
          'ticket_id': tid,
          'number': '20260101-R1001',
          'kind': 'final',
          'status': 'active',
          'total': 500000,
          'discount': 50000,
          'paid': 200000,
          'remaining': 250000,
        },
      ],
      'payments': [
        {
          'temp_id': 2,
          'table': 'payments',
          'client_uuid': 'm-r1-pay',
          'ticket_id': tid,
          'amount': 200000,
          'method': 'cash',
        },
      ],
    };
    final res1 = await MobileLinkService.pushRows(payload);
    expect(res1['ok'], isTrue, reason: '${res1['error']}');
    final ids = (res1['ids'] ?? {}) as Map<String, dynamic>;
    final invId = (((ids['invoices'] ?? {}) as Map).values.first) as int;
    final payId = (((ids['payments'] ?? {}) as Map).values.first) as int;

    // بدهکاری فاکتور = کل − تخفیف = ۴۵۰,۰۰۰
    final debit = await db.query('ledger',
        where: "ref_kind='sale' AND ref_id=? AND debit>0",
        whereArgs: [invId]);
    expect(debit.length, 1,
        reason: 'فاکتور قطعی موبایل باید یک ردیف بدهکاری داشته باشد');
    expect((debit.first['debit'] as num).toInt(), 450000,
        reason: 'بدهکاری = خالص (کل − تخفیف) — همان قرارداد PC');
    expect(debit.first['party_id'], custId);

    // credit پرداخت — namespace تمیز payment
    final credit = await db.query('ledger',
        where: "ref_kind='payment' AND ref_id=? AND credit>0",
        whereArgs: [payId]);
    expect(credit.length, 1,
        reason: 'پرداخت موبایل باید یک ردیف credit در دفتر داشته باشد');
    expect((credit.first['credit'] as num).toInt(), 200000);

    // پوش دوباره (همان client_uuid) → هیچ ردیف دوبله‌ای ساخته نمی‌شود
    final res2 = await MobileLinkService.pushRows(payload);
    expect(res2['ok'], isTrue);
    final debit2 = await db.query('ledger',
        where: "ref_kind='sale' AND ref_id=? AND debit>0",
        whereArgs: [invId]);
    final credit2 = await db.query('ledger',
        where: "ref_kind='payment' AND ref_id=? AND credit>0",
        whereArgs: [payId]);
    expect(debit2.length, 1, reason: 'پست دوبله ممنوع');
    expect(credit2.length, 1, reason: 'پست دوبله ممنوع');

    // ویرایش مبلغ روی گوشی → مبلغ دفتر sync می‌شود
    payload['invoices']![0]['total'] = 600000;
    final res3 = await MobileLinkService.pushRows(payload);
    expect(res3['ok'], isTrue);
    final debit3 = await db.query('ledger',
        where: "ref_kind='sale' AND ref_id=? AND debit>0",
        whereArgs: [invId]);
    expect((debit3.first['debit'] as num).toInt(), 550000,
        reason: 'ویرایش مبلغ روی گوشی به دفتر sync می‌شود');
  });

  test('R1-FIN-003ب — فاکتور پیش/ابطال‌شده پست نمی‌شود', () async {
    final db = await Db.instance();
    final now = DateTime.now().toIso8601String();
    final custId = await db.insert(
        'customers', {'name': 'مشتری پست‌نشدنی', 'created_at': now});
    final devId = await db.insert('devices',
        {'customer_id': custId, 'model': 'مدل', 'serial': 'SN-R1B'});
    final tid = await db.insert('tickets', {
      'code': 'RCP-R1FIN-002',
      'customer_id': custId,
      'device_id': devId,
      'defect': 'عیب',
      'intake_date': now,
      'due_date': now,
      'status': 'intake',
      'created_at': now,
      'updated_at': now,
    });
    final res = await MobileLinkService.pushRows({
      'invoices': [
        {
          'temp_id': 3,
          'table': 'invoices',
          'client_uuid': 'm-r1-pre',
          'ticket_id': tid,
          'number': '20260101-R1002',
          'kind': 'pre',
          'status': 'active',
          'total': 100000,
          'discount': 0,
        },
      ],
    });
    expect(res['ok'], isTrue, reason: '${res['error']}');
    final ids = (res['ids'] ?? {}) as Map<String, dynamic>;
    final invId = (((ids['invoices'] ?? {}) as Map).values.first) as int;
    final rows = await db.query('ledger',
        where: "ref_kind='sale' AND ref_id=?", whereArgs: [invId]);
    expect(rows, isEmpty,
        reason: 'پیش‌فاکتور مثل PC پست دفتر نمی‌شود');
  });
}
