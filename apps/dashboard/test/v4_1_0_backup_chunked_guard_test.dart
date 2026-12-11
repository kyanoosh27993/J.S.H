/// گارد رمزنگاری قطعه‌ای بک‌آپ — DB-008 (نسخه ۴.۱.۰)
/// طبق پرامپت تکمیلی بند ۵.۲: حافظه ثابت، نونس یکتا/قطعه، AAD سرآیند+
/// شماره قطعه، اعتبارسنجی تعداد/ترتیب/طول، بازبینی کامل خروجی قبل از
/// جایگزینی اتمیک، حذف امن فایل موقت در شکست، سازگاری بک‌آپ قدیمی.
library;

import 'dart:io';
import 'dart:typed_data';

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

/// ساخت فایل با محتوای شبه‌تصادفی قطعی (بدون CRC تصادم‌نگر)
Uint8List _content(int n, int seed) {
  var x = seed;
  final b = Uint8List(n);
  for (var i = 0; i < n; i++) {
    x = (1103515245 * x + 12345) & 0x7FFFFFFF;
    b[i] = (x >> 16) & 0xFF;
  }
  return b;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  const pass = 'رمز قطعه‌ای 410-۱۲۳!@#';
  const k64 = BackupCrypto.kMinChunkSize; // ۶۴ کیلوبایت — حداقل مجاز

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_db008_chunked');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    final err = await AppSession.I.loginWith(
        AuthService.defaultAdminUsername, AuthService.defaultAdminPassword);
    assert(err == null, 'ورود پیش‌فرض باید موفق شود: $err');
  });

  tearDown(() {
    BackupCrypto.failAfterChunks = -1; // درز تزریقی همیشه ریست
    BackupCrypto.largestBufferSeen = 0;
  });

  tearDownAll(() async {
    await Db.reset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('T1 — چرخه چندقطعه‌ای: بایت‌به‌بایت + مهر JSHENC2', () async {
    final src = File('${tempDir.path}/t1.db');
    final content = _content(200 * 1024, 11); // ۴ قطعه ۶۴کیلوبایتی
    await src.writeAsBytes(content, flush: true);
    final enc = File('${tempDir.path}/t1.enc');
    await BackupCrypto.encryptFile(src.path, enc.path, pass,
        chunkSize: k64);
    expect(BackupCrypto.isEncryptedFile(enc.path), isTrue,
        reason: 'قالب جدید باید با پیشون JSHENC شناسایی شود');
    final head = await enc.openRead(7, 8).map((e) => e.first).first;
    expect(head, BackupCrypto.formatVersion,
        reason: 'بایت نسخه پس از مهر ۷بایتی JSHENC2 باید ۲ باینری باشد');
    final dec = File('${tempDir.path}/t1.dec');
    await BackupCrypto.decryptToFile(enc.path, dec.path, pass);
    expect(await dec.readAsBytes(), content,
        reason: 'رمزگشایی باید محتوای اصلی را کامل برگرداند');
  });

  test('T2 — فایل بزرگ با قطعه پیش‌فرض: حافظه ثابت O(قطعه)', () async {
    final src = File('${tempDir.path}/t2.db');
    const mb = 24;
    final sink = src.openWrite();
    for (var i = 0; i < mb; i++) {
      sink.add(_content(1024 * 1024, 100 + i));
    }
    await sink.flush();
    await sink.close();
    final enc = '${tempDir.path}/t2.enc';
    final dec = '${tempDir.path}/t2.dec';
    BackupCrypto.largestBufferSeen = 0;
    await BackupCrypto.encryptFile(src.path, enc, pass);
    expect(BackupCrypto.largestBufferSeen <= BackupCrypto.kDefaultChunkSize + 64,
        isTrue,
        reason: 'رمزنگاری ${mb}MB نباید بافری بزرگ‌تر از یک قطعه بسازد — '
            'بزرگ‌ترین بافر: ${BackupCrypto.largestBufferSeen}');
    BackupCrypto.largestBufferSeen = 0;
    await BackupCrypto.decryptToFile(enc, dec, pass);
    expect(BackupCrypto.largestBufferSeen <= BackupCrypto.kDefaultChunkSize + 64,
        isTrue,
        reason: 'رمزگشایی ${mb}MB نباید بافری بزرگ‌تر از یک قطعه بسازد — '
            'بزرگ‌ترین بافر: ${BackupCrypto.largestBufferSeen}');
    // صحت محتوا — نمونه‌گیری نقطه‌ای + طول (مقایسه کامل ۲۴MB هم شدنی است)
    final orig = await src.readAsBytes();
    final back = await File(dec).readAsBytes();
    expect(back.length, orig.length);
    expect(back, orig, reason: 'محتوای ${mb}MB باید بی‌نقص برگردد');
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('T3 — رمز اشتباه: شکست صریح و بدون فایل خروجی', () async {
    final src = File('${tempDir.path}/t3.db');
    await src.writeAsBytes(_content(150 * 1024, 21), flush: true);
    final enc = '${tempDir.path}/t3.enc';
    await BackupCrypto.encryptFile(src.path, enc, pass, chunkSize: k64);
    final dec = '${tempDir.path}/t3.dec';
    await expectLater(
      BackupCrypto.decryptToFile(enc, dec, 'رمز اشتباه'),
      throwsA(isA<StateError>()),
      reason: 'MAC قطعه اول باید رمز اشتباه را رد کند',
    );
    expect(File(dec).existsSync(), isFalse,
        reason: 'با رمز اشتباه هیچ فایل خروجی‌ای نمی‌ماند');
    // فایل موقت رمزگشایی هم نباید روی دیسک بماند
    final leftovers = tempDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('.dec_tmp_'))
        .toList();
    expect(leftovers, isEmpty, reason: 'فایل موقت پس از شکست پاک می‌شود');
  });

  test('T4 — دست‌کاری یک بایت وسط قطعه دوم: MAC رد می‌کند', () async {
    final src = File('${tempDir.path}/t4.db');
    await src.writeAsBytes(_content(200 * 1024, 31), flush: true);
    final enc = File('${tempDir.path}/t4.enc');
    await BackupCrypto.encryptFile(src.path, enc.path, pass, chunkSize: k64);
    // ناف زدن یک بایت داخل بدنه قطعه دوم (پاس سرآیند + رکورد قطعه اول)
    final raf = await enc.open(mode: FileMode.append);
    await raf.setPosition(48 + 4 + k64 + 16 + 4 + 100);
    final one = await raf.read(1);
    await raf.setPosition(48 + 4 + k64 + 16 + 4 + 100);
    await raf.writeByte(one[0] ^ 0x01);
    await raf.close();
    await expectLater(
      BackupCrypto.decryptToFile(
          enc.path, '${tempDir.path}/t4.dec', pass),
      throwsA(isA<StateError>()),
      reason: 'احراز اصالت قطعه باید دست‌کاری را بگیرد',
    );
  });

  test('T5 — فایل ناقص (حذف آخرین قطعه): رد صریح', () async {
    final src = File('${tempDir.path}/t5.db');
    await src.writeAsBytes(_content(200 * 1024, 41), flush: true);
    final enc = File('${tempDir.path}/t5.enc');
    await BackupCrypto.encryptFile(src.path, enc.path, pass, chunkSize: k64);
    final raw = await enc.readAsBytes();
    // حذف کامل آخرین رکورد قطعه (۴ بایت طول + ۸ کیلوبایت بدنه + ۱۶ تاغ)
    final cut = raw.sublist(0, raw.length - (4 + 8 * 1024 + 16));
    await enc.writeAsBytes(cut, flush: true);
    await expectLater(
      BackupCrypto.decryptToFile(
          enc.path, '${tempDir.path}/t5.dec', pass),
      throwsA(isA<StateError>()),
      reason: 'قطعه آخر حذف‌شده = فایل ناقص — تعداد قطعه‌ها نمی‌خواند',
    );
  });

  test('T6 — جابجایی ترتیب دو قطعه هم‌اندازه: MAC رد می‌کند', () async {
    final src = File('${tempDir.path}/t6.db');
    await src.writeAsBytes(_content(300 * 1024, 51), flush: true);
    final enc = File('${tempDir.path}/t6.enc');
    await BackupCrypto.encryptFile(src.path, enc.path, pass, chunkSize: k64);
    // بازسازی ساختار و جابجایی رکورد قطعه ۰ و ۲ (هر دو ۶۴کیلوبایتی)
    final raw = (await enc.readAsBytes()).toList();
    const recLen = 4 + k64 + 16;
    Uint8List rec(int i) =>
        Uint8List.fromList(raw.sublist(48 + i * recLen, 48 + (i + 1) * recLen));
    final r0 = rec(0);
    final r2 = rec(2);
    final out = BytesBuilder();
    out.add(raw.sublist(0, 48));
    out.add(r2);
    out.add(rec(1));
    out.add(r0);
    out.add(raw.sublist(48 + 3 * recLen));
    await enc.writeAsBytes(out.takeBytes(), flush: true);
    await expectLater(
      BackupCrypto.decryptToFile(
          enc.path, '${tempDir.path}/t6.dec', pass),
      throwsA(isA<StateError>()),
      reason: 'AAD شماره قطعه است — قطعه جابجا MAC ندارد',
    );
  });

  test('T7 — دست‌کاری سرآیند (طول کل): همه قطعه‌ها رد می‌شوند', () async {
    final src = File('${tempDir.path}/t7.db');
    await src.writeAsBytes(_content(100 * 1024, 61), flush: true);
    final enc = File('${tempDir.path}/t7.enc');
    await BackupCrypto.encryptFile(src.path, enc.path, pass, chunkSize: k64);
    final raw = (await enc.readAsBytes()).toList();
    raw[36] = raw[36] ^ 0x01; // بایت plainLen
    await enc.writeAsBytes(raw, flush: true);
    await expectLater(
      BackupCrypto.decryptToFile(
          enc.path, '${tempDir.path}/t7.dec', pass),
      throwsA(isA<StateError>()),
      reason: 'سرآیند در AAD همه قطعه‌هاست — دست‌کاری‌اش همه MACها را می‌شکند',
    );
  });

  test('T8 — داده الحاقی پس از آخرین قطعه: رد صریح', () async {
    final src = File('${tempDir.path}/t8.db');
    await src.writeAsBytes(_content(100 * 1024, 71), flush: true);
    final enc = File('${tempDir.path}/t8.enc');
    await BackupCrypto.encryptFile(src.path, enc.path, pass, chunkSize: k64);
    final raf = await enc.open(mode: FileMode.append);
    await raf.writeFrom([0xDE, 0xAD, 0xBE, 0xEF]);
    await raf.close();
    await expectLater(
      BackupCrypto.decryptToFile(
          enc.path, '${tempDir.path}/t8.dec', pass),
      throwsA(isA<StateError>()),
      reason: 'داده اضافه پس از آخرین قطعه = فایل دست‌کاری‌شده',
    );
  });

  test('T9 — فایل خالی: چرخه سالم (صفر قطعه)', () async {
    final src = File('${tempDir.path}/t9.db');
    await src.writeAsBytes(const [], flush: true);
    final enc = '${tempDir.path}/t9.enc';
    await BackupCrypto.encryptFile(src.path, enc, pass, chunkSize: k64);
    final dec = '${tempDir.path}/t9.dec';
    await BackupCrypto.decryptToFile(enc, dec, pass);
    expect(File(dec).lengthSync(), 0, reason: 'فایل خالی باید خالی برگردد');
  });

  test('T10 — مرزها: دقیقاً قطعه، قطعه±۱', () async {
    for (final size in [k64 - 1, k64, k64 + 1]) {
      final src = File('${tempDir.path}/t10_$size.db');
      final content = _content(size, 81);
      await src.writeAsBytes(content, flush: true);
      final enc = '${tempDir.path}/t10_$size.enc';
      await BackupCrypto.encryptFile(src.path, enc, pass, chunkSize: k64);
      final dec = '${tempDir.path}/t10_$size.dec';
      await BackupCrypto.decryptToFile(enc, dec, pass);
      expect(await File(dec).readAsBytes(), content,
          reason: 'فایل $size بایتی باید بی‌نقص برگردد');
    }
  });

  test('T11 — سازگاری: بک‌آپ قدیمی JSHENC1 هنوز بازیابی می‌شود', () async {
    final src = File('${tempDir.path}/t11.db');
    final content = _content(80 * 1024, 91);
    await src.writeAsBytes(content, flush: true);
    final enc = '${tempDir.path}/t11.enc';
    await BackupCrypto.encryptFileLegacyV1(src.path, enc, pass);
    final head = await File(enc).openRead(0, 7).first;
    expect(String.fromCharCodes(head), 'JSHENC1',
        reason: 'فیکسچر باید واقعاً قالب قدیمی باشد');
    final dec = '${tempDir.path}/t11.dec';
    await BackupCrypto.decryptToFile(enc, dec, pass);
    expect(await File(dec).readAsBytes(), content,
        reason: 'بک‌آپ نسخه ۱ باید با همان رمز بازیابی شود');
  });

  test('T12 — کلید ماشینی JSHMACH2: چرخه + رمزگشایی شفاف', () async {
    final src = File('${tempDir.path}/t12.db');
    final content = _content(200 * 1024, 101);
    await src.writeAsBytes(content, flush: true);
    await BackupCrypto.encryptFileWithMachineKey(src.path, src.path);
    expect(BackupCrypto.isMachineEncryptedFile(src.path), isTrue,
        reason: 'مهر ماشینی قطعه‌ای شناسایی می‌شود');
    expect(BackupCrypto.isEncryptedFile(src.path), isFalse,
        reason: 'مهر رمز کاربر نیست — UI رمز نمی‌پرسد');
    final dec = '${tempDir.path}/t12.dec';
    await BackupCrypto.decryptToFile(src.path, dec, '');
    expect(await File(dec).readAsBytes(), content,
        reason: 'بک‌آپ خودکار ماشینی باید شفاف (بی‌رمز) بازیابی شود');
  });

  test('T13 — شکست وسط رمزنگاری: فایل موقت پاک، مبدا و مقصد سالم', () async {
    final src = File('${tempDir.path}/t13.db');
    final content = _content(200 * 1024, 111);
    await src.writeAsBytes(content, flush: true);
    final dst = File('${tempDir.path}/t13.out');
    await dst.writeAsBytes([1, 2, 3], flush: true); // مقصد از قبل موجود
    BackupCrypto.failAfterChunks = 2; // پس از قطعه دوم شکست بخور
    await expectLater(
      BackupCrypto.encryptFile(src.path, dst.path, pass,
          chunkSize: k64, replace: true),
      throwsA(isA<StateError>()),
    );
    expect(await src.readAsBytes(), content,
        reason: 'فایل مبدا (بانک سالم) هرگز دست نمی‌خورد');
    expect(dst.existsSync(), isTrue,
        reason: 'با replace=true مقصد قبلی تا موفقیت کامل بازنویسی نمی‌شود');
    expect(dst.lengthSync(), 3, reason: 'محتوای مقصد قبلی دست‌نخورده');
    final tmp = File('${dst.path}.enc_tmp');
    expect(tmp.existsSync(), isFalse,
        reason: 'فایل موقت پس از شکست پاک می‌شود');
  });

  test('T14 — شکست وسط رمزگشایی: خروجی نمی‌ماند، مبدا سالم', () async {
    final src = File('${tempDir.path}/t14.db');
    final content = _content(200 * 1024, 121);
    await src.writeAsBytes(content, flush: true);
    final enc = '${tempDir.path}/t14.enc';
    await BackupCrypto.encryptFile(src.path, enc, pass, chunkSize: k64);
    BackupCrypto.failAfterChunks = 1;
    final dec = '${tempDir.path}/t14.dec';
    await expectLater(
      BackupCrypto.decryptToFile(enc, dec, pass),
      throwsA(isA<StateError>()),
    );
    expect(File(dec).existsSync(), isFalse,
        reason: 'خروجی نیمه‌کاره هرگز ظاهر نمی‌شود');
    final leftovers = tempDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('.dec_tmp_'))
        .toList();
    expect(leftovers, isEmpty, reason: 'فایل موقت متن روشن پاک شده است');
    final encAfter = await File(enc).readAsBytes();
    expect(BackupCrypto.isEncryptedFile(enc), isTrue,
        reason: 'بک‌آپ رمزنگاری‌شده مبدا دست‌نخورده مانده است');
    // و با رفع تزریقی، همان فایل هنوز سالم رمزگشایی می‌شود
    BackupCrypto.failAfterChunks = -1;
    await BackupCrypto.decryptToFile(enc, '${tempDir.path}/t14.dec', pass);
    expect(await File('${tempDir.path}/t14.dec').readAsBytes(), content,
        reason: 'پس از رفع خطا، همان بک‌آپ باید سالم بازیابی شود');
    expect(encAfter.length, greaterThan(0));
  });

  test('T15 — رمزنگاری درجا (src == dst) مانند بک‌آپ دستی', () async {
    final f = File('${tempDir.path}/t15.db');
    final content = _content(150 * 1024, 131);
    await f.writeAsBytes(content, flush: true);
    await BackupCrypto.encryptFile(f.path, f.path, pass,
        chunkSize: k64, replace: true);
    expect(BackupCrypto.isEncryptedFile(f.path), isTrue);
    final dec = '${tempDir.path}/t15.dec';
    await BackupCrypto.decryptToFile(f.path, dec, pass);
    expect(await File(dec).readAsBytes(), content,
        reason: 'جایگزینی درجا باید از مسیر فایل موقت بی‌نقص باشد');
  });

  test('T16 — اعتبارسنجی اندازه قطعه', () async {
    final src = File('${tempDir.path}/t16.db');
    await src.writeAsBytes(_content(1000, 141), flush: true);
    await expectLater(
      BackupCrypto.encryptFile(src.path, '${tempDir.path}/t16a.enc', pass,
          chunkSize: 1024),
      throwsA(isA<ArgumentError>()),
      reason: 'قطعه کوچک‌تر از حداقل ممنوع',
    );
    await expectLater(
      BackupCrypto.encryptFile(src.path, '${tempDir.path}/t16b.enc', pass,
          chunkSize: BackupCrypto.kMaxChunkSize + 1),
      throwsA(isA<ArgumentError>()),
      reason: 'قطعه بزرگ‌تر از سقف ممنوع',
    );
  });

  test('T17 — چرخه کامل سرویس روی قالب قطعه‌ای: بک‌آپ → پاک‌سازی → بازیابی',
      () async {
    final db = await Db.instance();
    await db.execute(
        'CREATE TABLE IF NOT EXISTS db008_probe (id INTEGER PRIMARY KEY, txt TEXT)');
    await db.execute('DELETE FROM db008_probe');
    await db.execute(
        "INSERT INTO db008_probe (txt) VALUES ('نشانه DB-008')");

    final path = await BackupService.manualBackup(passphrase: pass);
    expect(BackupCrypto.isEncryptedFile(path), isTrue,
        reason: 'بک‌آپ دستی رمزدار باید قالب قطعه‌ای JSHENC2 باشد');
    final headBytes = await File(path).openRead(7, 8).first;
    expect(headBytes.length, 1);
    expect(headBytes.first, BackupCrypto.formatVersion,
        reason: 'بایت نسخه پس از مهر ۷بایتی JSHENC2 باید ۲ باینری باشد');

    await db.execute('DELETE FROM db008_probe');
    final gone = await db.rawQuery('SELECT COUNT(*) c FROM db008_probe');
    expect((gone.first['c'] as int), 0);

    final report = await BackupService.restoreBackup(path, passphrase: pass);
    expect(report.integrityOk, isTrue,
        reason: 'بازیابی بک‌آپ قطعه‌ای سالم باید موفق شود');
    final db2 = await Db.instance();
    final rows = await db2.rawQuery('SELECT COUNT(*) c FROM db008_probe');
    expect((rows.first['c'] as int), 1,
        reason: 'داده نشانه باید پس از بازیابی برگردد');
  });
}
