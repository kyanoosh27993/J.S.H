/// v3.6.1 — فاز ۱ امنیت (ROADMAP_36): گارد تست هر رفع
/// ─────────────────────────────────────────────────────────────
/// SEC-001  سینک بدون users + settings فقط کلیدهای مجاز
/// SEC-002  توکن فقط از هدر x-jsh-token (خاموشی مسیر URL)
/// SEC-003  سقف واقعی حجم بدنه — chunked هم دور نمی‌زند
/// SEC-005  سوپروایزر PBKDF2 (همان رمز) — بروت‌فورس هش عملی نیست
/// RBAC-002 بستن خود-ارتقا در UserRepo (ساخت مدیر/تغییر نقش خود)
/// RT-007   entitlement از توکن امضاشده، نه settings
/// RT-008   نشست غیرفعال/حذف‌شده فوراً بسته می‌شود + اعمال تغییر نقش
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/activation_service.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/license_v2_service.dart';
import 'package:jsh_service_dashboard/core/services/mobile_link_service.dart';
import 'package:jsh_service_dashboard/core/services/service_guard.dart';
import 'package:jsh_service_dashboard/core/services/supervisor_service.dart';
import 'package:jsh_service_dashboard/core/services/sync_service.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

/// توکن نمونه امضاشده با کلید خصوصی واقعی سازنده (همان فیکسچر فاز ۲)
const String kRealSampleToken =
    'JSHLIC2.eyJjdXN0IjoiQ1VTVC1TQU1QTEUiLCJlZGl0aW9uIjoicHJvZmVzc2lvbmFsIiwiZXhwIjoiMjAzMC0wMS0wMVQwMDowMDowMC4wMDBaIiwiZmVhdCI6WyJjb3JlIiwicG9zIiwiY3VzdG9tZXJzIiwiaW52ZW50b3J5IiwicmVwb3J0cyIsImFjY291bnRpbmciLCJ0aGVybWFsX3ByaW50IiwibWFuYWdlcl9zdGF0cyJdLCJmcCI6IlNBTVBMRS1GUCIsImlzcyI6IjIwMjYtMDEtMDFUMDA6MDA6MDAuMDAwWiIsImtleUlkIjoianNoLTIwMjYtMDEiLCJsaWQiOiJKU0gtTC1TQU1QTEUtMDAwMSIsIm1heERldiI6MywicGxhdCI6ImJvdGgiLCJwcm9kIjoiSlNIIiwidmVyIjoyfQ.3AiTloA_-yIEkk6H2KrP-LIQr3TI-5r7lConCnQlSGFSebwl2KLXRFVUkahzQCTYBo7QY9Q2CLckmG-w70c8Bg.jsh-2026-01';

void main() {
  // بدون TestWidgetsFlutterBinding — به HTTP واقعی روی localhost نیاز داریم
  // (binding تست، HttpClient را رهگیری و همه پاسخ‌ها را 400 می‌کند)
  late io.Directory tempDir;
  late int port;
  late String token; // توکن جفت‌شده برای تست‌های SEC-002/003

  setUpAll(() async {
    tempDir = await io.Directory.systemTemp.createTemp('jsh_v361_sec');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    await MobileLinkService.start(port: 0);
    port = MobileLinkService.state.value.port;
    // جفت‌سازی یک گوشی آزمایشی — توکن معتبر برای تست هدر
    final code = MobileLinkService.state.value.pairingCode;
    expect(code, isNotEmpty);
    final hc = io.HttpClient();
    final req =
        await hc.post('127.0.0.1', port, '/api/pair');
    req.headers.contentType = io.ContentType.json;
    req.write('{"pcCode":"$code","deviceName":"گوشی گارد ۳۶۱"}');
    final res = await req.close();
    expect(res.statusCode, 200);
    final body = jsonDecode(await res.transform(utf8.decoder).join());
    token = (body as Map)['token'] as String;
    expect(token, isNotEmpty);
    // کاربر عادی محدود برای تست‌های RBAC-002/RT-008
    final (uid, seedErr) = await UserRepo.create(
      username: 'sec_limited',
      displayName: 'کاربر محدود',
      role: kRoleUser,
      password: 'pass123456',
    );
    expect(seedErr, '');
    expect(uid, isNotNull);
  });

  tearDownAll(() async {
    await MobileLinkService.stop();
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('SEC-001 — سینک بدون users و settings فیلترشده', () {
    test('payload pull جدول users ندارد و settings فقط کلیدهای مجاز دارد',
        () async {
      // ردیف‌های حساس و مجاز در settings
      await SettingsRepo.set('license_v2_token', 'SECRET-TOKEN-XYZ');
      await SettingsRepo.set('license_hmac', 'SECRET-HMAC-VALUE');
      await SettingsRepo.set('name', 'فروشگاه گارد');
      await SettingsRepo.set('reminder_days', '3');

      final payload = await MobileLinkService.syncPullPayload();
      final tables = (payload['tables'] ?? {}) as Map<String, Object?>;

      // ۱) users هرگز به گوشی نمی‌رود
      expect(tables.containsKey('users'), isFalse,
          reason: 'SEC-001 — هش رمز کاربران نباید به گوشی برسد');
      expect(MobileLinkService.kSyncPullTablesServer.contains('users'),
          isFalse);

      // ۲) settings فقط کلیدهای مجاز
      final settings = (tables['settings'] ?? []) as List;
      final keys = settings
          .map((s) => '${(s as Map)['key']}')
          .toSet();
      expect(keys.contains('license_v2_token'), isFalse,
          reason: 'توکن لایسنس نباید در سینک برود');
      expect(keys.contains('license_hmac'), isFalse);
      expect(keys.contains('name'), isTrue);
      expect(keys.contains('reminder_days'), isTrue);
      expect(
          keys.difference(MobileLinkService.kSyncSettingKeys.toSet()),
          isEmpty,
          reason: 'هیچ کلید غیرمجازی نباید در payload باشد');

      // ۳) تک‌منبع — ثابت گوشی همان ثابت سرور است
      expect(kSyncSettingKeys,
          equals(MobileLinkService.kSyncSettingKeys));
    });
  });

  group('SEC-002 — توکن فقط از هدر x-jsh-token', () {
    test('توکن معتبر در URL → 401 (مسیر قدیمی خاموش)', () async {
      final hc = io.HttpClient();
      final req = await hc.get('127.0.0.1', port, '/api/verify?token=$token');
      final res = await req.close();
      expect(res.statusCode, 401,
          reason: 'توکن در URL حتی معتبر هم پذیرفته نمی‌شود');
      await res.drain();
    });

    test('توکن معتبر در هدر → 200', () async {
      final hc = io.HttpClient();
      final req = await hc.get('127.0.0.1', port, '/api/verify');
      req.headers.set('x-jsh-token', token);
      final res = await req.close();
      expect(res.statusCode, 200);
      await res.drain();
    });

    test('/api/session — sid با هدر گرفته می‌شود، با URL رد', () async {
      final hc = io.HttpClient();
      // URL — رد
      var req =
          await hc.get('127.0.0.1', port, '/api/session?token=$token');
      var res = await req.close();
      expect(res.statusCode, 401);
      await res.drain();
      // هدر — صدور sid
      req = await hc.get('127.0.0.1', port, '/api/session');
      req.headers.set('x-jsh-token', token);
      res = await req.close();
      expect(res.statusCode, 200);
      final body = jsonDecode(await res.transform(utf8.decoder).join());
      expect((body as Map)['sid'], isNotEmpty);
    });

    test('توکن غلط در هدر → 401 (پذیرش از مسیر دیگر نیست)', () async {
      final hc = io.HttpClient();
      final req = await hc.get('127.0.0.1', port, '/api/verify');
      req.headers.set('x-jsh-token', 'not-a-real-token');
      final res = await req.close();
      expect(res.statusCode, 401);
      await res.drain();
    });
  });

  group('SEC-003 — سقف واقعی بدنه (chunked دور نمی‌زند)', () {
    test('readBody جریان بیش از ۱۰ مگابایت را با استثنا رد می‌کند', () async {
      final chunk = List.filled(1024 * 1024, 65); // ۱ مگابایت
      Stream<List<int>> oversized() async* {
        for (var i = 0; i < 11; i++) {
          yield chunk; // ۱۱ مگابایت — از سقف می‌گذرد
        }
      }

      await expectLater(
        MobileLinkService.readBody(oversized()),
        throwsA(isA<BodyTooLargeException>()),
      );
    });

    test('readBody بدنه عادی JSON را درست می‌خواند', () async {
      final data = utf8.encode('{"op":"sync/pull","n":1}');
      Stream<List<int>> small() async* {
        yield data.sublist(0, 10);
        yield data.sublist(10);
      }

      final out = await MobileLinkService.readBody(small());
      expect(out['op'], 'sync/pull');
    });

    test('POST chunked بیش‌حجم از HTTP واقعی → 413', () async {
      final hc = io.HttpClient();
      // handshake بدنه را قبل از چک توکن می‌خواند — بهترین مسیر برای سنجش سقف
      final req = await hc.post('127.0.0.1', port, '/api/handshake');
      req.bufferOutput = false; // بدون Content-Length مشخص → chunked
      // نوشتن بیش از سقف — ۱۱ مگابایت
      final chunk = List.filled(1024 * 1024, 120);
      for (var i = 0; i < 11; i++) {
        req.add(chunk);
      }
      final res = await req.close();
      expect(res.statusCode, 413,
          reason: 'سقف باید با chunked هم اعمال شود');
      await res.drain();
    });
  });

  group('SEC-005 — سوپروایزر PBKDF2', () {
    test('رمز درست باز می‌کند، رمز غلط رد', () async {
      expect(SupervisorService.active, isFalse);
      expect(await SupervisorService.login('totally-wrong-pass'), isFalse);
      expect(SupervisorService.failCount, greaterThan(0));
      // رمز واقعی صاحب برنامه — تغییری نکرده؛ فقط ذخیره‌سازی PBKDF2 شده
      expect(await SupervisorService.login('AvrinSegal!Super1405'), isTrue);
      expect(SupervisorService.active, isTrue);
      SupervisorService.logout();
      expect(SupervisorService.active, isFalse);
    });

    test('verifyStrongHash فرمت جدید — هش قدیمی SHA-256 دیگر پذیرفته نیست',
        () {
      // هش قدیمی (SHA-256 تک‌دوری) در verifyStrongHash صادقانه false می‌دهد
      expect(AuthService.verifyStrongHash(
          'f3fd4187aff99a5c7110f3e6bc4149e45e87ae4c00816c0d33091ec6a2b1290f',
          'JSH::AVRIN_SEGAL::SUPER::1405',
          'AvrinSegal!Super1405'), isFalse);
    });
  });

  group('RBAC-002 — بستن خود-ارتقا', () {
    test('غیرمدیر نمی‌تواند اکانت مدیر بسازد', () async {
      final (limited, err) =
          await AuthService.login('sec_limited', 'pass123456');
      expect(err, '');
      final (id, createErr) = await UserRepo.create(
        username: 'escalated_admin',
        displayName: 'ارتقای غیرمجاز',
        role: kRoleAdmin,
        password: 'secret1234',
        actor: limited,
      );
      expect(id, isNull);
      expect(createErr, contains('مدیر'));
      final recents = await AuditRepo.recent(limit: 5);
      expect(recents.any((r) => r['action'] == 'rbac_escalation_blocked'),
          isTrue);
    });

    test('تغییر نقش اکانت خود ممنوع است', () async {
      final (limited, _) = await AuthService.login('sec_limited', 'pass123456');
      final row = await UserRepo.byUsernameRow('sec_limited');
      final err = await UserRepo.updateProfile(
        id: row!['id'] as int,
        displayName: 'کاربر محدود',
        role: kRoleAdmin,
        isActive: true,
        actor: limited,
      );
      expect(err, contains('خودتان'));
      // نقش در بانک دست‌نخورده ماند
      final after = await UserRepo.byUsernameRow('sec_limited');
      expect('${after!['role']}', kRoleUser);
    });

    test('مدیر همچنان می‌تواند برای دیگری مدیر بسازد', () async {
      final (admin, _) = await AuthService.login('admin', 'admin');
      final (id, err) = await UserRepo.create(
        username: 'delegated_admin',
        displayName: 'مدیر مجاز',
        role: kRoleAdmin,
        password: 'secret1234',
        actor: admin,
      );
      expect(err, '');
      expect(id, isNotNull);
    });
  });

  group('RT-007 — entitlement از توکن امضاشده نه settings', () {
    test('دستکاری edition بدون توکن → امکانات بسته + ردپای audit', () async {
      // فعال‌سازی واقعی — professional
      final state = LicenseState()..fingerprint = 'SAMPLE-FP';
      final err = await ActivationService.activate(state, kRealSampleToken);
      expect(err, isNull, reason: 'خطا: $err');
      expect(await LicenseV2Service.featureAllowed('pos'), isTrue);
      expect(await LicenseV2Service.featureAllowed('multi_branch'), isFalse);

      // پاک‌سازی معتبر — سپس دستکاری: edition ثبت بماند بدون توکن
      await LicenseV2Service.revokeLocal();
      await SettingsRepo.set('license_v2_edition', 'enterprise');
      expect(await LicenseV2Service.featureAllowed('multi_branch'), isFalse,
          reason: 'نسخه بدون توکن امضاشده هیچ امکاناتی باز نمی‌کند');
      final recents = await AuditRepo.recent(limit: 5);
      expect(recents.any((r) => r['action'] == 'license_v2_tamper_suspect'),
          isTrue);
    });

    test('دستکاری edition همراه توکن واقعی → امضا پیروز است', () async {
      // توکن معتبر + نسخه دستکاری‌شده در settings
      await SettingsRepo.set('license_v2_token', kRealSampleToken);
      await SettingsRepo.set('license_v2_edition', 'enterprise');
      // نسخه از امضای توکن در می‌آید: professional — multi_branch بسته
      expect(await LicenseV2Service.featureAllowed('multi_branch'), isFalse);
      // و هسته همچنان باز
      expect(await LicenseV2Service.featureAllowed('accounting'), isTrue);
    });

    test('توکن خراب‌شده → امکانات بسته + ردپای recheck', () async {
      // خراب‌سازی مستقل از مقدار امضا — ۱۰ کاراکتر اول بخش امضا X می‌شود
      final p3 = kRealSampleToken.split('.');
      final broken = '${p3[0]}.${p3[1]}.XXXXXXXXXX${p3[2].substring(10)}.${p3[3]}';
      await SettingsRepo.set('license_v2_token', broken);
      expect(await LicenseV2Service.featureAllowed('multi_branch'), isFalse);
      final recents = await AuditRepo.recent(limit: 5);
      expect(recents.any((r) => r['action'] == 'license_v2_recheck'), isTrue);
      // پاک‌سازی وضعیت لایسنس برای گروه‌های بعدی
      await LicenseV2Service.revokeLocal();
    });
  });

  group('RT-008 — راستی‌آزمایی نشست', () {
    test('غیرفعال‌سازی کاربر نشست را فوراً می‌بندد (بدون restart)', () async {
      final (id, err) = await UserRepo.create(
        username: 'rt008user',
        displayName: 'کاربر نشست',
        role: kRoleUser,
        password: 'pass123456',
      );
      expect(err, '');
      final (u, loginErr) = await AuthService.login('rt008user', 'pass123456');
      expect(loginErr, '');
      AppSession.I.currentUser = u;
      expect(await AppSession.I.revalidateSession(), isTrue);

      // غیرفعال‌سازی از بانک — مثل اقدام مدیر در نشست دیگر
      final db = await Db.instance();
      await db.update('users', {'is_active': 0},
          where: 'id = ?', whereArgs: [id]);
      expect(await AppSession.I.revalidateSession(force: true), isFalse);
      expect(AppSession.I.currentUser, isNull);

      // گارد سرویس هم fail-closed رد می‌کند
      await expectLater(
        ServiceGuard.require('page.dbmanager', 'عملیات محدود نشست مرده'),
        throwsA(isA<ServicePermissionException>()),
      );
      final recents = await AuditRepo.recent(limit: 5);
      expect(recents.any((r) => r['action'] == 'session_closed'), isTrue);
    });

    test('تغییر نقش بدون restart روی نشست اعمال می‌شود', () async {
      // فعال‌سازی دوباره همان کاربر
      final db = await Db.instance();
      final row = await UserRepo.byUsernameRow('rt008user');
      await db.update('users', {'is_active': 1},
          where: 'id = ?', whereArgs: [row!['id']]);
      final (u, _) = await AuthService.login('rt008user', 'pass123456');
      expect(u!.role, kRoleUser);
      AppSession.I.currentUser = u;

      // ارتقا از بانک (نشست مدیر دیگر)
      await db.update('users', {'role': kRoleAdmin},
          where: 'id = ?', whereArgs: [row['id']]);
      expect(await AppSession.I.revalidateSession(force: true), isTrue);
      expect(AppSession.I.currentUser!.role, kRoleAdmin);
      // و مجوز کامل اعمال شده
      expect(AppSession.I.can('page.dbmanager'), isTrue);

      // دموشن برعکس — دوباره کاربر
      await db.update('users', {'role': kRoleUser},
          where: 'id = ?', whereArgs: [row['id']]);
      expect(await AppSession.I.revalidateSession(force: true), isTrue);
      expect(AppSession.I.currentUser!.role, kRoleUser);
      expect(AppSession.I.can('page.dbmanager'), isFalse);
      AppSession.I.currentUser = null;
    });

    test('کاربر حذف‌شده — نشست بسته می‌شود', () async {
      final (id, err) = await UserRepo.create(
        username: 'rt008ghost',
        displayName: 'کاربر حذف',
        role: kRoleUser,
        password: 'pass123456',
      );
      expect(err, '');
      final (u, _) = await AuthService.login('rt008ghost', 'pass123456');
      AppSession.I.currentUser = u;
      final db = await Db.instance();
      await db.delete('users', where: 'id = ?', whereArgs: [id]);
      expect(await AppSession.I.revalidateSession(force: true), isFalse);
      expect(AppSession.I.currentUser, isNull);
    });

    test('گارد با نشست زنده اما بی‌مجوز همچنان رد می‌کند (رفساد RT-008 ندارد)',
        () async {
      final (u, _) = await AuthService.login('rt008user', 'pass123456');
      AppSession.I.currentUser = u;
      await expectLater(
        ServiceGuard.require('page.dbmanager', 'بدون مجوز'),
        throwsA(isA<ServicePermissionException>()),
      );
      AppSession.I.currentUser = null;
    });
  });
}
