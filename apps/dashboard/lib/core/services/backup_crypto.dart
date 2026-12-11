/// رمزنگاری بک‌آپ — فاز ۷ پرامپت ممیزی (PKG-P7) + DB-008 (4.1.0)
///
/// قالب‌های کانتینر:
///   نسخه ۱ (قدیمی — PKG-P7): کل فایل در یک جعبه GCM —
///     [JSHENC1|7][ver=1|1][salt|16][nonce|12][cipherText+tag]
///     ⚠ کل فایل در حافظه بارگذاری می‌شد (۲..۳ برابر حجم بانک) — فقط
///     برای «خواندن بک‌آپ‌های قدیمی» نگه داشته شده؛ نوشتن تازه ممنوع.
///   نسخه ۲ (DB-008 — 4.1.0): رمزنگاری قطعه‌ای جریانی با حافظه ثابت —
///     [JSHENC2|7][ver=2|1][salt|16][noncePrefix|8][chunkSize|4 BE]
///     [plainLen|8 BE][chunkCount|4 BE]
///     و پس از آن به‌ازای هر قطعه i:
///     [cipherLen|4 BE][cipherText(chunkSize)][GCM tag|16]
///
/// نکته‌های طراحی نسخه ۲ (طبق پرامپت تکمیلی بند ۵.۲):
/// • حافظه ثابت O(chunkSize) — مستقل از حجم بانک؛ هیچ readAsBytes کل‌فایلی.
/// • نونس یکتا برای هر قطعه: noncePrefix تصادفی ۸ بایتی هر رمزنگاری +
///   شماره قطعه ۴ بایتی — هیچ نونس تکراری با همان کلید رخ نمی‌دهد.
/// • هر قطعه تاغ GCM دارد؛ AAD هر قطعه = کل سرآیند + شماره قطعه —
///   جابجایی/حذف/دست‌کاری هر بخش از فایل با شکست MAC رد می‌شود.
/// • تعداد و ترتیب و طول قطعات با سرآیند اعتبارسنجی می‌شود؛ فایل ناقص
///   (قطعه آخر حذف‌شده) یا داده اضافه پس از آخرین قطعه = خطای صریح.
/// • نوشتن فقط در فایل موقت؛ پس از «بازبینی کامل خروجی» (خواندن و تأیید
///   MAC همه قطعه‌ها) جایگزینی اتمیک با rename انجام می‌شود — بک‌آپ سالم
///   هرگز با خروجی نیمه‌کاره بازنویسی نمی‌شود.
/// • شکست در هر مرحله = حذف امن فایل موقت (رونویسی صفر + delete)؛
///   فایل اصلی دست‌نخورده می‌ماند.
/// • سازگاری: بک‌آپ‌های JSHENC1/JSHMACH1 قدیمی همچنان بازیابی می‌شوند.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class BackupCrypto {
  BackupCrypto._();

  // ── مهرهای قالب ──
  /// مهر قالب قدیمی (نسخه ۱ — کل‌فایل) — فقط خواندن
  static final List<int> magic = utf8.encode('JSHENC1');

  /// مهر قالب قطعه‌ای (نسخه ۲ — DB-008) — نوشتن/خواندن جاری
  static final List<int> magic2 = utf8.encode('JSHENC2');

  /// R7-DB-009 — مهر بک‌آپ خودکار با کلید ماشینی؛ نسخه ۱ قدیمی
  static final List<int> machMagic = utf8.encode('JSHMACH1');

  /// مهر بک‌آپ خودکار ماشینی قطعه‌ای (نسخه ۲ — DB-008)
  static final List<int> machMagic2 = utf8.encode('JSHMACH2');

  static const int legacyFormatVersion = 1;
  static const int formatVersion = 2;

  /// دورهای PBKDF2 — ثابت عمومی برای تست و مستندات
  static const int kPbkdf2Iterations = 150000;
  static const int _saltLen = 16;
  static const int _nonceLen = 12;

  // ── پارامترهای قطعه‌ای (DB-008) ──
  /// اندازه قطعه پیش‌فرض — ۱ مگابایت؛ حافظه کل عملیات ≈ همین اندازه
  static const int kDefaultChunkSize = 1024 * 1024;
  static const int kMinChunkSize = 64 * 1024;
  static const int kMaxChunkSize = 16 * 1024 * 1024;
  static const int _prefixLen = 8;
  /// magic(7|8)+ver(1)+salt(16)+prefix(8)+chunkSize(4)+plainLen(8)+chunkCount(4)
  /// — طول کل = طول مهر + ۴۱؛ پارس با طول متغیر مهر (JSHENC۲=۷، JSHMACH۲=۸)

  static final Pbkdf2 _kdf = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: kPbkdf2Iterations,
    bits: 256,
  );

  static final AesGcm _aes = AesGcm.with256bits();

  // ── درزهای تست (فقط آزمون — هرگز در کد محصول خوانده نشود) ──

  /// گارد حافظه ثابت — بزرگ‌ترین بافر تخصیص‌یافته در مسیرهای قطعه‌ای؛
  /// پس از کار با فایل چندده‌مگابایتی باید ≤ chunkSize+overhead بماند.
  @visibleForTesting
  static int largestBufferSeen = 0;

  /// تزریق شکست: پس از نوشتن/خواندن قطعهٔ شماره N (۰ مبنا) خطا می‌دهد؛
  /// ‎-1 = غیرفعال. برای اثبات پاک‌سازی فایل موقت و سالم‌ماندن فایل اصلی.
  @visibleForTesting
  static int failAfterChunks = -1;

  /// R2-DB-006 — مسیرهای temp رمزگشایی «در حال استفاده»؛ GC استارتاپی
  /// نباید فایل‌های درگیر در یک بازیابی جاری را پاک کند
  static final Set<String> activeTempPaths = <String>{};

  static void _trackBuf(int n) {
    if (n > largestBufferSeen) largestBufferSeen = n;
  }

  static void _checkChunkSize(int chunkSize) {
    if (chunkSize < kMinChunkSize || chunkSize > kMaxChunkSize) {
      throw ArgumentError('اندازه قطعه باید بین '
          '${kMinChunkSize ~/ 1024} و ${kMaxChunkSize ~/ 1024} کیلوبایت باشد');
    }
  }

  // ═══════════════ کلید ماشینی (R7-DB-009) ═══════════════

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

  // ═══════════════ تشخیص مهر ═══════════════

  /// آیا فایل بک‌آپ رمزنگاری‌شده است؟ (JSHENC1 یا JSHENC2)
  static bool isEncryptedFile(String path) =>
      _hasPrefix(path, 'JSHENC', 6);

  /// آیا فایل با کلید ماشینی محافظت شده است؟ (JSHMACH1 یا JSHMACH2)
  static bool isMachineEncryptedFile(String path) =>
      _hasPrefix(path, 'JSHMACH', 7);

  static bool _hasPrefix(String path, String prefix, int n) {
    final f = File(path);
    if (!f.existsSync()) return false;
    final raf = f.openSync();
    try {
      final len = raf.lengthSync();
      if (len < n) return false;
      final head = raf.readSync(n);
      return _eq(head, utf8.encode(prefix));
    } finally {
      raf.closeSync();
    }
  }

  // ═══════════════ مشتق کلید ═══════════════

  /// کلید مشتق‌شده از رمز عبور + salt — برای تست‌های قطعیت در دسترس است
  static Future<List<int>> deriveKey(String passphrase, List<int> salt) async {
    final key = await _kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(passphrase)),
      nonce: salt,
    );
    return key.extractBytes();
  }

  // ═══════════════ رمزنگاری قطعه‌ای (DB-008) ═══════════════

  /// رمزنگاری فایل مبدا به مقصد — قالب قطعه‌ای JSHENC2، حافظه ثابت.
  /// فایل مقصد فقط پس از بازبینی کامل خروجی و با rename اتمیک ساخته
  /// می‌شود؛ شکست در هر مرحله فایل موقت را پاک می‌کند و فایل اصلی
  /// و مقصد قبلی دست‌نخورده می‌مانند.
  static Future<String> encryptFile(
    String srcPath,
    String dstPath,
    String passphrase, {
    bool replace = false,
    int chunkSize = kDefaultChunkSize,
  }) async {
    if (passphrase.isEmpty) {
      throw ArgumentError('رمز عبور بک‌آپ خالی است');
    }
    if (isEncryptedFile(srcPath) || isMachineEncryptedFile(srcPath)) {
      throw StateError('فایل مبدا از قبل رمزنگاری‌شده است — دوباره‌کاری ممنوع');
    }
    _checkChunkSize(chunkSize);
    final src = File(srcPath);
    if (!await src.exists()) {
      throw FileSystemException('فایل بک‌آپ یافت نشد', srcPath);
    }
    final dst = File(dstPath);
    if (!replace && await dst.exists()) {
      throw FileSystemException('فایل مقصد از قبل موجود است', dstPath);
    }
    final salt = _random(_saltLen);
    final key = await deriveKey(passphrase, salt);
    final tmp = '$dstPath.enc_tmp';
    try {
      await _encryptChunked(
        srcPath: srcPath,
        tmpPath: tmp,
        key: key,
        magicBytes: magic2,
        salt: salt,
        chunkSize: chunkSize,
      );
      // گام بازبینی — خروجی کامل خوانده و MAC همه قطعه‌ها تأیید می‌شود؛
      // فقط پس از آن جایگزینی اتمیک انجام می‌شود.
      await _readChunked(tmp, key);
      await File(tmp).rename(dstPath);
    } catch (_) {
      await _secureDelete(tmp);
      rethrow;
    }
    return dstPath;
  }

  /// رمزنگاری بک‌آپ خودکار با کلید ماشینی — قالب قطعه‌ای JSHMACH2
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
    final tmp = '$dstPath.enc_tmp';
    try {
      await _encryptChunked(
        srcPath: srcPath,
        tmpPath: tmp,
        key: key,
        magicBytes: machMagic2,
        salt: salt,
      );
      await _readChunked(tmp, key);
      await File(tmp).rename(dstPath);
    } catch (_) {
      await _secureDelete(tmp);
      rethrow;
    }
    return dstPath;
  }

  /// نوشتن جریانی: خواندن مبدا قطعه‌به‌قطعه، رمز هر قطعه با نونس یکتا
  /// و AAD سرآیند+شماره، نوشتن در فایل موقت. هیچ‌جا بیش از یک قطعه
  /// در حافظه نیست.
  static Future<void> _encryptChunked({
    required String srcPath,
    required String tmpPath,
    required List<int> key,
    required List<int> magicBytes,
    required List<int> salt,
    int chunkSize = kDefaultChunkSize,
  }) async {
    final srcRaf = await File(srcPath).open();
    final outRaf = await File(tmpPath).open(mode: FileMode.write);
    try {
      final plainLen = await srcRaf.length();
      final chunkCount =
          plainLen == 0 ? 0 : (plainLen + chunkSize - 1) ~/ chunkSize;
      if (chunkCount > 0xFFFFFFFF) {
        throw StateError('تعداد قطعه بیش از سقف قالب است — فایل بیش از حد بزرگ');
      }
      final prefix = _random(_prefixLen);
      final hdr = _header(magicBytes, salt, prefix, chunkSize, plainLen,
          chunkCount); // 48 بایت
      await outRaf.writeFrom(hdr);
      _trackBuf(hdr.length);
      final secretKey = SecretKey(key);
      var idx = 0;
      var remaining = plainLen;
      while (remaining > 0) {
        final want = remaining > chunkSize ? chunkSize : remaining;
        final plain = await _readExact(srcRaf, want);
        if (plain == null || plain.length != want) {
          throw StateError('فایل مبدا حین رمزنگاری کوتاه‌تر شد — عملیات متوقف شد');
        }
        _trackBuf(plain.length);
        if (failAfterChunks == idx) {
          throw StateError('شکست تزریقی تست پس از قطعه $idx');
        }
        final box = await _aes.encrypt(
          plain,
          secretKey: secretKey,
          nonce: _nonceOf(prefix, idx),
          aad: _aadOf(hdr, idx),
        );
        final row = BytesBuilder();
        row.add(_u32be(want));
        row.add(box.cipherText);
        row.add(box.mac.bytes);
        await outRaf.writeFrom(row.takeBytes());
        idx++;
        remaining -= want;
      }
      await outRaf.flush();
    } finally {
      try {
        await outRaf.close();
      } catch (_) {}
      try {
        await srcRaf.close();
      } catch (_) {}
    }
  }

  /// خواندن جریانی قالب قطعه‌ای: تأیید سرآیند، سپس به‌ازای هر قطعه
  /// MAC آن با AAD (سرآیند + شماره قطعه) احراز می‌شود؛ در صورت درخواست،
  /// متن روشن در [writePlainTo] نوشته می‌شود. تعداد/ترتیب/طول قطعه‌ها و
  /// پایان دقیق فایل کنترل می‌شود. [key] از پیش مشتق شده است.
  /// نکته: مهر JSHENC۲ هفت‌بایتی و JSHMACH۲ هشت‌بایتی است — سرآیند با
  /// طول متغیر مهر پارس می‌شود (فیلدها نسبت به انتهای مهر).
  static Future<void> _readChunked(
    String srcPath,
    List<int> key, {
    String? writePlainTo,
  }) async {
    final raf = await File(srcPath).open();
    RandomAccessFile? outRaf;
    try {
      final head7 = await _readExact(raf, 7);
      if (head7 == null) {
        throw StateError('فایل رمزنگاری‌شده کوتاه‌تر از سرآیند قالب است');
      }
      _trackBuf(head7.length);
      final isMach = _eq(head7, utf8.encode('JSHMACH'));
      final magicLen = isMach ? machMagic2.length : magic2.length;
      final hb = BytesBuilder()..add(head7);
      if (magicLen > 7) {
        final more = await _readExact(raf, magicLen - 7);
        if (more == null) {
          throw StateError('فایل رمزنگاری‌شده کوتاه‌تر از سرآیند قالب است');
        }
        hb.add(more);
      }
      // ver(1) + salt(16) + prefix(8) + chunkSize(4) + plainLen(8) + chunkCount(4)
      final rest = await _readExact(raf, 41);
      if (rest == null) {
        throw StateError('فایل رمزنگاری‌شده کوتاه‌تر از سرآیند قالب است');
      }
      hb.add(rest);
      final hdr = hb.takeBytes();
      _trackBuf(hdr.length);
      var off = magicLen;
      final ver = hdr[off];
      off += 1;
      if (ver != formatVersion) {
        throw StateError('نسخه قالب رمزنگاری ناشناخته: $ver');
      }
      off += _saltLen; // salt فقط هنگام مشتق کلید لازم است (کلید آماده است)
      final prefix = hdr.sublist(off, off + _prefixLen);
      off += _prefixLen;
      final chunkSize = _be32(hdr, off);
      off += 4;
      final plainLen = _be64(hdr, off);
      off += 8;
      final chunkCount = _be32(hdr, off);
      if (chunkSize < kMinChunkSize || chunkSize > kMaxChunkSize) {
        throw StateError('اندازه قطعه در سرآیند نامعتبر است');
      }
      final expectCount =
          plainLen == 0 ? 0 : (plainLen + chunkSize - 1) ~/ chunkSize;
      if (chunkCount != expectCount) {
        throw StateError('تعداد قطعه با طول محتوا نمی‌خواند — فایل دست‌کاری‌شده');
      }
      if (writePlainTo != null) {
        outRaf = await File(writePlainTo).open(mode: FileMode.write);
      }
      final secretKey = SecretKey(key);
      var done = 0;
      for (var idx = 0; idx < chunkCount; idx++) {
        final lenB = await _readExact(raf, 4);
        if (lenB == null) {
          throw StateError('فایل ناقص است — طول قطعه ${idx + 1}/$chunkCount یافت نشد');
        }
        final clen = _be32(lenB, 0);
        final expected =
            (plainLen - done) > chunkSize ? chunkSize : (plainLen - done);
        if (clen != expected) {
          throw StateError('طول قطعه ${idx + 1} با سرآیند نمی‌خواند — فایل ناقص/دست‌کاری‌شده');
        }
        final body = await _readExact(raf, clen + 16);
        if (body == null) {
          throw StateError('فایل ناقص است — بدنه قطعه ${idx + 1}/$chunkCount کامل نیست');
        }
        _trackBuf(body.length);
        if (failAfterChunks == idx) {
          throw StateError('شکست تزریفی تست هنگام قطعه $idx');
        }
        List<int> clear;
        try {
          clear = await _aes.decrypt(
            SecretBox(body.sublist(0, clen),
                nonce: _nonceOf(prefix, idx), mac: Mac(body.sublist(clen))),
            secretKey: secretKey,
            aad: _aadOf(hdr, idx),
          );
        } catch (_) {
          throw StateError('رمز عبور اشتباه یا فایل دست‌کاری‌شده — '
              'احراز اصالت قطعه ${idx + 1} ناموفق بود');
        }
        if (outRaf != null) {
          await outRaf.writeFrom(clear);
        }
        done += clen;
      }
      // پایان دقیق — داده اضافه پس از آخرین قطعه یعنی دست‌کاری
      final extra = await raf.read(1);
      if (extra.isNotEmpty) {
        throw StateError('داده اضافه پس از آخرین قطعه — فایل دست‌کاری‌شده');
      }
      if (done != plainLen) {
        throw StateError('جمع طول قطعه‌ها با طول اعلامی نمی‌خواند');
      }
      if (outRaf != null) {
        await outRaf.flush();
        await outRaf.close();
        outRaf = null;
      }
    } finally {
      try {
        await raf.close();
      } catch (_) {}
      if (outRaf != null) {
        try {
          await outRaf.close();
        } catch (_) {}
      }
    }
  }

  // ═══════════════ رمزگشایی (هر دو نسل قالب) ═══════════════

  /// رمزگشایی به فایل مقصد — رمز اشتباه/دست‌کاری = استثنا (تاغ GCM).
  /// قالب قطعه‌ای: جریانی با حافظه ثابت؛ متن روشن اول در فایل موقت
  /// نوشته و پس از تأیید کامل با rename اتمیک جایگزین می‌شود.
  /// قالب قدیمی (نسخه ۱): برای سازگاری بک‌آپ‌های پیشین، کل‌فایل (سقف
  /// حافظه = همان محدودیت نویسنده قدیم).
  static Future<String> decryptToFile(
    String srcPath,
    String dstPath,
    String passphrase,
  ) async {
    final src = File(srcPath);
    if (!await src.exists()) {
      throw FileSystemException('فایل بک‌آپ یافت نشد', srcPath);
    }
    // مهرها طول متفاوت دارند (JSHENC* = ۷ بایت، JSHMACH* = ۸ بایت) —
    // هشت بایت خوانده و با پیشون هر مهر تطبیق می‌دهیم
    final head = await _readAt(src, 0, 8);
    bool startsWith(List<int> m) {
      if (head.length < m.length) return false;
      return _eq(head.sublist(0, m.length), m);
    }

    final isMach1 = startsWith(machMagic);
    final isMach2 = startsWith(machMagic2);
    final isEnc1 = startsWith(magic);
    final isEnc2 = startsWith(magic2);
    final isMach = isMach1 || isMach2;
    final isChunked = isEnc2 || isMach2;
    if (!isMach && !isEnc1 && !isEnc2) {
      throw StateError('مهر رمزنگاری درست نیست');
    }
    if (!isMach && passphrase.isEmpty) {
      throw ArgumentError('رمز عبور بک‌آپ خالی است');
    }
    final List<int> key;
    if (isMach) {
      key = await machineKey();
    } else {
      // بک‌آپ رمز کاربر همیشه مهر ۷بایتی JSHENC* دارد — salt در آفست ثابت 8
      final salt = await _readAt(src, 8, _saltLen);
      key = await deriveKey(passphrase, salt);
    }
    if (isChunked) {
      final tmp = '$dstPath'
          '.dec_tmp_${DateTime.now().microsecondsSinceEpoch}';
      try {
        await _readChunked(srcPath, key, writePlainTo: tmp);
        await File(tmp).rename(dstPath);
      } catch (_) {
        await _secureDelete(tmp);
        rethrow;
      }
      return dstPath;
    }
    return _decryptLegacy(srcPath, dstPath, key);
  }

  /// رمزگشایی قالب قدیمی نسخه ۱ — کل فایل در یک جعبه GCM.
  /// فقط برای خواندن بک‌آپ‌های ساخته‌شده با نسخه‌های قبل از 4.1.0.
  static Future<String> _decryptLegacy(
      String srcPath, String dstPath, List<int> key) async {
    final bytes = await File(srcPath).readAsBytes();
    _trackBuf(bytes.length);
    if (bytes.length < magic.length + 1 + _saltLen + _nonceLen + 16) {
      throw StateError('فایل رمزنگاری‌شده کوتاه‌تر از حداقل قالب است');
    }
    final expectedMagic = _eq(bytes.sublist(0, machMagic.length), machMagic)
        ? machMagic
        : magic;
    if (!_eq(bytes.sublist(0, expectedMagic.length), expectedMagic)) {
      throw StateError('مهر رمزنگاری درست نیست');
    }
    final ver = bytes[expectedMagic.length];
    if (ver != legacyFormatVersion) {
      throw StateError('نسخه قالب رمزنگاری ناشناخته: $ver');
    }
    var i = expectedMagic.length + 1;
    i += _saltLen; // salt قبلاً برای مشتق کلید خوانده شد
    final nonce = bytes.sublist(i, i + _nonceLen);
    i += _nonceLen;
    final mac = Mac(bytes.sublist(bytes.length - 16));
    final cipherText = bytes.sublist(i, bytes.length - 16);
    List<int> clear;
    try {
      clear = await _aes.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: mac),
        secretKey: SecretKey(key),
      );
    } catch (_) {
      throw StateError('رمز عبور اشتباه یا فایل دست‌کاری‌شده — رمزگشایی ناموفق');
    }
    final dst = File(dstPath);
    await dst.writeAsBytes(clear, flush: true);
    return dstPath;
  }

  /// نویسنده قالب قدیمی — فقط برای گارد تست سازگاری بک‌آپ‌های پیشین
  /// (بازسازی بایت‌به‌بایت خروجی نسخه‌های قبل از 4.1.0).
  @visibleForTesting
  static Future<String> encryptFileLegacyV1(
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
      legacyFormatVersion,
      ...salt,
      ...nonce,
      ...secretBox.cipherText,
      ...secretBox.mac.bytes,
    ];
    await File(dstPath).writeAsBytes(out, flush: true);
    return dstPath;
  }

  // ═══════════════ سرویس‌های کمکی ═══════════════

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

  /// حذف امن فایل موقت — رونویسی صفر (متن روشن روی دیسک نمی‌ماند) سپس
  /// delete؛ شکست هر مرحله بی‌صدا می‌ماند چون در مسیر پاک‌سازی خطاست.
  static Future<void> _secureDelete(String path) async {
    final f = File(path);
    if (!await f.exists()) return;
    try {
      final len = await f.length(); // طول اصلی پیش از باز کردن نوشتنی
      final raf = await f.open(mode: FileMode.write); // truncate می‌کند
      try {
        const step = 1024 * 1024;
        final zeros = Uint8List(step);
        var left = len;
        while (left > 0) {
          final w = left > step ? step : left;
          await raf.writeFrom(zeros.sublist(0, w));
          left -= w;
        }
        await raf.flush();
      } finally {
        await raf.close();
      }
    } catch (_) {}
    try {
      await f.delete();
    } catch (_) {}
  }

  // ═══════════════ ابزارهای باینری ═══════════════

  static List<int> _header(List<int> magicBytes, List<int> salt,
      List<int> prefix, int chunkSize, int plainLen, int chunkCount) {
    final b = BytesBuilder();
    b.add(magicBytes); // 7
    b.addByte(formatVersion); // 1
    b.add(salt); // 16
    b.add(prefix); // 8
    b.add(_u32be(chunkSize)); // 4
    b.add(_u64be(plainLen)); // 8
    b.add(_u32be(chunkCount)); // 4
    return b.takeBytes();
  }

  /// AAD قطعه — سرآیند کامل (اتصال به سلت/پیشون نونس/طول‌ها) + شماره
  /// قطعه (ترتیب)؛ جابجایی/برش/الحاق هر بخش MAC را می‌شکند.
  static List<int> _aadOf(List<int> hdr, int idx) {
    final b = BytesBuilder();
    b.add(hdr);
    b.add(_u32be(idx));
    return b.takeBytes();
  }

  /// نونس یکتای هر قطعه: پیشون تصادفی ۸ بایتی فایل + شماره قطعه ۴ بایتی
  static List<int> _nonceOf(List<int> prefix, int idx) {
    final n = Uint8List(_nonceLen);
    n.setAll(0, prefix);
    n.setAll(_prefixLen, _u32be(idx));
    return n;
  }

  static List<int> _u32be(int v) => Uint8List.fromList(
      [(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF]);

  static List<int> _u64be(int v) => Uint8List.fromList([
        for (var s = 56; s >= 0; s -= 8) (v >> s) & 0xFF,
      ]);

  static int _be32(List<int> b, int off) =>
      (b[off] << 24) | (b[off + 1] << 16) | (b[off + 2] << 8) | b[off + 3];

  static int _be64(List<int> b, int off) {
    var v = 0;
    for (var i = 0; i < 8; i++) {
      v = (v << 8) | b[off + i];
    }
    return v;
  }

  /// خواندن دقیق n بایت از موقعیت جاری؛ null یعنی EOF پیش از انتها
  static Future<Uint8List?> _readExact(RandomAccessFile raf, int n) async {
    final b = await raf.read(n);
    if (b.length < n) return null;
    return b;
  }

  /// خواندن n بایت از آفست دلخواه بدون بارگذاری کل فایل
  static Future<Uint8List> _readAt(File f, int offset, int n) async {
    final raf = await f.open();
    try {
      await raf.setPosition(offset);
      final b = await raf.read(n);
      if (b.length < n) {
        throw StateError('فایل رمزنگاری‌شده کوتاه‌تر از حداقل قالب است');
      }
      return b;
    } finally {
      await raf.close();
    }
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
