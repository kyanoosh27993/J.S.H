/// مدیریت دیتابیس — قاعده ۹
/// بک‌آپ دستی/اتوماتیک + لیست/بازیابی/حذف + پوشه دلخواه + پاک‌سازی کامل (فقط سوپروایزر)
library;


import 'package:file_selector/file_selector.dart' as fs;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../core/services/backup_service.dart';
import '../../core/services/backup_crypto.dart';
import '../../core/services/repair_service.dart';
import 'repair_page.dart';
import 'migration_section.dart';
import '../../core/services/supervisor_service.dart';
import '../../core/utils.dart';
import '../../shared/widgets/data_table_pro.dart';
import 'supervisor_gate.dart';

class DbManagerPage extends StatefulWidget {
  const DbManagerPage({super.key});

  @override
  State<DbManagerPage> createState() => _DbManagerPageState();
}

class _DbManagerPageState extends State<DbManagerPage> {
  String section = 'manual';
  List<BackupInfo> backups = [];
  bool busy = false;
  String message = '';
  final folderCtrl = TextEditingController();
  bool supervisor = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    folderCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => busy = true);
    final list = section == 'auto'
        ? await BackupService.listAuto()
        : await BackupService.listManual();
    final dir = await BackupService.backupDir();
    if (!mounted) return;
    setState(() {
      backups = list;
      folderCtrl.text = dir;
      supervisor = SupervisorService.active;
      busy = false;
    });
  }

  /// R2-SEC-001 (4.0.1) — دیالوگ جمع‌آوری رمز بک‌آپ (دو بار تأیید).
  /// [required]: بازیابی/بررسی فایل رمزنگاری‌شده — خروجی بدون رمز ممنوع.
  /// خروجی: null = لغو؛ رشتهٔ خالی = بدون رمزنگاری (فقط برای بک‌آپ اختیاری).
  Future<String?> _askBackupPassphrase({bool required = false}) async {
    final c1 = TextEditingController();
    final c2 = TextEditingController();
    String? err;
    final r = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dctx) => StatefulBuilder(
        builder: (dctx, setD) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            icon: const Icon(Icons.enhanced_encryption,
                color: Color(0xFF0E7A5F), size: 30),
            title: Text(
                required ? 'رمز عبور بک‌آپ رمزنگاری‌شده' : 'رمز بک‌آپ (اختیاری)',
                style: const TextStyle(fontSize: 15)),
            content: SizedBox(
              width: 360,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (!required)
                  const Text(
                      'اگر رمز بدهید فایل بک‌آپ با AES-256 رمزنگاری می‌شود؛ '
                      'بدون رمز بک‌آپ ساده ذخیره می‌شود.',
                      style: TextStyle(fontSize: 12, height: 1.8)),
                const SizedBox(height: 8),
                const Text(
                    'هشدار مهم: رمز جایی ذخیره نمی‌شود — اگر فراموش شود، '
                    'بازیابی این بک‌آپ هرگز ممکن نخواهد بود.',
                    style: TextStyle(
                        fontSize: 11.5,
                        height: 1.8,
                        color: Color(0xFFE6A100))),
                const SizedBox(height: 10),
                TextField(
                  controller: c1,
                  obscureText: true,
                  decoration: InputDecoration(
                      labelText: 'رمز عبور',
                      border: const OutlineInputBorder(),
                      errorText: err),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: c2,
                  obscureText: true,
                  decoration: const InputDecoration(
                      labelText: 'تکرار رمز عبور',
                      border: OutlineInputBorder()),
                ),
              ]),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  if (required) {
                    setD(() => err =
                        'این بک‌آپ رمزنگاری‌شده است — بدون رمز قابل بازیابی نیست');
                    return;
                  }
                  Navigator.pop(dctx, ''); // بدون رمزنگاری
                },
                child: Text(required ? 'انصراف' : 'بدون رمز ادامه'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.lock, size: 15),
                onPressed: () {
                  final p1 = c1.text.trim();
                  if (p1.length < 4) {
                    setD(() => err = 'رمز حداقل ۴ نویسه باشد');
                    return;
                  }
                  if (p1 != c2.text.trim()) {
                    setD(() => err = 'تکرار رمز مطابقت ندارد');
                    return;
                  }
                  Navigator.pop(dctx, p1);
                },
                label: const Text('تأیید رمز'),
              ),
            ],
          ),
        ),
      ),
    );
    return r;
  }

  Future<void> _backupNow() async {
    setState(() {
      busy = true;
      message = '';
    });
    try {
      // R2-SEC-001 (4.0.1) — رمز اختیاری: داده شود → بک‌آپ رمزنگاری‌شده
      final pass = await _askBackupPassphrase();
      if (pass == null) {
        setState(() => busy = false);
        return; // لغو توسط کاربر
      }
      final path =
          await BackupService.manualBackup(passphrase: pass.isEmpty ? null : pass);
      await AuditRepo.log('manual_backup', path);
      setState(() => message = pass.isEmpty
          ? 'بک‌آپ ساخته شد: ${p.basename(path)}'
          : 'بک‌آپ رمزنگاری‌شده (AES-256) ساخته شد: ${p.basename(path)} — '
              'رمز را جایی امن نگه دارید؛ بدون آن بازیابی ناممکن است');
    } catch (e) {
      setState(() => message = 'خطا: $e');
    } finally {
      _load();
    }
  }

  /// v3.5 (فاز E) — هشدار غنی قبل از بازیابی اطلاعات قدیمی
  Future<bool> _warnOldRestore(String sourceName) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('⚠️ هشدار بازیابی اطلاعات قدیمی'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('بک‌آپ انتخابی: «$sourceName»', style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('اطلاعات این بک‌آپ قدیمی است و ممکن است:',
                  style: TextStyle(fontSize: 13)),
              const Text('• برخی فیلدهای اجباری فعلی در آن خالی یا ناقص باشد',
                  style: TextStyle(fontSize: 12.5)),
              const Text('• مثلا کد ملی یا شماره تماس مشتری‌ها را باید بعدا دستی تکمیل کنید',
                  style: TextStyle(fontSize: 12.5)),
              const SizedBox(height: 8),
              const Text('پیش از ادامه، برنامه خودش از وضعیت فعلی بک‌آپ اضطراری می‌گیرد '
                  'تا هر زمان بتوانید برگردید.', style: TextStyle(fontSize: 12.5)),
              const SizedBox(height: 8),
              const Text('بعد از بازیابی، فهرست اطلاعات ناقص نمایش داده می‌شود؛ '
                  'با کلیک روی هر سطر و تکمیل فیلدها، آن سطر از فهرست خارج می‌شود. '
                  'تا پاکسازی کامل فهرست، فقط همین بخش در دسترس است.',
                  style: TextStyle(fontSize: 12.5)),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('ادامه با احتیاط')),
          ],
        ),
      ),
    );
    return result == true;
  }

  /// v3.5 (فاز E) — پس از بازیابی: اسکن ناقص‌ها و ورود به repair-mode
  Future<void> _afterRestoreHandoff(String sourceName) async {
    final incomplete = await RepairService.scanIncomplete();
    await RepairService.setRepairMode(incomplete.isNotEmpty,
        source: sourceName);
    if (!mounted) return;
    if (incomplete.isNotEmpty) {
      Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => RepairPage()),
        (r) => false,
      );
    }
  }

  Future<void> _restore(BackupInfo b) async {
    // v3.5 (فاز E) — هشدار غنی به‌جای دو تایید ساده
    final ok = await _warnOldRestore(b.name);
    if (!ok) return;
    // R2-SEC-001 (4.0.1) — بک‌آپ رمزنگاری‌شده: رمز اجباری قبل از بازیابی
    String? pass;
    if (BackupCrypto.isEncryptedFile(b.path)) {
      pass = await _askBackupPassphrase(required: true);
      if (pass == null || pass.isEmpty) {
        setState(() => message =
            'بازیابی لغو شد — بک‌آپ رمزنگاری‌شده بدون رمز قابل بازیابی نیست');
        return;
      }
    }
    setState(() => busy = true);
    try {
      final report =
          await BackupService.restoreBackup(b.path, passphrase: pass);
      await AuditRepo.log('restore_backup', b.path);
      if (!mounted) return;
      setState(() =>
          message = 'بازیابی کامل انجام شد — گزارش در پنجره نمایش داده شد.');
      await _showReport('گزارش بازیابی — ${b.name}', report,
          remindRestart: true);
      await _afterRestoreHandoff(b.name);
    } catch (e) {
      if (mounted) setState(() => message = 'خطا: $e');
    } finally {
      _load();
    }
  }

  /// v0.14.1 — گزارش شفاف بازیابی/سلامت: رکورد هر جدول + فایل‌های اتچ
  Future<void> _showReport(String title, RestoreReport r,
      {bool remindRestart = false}) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: const TextStyle(fontSize: 15)),
        content: SizedBox(
          width: 420,
          child: ListView(shrinkWrap: true, children: [
            Row(children: [
              Icon(
                r.integrityOk ? Icons.verified : Icons.error,
                size: 20,
                color: r.integrityOk ? Colors.green : Colors.red,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(r.integrityOk
                    ? 'یکپارچگی فایل بک‌آپ: سالم (integrity_check = ok)'
                    : 'فایل بک‌آپ سالم نیست!'),
              ),
            ]),
            const SizedBox(height: 10),
            const Text('رکوردهای بازیابی‌شده به تفکیک:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            const SizedBox(height: 4),
            for (final e in r.tableCounts.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(_faTable(e.key),
                          style: const TextStyle(fontSize: 12.5)),
                      Text(toPersianDigits('${e.value}'),
                          style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold)),
                    ]),
              ),
            const SizedBox(height: 10),
            Row(children: [
              Icon(
                r.attachmentsMirrorFound
                    ? Icons.image
                    : Icons.image_not_supported,
                size: 20,
                color: r.attachmentsMirrorFound
                    ? Colors.green
                    : Colors.orange,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  r.attachmentsMirrorFound
                      ? 'عکس‌ها و اسناد اتچ‌شده: ${toPersianDigits('${r.attachmentsRestored}')} فایل بازیابی/همگام شد'
                      : 'آینه فایل‌های اتچ برای این بک‌آپ یافت نشد — عکس‌ها برگردانده نشدند',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
            ]),
            for (final w in r.warnings)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(w,
                    style: const TextStyle(
                        fontSize: 12, color: Colors.orange)),
              ),
            if (remindRestart) const SizedBox(height: 10),
            if (remindRestart)
              const Text(
                  'برای اطمینان کامل، برنامه را یک‌بار ببندید و باز کنید.',
                  style: TextStyle(fontSize: 12, color: Colors.blueGrey)),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('بستن'),
          ),
        ],
      ),
    );
  }

  static String _faTable(String t) => switch (t) {
        'customers' => 'مشتریان',
        'devices' => 'دستگاه‌ها',
        'tickets' => 'سفارشات',
        'ticket_items' => 'اقلام سفارشات',
        'invoices' => 'فاکتورها',
        'payments' => 'پرداخت‌ها',
        'parts' => 'قطعات',
        'reminders' => 'یادآوری‌ها',
        'warranties' => 'گارانتی‌ها',
        'attachments' => 'اتچمنتها (ردیف بانک)',
        'ticket_status_log' => 'تاریخچه وضعیت‌ها',
        'settings' => 'تنظیمات',
        'users' => 'کاربران',
        _ => t,
      };

  /// v0.14.1 — بررسی سلامت یک فایل بک‌آپ بدون بازیابی
  Future<void> _verify(BackupInfo b) async {
    // R2-SEC-001 (4.0.1) — بررسی سلامت فایل رمزنگاری‌شده با رمز انجام می‌شود
    String? pass;
    if (BackupCrypto.isEncryptedFile(b.path)) {
      pass = await _askBackupPassphrase(required: true);
      if (pass == null || pass.isEmpty) {
        setState(() => message =
            'بررسی لغو شد — بک‌آپ رمزنگاری‌شده بدون رمز قابل بررسی نیست');
        return;
      }
    }
    setState(() => busy = true);
    try {
      final r = await BackupService.verifyBackup(b.path, passphrase: pass);
      if (!mounted) return;
      await _showReport('بررسی سلامت — ${b.name}', r);
    } catch (e) {
      if (mounted) setState(() => message = 'خطا: $e');
    } finally {
      setState(() => busy = false);
    }
  }

  /// v0.14.1 — بازیابی از فایل دلخواه (پوشه دیگری/حافظه اکسترنال)
  Future<void> _restoreFromFile() async {
    final opened = await fs.openFile();
    if (opened == null) return;
    if (!opened.path.endsWith('.db')) {
      setState(() => message =
          'فایل انتخاب‌شده بک‌آپ بانک نیست (پسوند .db انتظار می‌رود)');
      return;
    }
    // v3.5 (فاز E) — هشدار غنی به‌جای دو تایید ساده
    final ok = await _warnOldRestore(p.basename(opened.path));
    if (!ok) return;
    // R2-SEC-001 (4.0.1) — رمز اجباری برای فایل رمزنگاری‌شده
    String? pass;
    if (BackupCrypto.isEncryptedFile(opened.path)) {
      pass = await _askBackupPassphrase(required: true);
      if (pass == null || pass.isEmpty) {
        setState(() => message =
            'بازیابی لغو شد — بک‌آپ رمزنگاری‌شده بدون رمز قابل بازیابی نیست');
        return;
      }
    }
    setState(() => busy = true);
    try {
      final report = await BackupService.restoreBackup(opened.path,
          passphrase: pass);
      await AuditRepo.log('restore_backup', opened.path);
      if (!mounted) return;
      setState(() => message = 'بازیابی کامل انجام شد');
      await _showReport(
          'گزارش بازیابی — ${p.basename(opened.path)}', report,
          remindRestart: true);
      await _afterRestoreHandoff(p.basename(opened.path));
    } catch (e) {
      if (mounted) setState(() => message = 'خطا: $e');
    } finally {
      _load();
    }
  }

  Future<void> _delete(BackupInfo b) async {
    final ok1 = await _confirm(
      'حذف بک‌آپ',
      'فایل «${b.name}» برای همیشه حذف می‌شود. ادامه؟',
    );
    if (!ok1) return;
    final ok2 = await _confirm('تایید نهایی حذف', 'مطمئن هستید؟ حذف بازگشت‌ناپذیر است.');
    if (!ok2) return;
    await BackupService.deleteBackup(b.path);
    await AuditRepo.log('delete_backup', b.path);
    _load();
  }

  Future<bool> _confirm(String title, String msg) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(msg, style: const TextStyle(fontSize: 13, height: 1.7)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('بله، انجام بده'),
          ),
        ],
      ),
    );
    return r == true;
  }

  Future<void> _pickFolder() async {
    try {
      final path = await fs.getDirectoryPath();
      if (path != null) {
        await BackupService.setBackupDir(path);
        _load();
      }
    } catch (_) {
      // پلتفرم پشتیبانی نمی‌کند — کاربر مسیر را دستی وارد می‌کند
    }
  }

  Future<void> _saveFolder() async {
    if (folderCtrl.text.trim().isEmpty) return;
    await BackupService.setBackupDir(folderCtrl.text.trim());
    await AuditRepo.log('set_backup_dir', folderCtrl.text.trim());
    _load();
    if (mounted) {
      setState(() => message = 'پوشه بک‌آپ ذخیره شد.');
    }
  }

  Future<void> _wipeAll() async {
    final ok = await showSupervisorGate(context, 'پاک‌سازی کامل دیتابیس');
    if (!ok) return;
    final ok1 = await _confirm(
      'پاک‌سازی کامل برنامه',
      'تمام مشتریان، سفارش‌ها، پرداخت‌ها، فاکتورها و تنظیمات برای همیشه حذف می‌شوند '
          'و برنامه به حالت خام برمی‌گردد.\nاین عملیات فقط با اکانت سوپروایزر انجام می‌شود.',
    );
    if (!ok1) return;
    final ok2 = await _confirm(
      'هشدار نهایی',
      'این آخرین تایید است. همه اطلاعات از بین می‌رود و بازگشتی نیست!',
    );
    if (!ok2) return;
    try {
      await BackupService.autoBackup(); // بک‌آپ اضطراری قبل از پاک‌سازی
      await BackupService.wipeAllData();
      await AuditRepo.log('wipe_database', 'پاک‌سازی کامل توسط سوپروایزر');
      if (!mounted) {
        return;
      }
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('انجام شد'),
          content: const Text('دیتابیس پاک شد و برنامه خام است.\nیک بک‌آپ اضطراری هم قبل از پاک‌سازی ذخیره شد.'),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('خب'))],
        ),
      );
      _load();
    } catch (e) {
      if (mounted) setState(() => message = 'خطا: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // v0.14.1 — کارت نمایان بازیابی: همیشه بالای صفحه در دسترس است
            Card(
              color: Colors.blue.withValues(alpha: 0.05),
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  const Icon(Icons.restore, size: 22, color: Colors.blue),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('بازیابی اطلاعات',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 13.5)),
                      const SizedBox(height: 3),
                      Text(
                          'از فهرست پایین روی «بررسی سلامت» و بعد «بازیابی» هر بک‌آپ بزنید؛ '
                          'پس از بازیابی، گزارش کامل (رکورد هر جدول + عکس‌های اتچ‌شده) نمایش داده می‌شود. '
                          'فایل بک‌آپ سالم نباشد، بازیابی متوقف می‌شود و هیچ چیزی خراب نمی‌شود.',
                          style: TextStyle(
                              fontSize: 11.5,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant)),
                    ]),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _restoreFromFile,
                    icon: const Icon(Icons.folder_open, size: 17),
                    label: const Text('بازیابی از فایل دلخواه'),
                  ),
                ]),
              ),
            ),
            // منوی آبشاری بخش‌های ماژول — قاعده ۱۱
            Row(
              children: [
                Text('مدیریت دیتابیس', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(width: 14),
                PopupMenuButton<String>(
                  initialValue: section,
                  tooltip: 'بخش‌های این ماژول',
                  onSelected: (v) {
                    setState(() => section = v);
                    _load();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'manual', child: Text('بک‌آپ دستی')),
                    PopupMenuItem(value: 'auto', child: Text('بک‌آپ اتوماتیک')),
                    PopupMenuItem(value: 'folder', child: Text('پوشه بک‌آپ')),
                    PopupMenuItem(
                        value: 'migration',
                        child: Text('مهاجرت به نسخه امضاشده جدید')),
                    PopupMenuItem(value: 'danger', child: Text('منطقه خطر')),
                  ],
                  child: Chip(
                    label: Text(_sectionLabel(section),
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    avatar: const Icon(Icons.expand_more, size: 16),
                  ),
                ),
                const Spacer(),
                if (section != 'folder' && section != 'danger' && section != 'migration')
                  FilledButton.icon(
                    onPressed: busy ? null : _backupNow,
                    icon: const Icon(Icons.backup, size: 18),
                    label: const Text('بک‌آپ جدید'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (message.isNotEmpty)
              Card(
                color: Colors.blue.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(message, style: const TextStyle(fontSize: 12.5)),
                ),
              ),
            if (busy) const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 6),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  String _sectionLabel(String s) {
    switch (s) {
      case 'auto':
        return 'بک‌آپ اتوماتیک';
      case 'folder':
        return 'پوشه بک‌آپ';
      case 'migration':
        return 'مهاجرت به نسخه جدید';
      case 'danger':
        return 'منطقه خطر';
      default:
        return 'بک‌آپ دستی';
    }
  }

  Widget _body() {
    switch (section) {
      case 'folder':
        return _folderSection();
      case 'danger':
        return _dangerSection();
      case 'migration':
        return const MigrationSection();
      default:
        return _listSection();
    }
  }

  Widget _listSection() {
    return ListView(
      children: [
        if (section == 'auto')
          Card(
            color: Colors.orange.shade50,
            child: const Padding(
              padding: EdgeInsets.all(10),
              child: Text(
                'بک‌آپ‌های اتوماتیک هنگام خروج برنامه به‌صورت بی‌صدا گرفته می‌شوند و '
                'بعد از ۳۰ روز به‌طور خودکار حذف می‌شوند تا فضای سیستم پر نشود. '
                'هر وقت خواستید می‌توانید بازیابی یا حذف کنید.',
                style: TextStyle(fontSize: 12.5, height: 1.7),
              ),
            ),
          ),
        if (backups.isEmpty && !busy)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('بک‌آپی در این بخش نیست.'),
          )
        else
          DataTablePro<BackupInfo>(
            rows: backups,
                            tableId: 'backups',
            showSums: false,
            columns: [
              ProColumn<BackupInfo>(
                label: 'نام فایل',
                display: (b) => b.name,
                width: 300,
              ),
              ProColumn<BackupInfo>(
                label: 'تاریخ',
                display: (b) => shamsiDateTime(b.createdAt),
                width: 160,
                numeric: (b) => b.createdAt.millisecondsSinceEpoch,
              ),
              ProColumn<BackupInfo>(
                label: 'حجم',
                display: (b) => '${toPersianDigits('${(b.sizeBytes / 1024).round()}')} کیلوبایت',
                width: 110,
                numeric: (b) => b.sizeBytes,
              ),
            ],
            rowAction: (b) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'بررسی سلامت فایل',
                  icon: const Icon(Icons.health_and_safety, size: 19),
                  onPressed: () => _verify(b),
                ),
                IconButton(
                  tooltip: 'بازیابی',
                  icon: const Icon(Icons.restore, size: 19),
                  onPressed: () => _restore(b),
                ),
                IconButton(
                  tooltip: 'حذف',
                  icon: Icon(Icons.delete, size: 19, color: Colors.red.shade400),
                  onPressed: () => _delete(b),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _folderSection() {
    return ListView(
      children: [
        Card(
          color: Colors.amber.shade50,
          child: const Padding(
            padding: EdgeInsets.all(10),
            child: Text(
              'پوشه پیش‌فرض بک‌آپ را خودتان مشخص کنید. '
              'توصیه مهم: این پوشه را در درایوی غیر از درایو ویندوز (مثلاً D:) قرار دهید '
              'تا اگر ویندوز خراب شد یا دوباره نصب شد، بک‌آپ‌های شما پاک نشوند.',
              style: TextStyle(fontSize: 12.5, height: 1.8),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: folderCtrl,
                decoration: const InputDecoration(
                  labelText: 'مسیر پوشه بک‌آپ',
                  hintText: 'مثال: D:/JSH_Backups',
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _pickFolder,
              icon: const Icon(Icons.folder_open, size: 18),
              label: const Text('انتخاب پوشه'),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: _saveFolder, child: const Text('ذخیره')),
          ],
        ),
      ],
    );
  }

  Widget _dangerSection() {
    return ListView(
      children: [
        Card(
          color: Colors.red.shade50,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.warning, color: Colors.red.shade700),
                    const SizedBox(width: 8),
                    const Text('منطقه خطر',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'پاک‌سازی کامل دیتابیس: همه مشتریان، سفارش‌ها، پرداخت‌ها، فاکتورها، '
                  'یادآوری‌ها و تنظیمات برای همیشه حذف می‌شوند و برنامه به حالت خام برمی‌گردد.\n'
                  'این عملیات فقط با اکانت سوپروایزر انجام می‌شود تا حتی مدیران هم نتوانند '
                  'اطلاعات فروشگاه را پاک کنند.\n'
                  'قبل از پاک‌سازی، یک بک‌آپ اضطراری به‌صورت خودکار گرفته می‌شود.',
                  style: TextStyle(fontSize: 12.5, height: 1.8),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
                      onPressed: _wipeAll,
                      icon: const Icon(Icons.delete_forever, size: 18),
                      label: const Text('پاک‌سازی کامل دیتابیس (فقط سوپروایزر)'),
                    ),
                    if (supervisor)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Chip(
                          backgroundColor: Colors.green.shade100,
                          label: const Text('حالت سوپروایزر فعال',
                              style: TextStyle(fontSize: 11.5)),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('گزارش رویدادهای امنیتی (آخرین ۵۰ مورد)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 6),
                FutureBuilder<List<Map<String, Object?>>>(
                  future: AuditRepo.recent(limit: 50),
                  builder: (_, snap) {
                    final rows = snap.data ?? [];
                    if (rows.isEmpty) {
                      return const Text('رویدادی ثبت نشده است',
                          style: TextStyle(fontSize: 12, color: Colors.blueGrey));
                    }
                    return Column(
                      children: [
                        for (final r in rows)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.security, size: 15),
                            title: Text((r['action'] ?? '') as String,
                                style: const TextStyle(fontSize: 12)),
                            subtitle: Text(
                                '${(r['detail'] ?? '') as String}\n${(r['created_at'] ?? '') as String}',
                                style: const TextStyle(fontSize: 10.5)),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
