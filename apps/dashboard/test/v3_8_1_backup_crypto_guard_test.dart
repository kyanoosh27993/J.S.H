/// گارد رمزنگاری بک‌آپ — فاز ۷ پرامپت ممیزی (PKG-P7)
/// سطح موتور با SQLite واقعی (نه Mock): چرخه کامل رمزنگاری → بک‌آپ دستی
/// رمزدار → پاک‌سازی جدول → بازیابی با رمز → اثبات برگشت داده.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/app_session.dart';
import 'package:jsh_service_dashboard/core/services/auth_service.dart';
import 'package:jsh_service_dashboard/core/services/backup_crypto.dart';
import 'package:jsh_service_dashboard/core/services/backup_service.dart';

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
  const pass = 'رمز تستی P7-۱۲۳!@#';

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_p7_crypto');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    final err = await AppSession.I.loginWith(
        AuthService.defaultAdminUsername, AuthService.defaultAdminPassword);
    assert(err == null, 'ورود پیش‌فرض باید موفق شود: $err');
  });

  tearDownAll(() async {
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('T1 — چرخه رمز/رمزگشایی: بایت به بایت برابر + تشخیص مهر', () async {
    final src = File('${tempDir.path}/plain.db');
    final content = List<int>.generate(5000, (i) => i % 251);
    await src.writeAsBytes(content, flush: true);
    expect(BackupCrypto.isEncryptedFile(src.path), isFalse,
        reason: 'فایل ساده نباید رمزنگاری‌شده تشخیص داده شود');
    final enc = File('${tempDir.path}/plain.enc');
    await BackupCrypto.encryptFile(src.path, enc.path, pass);
    expect(BackupCrypto.isEncryptedFile(enc.path), isTrue,
        reason: 'فایل رمز شده باید مهر JSHENC1 داشته باشد');
    final dec = File('${tempDir.path}/plain.dec');
    await BackupCrypto.decryptToFile(enc.path, dec.path, pass);
    expect(await dec.readAsBytes(), content,
        reason: 'رمزگشایی باید محتوای اصلی را بایت‌به‌بایت برگرداند');
  });

  test('T2 — رمز عبور اشتباه: شکست با پیام شفاف و بدون فایل خروجی', () async {
    final src = File('${tempDir.path}/wrong.db');
    await src.writeAsBytes(List<int>.filled(100, 7), flush: true);
    final enc = File('${tempDir.path}/wrong.enc');
    await BackupCrypto.encryptFile(src.path, enc.path, pass);
    final dec = File('${tempDir.path}/wrong.dec');
    await expectLater(
      BackupCrypto.decryptToFile(enc.path, dec.path, 'رمز اشتباه'),
      throwsA(isA<StateError>()),
      reason: 'تاغ GCM باید رمز اشتباه را رد کند',
    );
    expect(dec.existsSync(), isFalse,
        reason: 'با رمز اشتباه فایل رمزگشایی‌شده ساخته نمی‌شود');
  });

  test('T3 — دست‌کاری یک بایت از متن رمز: شکست رمزگشایی', () async {
    final src = File('${tempDir.path}/tamper.db');
    await src.writeAsBytes(List<int>.generate(300, (i) => i), flush: true);
    final enc = File('${tempDir.path}/tamper.enc');
    await BackupCrypto.encryptFile(src.path, enc.path, pass);
    final raw = await enc.readAsBytes();
    raw[raw.length - 40] =
        raw[raw.length - 40] ^ 0x01; // یک بایت در وسط متن رمز
    await enc.writeAsBytes(raw, flush: true);
    await expectLater(
      BackupCrypto.decryptToFile(enc.path, '${tempDir.path}/tamper.dec', pass),
      throwsA(isA<StateError>()),
      reason: 'GCM باید دست‌کاری را تشخیص دهد (صحت محتوا)',
    );
  });

  test('T4 — قطعیت KDF و یکتایی سلت/نونس', () async {
    final salt = List<int>.generate(16, (i) => i + 1);
    final k1 = await BackupCrypto.deriveKey(pass, salt);
    final k2 = await BackupCrypto.deriveKey(pass, salt);
    expect(k1, k2, reason: 'همان رمز+سلت باید همان کلید را بدهد');
    final k3 = await BackupCrypto.deriveKey('رمز دیگر', salt);
    expect(k1, isNot(k3), reason: 'رمز متفاوت باید کلید متفاوت بدهد');
    // دو رمزنگاری از محتوای یکسان → خروجی متفاوت (سلت/نونس تصادفی)
    final src = File('${tempDir.path}/uniq.db');
    await src.writeAsBytes(List<int>.filled(200, 9), flush: true);
    await BackupCrypto.encryptFile(src.path, '${tempDir.path}/u1.enc', pass);
    await BackupCrypto.encryptFile(src.path, '${tempDir.path}/u2.enc', pass);
    final c1 = await File('${tempDir.path}/u1.enc').readAsBytes();
    final c2 = await File('${tempDir.path}/u2.enc').readAsBytes();
    expect(c1, isNot(c2),
        reason: 'سلت/نونس تصادفی باید خروجی‌های متمایز بسازد');
  });

  test('T5 — چرخه کامل سرویس: بک‌آپ رمزدار → پاک‌سازی → بازیابی با رمز',
      () async {
    final db = await Db.instance();
    await db.execute(
        'CREATE TABLE IF NOT EXISTS p7_probe (id INTEGER PRIMARY KEY, txt TEXT)');
    await db.execute("DELETE FROM p7_probe");
    await db.execute("INSERT INTO p7_probe (txt) VALUES ('نشانه فاز ۷')");

    final path = await BackupService.manualBackup(passphrase: pass);
    expect(BackupCrypto.isEncryptedFile(path), isTrue,
        reason: 'بک‌آپ دستی با رمز باید رمزنگاری‌شده ذخیره شود');

    // پاک‌سازی جدول نشانه — بازیابی باید آن را برگرداند
    await db.execute('DELETE FROM p7_probe');
    final gone = await db.rawQuery('SELECT COUNT(*) c FROM p7_probe');
    expect((gone.first['c'] as int), 0);

    final report = await BackupService.restoreBackup(path, passphrase: pass);
    expect(report.integrityOk, isTrue,
        reason: 'بازیابی بک‌آپ رمزدار سالم باید موفق شود');
    final db2 = await Db.instance();
    final rows = await db2.rawQuery('SELECT COUNT(*) c FROM p7_probe');
    expect((rows.first['c'] as int), 1,
        reason: 'داده نشانه باید پس از بازیابی برگردد');
  });

  test('T6 — بازیابی بک‌آپ رمزدار بدون رمز: رد با پیام شفاف', () async {
    final db = await Db.instance();
    await db.execute(
        'CREATE TABLE IF NOT EXISTS p7_probe (id INTEGER PRIMARY KEY, txt TEXT)');
    final path = await BackupService.manualBackup(passphrase: pass);
    await expectLater(
      BackupService.restoreBackup(path),
      throwsA(isA<StateError>()),
      reason: 'بک‌آپ رمزدار بدون رمز نباید بازیابی شود',
    );
  });

  test('T7 — verify روی بک‌آپ رمزدار: گزارش رمزنگاری‌شده', () async {
    final db = await Db.instance();
    await db.execute(
        'CREATE TABLE IF NOT EXISTS p7_probe (id INTEGER PRIMARY KEY, txt TEXT)');
    final path = await BackupService.manualBackup(passphrase: pass);
    final noPass = await BackupService.verifyBackup(path);
    expect(noPass.encrypted, isTrue);
    expect(noPass.integrityOk, isFalse);
    expect(noPass.warnings.join(' '), contains('رمز عبور'));
    final withPass = await BackupService.verifyBackup(path, passphrase: pass);
    expect(withPass.encrypted, isTrue);
    expect(withPass.integrityOk, isTrue,
        reason: 'با رمز درست، سلامت روی نسخه رمزگشایی‌شده بررسی می‌شود');
  });
}
