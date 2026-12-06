/// حسابرسی ۰-۱۰۰ — گارد هاردنینگ رمز (v2.5.1): PBKDF2-HMAC-SHA256
///   ۱) ورود admin پیش‌فرض — هش جدید PBKDF2 — ورود موفق
///   ۲) هش قدیمی SHA-256 — ورود موفق + مهاجرت شفاف به PBKDF2 + ورود مجدد
///   ۳) کاربر جدید و تغییر رمز — مستقیماً فرمت جدید
///   ۴) رمز اشتباه — رد؛ هش قدیمی دست‌نخورده اگر رمز غلط بود
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart'
    show AuthService;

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
    tempDir = await Directory.systemTemp.createTemp('jsh_audit_auth');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
    await AuthService.ensureSeeded();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('۱) ورود admin با هش PBKDF2 — فرمت ذخیره جدید', () async {
    final (user, err) =
        await AuthService.login('admin', 'admin');
    expect(err, isEmpty, reason: 'ورود با رمز پیش‌فرض باید موفق باشد');
    expect(user, isNotNull);
    final db = await Db.instance();
    final row = await db.query('users',
        where: 'username = ?', whereArgs: ['admin'], limit: 1);
    final stored = (row.first['password_hash'] ?? '') as String;
    expect(stored.startsWith('pbkdf2\$'), isTrue,
        reason: 'اکانت اول باید مستقیماً PBKDF2 باشد — $stored');
    expect(stored.split('\$').length, 3);
  });

  test('۲) هش قدیمی — ورود موفق و مهاجرت شفاف به PBKDF2', () async {
    final db = await Db.instance();
    // کاربر با فرمت قدیمی
    final salt = AuthService.randomSalt();
    final legacy = AuthService.hash(salt, 'legacy-pass-1');
    final uid = await db.insert('users', {
      'username': 'legacy_user',
      'display_name': 'کاربر قدیمی',
      'role': 'user',
      'salt': salt,
      'password_hash': legacy,
      'is_active': 1,
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
    // ورود اول — موفق با فرمت قدیمی
    final (u1, e1) = await AuthService.login('legacy_user', 'legacy-pass-1');
    expect(e1, isEmpty);
    expect(u1, isNotNull);
    // هش ارتقا یافته
    final row = await db.query('users',
        where: 'id = ?', whereArgs: [uid], limit: 1);
    final stored = (row.first['password_hash'] ?? '') as String;
    expect(stored.startsWith('pbkdf2\$'), isTrue,
        reason: 'مهاجرت شفاف به PBKDF2 — $stored');
    expect(stored != legacy, isTrue);
    // ورود مجدد با همان رمز — موفق با فرمت جدید
    final (u2, e2) = await AuthService.login('legacy_user', 'legacy-pass-1');
    expect(e2, isEmpty);
    expect(u2, isNotNull);
  });

  test('۳) کاربر جدید و تغییر رمز — فرمت جدید PBKDF2', () async {
    final (id, err) = await UserRepo.create(
        username: 'new_user', displayName: 'کاربر جدید', role: 'user', password: 'S3cure!pass');
    expect(err, isEmpty);
    final db = await Db.instance();
    final row = await db.query('users',
        where: 'id = ?', whereArgs: [id], limit: 1);
    expect(((row.first['password_hash'] ?? '') as String).startsWith('pbkdf2\$'),
        isTrue);
    final err2 = await UserRepo.setPassword(id: id as int, password: 'NewPass#99');
    expect(err2, isNull);
    final row2 = await db.query('users',
        where: 'id = ?', whereArgs: [id], limit: 1);
    expect(((row2.first['password_hash'] ?? '') as String).startsWith('pbkdf2\$'),
        isTrue);
    final (u, e) = await AuthService.login('new_user', 'NewPass#99');
    expect(e, isEmpty);
    expect(u, isNotNull);
  });

  test('۴) رمز اشتباه — رد و بدون مهاجرت', () async {
    final db = await Db.instance();
    final salt = AuthService.randomSalt();
    final legacy = AuthService.hash(salt, 'right-pass');
    await db.insert('users', {
      'username': 'legacy_wrong',
      'display_name': 'کاربر',
      'role': 'user',
      'salt': salt,
      'password_hash': legacy,
      'is_active': 1,
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
    final (_, err) = await AuthService.login('legacy_wrong', 'WRONG-pass');
    expect(err, isNotEmpty);
    final row = await db.query('users',
        where: 'username = ?', whereArgs: ['legacy_wrong'], limit: 1);
    expect((row.first['password_hash'] ?? '') as String, legacy,
        reason: 'رمز غلط هرگز هش را تغییر نمی‌دهد');
  });

  test('۵) verifyStrongHash — رفت‌وبرگشت و مقاومت در برابر رمز اشتباه', () {
    final salt = AuthService.randomSalt();
    final h = AuthService.strongHash(salt, 'abc');
    expect(AuthService.isLegacyHash(h), isFalse);
    expect(AuthService.verifyStrongHash(h, salt, 'abc'), isTrue);
    expect(AuthService.verifyStrongHash(h, salt, 'abd'), isFalse);
    expect(AuthService.verifyStrongHash(h, '${salt}x', 'abc'), isFalse);
    expect(AuthService.isLegacyHash(AuthService.hash(salt, 'abc')), isTrue);
  });
}
