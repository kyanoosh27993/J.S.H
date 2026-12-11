/// گارد دلتای صندوق پرداخت موبایل — R9-FIN-003 (نسخه ۴.۱.۰)
/// پرداخت‌های pushRows قبلاً فقط ردیف دفتر می‌ساختند و موجودی صندوق/
/// بانک را تغییر نمی‌دادند (تصمیم محصول معوق). اکنون: دلتای منبع وجه +
/// account_ops ایده‌مپوتنت (client_uuid) + op_id روی payments + ثبت
/// مقصد تفکیک‌شده روی خود ردیف. تصمیم محصول: مقصد از خود ردیف گوشی،
/// وگرنه حساب پیش‌فرض همان نوع (bank → نخستین حساب بانکی، بقیه →
/// نخستین صندوق).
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
    tempDir = await Directory.systemTemp.createTemp('jsh_r9_fin003');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  Future<int> seedTicket(String code) async {
    final db = await Db.instance();
    final now = DateTime.now().toIso8601String();
    final custId = await db
        .insert('customers', {'name': 'مشتری $code', 'created_at': now});
    final devId = await db.insert(
        'devices', {'customer_id': custId, 'model': 'مدل', 'serial': code});
    return db.insert('tickets', {
      'code': code,
      'customer_id': custId,
      'device_id': devId,
      'defect': 'عیب',
      'intake_date': now,
      'due_date': now,
      'status': 'intake',
      'created_at': now,
      'updated_at': now,
    });
  }

  test('R9-FIN-003 — پرداخت نقدی موبایل: موجودی صندوق پیش‌فرض بالا می‌رود',
      () async {
    final db = await Db.instance();
    final tid = await seedTicket('RCP-R9F-001');
    final before = (await db.rawQuery(
            'SELECT COALESCE(balance,0) b FROM cashboxes ORDER BY id ASC LIMIT 1'))
        .first['b'] as int;
    final res = await MobileLinkService.pushRows({
      'payments': [
        {
          'temp_id': 1,
          'table': 'payments',
          'client_uuid': 'm-r9-pay-1',
          'ticket_id': tid,
          'amount': 150000,
          'method': 'cash',
        },
      ],
    });
    expect(res['ok'], isTrue, reason: '${res['error']}');
    final after = (await db.rawQuery(
            'SELECT COALESCE(balance,0) b FROM cashboxes ORDER BY id ASC LIMIT 1'))
        .first['b'] as int;
    expect(after - before, 150000,
        reason: 'پرداخت موبایل باید موجودی صندوق پیش‌فرض را زیاد کند');
    // account_ops + اتصال op_id به ردیف payment
    final ops = await db.query('account_ops',
        where: "client_uuid='m-r9-pay-1' AND kind='receive'");
    expect(ops.length, 1, reason: 'یک عملیات دریافت — نه بیشتر');
    expect((ops.first['amount'] as num).toInt(), 150000);
    expect('${ops.first['source']}', 'cashbox');
    final pay = (await db.query('payments',
        where: "ticket_id=?", whereArgs: [tid]))
      .first;
    expect(pay['op_id'], ops.first['id'],
        reason: 'payments.op_id به عملیات صندوق وصل شد');
    expect('${pay['dest_kind']}', 'cashbox',
        reason: 'مقصد تفکیک‌شده روی ردیف پرداخت ثبت شد');
  });

  test('R9-FIN-003 — پوش دوباره همان client_uuid: بدون پست دوبله؛ ویرایش مبلغ → دلتا',
      () async {
    final db = await Db.instance();
    final tid = await seedTicket('RCP-R9F-002');
    final payload = {
      'payments': [
        {
          'temp_id': 1,
          'table': 'payments',
          'client_uuid': 'm-r9-pay-2',
          'ticket_id': tid,
          'amount': 100000,
          'method': 'cash',
        },
      ],
    };
    final r1 = await MobileLinkService.pushRows(payload);
    expect(r1['ok'], isTrue);
    final bal1 = (await db.rawQuery(
            'SELECT COALESCE(balance,0) b FROM cashboxes ORDER BY id ASC LIMIT 1'))
        .first['b'] as int;
    // پوش تکراری — هیچ تغییری
    final r2 = await MobileLinkService.pushRows(payload);
    expect(r2['ok'], isTrue);
    final bal2 = (await db.rawQuery(
            'SELECT COALESCE(balance,0) b FROM cashboxes ORDER BY id ASC LIMIT 1'))
        .first['b'] as int;
    expect(bal2, bal1, reason: 'پوش تکراری نباید دوباره موجودی را تغییر دهد');
    final ops = await db.query('account_ops',
        where: "client_uuid='m-r9-pay-2' AND kind='receive'");
    expect(ops.length, 1);
    // ویرایش مبلغ روی گوشی → فقط دلتای تفاوت
    payload['payments'] = [
      {
        'temp_id': 1,
        'table': 'payments',
        'client_uuid': 'm-r9-pay-2',
        'ticket_id': tid,
        'amount': 130000,
        'method': 'cash',
      },
    ];
    final r3 = await MobileLinkService.pushRows(payload);
    expect(r3['ok'], isTrue);
    final bal3 = (await db.rawQuery(
            'SELECT COALESCE(balance,0) b FROM cashboxes ORDER BY id ASC LIMIT 1'))
        .first['b'] as int;
    expect(bal3 - bal2, 30000,
        reason: 'ویرایش مبلغ فقط دلتای ۳۰هزار را اعمال می‌کند');
    final opsAfter = await db.query('account_ops',
        where: "client_uuid='m-r9-pay-2' AND kind='receive'");
    expect((opsAfter.first['amount'] as num).toInt(), 130000);
  });

  test('R9-FIN-003 — پرداخت بانکی موبایل: نخستین حساب بانکی', () async {
    final db = await Db.instance();
    final bankId = await db.insert('bank_accounts', {
      'name': 'بانک تست R9',
      'balance': 0,
    });
    final tid = await seedTicket('RCP-R9F-003');
    final res = await MobileLinkService.pushRows({
      'payments': [
        {
          'temp_id': 1,
          'table': 'payments',
          'client_uuid': 'm-r9-pay-3',
          'ticket_id': tid,
          'amount': 90000,
          'method': 'bank',
        },
      ],
    });
    expect(res['ok'], isTrue, reason: '${res['error']}');
    final bal = (await db.rawQuery(
            'SELECT COALESCE(balance,0) b FROM bank_accounts WHERE id=?',
            [bankId])).first['b'] as int;
    expect(bal, 90000, reason: 'پرداخت بانکی به نخستین حساب بانکی می‌رود');
    final pay = (await db
        .query('payments', where: 'ticket_id=?', whereArgs: [tid])).first;
    expect('${pay['dest_kind']}', 'bank');
    expect(pay['dest_id'], bankId);
  });

  test('R9-FIN-003 — dest_id معتبر از خود ردیف گوشی ترجیح دارد', () async {
    final db = await Db.instance();
    final boxes = await db.rawQuery('SELECT id FROM cashboxes ORDER BY id ASC');
    final lastId = boxes.last['id'] as int;
    final tid = await seedTicket('RCP-R9F-004');
    final res = await MobileLinkService.pushRows({
      'payments': [
        {
          'temp_id': 1,
          'table': 'payments',
          'client_uuid': 'm-r9-pay-4',
          'ticket_id': tid,
          'amount': 50000,
          'method': 'cash',
          'dest_kind': 'cashbox',
          'dest_id': lastId,
        },
      ],
    });
    expect(res['ok'], isTrue, reason: '${res['error']}');
    final pay = (await db
        .query('payments', where: 'ticket_id=?', whereArgs: [tid])).first;
    expect(pay['dest_id'], lastId,
        reason: 'مقصد صریح گوشی حفظ می‌شود (صندوق آخر، نه پیش‌فرض)');
    final ops = await db.query('account_ops',
        where: "client_uuid='m-r9-pay-4' AND kind='receive'");
    expect(ops.first['source_id'], lastId);
  });

  test('R9-FIN-003 — دفتر حساب همچنان درست پست می‌شود (رگرسیون R1)', () async {
    final db = await Db.instance();
    final tid = await seedTicket('RCP-R9F-005');
    final res = await MobileLinkService.pushRows({
      'payments': [
        {
          'temp_id': 1,
          'table': 'payments',
          'client_uuid': 'm-r9-pay-5',
          'ticket_id': tid,
          'amount': 70000,
          'method': 'cash',
        },
      ],
    });
    expect(res['ok'], isTrue);
    final ids = (res['ids'] ?? {}) as Map<String, dynamic>;
    final payId = (((ids['payments'] ?? {}) as Map).values.first) as int;
    final credit = await db.query('ledger',
        where: "ref_kind='payment' AND ref_id=? AND credit>0",
        whereArgs: [payId]);
    expect(credit.length, 1);
    expect((credit.first['credit'] as num).toInt(), 70000,
        reason: 'ردیف دفتر مثل قبل — پست صندوق جایگزینش نشده');
  });
}
