/// ویزارد مهاجرت به نسخه امضاشده جدید — v4.2.1 فاز ۳
///
/// چرا این ویزارد لازم است؟ نسخه‌های 4.1.0 و 4.2.0 اندروید با کلید debug
/// موقتیِ Runner ساخته شده‌اند (Certificateهای متفاوت — شواهد در STATE فاز صفر).
/// نسخه 4.2.1 با کلید دائمی سازنده امضا می‌شود؛ اندروید اجازه نمی‌دهد نسخهٔ
/// جدید را روی نسخهٔ با کلید متفاوت نصب کند؛ کاربر باید مسیر مهاجرت رسمی را
/// برود: بک‌آپ رمزدار → خروج از فضای خصوصی برنامه → (سینک صف آفلاین) →
/// حذف نسخه قدیمی → نصب نسخه امضاشده → جفت‌سازی/ورود → بازیابی/سینک کامل →
/// مقایسه شمار رکوردها. این صفحه کاربر را قدم‌به‌قدم با پیام‌های فارسی ساده
/// همراهی می‌کند و «خودش» هرگز چیزی را حذف نمی‌کند.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart' as fs;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../core/services/backup_service.dart';
import '../../core/services/sync_service.dart';

/// گام‌های ویزارد مهاجرت
enum MigrationStep {
  intro, // چرا مهاجرت؟ چک‌لیست شروع
  backup, // بک‌آپ رمزدار + تأیید سلامت + عکسِ شمار رکوردها
  export, // خروج بک‌آپ از فضای خصوصی برنامه (اندروید)
  syncGate, // صف آفلاین باید خالی/تأییدشده باشد (اندروید)
  install, // راهنمای حذف نسخه قدیمی و نصب نسخه امضاشده
  compare, // مقایسه شمار رکوردها پس از نصب نسخه جدید
}

/// منطقی خالص و قابل تست ویزارد — گارد: v4_2_1_migration_wizard_test
class MigrationWizardLogic {
  /// ترتیب گام‌ها بر اساس پلتفرم — در ویندوز دیتابیس در پوشه نصب می‌ماند
  /// و ارتقا بدون حذف است؛ فقط اندروید به خروج فایل و گیت سینک نیاز دارد.
  static List<MigrationStep> stepsFor({required bool isAndroid}) {
    if (isAndroid) {
      return const [
        MigrationStep.intro,
        MigrationStep.backup,
        MigrationStep.export,
        MigrationStep.syncGate,
        MigrationStep.install,
        MigrationStep.compare,
      ];
    }
    return const [
      MigrationStep.intro,
      MigrationStep.backup,
      MigrationStep.install,
      MigrationStep.compare,
    ];
  }

  /// گیت سینک: صف آفلاین خالی = عبور آزاد؛ صف غیرخالی = تأیید صریح کاربر
  /// («همه ثبت‌های من به ویندوز رسیده است») لازم است.
  static bool syncGateOk({required int pending, required bool confirmed}) {
    if (pending <= 0) return true;
    return confirmed;
  }

  /// مقایسه شمار رکوردهای قبل/بعد — جدول → (قبل، بعد، سالم؟)
  /// سالم یعنی بعد ≥ قبل برای همه جدول‌ها (سینک/بازیابی کامل حداقل همه
  /// رکوردهای قبلی را برمی‌گرداند؛ بیشتر شدن طبیعی است).
  static Map<String, MigrationCountDiff> compareCounts(
      Map<String, int> before, Map<String, int> after) {
    final out = <String, MigrationCountDiff>{};
    for (final e in before.entries) {
      final b = e.value;
      final a = after[e.key] ?? 0;
      out[e.key] = MigrationCountDiff(
          table: e.key, before: b, after: a, ok: a >= b);
    }
    // جدول‌های تازه‌رسیده‌ای که در عکس قبل نبودند
    for (final e in after.entries) {
      if (!before.containsKey(e.key)) {
        out[e.key] = MigrationCountDiff(
            table: e.key, before: 0, after: e.value, ok: true);
      }
    }
    return out;
  }

  static bool allOk(Map<String, MigrationCountDiff> diffs) =>
      diffs.values.every((d) => d.ok);
}

class MigrationCountDiff {
  final String table;
  final int before;
  final int after;
  final bool ok;
  const MigrationCountDiff(
      {required this.table,
      required this.before,
      required this.after,
      required this.ok});
}

class MigrationSection extends StatefulWidget {
  const MigrationSection({super.key});

  @override
  State<MigrationSection> createState() => _MigrationSectionState();
}

class _MigrationSectionState extends State<MigrationSection> {
  final List<MigrationStep> _steps = MigrationWizardLogic.stepsFor(
      isAndroid: Platform.isAndroid || !Platform.isWindows);

  int _cursor = 0;
  bool busy = false;
  String message = '';

  // خروجی گام‌ها
  String? _backupPath;
  Map<String, int> _beforeCounts = {};
  bool _backupIntegrityOk = false;
  String _exportedTo = '';
  int _pending = -1;
  bool _syncConfirmed = false;
  DateTime? _lastSync;

  bool get _isAndroid => Platform.isAndroid || !Platform.isWindows;

  Future<void> _runBackup() async {
    final pass = await _askPassphrase();
    if (pass == null) return;
    setState(() => busy = true);
    try {
      final path = await BackupService.manualBackup(passphrase: pass);
      final report = await BackupService.verifyBackup(path, passphrase: pass);
      if (!report.integrityOk) {
        setState(() {
          busy = false;
          message =
              'بک‌آپ ساخته شد اما بررسی سلامت موفق نبود — دوباره تلاش کنید '
              'یا با پشتیبانی تماس بگیرید. (${report.warnings.join(' • ')})';
        });
        return;
      }
      setState(() {
        _backupPath = path;
        _beforeCounts = Map<String, int>.from(report.tableCounts);
        _backupIntegrityOk = report.integrityOk;
        busy = false;
        message =
            'بک‌آپ رمزدار سالم ساخته شد (${_beforeCounts.length} جدول شمارش شد). '
            'رمز بک‌آپ را جایی امن یادداشت کنید — بدون آن بازیابی ممکن نیست.';
      });
    } catch (e) {
      setState(() {
        busy = false;
        message = 'ساخت بک‌آپ ناموفق بود: $e';
      });
    }
  }

  Future<String?> _askPassphrase() {
    final c1 = TextEditingController();
    final c2 = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('رمز بک‌آپ مهاجرت'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'یک رمز قوی وارد کنید. این رمز برای بازیابی اطلاعات روی '
              'نسخه جدید لازم است — اگر فراموش شود، بازیابی ناممکن است.',
              style: TextStyle(fontSize: 12.5, height: 1.7),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: c1,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'رمز عبور'),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: c2,
              obscureText: true,
              decoration:
                  const InputDecoration(labelText: 'تکرار رمز عبور'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
          FilledButton(
            onPressed: () {
              if (c1.text.isEmpty || c1.text.length < 4) {
                ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                    content: Text('رمز حداقل ۴ نویسه باشد')));
                return;
              }
              if (c1.text != c2.text) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('دو رمز یکسان نیست')));
                return;
              }
              Navigator.pop(ctx, c1.text);
            },
            child: const Text('تأیید و ساخت بک‌آپ'),
          ),
        ],
      ),
    );
  }

  Future<void> _exportBackup() async {
    if (_backupPath == null) return;
    try {
      final name = p.basename(_backupPath!);
      final loc = await fs.getSaveLocation(
          suggestedName: name,
          acceptedTypeGroups: [
            fs.XTypeGroup(label: 'نسخه پشتیبان JSH', extensions: [
              'jshenc',
              'db',
              'bak',
            ])
          ]);
      if (loc == null) return;
      await File(_backupPath!).copy(loc.path);
      setState(() {
        _exportedTo = loc.path;
        message =
            'بک‌آپ در مسیر انتخابی شما ذخیره شد. این فایل با حذف برنامه از بین '
            'نمی‌رود و روی نسخه جدید قابل بازیابی است.';
      });
    } catch (e) {
      setState(() => message = 'خروج بک‌آپ ناموفق بود: $e');
    }
  }

  Future<void> _checkPending() async {
    setState(() => busy = true);
    try {
      final n = await SyncService.pendingCount();
      final st = SyncService.status.value;
      setState(() {
        _pending = n;
        _lastSync = st.lastSync;
        busy = false;
        message = n == 0
            ? 'صف آفلاین خالی است — همه ثبت‌های این گوشی به ویندوز رسیده است.'
            : 'هشدار: $n ثبت ارسال‌نشده به ویندوز در این گوشی مانده است. '
                'قبل از حذف برنامه حتماً به ویندوز وصل و سینک کنید!';
      });
    } catch (e) {
      setState(() {
        busy = false;
        message = 'بررسی صف سینک ناموفق بود: $e';
      });
    }
  }

  void _next() => setState(() {
        if (_cursor < _steps.length - 1) _cursor++;
      });

  bool _canLeave(MigrationStep s) {
    switch (s) {
      case MigrationStep.intro:
        return true;
      case MigrationStep.backup:
        return _backupIntegrityOk;
      case MigrationStep.export:
        return _exportedTo.isNotEmpty;
      case MigrationStep.syncGate:
        return MigrationWizardLogic.syncGateOk(
            pending: _pending, confirmed: _syncConfirmed);
      case MigrationStep.install:
        return true;
      case MigrationStep.compare:
        return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final step = _steps[_cursor];
    return ListView(
      children: [
        Card(
          color: Colors.amber.shade50,
          child: const Padding(
            padding: EdgeInsets.all(10),
            child: Text(
              'مهاجرت به نسخه امضاشده جدید (۴.۲.۱ به بعد):\n'
              'نسخه‌های قبلی اندروید (۴.۱.۰ و ۴.۲.۰) با کلید موقتی ساخته شده بودند و '
              'نصب نسخه جدید روی آن‌ها از طرف اندروید ممنوع است. با این راهنما، '
              'اطلاعات شما با خیال راحت به نسخه جدید منتقل می‌شود. این صفحه هیچ '
              'چیزی را حذف نمی‌کند؛ حذف نسخه قدیمی همیشه با تأیید خودتان است.',
              style: TextStyle(fontSize: 12.5, height: 1.9),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < _steps.length; i++)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ChoiceChip(
                  label: Text('${i + 1}'),
                  selected: i == _cursor,
                  onSelected: _canLeave(_steps[i]) || i <= _cursor
                      ? (_) => setState(() => _cursor = i)
                      : null,
                ),
              ),
            const Spacer(),
            if (message.isNotEmpty)
              Flexible(
                child: Text(
                  message,
                  style: TextStyle(
                      fontSize: 12,
                      color: _hasErrorInMessage()
                          ? Colors.red.shade700
                          : cs.primary),
                ),
              ),
          ],
        ),
        if (busy) const LinearProgressIndicator(minHeight: 2),
        const SizedBox(height: 10),
        _cardFor(step),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            FilledButton.icon(
              onPressed: _cursor > 0
                  ? () => setState(() => _cursor--)
                  : null,
              icon: const Icon(Icons.arrow_forward, size: 18),
              label: const Text('گام قبل'),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed:
                  _cursor < _steps.length - 1 && _canLeave(step) && !busy
                      ? _next
                      : null,
              icon: const Icon(Icons.arrow_back, size: 18),
              label: const Text('گام بعد'),
            ),
          ],
        ),
      ],
    );
  }

  bool _hasErrorInMessage() =>
      message.contains('ناموفق') || message.contains('هشدار');

  Widget _cardFor(MigrationStep s) {
    switch (s) {
      case MigrationStep.intro:
        return _stepCard(
          'گام ۱ — پیش از شروع',
          [
            'اگر تا حالا بک‌آپ ندارید، آرام باشید؛ همین صفحه قدم‌به‌قدم همراهتان است.',
            'برنامه ویندوزی شما مرجع اصلی اطلاعات است؛ همه مشتری‌ها، سفارش‌ها، '
                'فاکتورها و تنظیمات روی آن باقی می‌ماند.',
            'روی این گوشی هر چیزی ثبت کرده‌اید که هنوز به ویندوز سینک نشده، '
                'باید اول سینک شود (گام مربوطه همین را چک می‌کند).',
            'رمز بک‌آپی که می‌سازید را جایی امن نگه دارید — بدون آن بازیابی نمی‌شود.',
          ],
        );
      case MigrationStep.backup:
        return _stepCard(
          'گام ۲ — بک‌آپ رمزدار و بررسی سلامت',
          [
            'یک نسخه پشتیبان رمزدار (AES-256) از اطلاعات همین گوشی ساخته می‌شود '
                'و بلافاصله سلامتش بررسی و شمار رکوردهای هر جدول ثبت می‌شود.',
            'این بک‌آپ روی نسخه جدید هم قابل بازیابی است.',
          ],
          extra: Column(
            children: [
              const SizedBox(height: 6),
              FilledButton.icon(
                onPressed: busy ? null : _runBackup,
                icon: const Icon(Icons.enhanced_encryption, size: 18),
                label: Text(_backupIntegrityOk
                    ? 'بک‌آپ سالم ساخته شد — ساخت مجدد'
                    : 'ساخت بک‌آپ رمزدار'),
              ),
              if (_backupPath != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '$_backupPath\n'
                    '${_beforeCounts.length} جدول — '
                    'مجموع رکوردها: ${_beforeCounts.values.fold<int>(0, (a, b) => a + b)}',
                    style: const TextStyle(fontSize: 11.5, height: 1.7),
                  ),
                ),
              if (_beforeCounts.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final e in _beforeCounts.entries)
                        if (e.value > 0)
                          Chip(
                            label: Text('${e.key}: ${e.value}',
                                style: const TextStyle(fontSize: 10.5)),
                            visualDensity: VisualDensity.compact,
                          ),
                    ],
                  ),
                ),
            ],
          ),
        );
      case MigrationStep.export:
        return _stepCard(
          'گام ۳ — خروج بک‌آپ از حافظه خصوصی برنامه',
          [
            'با حذف برنامه اندروید، هر چیزی داخل حافظه خصوصی خودش پاک می‌شود. '
                'بک‌آپ را در پوشه‌ای مثل Downloads یا کارت حافظه ذخیره کنید تا '
                'بعد از نصب نسخه جدید قابل بازیابی باشد.',
            'روی ویندوز این کار لازم نیست — بک‌آپ‌ها از قبل در پوشه «اسناد» '
                'خارج از پوشه برنامه ذخیره می‌شوند.',
          ],
          extra: Column(
            children: [
              const SizedBox(height: 6),
              FilledButton.icon(
                onPressed: _backupPath == null ? null : _exportBackup,
                icon: const Icon(Icons.save_alt, size: 18),
                label: const Text('ذخیره بک‌آپ در پوشه انتخابی من'),
              ),
              if (_exportedTo.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('ذخیره شد: $_exportedTo',
                      style: const TextStyle(fontSize: 11.5)),
                ),
            ],
          ),
        );
      case MigrationStep.syncGate:
        return _stepCard(
          'گام ۴ — صف آفلاین باید خالی باشد',
          [
            'هر ثبتِ این گوشی که هنوز به ویندوز نرسیده، با حذف برنامه از بین '
                'می‌رود. دکمه بررسی را بزنید؛ اگر چیزی مانده بود، به وای‌فای '
                'همان ویندوز وصل شوید، برنامه را سینک کنید و دوباره بررسی کنید.',
          ],
          extra: Column(
            children: [
              const SizedBox(height: 6),
              FilledButton.icon(
                onPressed: busy ? null : _checkPending,
                icon: const Icon(Icons.sync, size: 18),
                label: const Text('بررسی صف ارسال‌نشده'),
              ),
              if (_pending > 0)
                CheckboxListTile(
                  value: _syncConfirmed,
                  onChanged: (v) =>
                      setState(() => _syncConfirmed = v ?? false),
                  title: const Text(
                    'می‌دانم ثبت‌های ارسال‌نشده روی گوشی دارم و با از بین '
                    'رفتن آن‌ها موافقم (توصیه: اول سینک کنید)',
                    style: TextStyle(fontSize: 12.5),
                  ),
                ),
              if (_lastSync != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'آخرین سینک موفق: $_lastSync',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
            ],
          ),
        );
      case MigrationStep.install:
        return _stepCard(
          _isAndroid ? 'گام ۵ — نصب نسخه امضاشده جدید' : 'گام ۳ — نصب نسخه جدید',
          [
            if (_isAndroid) ...[
              '۱. فایل APK نسخه جدید (jsh-android.apk) را از صفحه Releases '
                  'گیت‌هاب برنامه دانلود کنید.',
              '۲. نسخه قدیمی برنامه را حذف کنید (تنظیمات ← برنامه‌ها ← JSH). '
                  'حذف برنامه دیتابیس ویندوز را دست نمی‌زند.',
              '۳. فایل APK جدید را نصب کنید (مجوز نصب از منابع ناشناس).',
              '۴. نکته مهم: با تغییر کلید امضا، شناسه دستگاه شما عوض می‌شود و '
                  'برنامه کد فعال‌سازی تازه می‌خواهد — از سازنده (۰۹۱۳۰۳۵۶۲۵۰) '
                  'کد جدید بگیرید.',
              '۵. برنامه جدید را باز کنید، فعال‌سازی کنید و با همان نام کاربری '
                  'و رمز ویندوز وارد شوید، سپس با ویندوز جفت‌سازی (Pairing) کنید '
                  'تا همه اطلاعات از ویندوز روی گوشی بیاید.',
            ] else ...[
              '۱. نصب‌کننده جدید (jsh-dashboard-setup-*.exe) را از صفحه Releases '
                  'دانلود کنید.',
              '۲. آن را روی همین پوشه نصب فعلی اجرا کنید — نصب‌کننده دیتابیس و '
                  'بک‌آپ‌ها را نگه می‌دارد و فقط برنامه به‌روز می‌شود.',
              '۳. پس از نصب، برنامه را باز کنید و ورود انجام دهید.',
            ],
          ],
        );
      case MigrationStep.compare:
        return _stepCard(
          _isAndroid ? 'گام ۶ — مقایسه و تأیید نهایی' : 'گام ۴ — مقایسه و تأیید نهایی',
          [
            'پس از ورود در نسخه جدید (اندروید: پس از جفت‌سازی و سینک کامل؛ '
                'ویندوز: پس از باز شدن برنامه)، شمار رکوردها را با عکس زیر '
                'مقایسه کنید — همه جدول‌ها باید حداقل همان تعداد قبل را داشته '
                'باشند.',
            'اندروید: اگر پس از سینک چیزی کم بود، بک‌آپی که در گام قبل خارج '
                'کردید را از «مدیریت پایگاه داده ← بازیابی از فایل دلخواه» '
                'بازیابی کنید و نتیجه شمارش را با همین عکس بسنجید.',
          ],
          extra: _beforeCounts.isEmpty
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: DataTable(
                    columnSpacing: 18,
                    headingTextStyle: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 12),
                    dataTextStyle: const TextStyle(fontSize: 11.5),
                    columns: const [
                      DataColumn(label: Text('جدول')),
                      DataColumn(label: Text('رکورد قبل از مهاجرت'), numeric: true),
                    ],
                    rows: [
                      for (final e in _beforeCounts.entries)
                        if (e.value > 0)
                          DataRow(cells: [
                            DataCell(Text(e.key)),
                            DataCell(Text('${e.value}')),
                          ]),
                    ],
                  ),
                ),
        );
    }
  }

  Widget _stepCard(String title, List<String> lines, {Widget? extra}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: const TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 8),
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 7, left: 2, right: 2),
                      child: Icon(Icons.check_circle_outline,
                          size: 13, color: Colors.teal),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                        child:
                            Text(l, style: const TextStyle(fontSize: 12.5, height: 1.8))),
                  ],
                ),
              ),
            if (extra != null) extra,
          ],
        ),
      ),
    );
  }
}
