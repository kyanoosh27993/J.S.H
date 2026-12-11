/// سرویس بک‌آپ — قاعده ۹
/// بک‌آپ دستی به پوشه دلخواه + بک‌آپ اتوماتیک هنگام خروج (بی‌صدا)
/// + حذف خودکار بک‌آپ‌های اتوماتیک بعد از ۳۰ روز + بازیابی و حذف با هشدار
library;

import 'dart:convert';
import 'dart:io';

import 'package:meta/meta.dart';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../db/db.dart';
import '../repos.dart';
import 'backup_crypto.dart';
import 'file_guard.dart';
import 'service_guard.dart';
import 'supervisor_service.dart' show AuditRepo;

enum BackupKind { manual, auto }

class BackupInfo {
  final String path;
  final BackupKind kind;
  final DateTime createdAt;
  final int sizeBytes;

  BackupInfo({
    required this.path,
    required this.kind,
    required this.createdAt,
    required this.sizeBytes,
  });

  String get name => p.basename(path);

  static BackupInfo fromFile(File f) {
    final name = p.basename(f.path);
    final kind = name.contains('_auto_') ? BackupKind.auto : BackupKind.manual;
    final stamp = RegExp(r'(\d{8})_(\d{6})').firstMatch(name);
    DateTime created = f.lastModifiedSync();
    if (stamp != null) {
      final s = stamp.group(1)! + stamp.group(2)!;
      final parsed = DateTime.tryParse(
          '${s.substring(0, 4)}-${s.substring(4, 6)}-${s.substring(6, 8)}T'
          '${s.substring(8, 10)}:${s.substring(10, 12)}:${s.substring(12)}');
      if (parsed != null) created = parsed;
    }
    return BackupInfo(
      path: f.path,
      kind: kind,
      createdAt: created,
      sizeBytes: f.lengthSync(),
    );
  }
}

/// گزارش کامل بازیابی (v0.14.1) — شفافیت کامل: کاربر می‌بیند چه چیزی
/// و با چند رکورد بازیابی شده و آیا فایل بک‌آپ سالم بوده یا نه
class RestoreReport {
  final bool integrityOk;
  final Map<String, int> tableCounts; // جدول → تعداد رکورد بازیابی‌شده
  final int attachmentsRestored; // تعداد فایل عکس/سند بازیابی‌شده
  final bool attachmentsMirrorFound;
  final List<String> warnings;
  final int
      attachmentsSkipped; // فایل‌های ردشده (مسیر نامعتبر/پسوند ممنوع/دست‌کاری)
  // فاز ۷ (PKG-P7) — بک‌آپ رمزنگاری‌شده (JSHENC1) — سلامت فقط پس از
  // رمزگشایی با رمز عبور قابل بررسی است
  final bool encrypted;

  RestoreReport({
    required this.integrityOk,
    required this.tableCounts,
    required this.attachmentsRestored,
    required this.attachmentsMirrorFound,
    required this.warnings,
    this.attachmentsSkipped = 0,
    this.encrypted = false,
  });
}

class BackupService {
  /// جدول‌های اصلی برای شمارش رکوردها در گزارش بازیابی/سلامت
  static const List<String> _countTables = [
    'customers', 'devices', 'tickets', 'ticket_items', 'invoices',
    'payments', 'parts', 'reminders', 'warranties', 'attachments',
    'ticket_status_log', 'settings', 'users',
    // v0.15 — جداول حسابداری و انبارداری (قاعده همیشگی: هر جدول جدید اینجا)
    'units', 'vendors', 'warehouses', 'cashboxes', 'bank_accounts',
    'purchase_invoices', 'purchase_items', 'overhead_costs',
    'account_ops', 'ledger', 'inventory_moves',
    // v2.5.2 — حسابرسی عمیق: جدول‌های جاافتاده در گزارش بازیابی/سلامت
    'sales_returns', 'sales_return_items', 'purchase_returns',
    'purchase_return_items', 'warranty_records', 'warranty_adjusts',
    'discount_approvals', 'report_templates', 'email_queue', 'audit_log',
    // v3.6.5 — برچسب‌های متمرکز
    'labels',
  ];

  /// v3.6.5 — دسترسی گارد تست به فهرست جدول‌های شمارش (قاعده: هر جدول جدید اینجا)
  @visibleForTesting
  static List<String> get countTablesForTest => _countTables;

  /// بررسی سلامت فایل بک‌آپ (v0.14.1) — PRAGMA integrity_check روی نسخه کپی
  /// + شمارش رکورد هر جدول. فایل اصلی دست‌نخورده می‌ماند.
  static Future<RestoreReport> verifyBackup(String path,
      {String? passphrase}) async {
    final f = File(path);
    if (!await f.exists()) throw Exception('فایل بک‌آپ یافت نشد');
    // فاز ۷ (PKG-P7) — بک‌آپ رمزنگاری‌شده (مهر JSHENC1): سلامت مستقیم
    // معنا ندارد؛ اگر رمز آمده باشد نسخه موقت رمزگشایی می‌شود و همان
    // بررسی روی آن انجام می‌گیرد، وگرنه گزارش شفاف برمی‌گردد
    // R7-DB-009 — بک‌آپ خودکار ماشینی: بررسی سلامت شفاف و بی‌رمز
    final isMach = BackupCrypto.isMachineEncryptedFile(path);
    if (BackupCrypto.isEncryptedFile(path) || isMach) {
      if (!isMach && (passphrase == null || passphrase.isEmpty)) {
        return RestoreReport(
          integrityOk: false,
          tableCounts: const {},
          attachmentsRestored: 0,
          attachmentsMirrorFound: false,
          encrypted: true,
          warnings: [
            'بک‌آپ رمزنگاری‌شده است (AES-256-GCM) — برای بررسی سلامت '
                'و بازیابی، رمز عبور همان بک‌آپ لازم است.',
          ],
        );
      }
      final decTmp = '${path}.verify_tmp';
      try {
        await BackupCrypto.decryptToFile(
            path, decTmp, isMach ? '' : (passphrase ?? ''));
        final r = await _verifyPlain(decTmp, mirrorPath: path);
        return RestoreReport(
          integrityOk: r.integrityOk,
          tableCounts: r.tableCounts,
          attachmentsRestored: r.attachmentsRestored,
          attachmentsMirrorFound: r.attachmentsMirrorFound,
          attachmentsSkipped: r.attachmentsSkipped,
          encrypted: true,
          warnings: [
            ...r.warnings,
            'سلامت روی نسخه رمزگشایی‌شده بررسی شد — فایل اصلی رمزنگاری‌شده باقی ماند.',
          ],
        );
      } catch (e) {
        return RestoreReport(
          integrityOk: false,
          tableCounts: const {},
          attachmentsRestored: 0,
          attachmentsMirrorFound: false,
          encrypted: true,
          warnings: ['رمزگشایی ناموفق: $e'],
        );
      } finally {
        try {
          await File(decTmp).delete();
        } catch (_) {}
      }
    }
    return _verifyPlain(path, mirrorPath: path);
  }

  /// بررسی سلامت نسخه رمزگشایی‌شده/ساده — منطق قبلی verifyBackup
  static Future<RestoreReport> _verifyPlain(String path,
      {String? mirrorPath}) async {
    final f = File(path);
    final tmp = Directory.systemTemp.createTempSync('jsh_verify');
    final dbFile = File(p.join(tmp.path, 'verify.db'));
    try {
      await f.copy(dbFile.path);
      final db = await openDatabase(dbFile.path);
      var integ = ((await db.rawQuery('PRAGMA integrity_check'))
              .first
              .values
              .first as String)
          .toLowerCase();
      // مقاوم‌سازی: اگر یک‌بار خطا داد، با کپی تازه دوباره می‌کنیم
      if (integ != 'ok') {
        try {
          await db.close();
        } catch (_) {}
        final db2File = File(p.join(tmp.path, 'verify2.db'));
        await f.copy(db2File.path);
        final db2 = await openDatabase(db2File.path);
        integ = ((await db2.rawQuery('PRAGMA integrity_check'))
                .first
                .values
                .first as String)
            .toLowerCase();
        try {
          await db2.close();
        } catch (_) {}
      }
      final counts = <String, int>{};
      for (final t in _countTables) {
        try {
          final r = await db.rawQuery('SELECT COUNT(*) c FROM `$t`');
          counts[t] = (r.first['c'] ?? 0) as int;
        } catch (_) {}
      }
      await db.close();
      // آینه اتچمنتها کنار فایل بک‌آپ اصلی یا در پوشه بک‌آپ تنظیم‌شده
      // (PKG-P7: اگر path نسخه رمزگشایی tmp است، آینه کنار فایل اصلی)
      final mirror = _mirrorFor(mirrorPath ?? path);
      final mirrorFound = mirror != null && await Directory(mirror).exists();
      var attCount = 0;
      if (mirrorFound) {
        await for (final e in Directory(mirror).list(recursive: true)) {
          if (e is File) attCount++;
        }
      }
      return RestoreReport(
        integrityOk: integ == 'ok',
        tableCounts: counts,
        attachmentsRestored: attCount,
        attachmentsMirrorFound: mirrorFound,
        warnings: [
          if (integ != 'ok')
            'بررسی یکپارچگی ناموفق بود (نتیجه: $integ) — از فایل دیگری استفاده کنید!',
          if (!mirrorFound)
            'آینه فایل‌های اتچ کنار این بک‌آپ یافت نشد؛ عکس‌ها/اسناد این بک‌آپ بازیابی نمی‌شوند.',
        ],
      );
    } finally {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// آینه اتچمنتها — اول کنار خود فایل بک‌آپ (پورتابل)، بعد پوشه بک‌آپ تنظیم‌شده
  static String? _mirrorFor(String backupPath) {
    final beside = p.join(p.dirname(backupPath), 'attachments_mirror');
    if (p.basename(p.dirname(backupPath)) == 'attachments_mirror') return null;
    return beside;
  }

  /// بازیابی کامل فایل‌های اتچ از آینه بک‌آپ به پوشه برنامه — برگرداندن تعداد
  /// فاز ۱ Commercial 3.0: گارد مسیر امن (Path Traversal / Zip Slip) + پسوند
  /// مجاز + راستی‌آزمایی مانیفست هش — فایل دست‌کاری‌شده بازیابی نمی‌شود.
  /// R10/DB-010 (4.2.0) — گارد symlink: پیوندهای نمادین در آینه هرگز دنبال
  /// نمی‌شوند (followLinks=false + رد Link) و مسیر مقصدِ پیوندی رد می‌شود —
  /// فایل بیرون از آینه/ریشه از مسیر پیوند بازیابی نمی‌شود.
  static Future<int> _restoreAttachments(String backupPath) async {
    final mirror = _mirrorFor(backupPath);
    if (mirror == null) return 0;
    return restoreAttachmentsFromMirror(mirror);
  }

  /// بازیابی از پوشهٔ آینه — عمومی برای گارد تست (R10/DB-010)
  static Future<int> restoreAttachmentsFromMirror(String mirror,
      {String? destRootOverride}) async {
    if (!await Directory(mirror).exists()) return 0;
    final docs = await getApplicationDocumentsDirectory();
    final destRoot = destRootOverride ?? p.join(docs.path, 'attachments');
    var restored = 0;
    // مانیفست (اختیاری — بک‌آپ‌های قدیمی بدون آن هم بازیابی می‌شوند)
    Map<String, String>? manifest;
    try {
      final mf = File(p.join(mirror, '_manifest.json'));
      if (await mf.exists()) {
        manifest = await _parseManifest(await mf.readAsString());
      }
    } catch (_) {}
    var skippedExternal = 0;
    // R10/DB-010 — followLinks=false: پوشهٔ پیوندی داخل آینه دنبال نمی‌شود
    await for (final e
        in Directory(mirror).list(recursive: true, followLinks: false)) {
      if (e is! File) continue; // Link/دایرکتوری رد
      final rel = p.relative(e.path, from: mirror);
      if (p.basename(rel) == '_manifest.json') continue;
      // گارد ۱ — مسیر امن: هرگز خارج از ریشه اتچمنتها نمی‌نویسیم
      final destPath = SafePath.resolve(destRoot, rel);
      if (destPath == null) continue;
      // گارد ۲ — پسوند مجاز: اجرایی/اسکریپت هرگز بازیابی نمی‌شود
      if (!FileGuard.extensionAllowed(rel)) continue;
      // R6-SEC-002 (4.0.2) — فایل بیرون از مانیفست هرگز بازیابی نمی‌شود
      // (قبلاً فایل‌های اضافه‌شده به پوشهٔ آینه بدون بررسی هش کپی می‌شدند)
      if (manifest != null &&
          !manifest.containsKey(rel.replaceAll('\\', '/'))) {
        skippedExternal++;
        continue;
      }
      // گارد ۳ — مانیفست هش: محتوای دست‌کاری‌شده رد می‌شود
      if (manifest != null) {
        final expected = manifest[rel.replaceAll('\\', '/')];
        if (expected != null) {
          try {
            final actual = FileGuard.hashBytes(await e.readAsBytes());
            if (actual != expected) continue;
          } catch (_) {
            continue;
          }
        }
      }
      // R10/DB-010 — سورس پیوندی (فایل symlink داخل آینه) رد می‌شود
      if (!await SafePath.symlinkFree(e.path)) {
        skippedExternal++;
        continue;
      }
      final dest = File(destPath);
      // R10/DB-010 — مقصدِ پیوندی = نوشتن از ریشه بیرون؛ رد می‌شود
      if (!await SafePath.symlinkFree(destPath)) {
        skippedExternal++;
        continue;
      }
      try {
        await dest.parent.create(recursive: true);
        // فقط اگر فایل مقصد موجود نیست یا کوتاه‌تر است (جلوگیری از بازنویسی جدیدتر)
        if (!await dest.exists() || await dest.length() < await e.length()) {
          await e.copy(dest.path);
          restored++;
        }
      } catch (_) {}
    }
    // R6-SEC-002 — فایل‌های ردشده در لاگ حسابرسی می‌مانند
    // R10/DB-010 — رفع باگ: این بلوک قبلاً بعد از return بود (کد مرده —
    // لاگ ردِ فایل بیرون مانیفست هرگز ثبت نمی‌شد)
    if (skippedExternal > 0) {
      try {
        await AuditRepo.log('mirror_skip_external',
            '$skippedExternal فایل اتچمنت بیرون از مانیفست بازیابی نشد (سیاست SEC-002)');
      } catch (_) {}
    }
    return restored;
  }

  static Future<Map<String, String>> _parseManifest(String raw) async {
    final out = <String, String>{};
    try {
      // بدون import jsonDecode مستقیم — json از dart:convert
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['files'] is Map) {
        (decoded['files'] as Map).forEach((k, v) {
          if (k is String && v is String) out[k] = v;
        });
      }
    } catch (_) {}
    return out;
  }

  /// پوشه بک‌آپ: انتخاب کاربر از تنظیمات؛ پیش‌فرض: اسناد/JSH_backups
  static Future<String> backupDir() async {
    final configured = await SettingsRepo.get('backup_dir');
    if (configured.trim().isNotEmpty) {
      final d = Directory(configured.trim());
      if (!await d.exists()) await d.create(recursive: true);
      return configured.trim();
    }
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory(p.join(docs.path, 'JSH_backups'));
    if (!await d.exists()) await d.create(recursive: true);
    return d.path;
  }

  static Future<void> setBackupDir(String path) async {
    await SettingsRepo.set('backup_dir', path.trim());
    await Directory(path.trim()).create(recursive: true);
  }

  static Future<String> _make(String tag) async {
    final dir = await backupDir();
    final now = DateTime.now();
    // v3.5 (فاز E) — نام یکتا با میلی‌ثانیه: دو بک‌آپ در یک ثانیه (مثلا بک‌آپ
    // اضطراری درست قبل از بازیابی) نباید فایل هم را بازنویسی کنند
    var stamp = '${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}';
    if (now.millisecond > 0 || now.microsecond > 0) {
      stamp += '_${now.millisecond.toString().padLeft(3, '0')}';
    }
    var target = p.join(dir, 'JSH_backup_${tag}_$stamp.db');
    // اگر حتی همین نام موجود بود (تکرار دقیق)، پسوند شمارشی
    var seq = 0;
    while (await File(target).exists()) {
      seq++;
      target = p.join(dir, 'JSH_backup_${tag}_${stamp}_x$seq.db');
      if (seq > 50) break;
    }
    String created;
    try {
      created = await Db.backupTo(target);
    } catch (_) {
      // fallback مقاوم — بدون همگام‌سازی WAL، کپی ممکن است ناسالم شود
      final db = await Db.instance();
      try {
        await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
      } catch (_) {}
      await db.execute("VACUUM INTO '${target.replaceAll("'", "''")}'");
      created = target;
    }
    // تازگی فایل برای مرتب‌سازی درست
    await File(created).setLastModified(now);
    return created;
  }

  /// v0.12.5 — آینه افزایشی عکس‌های اتچ‌شده کنار بک‌آپ بانک.
  /// فایل‌های اتچ هرگز تغییر نمی‌کنند، پس فقط فایل‌های جدید/تغییریافته کپی
  /// می‌شوند — برای هزاران عکس سریع می‌ماند.
  static Future<int> mirrorAttachments() async {
    final docs = await getApplicationDocumentsDirectory();
    final srcRoot = p.join(docs.path, 'attachments');
    if (!await Directory(srcRoot).exists()) return 0;
    final destRoot = p.join(await backupDir(), 'attachments_mirror');
    var copied = 0;
    final srcDir = Directory(srcRoot);
    await for (final e in srcDir.list(recursive: true)) {
      if (e is! File) continue;
      final rel = p.relative(e.path, from: srcRoot);
      final dest = p.join(destRoot, rel);
      final df = File(dest);
      if (await df.exists()) {
        final s1 = await e.length();
        final s2 = await df.length();
        final t1 = (await e.lastModified()).millisecondsSinceEpoch;
        final t2 = (await df.lastModified()).millisecondsSinceEpoch;
        if (s1 == s2 && t1 <= t2) continue;
      }
      await df.parent.create(recursive: true);
      try {
        await e.copy(dest);
        copied++;
      } catch (_) {}
    }
    // فاز ۱ — مانیفست هش کل آینه (ضد دست‌کاری در بازیابی)
    try {
      await _writeMirrorManifest(destRoot);
    } catch (_) {}
    return copied;
  }

  /// نوشتن `_manifest.json` در ریشه آینه — نام نسبی → sha256 محتوا
  static Future<void> _writeMirrorManifest(String mirrorRoot) async {
    final dir = Directory(mirrorRoot);
    if (!await dir.exists()) return;
    final map = <String, String>{};
    await for (final e in dir.list(recursive: true)) {
      if (e is! File) continue;
      final rel = p.relative(e.path, from: mirrorRoot).replaceAll('\\', '/');
      if (rel == '_manifest.json') continue;
      try {
        map[rel] = FileGuard.hashBytes(await e.readAsBytes());
      } catch (_) {}
    }
    final mf = File(p.join(mirrorRoot, '_manifest.json'));
    await mf.writeAsString(jsonEncode({'version': 1, 'files': map}));
  }

  /// بک‌آپ دستی با نام و پیام نتیجه
  /// RBAC-001 (v3.6.1): خروجی کامل داده‌ها = عملیات حساس؛ گارد سرویس‌لایه
  /// با page.dbmanager (بازکردن منو کافی نیست — خود عملیات گیت می‌شود).
  /// autoBackup بدون گارد می‌ماند: هنگام خروج/زمان‌بند، بدون نشست اجرا می‌شود.
  /// [passphrase] — فاز ۷ (PKG-P7): اگر داده شود، فایل بانک پس از ساخت
  /// با AES-256-GCM در همان‌جا رمز می‌شود (rename اتمیک روی tmp).
  /// بک‌آپ خودکار (autoBackup) بدون کاربر حاضر است و رمز ندارد — مستند.
  /// R2-DB-006 (4.0.1) — پاک‌سازی فایل‌های موقت رمزگشایی که با کرش/برق‌قطعی
  /// روی دیسک مانده‌اند (plaintext!) — در هر عملیات بک‌آپ/بازیابی اجرا می‌شود
  static Future<int> cleanupDecryptTemps() async {
    var removed = 0;
    final dirs = <Directory>{};
    try {
      final bd = await backupDir();
      dirs.add(Directory(bd));
    } catch (_) {}
    try {
      dirs.add(await getApplicationDocumentsDirectory());
    } catch (_) {}
    for (final d in dirs) {
      if (!await d.exists()) continue;
      try {
        await for (final e in d.list()) {
          if (e is! File) continue;
          final n = p.basename(e.path);
          if (BackupCrypto.activeTempPaths.contains(e.path)) {
            continue; // درگیر بازیابی جاری — دست نمی‌زنیم
          }
          if (n.endsWith('.verify_tmp') ||
              n.contains('.dec_tmp_') ||
              n.endsWith('.enc_tmp')) {
            try {
              await e.delete();
              removed++;
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
    return removed;
  }

  static Future<String> manualBackup({String? passphrase}) async {
    await ServiceGuard.require('page.dbmanager', 'تهیه نسخه پشتیبان دستی');
    try {
      await cleanupDecryptTemps();
    } catch (_) {}
    final dbPath = await _make('manual');
    if (passphrase != null && passphrase.isNotEmpty) {
      await BackupCrypto.encryptFile(dbPath, dbPath, passphrase, replace: true);
      try {
        await AuditRepo.log(
            'backup_encrypted', 'بک‌آپ دستی با رمزنگاری AES-256-GCM ساخته شد');
      } catch (_) {}
    }
    try {
      await mirrorAttachments();
    } catch (_) {}
    return dbPath;
  }

  /// بک‌آپ اتوماتیک هنگام خروج — بی‌صدا؛ خطا نادیده گرفته می‌شود
  static Future<void> autoBackup() async {
    try {
      final autoPath = await _make('auto');
      // R7-DB-009 (4.0.2) — بک‌آپ خودکار دیگر plaintext نمی‌ماند؛ با کلید
      // ماشینی (JSHMACH1) محافظت و بازیابی/بررسی آن شفاف انجام می‌شود
      try {
        await BackupCrypto.encryptFileWithMachineKey(autoPath, autoPath);
      } catch (_) {}
      try {
        await mirrorAttachments();
      } catch (_) {}
      await cleanupAutoBackups();
    } catch (_) {}
  }

  static Future<List<BackupInfo>> listAll() async {
    final dir = await backupDir();
    final d = Directory(dir);
    if (!await d.exists()) return [];
    final out = <BackupInfo>[];
    await for (final f in d.list()) {
      if (f is File && p.basename(f.path).startsWith('JSH_backup_')) {
        out.add(BackupInfo.fromFile(f));
      }
    }
    out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out;
  }

  static Future<List<BackupInfo>> listAuto() async =>
      (await listAll()).where((b) => b.kind == BackupKind.auto).toList();

  static Future<List<BackupInfo>> listManual() async =>
      (await listAll()).where((b) => b.kind == BackupKind.manual).toList();

  /// حذف خودکار بک‌آپ‌های اتوماتیک قدیمی‌تر از ۳۰ روز
  static Future<int> cleanupAutoBackups({int days = 30}) async {
    final autos = await listAuto();
    final limit = DateTime.now().subtract(Duration(days: days));
    var removed = 0;
    for (final b in autos) {
      if (b.createdAt.isBefore(limit)) {
        try {
          await File(b.path).delete();
          removed++;
        } catch (_) {}
      }
    }
    return removed;
  }

  static Future<void> deleteBackup(String path) async {
    final f = File(path);
    if (await f.exists()) await f.delete();
  }

  /// DB-005 (v3.6.1) — بررسی سازگاری نسخه بک‌آپ با شماتیک برنامه:
  /// (الف) فایل باید بانک برنامه J.S.H باشد (جدول settings موجود)
  /// (ب) user_version بک‌آپ نباید جدیدتر از kDbSchemaVersion برنامه باشد —
  /// بازیابی بک‌آپِ نسخه جدیدتر روی برنامه قدیمی = خرابی اجتناب‌ناپذیر؛ صریحاً رد می‌شود.
  /// خروجی: (ok, پیام خطا یا '', هشدار احتمالی)
  static Future<(bool, String, String)> _checkBackupCompatibility(
      String path) async {
    final tmp = Directory.systemTemp.createTempSync('jsh_compat');
    final dbFile = File(p.join(tmp.path, 'compat.db'));
    try {
      await File(path).copy(dbFile.path);
      final db = await openDatabase(dbFile.path);
      final v = ((await db.rawQuery('PRAGMA user_version')).first.values.first
              as int?) ??
          0;
      // شناسایی بانک برنامه — جدول settings هسته همه نسخه‌ها است
      final tbl = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='settings'");
      await db.close();
      if (tbl.isEmpty) {
        return (
          false,
          'فایل انتخابی بانک برنامه J.S.H نیست (جدول settings یافت نشد)',
          ''
        );
      }
      if (v > kDbSchemaVersion) {
        return (
          false,
          'این بک‌آپ با نسخه جدیدتری از برنامه ساخته شده (شماتیک $v روی $kDbSchemaVersion) — '
              'ابتدا برنامه را به‌روز کنید و سپس بازیابی را انجام دهید',
          ''
        );
      }
      final warn = v < kDbSchemaVersion
          ? 'بک‌آپ متعلق به شماتیک قدیمی‌تر ($v) است؛ مهاجرت‌ها هنگام باز شدن خودکار اعمال می‌شوند'
          : '';
      return (true, '', warn);
    } catch (e) {
      return (false, 'بررسی سازگاری بک‌آپ ناموفق بود: $e', '');
    } finally {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// بازیابی کامل (v0.14.1) — بانک + فایل‌های اتچ، با بررسی سلامت قبلی
  /// اتمیک: ابتدا در فایل موقت کپی و سپس rename — قطع وسط کار بانک را خراب نمی‌کند
  /// خروجی: گزارش شفاف شمارش رکوردها/اتچمنتها برای نمایش به کاربر
  /// [passphrase] — فاز ۷ (PKG-P7): اگر فایل بک‌آپ رمزنگاری‌شده باشد
  /// (مهر JSHENC1) رمز عبور اجباری است؛ نسخه رمزگشایی موقت در tmp ساخته
  /// می‌شود، فایل اصلی دست‌نخورده می‌ماند و پس از بازیابی حذف می‌شود.
  static Future<RestoreReport> restoreBackup(String path,
      {String? passphrase}) async {
    // فاز ۱ — گارد مجوز در لایه سرویس (نه فقط مخفی‌کردن دکمه)
    await ServiceGuard.require('page.dbmanager', 'بازیابی بک‌آپ');
    try {
      await cleanupDecryptTemps();
    } catch (_) {}
    final f = File(path);
    if (!await f.exists()) throw Exception('فایل بک‌آپ یافت نشد');
    // فاز ۷ (PKG-P7) — رمزگشایی در صورت نیاز (بک‌آپ رمزنگاری‌شده)
    final (workPath, _) =
        await BackupCrypto.maybeDecryptToTemp(path, passphrase);
    final workFile = File(workPath);
    final isTmp = workPath != path;
    try {
      // گام ۱ — سلامت فایل قبل از هر تغییری؛ اگر خراب بود هیچ‌چیز دست نمی‌خورد
      final verify = await verifyBackup(workPath);
      if (!verify.integrityOk) {
        throw Exception(
            'فایل بک‌آپ سالم نیست (integrity_check ناموفق) — بازیابی انجام نشد');
      }
      // DB-005 (v3.6.1) — سازگاری نسخه بک‌آپ قبل از هر تعویضی
      final (ok, err, compatWarn) = await _checkBackupCompatibility(workPath);
      if (!ok) throw Exception(err);
      // v3.5 (فاز E) — بک‌آپ اضطراری از وضعیت فعلی قبل از تعویض بانک؛
      // اگر بازیابی ناموفق بود یا پشیمان شد، راه بازگشت همیشه موجود است
      // DB-009 (v3.6.1): شکست بک‌آپ اضطراری بازیابی را قطع نمی‌کند ولی
      // در گزارش هشدار صریح می‌آید (برخلاف پاک‌سازی کامل که abort می‌شود)
      var emergencyOk = true;
      try {
        await manualBackup();
      } catch (_) {
        emergencyOk = false;
      }
      await Db.reset();
      final target = await Db.dbPath();
      final tmp = File('$target.restore_tmp');
      await workFile.copy(tmp.path);
      // حذف فایل‌های جانبی WAL/SHM تا بانک قدیمی ردپا نگذارد
      for (final side in [File('$target-wal'), File('$target-shm')]) {
        if (await side.exists()) await side.delete();
      }
      // DB-004 (v3.6.1) — دو مرحله‌ای rename: نسخه فعلی اول به restore_old
      // می‌رود، بعد tmp روی جای بانک می‌نشیند؛ پنجره بدون بانک حذف شد و
      // حتی کرش بین دو rename با خودترمیمی Db.instance بازگردانی می‌شود.
      final oldFile = File('$target.restore_old');
      if (await oldFile.exists()) {
        try {
          await oldFile.delete();
        } catch (_) {}
      }
      if (await File(target).exists()) {
        await File(target).rename(oldFile.path);
      }
      await tmp.rename(target);
      final db = await Db.instance();
      // DB-004 (v3.6.1) — بانک جدید سالم باز شد؛ نسخه قبلی (restore_old) حذف می‌شود
      try {
        await File('$target.restore_old').delete();
      } catch (_) {}
      // گام ۲ — بازیابی فایل‌های اتچ (عکس‌ها و اسناد) از آینه کنار بک‌آپ
      var attRestored = 0;
      try {
        attRestored = await _restoreAttachments(path);
      } catch (_) {}
      // گام ۳ — شمارش رکوردهای واقعی بانک بازیابی‌شده برای گزارش
      final counts = <String, int>{};
      for (final t in _countTables) {
        try {
          final r = await db.rawQuery('SELECT COUNT(*) c FROM `$t`');
          counts[t] = (r.first['c'] ?? 0) as int;
        } catch (_) {}
      }
      final mirror = _mirrorFor(path);
      final mirrorFound = mirror != null && await Directory(mirror).exists();
      return RestoreReport(
        integrityOk: true,
        tableCounts: counts,
        attachmentsRestored: attRestored,
        attachmentsMirrorFound: mirrorFound,
        warnings: [
          if (!emergencyOk)
            'بک‌آپ اضطراری از وضعیت قبل از بازیابی ساخته نشد؛ اگر پشیمان شد '
                'از فایل‌های بک‌آپ قبلی استفاده کنید (DB-009).',
          if (compatWarn.isNotEmpty) compatWarn,
          if (!mirrorFound)
            'آینه فایل‌های اتچ کنار این بک‌آپ یافت نشد؛ دیتابیس بازیابی شد '
                'ولی عکس‌ها/اسناد از این بک‌آپ برگردانده نشدند.',
          if (mirrorFound && attRestored == 0)
            'همه فایل‌های اتچ این بک‌آپ از قبل در برنامه موجود بودند.',
        ],
      );
    } finally {
      // PKG-P7 — نسخه موقت رمزگشایی‌شده هرگز روی دیسک نمی‌ماند
      if (isTmp) {
        try {
          await workFile.delete();
        } catch (_) {}
        try {
          BackupCrypto.activeTempPaths.remove(workPath);
        } catch (_) {}
      }
    }
  }

  /// پاک‌سازی کامل دیتابیس (فقط سوپروایزر) — رکورد لایسنس حفظ می‌شود
  /// پاک‌سازی کامل — v0.15.1: ترتیب فرزند→والد (PRAGMA foreign_keys=ON فعال است
  /// در db.dart) + جدول‌های حسابداری v0.15 + اجرا در یک تراکنش تا نیمه‌کاره نماند.
  /// کاربران، مجوزها و وضعیت لایسنس حفظ می‌شوند (برنامه فعال و لاگین می‌ماند).
  static Future<void> wipeAllData() async {
    // فاز ۱ — پاک‌سازی کامل فقط با سوپروایزر/سازنده — گارد در سرویس
    await ServiceGuard.requireSupervisor('پاک‌سازی کامل دیتابیس');
    // DB-009 (v3.6.1) — بک‌آپ اضطراری قبل از پاک‌سازی باید واقعا ساخته شود؛
    // شکست آن = abort (قبلاً خطا swallow می‌شد و داده بدون نسخه امن نابود می‌شد)
    try {
      await manualBackup();
    } catch (e) {
      await AuditRepo.log('wipe_abort',
          'پاک‌سازی کامل انجام نشد — ساختن بک‌آپ اضطراری ناموفق بود: $e');
      throw Exception(
          'پاک‌سازی انجام نشد: نسخه پشتیبان اضطراری ساخته نشد ($e) — '
          'برای جلوگیری از از‌دست‌رفتن داده، عملیات متوقف شد (DB-009).');
    }
    final db = await Db.instance();
    // v0.15.1 — ترتیب FK-امن کامل: inventory_moves.ticket_id به tickets
    // ارجاع دارد و باید قبل از tickets حذف شود (علت خطای پاک‌سازی)
    const tables = [
      // v2.5.2 — حسابرسی عمیق: جدول‌های برگشت نسخه ۴ (جاافتاده بودند —
      // «پاک‌سازی کامل» داده برگشت/مبلغ بازگشتی را باقی می‌گذاشت!) +
      // تاییدهای تخفیف + قالب‌های گزارش‌ساز — ترتیب FK-امن:
      // فرزند قبل از والد
      'sales_return_items', 'sales_returns',
      'purchase_return_items', 'purchase_returns',
      'discount_approvals',
      // فرزندان گارانتی و سفارش
      'warranty_records', 'warranty_adjusts', 'warranties', 'attachments',
      'ticket_items', 'ticket_status_log', 'payments', 'invoices',
      'reminders', 'inventory_moves',
      // سفارش و مشتری
      'tickets', 'devices', 'customers',
      // انبار و یادآوری‌ها
      'parts', 'email_queue',
      // حسابداری v0.15 — فرزند قبل از والد
      'ledger', 'account_ops', 'overhead_costs', 'purchase_items',
      'purchase_invoices',
      // مستندهای پایه انبار/حسابداری (بذر پیش‌فرض در باز شدن بعدی دوباره می‌آید)
      'report_templates', 'warehouses', 'cashboxes', 'bank_accounts',
      'units', 'vendors',
      // v3.6.5 — برچسب‌های متمرکز (بدون FK؛ قبل از settings)
      'labels',
      // لاگ و تنظیمات
      'audit_log', 'settings',
    ];
    await db.transaction((txn) async {
      for (final t in tables) {
        await txn.delete(t);
      }
    });
    await db.execute('VACUUM');
  }
}
