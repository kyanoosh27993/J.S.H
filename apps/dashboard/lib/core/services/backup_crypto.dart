/// رمزنگاری بک‌آپ — فاز ۷ پرامپت ممیزی (PKG-P7)
/// فایل بانک خروجی (کپی SQLite) با AES-256-GCM رمز می‌شود؛ کلید از رمز
/// عبور کاربر با PBKDF2-HMAC-SHA256 (۱۵۰ هزار دور) گرفته می‌شود.
///
/// قالب کانتینر (نسخه ۱):
///   [JSHENC1 | 6 بایت][نسخه | 1 بایت][salt | 16 بایت][nonce | 12 بایت]
///   [cipherText + GCM tag]
///
/// نکته‌های طراحی:
/// • تاغ GCM هم صحت محتوا و هم درستی رمز عبور را یک‌جا تضمین می‌کند —
///   رمز اشتباه یا دست‌کاری فایل = شکست رمزگشایی (هرگز خروجی خراب نمی‌دهد).
/// • salt تصادفی برای هر بک‌آپ؛ nonce تصادفی برای هر رمزنگاری.
/// • اتچمنت‌ها داخل بانک نیستند (آینه جدا) — این لایه فقط فایل بانک را
///   می‌پوشاند؛ رمزنگاری DB در حالت سکون (SQLCipher) طبق DB_POLICY نیازمند
///   اثبات بیلد بومی CI است و جداگانه تعیین تکلیف می‌شود.
library;

import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'dart:math';
import 'package:cryptography/cryptography.dart';

class BackupCrypto {
  BackupCrypto._();

  /// مهر ابتدای فایل — تشخیص رمزنگاری‌شده بودن بدون رمز عبور
  static final List<int> magic = utf8.encode('JSHENC1');

  /// R7-DB-009 (4.0.2) — مهر بک‌آپ خودکارِ محافظت‌شده با کلید ماشینی
  /// (دشمنِ «کپی casual پوشه»؛ توثیق کامل در برابر دسترسی کامل دیسک نیست
  /// و همین‌طور صادقانه مستند شده است)
  static final List<int> machMagic = utf8.encode('JSHMACH1');
  static const int formatVersion = 1;

  /// دورهای PBKDF2 — ثابت عمومی برای تست و مستندات
  static const int kPbkdf2Iterations = 150000;
  static const int _saltLen = 16;
  static const int _nonceLen = 12;

  static final Pbkdf2 _kdf = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: kPbkdf2Iterations,
    bits: 256,
  );

  static final AesGcm _aes = AesGcm.with256bits();

  /// R2-DB-006 — مسیرهای temp رمزگشایی «در حال استفاده»؛ GC استارتاپی
  /// نباید فایل‌های درگیر در یک بازیابی جاری را پاک کند
  static final Set<String> activeTempPaths = <String>{};

  /// کلید ماشینی — یک بار ساخته، کنار داده (app support) با مجوز 600
  static List<int>? _machineKeyCache;
  static Future<List<int>> machineKey() async {
    if (_machineKeyCache != null) return _machineKeyCache!;
    final dir = await getApplicationSupportDirectory();
    final f = File(p.join(dir.path, 'jsh_machine.key'));
    if (await f.exists()) {
      final b = await f.readAsBytes();
      if (b.length == 32) {
        _machineKeyCache = b;
        return b;
      }
    }
    final nk = await _aes.newSecretKey();
    final key = await nk.extractBytes();
    await f.writeAsBytes(key, flush: true);
    // مجوز 600 فقط POSIX است — تلاش با Process.run کوتاه و بی‌خطر؛
    // شکستش بی‌اهمیت (ویندوز ACL خودش را دارد)
    try {
      await Process.run('chmod', <String>['600', f.path]);
    } catch (_) {}
    _machineKeyCache = key;
    return key;
  }

  /// رمزنگاری بک‌آپ خودکار با کلید ماشینی — همان قالب، مهر JSHMACH1
  static Future<String> encryptFileWithMachineKey(String srcPath,
      String dstPath) async {
    if (isEncryptedFile(srcPath) || isMachineEncryptedFile(srcPath)) {
      return srcPath; // از قبل محافظت‌شده — دوباره‌کاری ممنوع
    }
    final src = File(srcPath);
    if (!await src.exists()) {
      throw FileSystemException('فایل بک‌آپ یافت نشد', srcPath);
    }
    final key = await machineKey();
    // salt در قالب ماشینی استفاده نمی‌شود اما برای یکدستی parser همیشه
    // ۱۶ بایت رزرو می‌شود (decoder offset ثابت)
    final salt = _random(_saltLen);
    final nonce = _random(_nonceLen);
    final secretBox = await _aes.encrypt(
      await src.readAsBytes(),
      secretKey: SecretKey(key),
      nonce: nonce,
    );
    final out = <int>[
      ...machMagic,
      formatVersion,
      ...salt,
      ...nonce,
      ...secretBox.cipherText,
      ...secretBox.mac.bytes,
    ];
    final tmp = File('${dstPath}.enc_tmp');
    await tmp.writeAsBytes(out, flush: true);
    await tmp.rename(dstPath);
    return dstPath;
  }

  /// آیا فایل با کلید ماشینی محافظت شده است؟ (مهر JSHMACH1)
  static bool isMachineEncryptedFile(String path) {
    final f = File(path);
    if (!f.existsSync()) return false;
    final raf = f.openSync();
    try {
      final len = raf.lengthSync();
      if (len < machMagic.length) return false;
      final head = raf.readSync(machMagic.length);
      return _eq(head, machMagic);
    } finally {
      raf.closeSync();
    }
  }

  /// آیا فایل بک‌آپ رمزنگاری‌شده است؟ (مهر JSHENC1)
  static bool isEncryptedFile(String path) {
    final f = File(path);
    if (!f.existsSync()) return false;
    final raf = f.openSync();
    try {
      final len = raf.lengthSync();
      if (len < magic.length) return false;
      final head = raf.readSync(magic.length);
      return _eq(head, magic);
    } finally {
      raf.closeSync();
    }
  }

  /// کلید مشتق‌شده از رمز عبور + salt — برای تست‌های قطعیت کافی در دسترس است
  static Future<List<int>> deriveKey(String passphrase, List<int> salt) async {
    final key = await _kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(passphrase)),
      nonce: salt,
    );
    return key.extractBytes();
  }

  /// رمزنگاری فایل مبدا به مقصد (فایل مقصد قبل از نوشتن حذف نمی‌شود؛
  /// فقط در پایان با rename اتمیک جایگزین می‌شود اگر [replace] باشد)
  static Future<String> encryptFile(
    String srcPath,
    String dstPath,
    String passphrase, {
    bool replace = false,
  }) async {
    if (passphrase.isEmpty) {
      throw ArgumentError('رمز عبور بک‌آپ خالی است');
    }
    if (isEncryptedFile(srcPath)) {
      throw StateError('فایل مبدا از قبل رمزنگاری‌شده است — دوباره‌کاری ممنوع');
    }
    final src = File(srcPath);
    if (!await src.exists()) {
      throw FileSystemException('فایل بک‌آپ یافت نشد', srcPath);
    }
    final salt = _random(_saltLen);
    final nonce = _random(_nonceLen);
    final key = await deriveKey(passphrase, salt);
    final secretBox = await _aes.encrypt(
      await src.readAsBytes(),
      secretKey: SecretKey(key),
      nonce: nonce,
    );
    final out = <int>[
      ...magic,
      formatVersion,
      ...salt,
      ...nonce,
      ...secretBox.cipherText,
      ...secretBox.mac.bytes,
    ];
    final dst = File(dstPath);
    if (!replace && await dst.exists()) {
      throw FileSystemException('فایل مقصد از قبل موجود است', dstPath);
    }
    // نوشتن به tmp و سپس rename — نوشتن نیمه‌تمام هرگز بک‌آپ را خراب نمی‌کند
    final tmp = File('${dstPath}.enc_tmp');
    await tmp.writeAsBytes(out, flush: true);
    if (replace) {
      await tmp.rename(dstPath);
    } else {
      await tmp.rename(dst.path);
    }
    return dstPath;
  }

  /// رمزگشایی به فایل مقصد — رمز اشتباه/دست‌کاری = استثنا (تاغ GCM)
  static Future<String> decryptToFile(
    String srcPath,
    String dstPath,
    String passphrase,
  ) async {
    final src = File(srcPath);
    if (!await src.exists()) {
      throw FileSystemException('فایل بک‌آپ یافت نشد', srcPath);
    }
    final bytes = await src.readAsBytes();
    final isMach = bytes.length >= machMagic.length &&
        _eq(bytes.sublist(0, machMagic.length), machMagic);
    if (!isMach && passphrase.isEmpty) {
      throw ArgumentError('رمز عبور بک‌آپ خالی است');
    }
    if (bytes.length < magic.length + 1 + _saltLen + _nonceLen + 16) {
      throw StateError('فایل رمزنگاری‌شده کوتاه‌تر از حداقل قالب است');
    }
    // R7-DB-009 — dispatch مهر: JSHMACH1 (ماشینی) یا JSHENC1 (رمز کاربر)
    final expectedMagic = isMach ? machMagic : magic;
    if (!_eq(bytes.sublist(0, expectedMagic.length), expectedMagic)) {
      throw StateError('مهر رمزنگاری درست نیست');
    }
    final ver = bytes[expectedMagic.length];
    if (ver != formatVersion) {
      throw StateError('نسخه قالب رمزنگاری ناشناخته: $ver');
    }
    var i = expectedMagic.length + 1;
    final salt = bytes.sublist(i, i + _saltLen);
    i += _saltLen;
    final nonce = bytes.sublist(i, i + _nonceLen);
    i += _nonceLen;
    final mac = Mac(bytes.sublist(bytes.length - 16));
    final cipherText = bytes.sublist(i, bytes.length - 16);
    // R7-DB-009 — مهر ماشینی: کلید از فایل ماشینی؛ JSHENC1: PBKDF2 از رمز
    final key = isMach ? await machineKey() : await deriveKey(passphrase, salt);
    List<int> clear;
    try {
      clear = await _aes.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: mac),
        secretKey: SecretKey(key),
      );
    } catch (_) {
      throw StateError(
          'رمز عبور اشتباه یا فایل دست‌کاری‌شده — رمزگشایی ناموفق');
    }
    final dst = File(dstPath);
    await dst.writeAsBytes(clear, flush: true);
    return dstPath;
  }

  /// اگر فایل رمزنگاری‌شده بود، به نسخه موقت رمزگشایی‌شده می‌رسد؛
  /// در غیر این صورت همان مسیر اصلی برمی‌گردد. caller باید مسیر tmp را
  /// پس از استفاده حذف کند.
  static Future<(String, bool)> maybeDecryptToTemp(
    String path,
    String? passphrase,
  ) async {
    if (!isEncryptedFile(path) && !isMachineEncryptedFile(path)) {
      return (path, false);
    }
    if (isEncryptedFile(path) && (passphrase == null || passphrase.isEmpty)) {
      throw StateError('بک‌آپ رمزنگاری‌شده است — رمز عبور لازم است');
    }
    final tmp = '${path.replaceAll(RegExp(r'[\\/]+$'), '')}'
        '.dec_tmp_${DateTime.now().microsecondsSinceEpoch}';
    await decryptToFile(path, tmp, passphrase ?? '');
    activeTempPaths.add(tmp);
    return (tmp, true);
  }

  /// سلت/نونس باید crypto-strong باشند — Random.secure (CSPRNG سیستم‌عامل)
  static List<int> _random(int n) {
    final rng = Random.secure();
    return List<int>.generate(n, (_) => rng.nextInt(256));
  }

  static bool _eq(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
