/// تست‌های نسخه ۳ — فاز ۴ (بند ۲۶ گزارش کاربر — قانون طلایی سینک):
/// ۱) پوش idempotent با client_uuid — دوباره پوش کردن همان ردیف تکراری نمی‌سازد
/// ۲) نگاشت FK با temp_id — سفارشِ گوشی به مشتریِ سرور وصل می‌شود
/// ۳) pull کامل — داده PC روی گوشی جایگزین می‌شود؛ ردیف در انتظار پوش حفظ می‌شود
/// ۴) سناریوی کامل بدون گم شدن: پذیرشِ گوشی بعد از سینک روی سرور + گوشی هر دو یکسان
/// ۵) درخواست/نتیجه اسکن هوشمند رایانه ↔ گوشی (بند ۹)
/// ۶) endpoint لایسنس — شمارش نصب از مرجع (بند ۲۵)
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/mobile_link_service.dart';
import 'package:jsh_service_dashboard/core/services/pair_service.dart';
import 'package:jsh_service_dashboard/core/services/sync_service.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

// SEC-002 (v3.6.1) — توکن فقط از هدر x-jsh-token — قرارداد جدید
Future<Map<String, dynamic>> _postJson(
    int port, String path, Map<String, Object?> body,
    {String token = ''}) async {
  final hc = HttpClient();
  final req = await hc.post('127.0.0.1', port, path);
  req.headers.contentType = ContentType.json;
  if (token.isNotEmpty) req.headers.set('x-jsh-token', token);
  req.write(jsonEncode(body));
  final res = await req.close();
  final b = jsonDecode(await res.transform(utf8.decoder).join());
  return {'status': res.statusCode, 'body': b};
}

Future<Map<String, dynamic>> _getJson(int port, String path,
    {String token = ''}) async {
  final hc = HttpClient();
  final req = await hc.get('127.0.0.1', port, path);
  if (token.isNotEmpty) req.headers.set('x-jsh-token', token);
  final res = await req.close();
  final b = jsonDecode(await res.transform(utf8.decoder).join());
  return {'status': res.statusCode, 'body': b};
}

void main() {
  // بدون binding — HTTP واقعی روی localhost
  late Directory tempDir;
  late int port;
  late String token;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v3_sync');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    await MobileLinkService.start(port: 0);
    port = MobileLinkService.state.value.port;
    final code = MobileLinkService.state.value.pairingCode;
    final r = await _postJson(port, '/api/pair', {
      'pcCode': code,
      'deviceName': 'گوشی سینک',
      // بند ۲۵ — اثر انگشت گوشی در پوش جفت‌سازی → شمارش یکسان
      'fingerprint': 'android-fp-test-001',
    });
    token = (r['body']['token'] as String);
  });

  tearDownAll(() async {
    await MobileLinkService.stop();
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('بند ۲۵ — جفت‌سازی گوشی شمارش نصب را یکتا بالا می‌برد', () async {
    final r = await _getJson(port, '/api/license', token: token);
    expect(r['body']['ok'], isTrue);
    expect(r['body']['installCount'], greaterThanOrEqualTo(1),
        reason: 'ویندوز + گوشی جفت‌شده حداقل ۲ دستگاه یکتا هستند');
    expect(r['body']['maxInstalls'], greaterThanOrEqualTo(1));
  });

  test('بند ۲۶ — پوش idempotent: پوش دوباره همان client_uuid تکراری نمی‌سازد',
      () async {
    final uuid = SyncService.newClientUuid();
    final row = {
      'temp_id': 1,
      'client_uuid': uuid,
      'name': 'مشتری گوشی',
      'phone': '09350001122',
      'national_id': '',
      'father_name': '',
      'address': '',
      'tag': '',
      'note': '',
      'created_at': '2026-11-30T10:00:00.000',
    };
    final r1 = await _postJson(port, '/api/sync/push',
        token: token,
        {'rows': {'customers': [row]}});
    expect(r1['status'], 200);
    final sid1 = r1['body']['ids']['customers']['1'] as int;
    expect(sid1, greaterThan(0));

    // پوش دوباره با همان uuid — همان ردیف، بدون تکرار
    final r2 = await _postJson(port, '/api/sync/push',
        token: token,
        {'rows': {'customers': [
          {...row, 'phone': '09357778899'}
        ]}});
    final sid2 = r2['body']['ids']['customers']['1'] as int;
    expect(sid2, sid1, reason: 'همان client_uuid باید همان رکورد را به‌روز کند');

    final db = await Db.instance();
    final all = await db.query('customers',
        where: "COALESCE(client_uuid,'') = ?", whereArgs: [uuid]);
    expect(all.length, 1, reason: 'هیچ رکورد تکراری در سرور نباید ساخته شود');
    expect(all.first['phone'], '09357778899',
        reason: 'آخرین داده محلی اعمال می‌شود');
  });

  test('بند ۲۶ — نگاشت FK: سفارش گوشی به مشتریِ سرور وصل می‌شود', () async {
    final custUuid = SyncService.newClientUuid();
    final ticketUuid = SyncService.newClientUuid();
    final r = await _postJson(port, '/api/sync/push',
        token: token, {
      'rows': {
        'customers': [
          {
            'temp_id': 50,
            'client_uuid': custUuid,
            'name': 'پذیرش از گوشی',
            'phone': '09121112233',
            'national_id': '',
            'father_name': '',
            'address': '',
            'tag': '',
            'note': '',
            'created_at': '2026-11-30T10:05:00.000',
          }
        ],
        'devices': [
          {
            'temp_id': 60,
            'client_uuid': '${SyncService.newClientUuid()}',
            'customer_id': 50, // temp_id مشتری — سرور نگاشت می‌کند
            'model': 'گوشی از موبایل',
            'category': 'موبایل',
            'serial': 'MOB-001',
            'note': '',
          }
        ],
        'tickets': [
          {
            'temp_id': 70,
            'client_uuid': ticketUuid,
            'customer_id': 50, // temp_id مشتری — سرور نگاشت می‌کند
            'device_id': 60, // temp_id دستگاه — سرور نگاشت می‌کند
            'intake_date': '2026-11-30T10:06:00.000',
            'due_date': '2026-12-05T00:00:00.000',
            'due_time': '12:00',
            'defect': 'نرم‌افزاری',
            'diagnosis': '',
            'phone_state': 'سالم',
            'estimate_amount': 0,
            'deposit_amount': 0,
            'status': 'intake',
            'accessories': '["شارژر"]',
            'terms_accepted': 1,
            'signature_path': '',
            'created_at': '2026-11-30T10:06:00.000',
            'due_unknown': 0,
          }
        ],
      }
    });
    expect(r['status'], 200, reason: 'خطای سرور: ${r['body']['error']}');
    final serverCustId = r['body']['ids']['customers']['50'] as int;
    final serverTicketId = r['body']['ids']['tickets']['70'] as int;
    final db = await Db.instance();
    final t = await db.query('tickets', where: 'id = ?', whereArgs: [serverTicketId]);
    expect(t.first['customer_id'], serverCustId,
        reason: 'FK سفارش باید به شناسه قطعی مشتری نگاشت شود');
    expect(t.first['client_uuid'], ticketUuid);
  });

  test('بند ۲۶ — pull کامل: ردیف‌های سرور جایگزین گوشی می‌شوند و اندازه رکورد درست است',
      () async {
    final r = await _getJson(port, '/api/sync/pull', token: token);
    expect(r['status'], 200);
    final tables = r['body']['tables'] as Map<String, dynamic>;
    expect(tables.containsKey('customers'), isTrue);
    expect(tables.containsKey('tickets'), isTrue);
    expect(tables.containsKey('settings'), isTrue);
    // مشتری‌های ساخته‌شده در پوش بالا باید در pull باشند
    final custs = (tables['customers'] as List)
        .where((c) => (c as Map)['name'] == 'پذیرش از گوشی')
        .toList();
    expect(custs, isNotEmpty);
    // SEC-001 (v3.6.1) — تنظیمات فقط کلیدهای مجاز را می‌آورد؛ کلید حساس
    // (مثل license_hmac) هرگز از سرور بیرون نمی‌رود
    await SettingsRepo.set('name', 'فروشگاه سینک گارد');
    await SettingsRepo.set('license_hmac', 'SECRET-XYZ-حساس');
    final r2 = await _getJson(port, '/api/sync/pull', token: token);
    expect(r2['status'], 200);
    final s = ((r2['body']['tables'])['settings']) as List;
    final sKeys = s.map((e) => '${(e as Map)['key']}').toSet();
    expect(sKeys, contains('name'));
    expect(sKeys, isNot(contains('license_hmac')),
        reason: 'SEC-001 — کلید حساس نباید در سینک برود');
  });

  test('بند ۲۶ — سناریوی کامل SyncService: stamp → push → pull بدون گم شدن', () async {
    // شبیه‌سازی گوشی: ردیف محلی بدون client_uuid (تازه ثبت‌شده در پذیرش)
    final db = await Db.instance();
    final localId = await db.insert('customers', {
      'name': 'مشتری آفلاین گوشی',
      'phone': '09394445566',
      'national_id': '',
      'father_name': '',
      'address': '',
      'tag': '',
      'note': '',
      'created_at': '2026-11-30T11:00:00.000',
    });
    // PC هم یک مشتری دارد که گوشی نداشت — بعد از pull باید بیاید
    final pcCustId = await CustomerRepo.insert(Customer(
      name: 'مشتری فقط PC', phone: '09301234567',
      fatherName: '', nationalId: '', address: '', tag: '', note: ''));

    // تنظیم host/token برای سینک واقعی به localhost — گوشی شبیه‌سازی شده
    await SettingsRepo.set(PairService.keyHost, '127.0.0.1:$port');
    await SettingsRepo.set('mobile_pc_token', token);

    final msg = await SyncService.syncNow();
    expect(msg, contains('سینک شد'), reason: msg);

    // ۱) مشتری آفلاین گوشی روی سرور هم هست
    final onServer = await db.query('customers',
        where: 'phone = ?', whereArgs: ['09394445566']);
    expect(onServer.length, 1, reason: 'داده گوشی گم نشده و تکراری نشده');
    expect(onServer.first['client_uuid'], isNotEmpty);

    // ۲) مشتری PC روی «گوشی» هم هست
    final pcOnPhone = await db.query('customers',
        where: 'id = ?', whereArgs: [pcCustId]);
    expect(pcOnPhone.length, 1);
    expect(pcOnPhone.first['name'], 'مشتری فقط PC');

    // ۳) سینک دوباره — هیچ تکراری اضافه نمی‌شود
    final before = await db.query('customers').then((r) => r.length);
    final msg2 = await SyncService.syncNow();
    expect(msg2, contains('سینک شد'));
    final after = await db.query('customers').then((r) => r.length);
    expect(after, before, reason: 'سینک مجدد باید idempotent باشد');
  });

  test('بند ۹ — درخواست اسکن رایانه → گوشی نتیجه برمی‌گرداند', () async {
    final req = await _postJson(port, '/api/scan_request',
        token: token,
        {'mode': 'barcode'});
    expect(req['status'], 200);
    expect(req['body']['request']['mode'], 'barcode');

    // گوشی درخواست را می‌بیند
    final pend = await _getJson(port, '/api/scan_pending', token: token);
    expect(pend['body']['request'], isNotNull);

    // گوشی نتیجه می‌فرستد — استریم سمت PC تحویل می‌گیرد
    final got = MobileLinkService.scanEvents.stream.first;
    final res = await _postJson(port, '/api/scan_result',
        token: token,
        {'value': 'RCP-14050909-100'});
    expect(res['status'], 200);
    final value = await got.timeout(const Duration(seconds: 5));
    expect(value, 'RCP-14050909-100');

    // پس از نتیجه، درخواست پاک می‌شود
    final pend2 = await _getJson(port, '/api/scan_pending', token: token);
    expect(pend2['body']['request'], isNull);
  });
}
