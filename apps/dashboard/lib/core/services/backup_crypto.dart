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
import 'dart:math';
import 'package:cryptography/cryptography.dart';

class BackupCrypto {
  BackupCrypto._();

  /// مهر ابتدای فایل — تشخیص رمزنگاری‌شده بودن بدون رمز عبور
  static final List<int> magic = utf8.encode('JSHENC1');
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
    if (passphrase.isEmpty) {
      throw ArgumentError('رمز عبور بک‌آپ خالی است');
    }
    final src = File(srcPath);
    if (!await src.exists()) {
      throw FileSystemException('فایل بک‌آپ یافت نشد', srcPath);
    }
    final bytes = await src.readAsBytes();
    if (bytes.length < magic.length + 1 + _saltLen + _nonceLen + 16) {
      throw StateError('فایل رمزنگاری‌شده کوتاه‌تر از حداقل قالب است');
    }
    if (!_eq(bytes.sublist(0, magic.length), magic)) {
      throw StateError('مهر رمزنگاری درست نیست');
    }
    final ver = bytes[magic.length];
    if (ver != formatVersion) {
      throw StateError('نسخه قالب رمزنگاری ناشناخته: $ver');
    }
    var i = magic.length + 1;
    final salt = bytes.sublist(i, i + _saltLen);
    i += _saltLen;
    final nonce = bytes.sublist(i, i + _nonceLen);
    i += _nonceLen;
    final mac = Mac(bytes.sublist(bytes.length - 16));
    final cipherText = bytes.sublist(i, bytes.length - 16);
    final key = await deriveKey(passphrase, salt);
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
    if (!isEncryptedFile(path)) return (path, false);
    if (passphrase == null || passphrase.isEmpty) {
      throw StateError('بک‌آپ رمزنگاری‌شده است — رمز عبور لازم است');
    }
    final tmp = '${path.replaceAll(RegExp(r'[\\/]+$'), '')}'
        '.dec_tmp_${DateTime.now().microsecondsSinceEpoch}';
    await decryptToFile(path, tmp, passphrase);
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
