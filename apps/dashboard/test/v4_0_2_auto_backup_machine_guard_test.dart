/// گارد بک‌آپ خودکارِ محافظت‌شده — R7-DB-009 (نسخه ۴.۰.۲)
/// بک‌آپ خودکار قبلاً تا ۳۰ روز plaintext می‌ماند؛ اکنون با کلید ماشینی
/// (JSHMACH1) رمز می‌شود و بازیابی/بررسی آن بدون رمز و شفاف انجام می‌شود.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/services/backup_crypto.dart';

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
    tempDir = await Directory.systemTemp.createTemp('jsh_r7_db009');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('R7-DB-009 — چرخهٔ کلید ماشینی: رمزنگاری، مهر، رمزگشایی شفاف', () async {
    // کلید ماشینی ساخته/خوانده می‌شود و ثابت است
    final k1 = await BackupCrypto.machineKey();
    final k2 = await BackupCrypto.machineKey();
    expect(k1.length, 32);
    expect(k2, k1, reason: 'کلید ماشینی بین فراخوانی‌ها ثابت است');
    final keyFile = File(
        '${tempDir.path}${Platform.pathSeparator}support${Platform.pathSeparator}jsh_machine.key');
    expect(await keyFile.exists(), isTrue);

    // فایل ساده → رمزنگاری ماشینی → مهر JSHMACH1 (نه JSHENC1)
    final src = File('${tempDir.path}/plain.db');
    await src.writeAsBytes(List.generate(512, (i) => i % 256));
    await BackupCrypto.encryptFileWithMachineKey(src.path, src.path);
    expect(BackupCrypto.isMachineEncryptedFile(src.path), isTrue,
        reason: 'مهر ماشینی شناسایی می‌شود');
    expect(BackupCrypto.isEncryptedFile(src.path), isFalse,
        reason: 'مهر JSHENC1 نیست — پس UI رمز نمی‌پرسد');

    // رمزگشایی شفاف بدون رمز (مسیر بازیابی خودکار)
    final dst = '${tempDir.path}/restored.db';
    await BackupCrypto.decryptToFile(src.path, dst, '');
    final restored = await File(dst).readAsBytes();
    expect(restored.length, 512);
    expect(restored[10], 10 % 256, reason: 'محتوای سالم برگشت');
  });

  test('R7-DB-009 — فایل JSHENC1 بدون رمز همچنان رد می‌شود', () async {
    // فایل ماشینی را با مهر JSHENC1 جعل می‌کنیم — بدون رمز نباید رمزگشایی شود
    final f = File('${tempDir.path}/fake_enc.db');
    await f.writeAsBytes(
        [...BackupCrypto.magic, ...List.generate(64, (i) => 0)]);
    expect(
      () async => await BackupCrypto.decryptToFile(f.path,
          '${tempDir.path}/out.db', ''),
      throwsA(isA<ArgumentError>()),
      reason: 'بک‌آپ رمزدار کاربر بدون رمز بازیابی نمیشود — حتی با فایل خراب',
    );
  });
}
