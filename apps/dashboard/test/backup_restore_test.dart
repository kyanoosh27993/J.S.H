/// تست رفت‌وبرگشت بک‌آپ/بازیابی (v0.14.1) — قاعده همیشگی:
/// با هر تغییر ساختار برنامه این تست باید سبز بماند تا بازیابی
/// ۱۰۰٪ و بدون از دست رفتن هیچ اطلاعاتی تضمین شود.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/backup_service.dart';
import 'package:jsh_service_dashboard/core/services/service_guard.dart';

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
    tempDir = await Directory.systemTemp.createTemp('jsh_backup_restore_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
    // RT-003: بای‌پس بدون نشست حالا صریح است — این فایل تست نشست نمی‌سازد
    ServiceGuard.testUnauthenticatedBypass = true;
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('رفت‌وبرگشت کامل: بک‌آپ → تغییر داده → بازیابی → برابری کامل', () async {
    // ── داده‌های اولیه ──
    final cid = await CustomerRepo.insert(Customer(name: 'مشتری تست', phone: '09120000000'));
    final did = await DeviceRepo.insert(Device(
      customerId: cid,
      model: 'iPhone 12',
      serial: 'SN-TEST-1',
    ));
    final now = DateTime.now();
    final tid = await TicketRepo.insert(Ticket(
      customerId: cid,
      deviceId: did,
      intakeDate: now,
      dueDate: now.add(const Duration(days: 3)),
      code: 'T-BK-1',
      defect: 'روشن نمی‌شود',
      phoneState: 'خوب',
    ));
    await TicketItemRepo.insert(TicketItem(
      ticketId: tid,
      kind: 'part',
      description: 'تاچ ال سی دی',
      qty: 1,
      price: 2500000,
    ));
    final countBefore = await (await Db.instance())
        .rawQuery('SELECT COUNT(*) c FROM tickets');
    final ticketsBefore = (countBefore.first['c'] ?? 0) as int;

    // ── بک‌آپ دستی ──
    final backupPath = await BackupService.manualBackup();
    expect(File(backupPath).existsSync(), isTrue);

    // ── بررسی سلامت فایل بک‌آپ ──
    final verify = await BackupService.verifyBackup(backupPath);
    expect(verify.integrityOk, isTrue,
        reason: 'فایل بک‌آپ تازه باید integrity_check = ok بدهد');
    expect(verify.tableCounts['tickets'], ticketsBefore);

    // ── تغییر داده بعد از بک‌آپ (باید با بازیابی از بین برود) ──
    final cid2 =
        await CustomerRepo.insert(Customer(name: 'بعد از بک‌آپ', phone: '09350000000'));
    expect(await CustomerRepo.byId(cid2), isNotNull);

    // ── بازیابی ──
    final report = await BackupService.restoreBackup(backupPath);
    expect(report.integrityOk, isTrue);
    expect(report.tableCounts['tickets'], ticketsBefore);

    // رکورد بعد از بک‌آپ باید از بین رفته باشد
    expect(await CustomerRepo.byId(cid2), isNull);
    // رکورد قبل از بک‌آپ باید برگشته باشد با همان جزئیات
    final c = await CustomerRepo.byId(cid);
    expect(c, isNotNull);
    expect(c!.name, 'مشتری تست');
    final items = await TicketItemRepo.byTicket(tid);
    expect(items, hasLength(1));
    expect(items.first.description, 'تاچ ال سی دی');
    expect(items.first.price, 2500000);
  });

  test('بازیابی فایل خراب باید متوقف شود و داده‌ها دست‌نخورده بمانند', () async {
    final bad = p.join(await BackupService.backupDir(), 'corrupted.db');
    await File(bad).writeAsBytes(List.generate(1024, (i) => i % 251));
    await expectLater(
      BackupService.restoreBackup(bad),
      throwsException,
      reason: 'فایل غیر-SQLite باید در بررسی سلامت رد شود',
    );
    // داده‌ها باید سر جای خودشان باشند
    final db = await Db.instance();
    final r = await db.rawQuery('SELECT COUNT(*) c FROM tickets');
    expect((r.first['c'] ?? 0) as int, greaterThan(0));
  });

  test('بازیابی اتچمنتها از آینه بک‌آپ — عکس‌ها هم برگردانده می‌شوند', () async {
    // فایل اتچ نمونه در پوشه برنامه + ردیف بانک
    final docs =
        await Directory(p.join(tempDir.path, 'docs')).create(recursive: true);
    final attDir = Directory(p.join(docs.path, 'attachments', 'ticket_999999'));
    await attDir.create(recursive: true);
    final attFile = File(p.join(attDir.path, 'photo_before.jpg'));
    await attFile.writeAsBytes([1, 2, 3, 4, 5, 6, 7, 8]);

    // بک‌آپ (آینه اتچمنتها کنار فایل بانک ساخته می‌شود)
    final backupPath = await BackupService.manualBackup();
    final mirror =
        Directory(p.join(p.dirname(backupPath), 'attachments_mirror'));
    expect(mirror.existsSync(), isTrue,
        reason: 'بک‌آپ دستی باید آینه اتچمنتها بسازد');
    expect(
        File(p.join(mirror.path, 'ticket_999999', 'photo_before.jpg'))
            .existsSync(),
        isTrue);

    // شبیه‌سازی گم‌شدن فایل اتچ (مثلاً نصب مجدد/ماشین دیگر)
    await attFile.delete();

    // بازیابی → فایل اتچ باید برگردد
    final report = await BackupService.restoreBackup(backupPath);
    expect(report.attachmentsMirrorFound, isTrue);
    expect(report.attachmentsRestored, greaterThanOrEqualTo(1));
    expect(attFile.existsSync(), isTrue,
        reason: 'عکس اتچ‌شده باید با بازیابی برگردد');
    expect(await attFile.readAsBytes(), [1, 2, 3, 4, 5, 6, 7, 8]);
  });

  test('v0.14.2 — بک‌آپ حین اتصال باز، آخرین تراکنش‌ها را کامل دارد (VACUUM INTO)',
      () async {
    final db = await Db.instance();
    // رکورد تازه درست قبل از بک‌آپ — باید در اسنپ‌شات باشد
    final cid = await CustomerRepo.insert(
        Customer(name: 'تراکنش لحظه بک‌آپ', phone: '09140000000'));

    final backupPath = await Db.backupTo(p.join(
        await BackupService.backupDir(), 'JSH_snapshot_test.db'));
    expect(File(backupPath).existsSync(), isTrue);

    // اسنپ‌شات مستقل را باز می‌کنیم و رکورد لحظه‌ای را چک می‌کنیم
    final snap = await openDatabase(backupPath, readOnly: true);
    final rows = await snap.rawQuery(
        "SELECT COUNT(*) c FROM customers WHERE name = 'تراکنش لحظه بک‌آپ'");
    expect((rows.first['c'] ?? 0) as int, 1,
        reason:
            'بک‌آپ VACUUM INTO باید همه تراکنش‌های ثبت‌شده را شامل باشد');
    final integ = ((await snap.rawQuery('PRAGMA integrity_check'))
            .first
            .values
            .first as String)
        .toLowerCase();
    expect(integ, 'ok');
    await snap.close();
    // رکورد منبع هنوز سر جایش است
    expect(await CustomerRepo.byId(cid), isNotNull);
  });
}
