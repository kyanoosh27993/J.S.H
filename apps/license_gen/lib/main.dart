/// برنامه جانبی تولید کد فعال‌سازی J.S.H — فقط روی رایانه سازنده اجرا می‌شود
/// بند ۲ درخواست صاحب پروژه:
///   • با دادن شناسه دستگاه، کد فعال‌سازی می‌سازد (تاریخ اعتبار + سقف نصب توسط سازنده)
///   • گزارش همه کدهای صادرشده در بانک محلی: کد، خریدار، تاریخ صدور، اعتبار، نصب‌های گزارش‌شده
///   • خروجی CSV برای آرشیو
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shamsi_date/shamsi_date.dart' as j;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:activation_core/activation_core.dart';
import 'package:license_v2_core/license_v2_core.dart' as l2;

void main() {
  runApp(const GenApp());
}

class GenApp extends StatelessWidget {
  const GenApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'مولد کد فعال‌سازی J.S.H',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF2563EB), useMaterial3: true),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: HomePage(),
      ),
    );
  }
}

/// لایه بانک گزارش کدها
class CodeDb {
  static Database? _db;

  static Future<Database> instance() async {
    if (_db != null) return _db!;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await getApplicationSupportDirectory();
    final db = await databaseFactory.openDatabase(
      p.join(dir.path, 'jsh_license_gen.db'),
      options: OpenDatabaseOptions(version: 1),
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS activation_codes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        device_short TEXT DEFAULT '',
        buyer TEXT DEFAULT '',
        expiry TEXT NOT NULL,
        max_reinstalls INTEGER DEFAULT 0,
        note TEXT DEFAULT '',
        installs_reported INTEGER DEFAULT 0,
        created_at TEXT NOT NULL
      );
    ''');
    _db = db;
    return db;
  }

  static Future<void> insertCode(Map<String, Object?> row) async {
    final db = await instance();
    await db.insert('activation_codes', row);
  }

  /// نسخه ۳ — فاز ۱ (بند ۱ گزارش کاربر): کد فعال‌سازی تابعی از دستگاه+تاریخ است
  /// و تولید دوباره با همان ورودی همان کد را میسازد؛ در این حالت خطای UNIQUE
  /// نباید به کاربر نمایش داده شود — کد موجود معتبر است و فقط گزارش میشود.
  /// خروجی: شناسه رکورد — اگر کد قبلاً موجود باشد همان رکورد قدیمی برگردانده
  /// میشود و یادداشت/خریدار خالی‌تر (جدیدتر) بهروزرسانی میشوند.
  static Future<(int, bool)> insertCodeIdempotent(Map<String, Object?> row) async {
    final db = await instance();
    final code = row['code'] as String;
    final existing = await db.query('activation_codes',
        where: 'code = ?', whereArgs: [code], limit: 1);
    if (existing.isNotEmpty) {
      final id = existing.first['id'] as int;
      // تکمیل اطلاعات خالی با ورودی جدید — هیچ داده‌ای از بین نمیرود
      final cur = existing.first;
      final merged = <String, Object?>{
        'buyer': (cur['buyer'] as String).isEmpty
            ? (row['buyer'] ?? '')
            : cur['buyer'],
        'note': (cur['note'] as String).isEmpty
            ? (row['note'] ?? '')
            : cur['note'],
      };
      await db.update('activation_codes', merged,
          where: 'id = ?', whereArgs: [id]);
      return (id, true);
    }
    final id = await db.insert('activation_codes', row);
    return (id, false);
  }

  static Future<List<Map<String, Object?>>> all() async {
    final db = await instance();
    return db.query('activation_codes', orderBy: 'id DESC');
  }

  static Future<void> bumpInstalls(int id, int delta) async {
    final db = await instance();
    await db.rawUpdate(
        'UPDATE activation_codes SET installs_reported = installs_reported + ? WHERE id = ?',
        [delta, id]);
  }

  static Future<String> exportCsv(String dirPath) async {
    final rows = await all();
    final sb = StringBuffer()
      ..writeln('code,buyer,expiry,max_reinstalls,installs_reported,created_at,note');
    for (final r in rows) {
      String esc(Object? v) =>
          '"${(v ?? '').toString().replaceAll('"', '""')}"';
      sb.writeln([
        esc(r['code']),
        esc(r['buyer']),
        esc(r['expiry']),
        esc(r['max_reinstalls']),
        esc(r['installs_reported']),
        esc(r['created_at']),
        esc(r['note']),
      ].join(','));
    }
    final f = File(p.join(dirPath,
        'jsh_activation_codes_${DateTime.now().millisecondsSinceEpoch}.csv'));
    await f.writeAsString(sb.toString());
    return f.path;
  }

  // ═══ لایسنس نسخه ۲ (Ed25519) — فاز ۲ Commercial 3.0 ═══
  static Future<List<Map<String, Object?>>> allV2() async {
    final db = await instance();
    await db.execute('''
      CREATE TABLE IF NOT EXISTS license_v2_issued (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        token TEXT NOT NULL,
        license_id TEXT NOT NULL,
        customer TEXT DEFAULT '',
        fingerprint TEXT DEFAULT '',
        edition TEXT DEFAULT '',
        platform TEXT DEFAULT '',
        max_devices INTEGER DEFAULT 1,
        expiry TEXT NOT NULL,
        created_at TEXT NOT NULL,
        kind TEXT DEFAULT 'issue'
      );
    ''');
    return db.query('license_v2_issued', orderBy: 'id DESC');
  }

  static Future<void> insertV2(Map<String, Object?> row) async {
    final db = await instance();
    await db.execute('''
      CREATE TABLE IF NOT EXISTS license_v2_issued (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        token TEXT NOT NULL,
        license_id TEXT NOT NULL,
        customer TEXT DEFAULT '',
        fingerprint TEXT DEFAULT '',
        edition TEXT DEFAULT '',
        platform TEXT DEFAULT '',
        max_devices INTEGER DEFAULT 1,
        expiry TEXT NOT NULL,
        created_at TEXT NOT NULL,
        kind TEXT DEFAULT 'issue'
      );
    ''');
    await db.insert('license_v2_issued', row);
  }
}

String toFa(String s) {
  const en = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
  const fa = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
  for (var i = 0; i < 10; i++) {
    s = s.replaceAll(en[i], fa[i]);
  }
  return s;
}

String shamsi(DateTime dt) {
  final d = j.Jalali.fromDateTime(dt);
  return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
}

/// پارس «۱۴۰۵/۰۹/۰۴» به میلادی
DateTime? parseShamsi(String input) {
  var s = input.trim();
  const fa = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
  const en = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
  for (var i = 0; i < 10; i++) {
    s = s.replaceAll(fa[i], en[i]);
  }
  s = s.replaceAll(RegExp(r'[-٫]'), '/');
  final parts = s.split('/');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0].trim());
  final m = int.tryParse(parts[1].trim());
  final d = int.tryParse(parts[2].trim());
  if (y == null || m == null || d == null) return null;
  try {
    return j.Jalali(y, m, d).toDateTime();
  } catch (_) {
    return null;
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 4, vsync: this);

  final deviceIdCtrl = TextEditingController();
  final buyerCtrl = TextEditingController();
  final expiryCtrl = TextEditingController(text: '');
  final reinstallsCtrl = TextEditingController(text: '0');
  final noteCtrl = TextEditingController();

  // لایسنس نسخه ۲ (Ed25519) — فاز ۲ Commercial 3.0
  final v2SeedCtrl = TextEditingController(); // seed خصوصی — فقط سازنده
  final v2CustomerCtrl = TextEditingController();
  final v2FpCtrl = TextEditingController();
  final v2ExpiryCtrl = TextEditingController(text: '');
  final v2MaxDevCtrl = TextEditingController(text: '3');
  String v2Edition = 'professional';
  String? v2Token;
  String? v2Error;
  String? v2Platform = 'both';
  List<Map<String, Object?>> v2Rows = [];

  String? lastCode;
  String? lastError;
  String? _dupNote;
  List<Map<String, Object?>> rows = [];

  @override
  void initState() {
    super.initState();
    _reload();
    _reloadV2();
  }

  Future<void> _reload() async {
    final r = await CodeDb.all();
    if (mounted) setState(() => rows = r);
  }

  /// اعتبار سریع شناسه دستگاه: ۳۲ کاراکتر هگز (با یا بدون خط تیره)
  String? _validateDeviceId(String raw) {
    final s = raw.replaceAll('-', '').trim().toLowerCase();
    if (s.length != 32) {
      return 'شناسه دستگاه باید ۳۲ کاراکتر باشد (همان که برنامه در صفحه فعال‌سازی نشان می‌دهد).';
    }
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(s)) {
      return 'شناسه دستگاه فقط باید رقم و حروف انگلیسی (hex) باشد.';
    }
    return null;
  }

  Future<void> _generate() async {
    setState(() {
      lastCode = null;
      lastError = null;
    });
    final devErr = _validateDeviceId(deviceIdCtrl.text);
    if (devErr != null) {
      setState(() => lastError = devErr);
      return;
    }
    final expiry = parseShamsi(expiryCtrl.text);
    if (expiry == null) {
      setState(() => lastError = 'تاریخ اعتبار را به شمسی وارد کنید؛ مثال: ۱۴۰۶/۰۹/۰۴');
      return;
    }
    final buyer = buyerCtrl.text.trim();
    if (buyer.isEmpty) {
      setState(() => lastError = 'نام خریدار را وارد کنید (برای گزارش کدها).');
      return;
    }
    final maxRe = int.tryParse(reinstallsCtrl.text.trim()) ?? 0;
    final device =
        deviceIdCtrl.text.replaceAll('-', '').trim().toLowerCase();
    final code = ActivationCodec.generate(
      expiry: DateTime.utc(expiry.year, expiry.month, expiry.day, 12),
      deviceId: device,
      maxReinstalls: maxRe.clamp(0, 255),
    );
    // v0.12.5 — خطای پایگاه‌داده (مثلاً روی اندروید) دیگر خاموش نیست
    // نسخه ۳ — فاز ۱: ثبت idempotent — تولید دوباره همان کد دیگر خطای UNIQUE نمی‌دهد
    try {
      final (_, duplicate) = await CodeDb.insertCodeIdempotent({
        'code': code,
        'device_short': ActivationCodec.shortDeviceId(device),
        'buyer': buyer,
        'expiry': shamsi(expiry),
        'max_reinstalls': maxRe.clamp(0, 255),
        'note': noteCtrl.text.trim(),
        'installs_reported': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      setState(() {
        lastCode = code;
        lastError = null;
        _dupNote = duplicate
            ? 'این کد قبلاً برای همین دستگاه و همین تاریخ اعتبار ساخته شده و همچنان معتبر است — همان را برای خریدار بفرستید.'
            : null;
      });
    } catch (e) {
      setState(() {
        lastCode = code;
        lastError =
            'ذخیره کد در پایگاه‌داده ناموفق بود اما کد ساخته شد و در کادر سبز قابل استفاده است:\n\nخطا: $e';
      });
      return;
    }
    _tabs.index = 0;
    await _reload();
  }

  void _quickExpiry(int months) {
    final now = DateTime.now();
    final target = DateTime(now.year, now.month + months, now.day);
    final jd = j.Jalali.fromDateTime(target);
    setState(() => expiryCtrl.text =
        '${jd.year}/${jd.month.toString().padLeft(2, '0')}/${jd.day.toString().padLeft(2, '0')}');
  }

  Future<void> _exportCsv() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final path = await CodeDb.exportCsv(docs.path);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('خروجی CSV ذخیره شد:\n$path')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('خطا در خروجی: $e')));
      }
    }
  }

  // ═══ لایسنس نسخه ۲ — صدور/تمدید با امضای Ed25519 ═══
  Future<void> _reloadV2() async {
    try {
      final r = await CodeDb.allV2();
      if (mounted) setState(() => v2Rows = r);
    } catch (_) {}
  }

  Future<void> _issueV2() async {
    setState(() {
      v2Token = null;
      v2Error = null;
    });
    final seed = v2SeedCtrl.text.trim().toLowerCase();
    if (seed.length != 64 || !RegExp(r'^[0-9a-f]{64}$').hasMatch(seed)) {
      setState(() =>
          v2Error = 'کلید خصوصی (seed) باید ۶۴ کاراکتر hex باشد — از فایل کلید مخصوص شما');
      return;
    }
    final customer = v2CustomerCtrl.text.trim();
    if (customer.isEmpty) {
      setState(() => v2Error = 'شناسه/نام مشتری را وارد کنید');
      return;
    }
    final fp = v2FpCtrl.text.trim().isEmpty
        ? 'ANY-DEVICE' // لایسنس سیار — قید دستگاه در فعال‌سازی سمت مشتری چک می‌شود
        : v2FpCtrl.text.trim();
    final expiry = parseShamsi(v2ExpiryCtrl.text);
    if (expiry == null) {
      setState(() => v2Error = 'تاریخ پایان اعتبار را شمسی وارد کنید؛ مثال: ۱۴۰۶/۰۹/۰۴');
      return;
    }
    final maxDev = int.tryParse(v2MaxDevCtrl.text.trim()) ?? 1;
    try {
      final kp = await l2.LicenseV2Signer.keyPairFromSeed(
          List.generate(32, (i) =>
              int.parse(seed.substring(i * 2, i * 2 + 2), radix: 16)));
      final seq = v2Rows.length + 1;
      final payload = l2.LicenseV2Payload(
        licenseId:
            'JSH-L-2-${DateTime.now().year}-$seq',
        customerId: customer,
        productId: 'JSH',
        deviceFingerprint: fp,
        platform: v2Platform ?? 'both',
        edition: v2Edition,
        features: List.from(l2.kEditionFeatures[v2Edition] ?? const []),
        issuedAt: DateTime.now().toUtc(),
        expiry: DateTime.utc(expiry.year, expiry.month, expiry.day, 23, 59, 59),
        maxDevices: maxDev.clamp(1, 50),
      );
      final token = await l2.LicenseV2Signer.signToken(payload, kp);
      await CodeDb.insertV2({
        'token': token,
        'license_id': payload.licenseId,
        'customer': customer,
        'fingerprint': fp,
        'edition': v2Edition,
        'platform': payload.platform,
        'max_devices': payload.maxDevices,
        'expiry': shamsi(expiry),
        'created_at': DateTime.now().toIso8601String(),
        'kind': 'issue',
      });
      setState(() => v2Token = token);
      await _reloadV2();
    } catch (e) {
      setState(() => v2Error = 'خطا در صدور: $e');
    }
  }

  Future<void> _saveV2TokenFile() async {
    if (v2Token == null) return;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final f = File(p.join(docs.path,
          'jsh_license_${DateTime.now().millisecondsSinceEpoch}.txt'));
      await f.writeAsString(v2Token!);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('فایل لایسنس ذخیره شد:\n${f.path}')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('خطا: $e')));
      }
    }
  }

  Widget _v2Tab() {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Text('صدور لایسنس امضاشده نسخه ۲ — Ed25519 (کاملاً آفلاین)',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text('کلید خصوصی فقط همین‌جا استفاده می‌شود و هرگز در هیچ فایل لایسنس یا مخزنی نیست.',
            style: TextStyle(fontSize: 11.5, color: Colors.blueGrey.shade600)),
        const SizedBox(height: 10),
        _field(v2SeedCtrl, 'کلید خصوصی (seed — ۶۴ کاراکتر hex از فایل کلید شما)'),
        _field(v2CustomerCtrl, 'مشتری', hint: 'مثال: CUST-RAFSANJAN-07 یا موبایل رضایی'),
        _field(v2FpCtrl, 'اثر انگشت دستگاه (اختیاری — خالی = لایسنس سیار)',
            hint: 'کپی از صفحه فعال‌سازی برنامه مشتری'),
        _field(v2ExpiryCtrl, 'پایان اعتبار (شمسی)', hint: '۱۴۰۶/۰۹/۰۴'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final m in [1, 3, 6, 12, 24])
              OutlinedButton(
                  onPressed: () {
                    final now = DateTime.now();
                    final target = DateTime(now.year, now.month + m, now.day);
                    final jd = j.Jalali.fromDateTime(target);
                    setState(() => v2ExpiryCtrl.text =
                        '${jd.year}/${jd.month.toString().padLeft(2, '0')}/${jd.day.toString().padLeft(2, '0')}');
                  },
                  child: Text(toFa(m >= 12 ? '${m ~/ 12} سال' : '$m ماه'))),
          ],
        ),
        const SizedBox(height: 10),
        Row(children: [
          const Text('نسخه محصول:'),
          const SizedBox(width: 10),
          DropdownButton<String>(
            value: v2Edition,
            items: [
              for (final e in l2.kLicenseV2Editions)
                DropdownMenuItem(value: e, child: Text(e)),
            ],
            onChanged: (v) => setState(() => v2Edition = v ?? v2Edition),
          ),
          const SizedBox(width: 20),
          const Text('پلتفرم:'),
          const SizedBox(width: 10),
          DropdownButton<String>(
            value: v2Platform,
            items: const [
              DropdownMenuItem(value: 'both', child: Text('هر دو')),
              DropdownMenuItem(value: 'windows', child: Text('ویندوز')),
              DropdownMenuItem(value: 'android', child: Text('اندروید')),
            ],
            onChanged: (v) => setState(() => v2Platform = v),
          ),
        ]),
        _field(v2MaxDevCtrl, 'حداکثر تعداد دستگاه'),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _issueV2,
          icon: const Icon(Icons.enhanced_encryption),
          label: const Text('صدور لایسنس نسخه ۲'),
        ),
        if (v2Error != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(8)),
            child: Text(v2Error!, style: const TextStyle(fontSize: 13)),
          ),
        ],
        if (v2Token != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.green.shade50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.green.shade200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('لایسنس ساخته شد و در تاریخچه ثبت شد:',
                    style: TextStyle(fontSize: 12.5)),
                const SizedBox(height: 8),
                SelectableText(v2Token!,
                    style: const TextStyle(fontSize: 11)),
                const SizedBox(height: 10),
                Row(children: [
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: v2Token!));
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('توکن کپی شد')));
                      }
                    },
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('کپی'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _saveV2TokenFile,
                    icon: const Icon(Icons.save, size: 18),
                    label: const Text('ذخیره فایل لایسنس'),
                  ),
                ]),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),
        Text('تاریخچه لایسنس‌های نسخه ۲ (${toFa('${v2Rows.length}')})',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        for (final r in v2Rows.take(20))
          Card(
            child: ListTile(
              dense: true,
              title: Text('${r['license_id']} — ${r['customer']}'),
              subtitle: Text(
                  'نسخه: ${r['edition']} — انقضا: ${toFa('${r['expiry']}')} — دستگاه‌ها: ${toFa('${r['max_devices']}')}'),
              trailing: IconButton(
                icon: const Icon(Icons.copy, size: 18),
                onPressed: () async {
                  await Clipboard.setData(
                      ClipboardData(text: '${r['token']}'));
                },
              ),
            ),
          ),
      ],
    );
  }

  @override
  void dispose() {
    _tabs.dispose();
    deviceIdCtrl.dispose();
    buyerCtrl.dispose();
    expiryCtrl.dispose();
    reinstallsCtrl.dispose();
    noteCtrl.dispose();
    v2SeedCtrl.dispose();
    v2CustomerCtrl.dispose();
    v2FpCtrl.dispose();
    v2ExpiryCtrl.dispose();
    v2MaxDevCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مولد کد فعال‌سازی J.S.H — فقط سازنده'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'تولید کد'),
            Tab(text: 'لایسنس نسخه ۲'),
            Tab(text: 'تاریخچه کدها'),
            Tab(text: 'راهنما'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _generateTab(),
          _v2Tab(),
          _historyTab(),
          _helpTab(),
        ],
      ),
    );
  }

  Widget _field(TextEditingController c, String label, {String? hint, int maxLines = 1}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: c,
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  Widget _generateTab() {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        _field(deviceIdCtrl, 'شناسه دستگاه (۳۲ کاراکتر — کپی‌شده از صفحه فعال‌سازی برنامه)',
            hint: 'مثال: 8f3b1c2d-4e5f-6a7b-8c9d-0e1f2a3b4c5d (بدون خط تیره هم قابل استفاده است)'),
        _field(buyerCtrl, 'نام خریدار', hint: 'مثال: موبایل رضایی'),
        _field(expiryCtrl, 'تاریخ پایان اعتبار (شمسی)', hint: '۱۴۰۶/۰۹/۰۴'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final m in [1, 3, 6, 12, 24])
              OutlinedButton(
                  onPressed: () => _quickExpiry(m),
                  child: Text(toFa(m >= 12
                      ? '${m ~/ 12} سال'
                      : '$m ماه'))),
          ],
        ),
        const SizedBox(height: 10),
        _field(reinstallsCtrl, 'سقف نصب مجدد روی همان دستگاه (۰ = پیش‌فرض ۳ بار)'),
        _field(noteCtrl, 'یادداشت (اختیاری)', hint: 'مثال: خرید یک‌ساله نسخه کامل'),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _generate,
          icon: const Icon(Icons.vpn_key_rounded),
          label: const Text('تولید کد فعال‌سازی'),
        ),
        if (lastError != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(8)),
            child: Text(lastError!, style: const TextStyle(fontSize: 13)),
          ),
        ],
        if (lastCode != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.green.shade50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.green.shade200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                    _dupNote == null
                        ? 'کد فعال‌سازی ساخته شد و در تاریخچه ثبت شد:'
                        : 'کد فعال‌سازی معتبر است:',
                    style: const TextStyle(fontSize: 12.5)),
                const SizedBox(height: 8),
                SelectableText(lastCode!,
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1)),
                if (_dupNote != null) ...[
                  const SizedBox(height: 6),
                  Text(_dupNote!,
                      style: TextStyle(
                          fontSize: 11.5, color: Colors.blueGrey.shade700)),
                ],
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: lastCode!));
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('کد کپی شد — برای خریدار بفرستید')));
                    }
                  },
                  icon: const Icon(Icons.copy, size: 18),
                  label: const Text('کپی کد'),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _historyTab() {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Text('تعداد کدها: ${toFa('${rows.length}')}',
                style: const TextStyle(fontSize: 13)),
            const Spacer(),
            OutlinedButton.icon(
              onPressed: _exportCsv,
              icon: const Icon(Icons.download, size: 18),
              label: const Text('خروجی CSV'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _reload,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('به‌روزرسانی'),
            ),
          ]),
          const SizedBox(height: 10),
          Expanded(
            child: rows.isEmpty
                ? const Center(child: Text('هنوز کدی تولید نشده است'))
                : SingleChildScrollView(
                    child: DataTable(
                      columnSpacing: 18,
                      headingTextStyle: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold),
                      dataTextStyle: const TextStyle(fontSize: 11.5),
                      columns: const [
                        DataColumn(label: Text('#')),
                        DataColumn(label: Text('کد فعال‌سازی')),
                        DataColumn(label: Text('خریدار')),
                        DataColumn(label: Text('انقضا')),
                        DataColumn(label: Text('سقف نصب')),
                        DataColumn(label: Text('نصب گزارش‌شده')),
                        DataColumn(label: Text('ثبت نصب')),
                      ],
                      rows: [
                        for (final r in rows)
                          DataRow(cells: [
                            DataCell(Text(toFa('${r['id']}'))),
                            DataCell(SelectableText('${r['code']}')),
                            DataCell(Text('${r['buyer']}')),
                            DataCell(Text(toFa('${r['expiry']}'))),
                            DataCell(Text((r['max_reinstalls'] as int? ?? 0) == 0
                                ? 'پیش‌فرض'
                                : toFa('${r['max_reinstalls']}'))),
                            DataCell(
                                Text(toFa('${r['installs_reported']}'))),
                            DataCell(IconButton(
                              tooltip: 'خریدار نصب را گزارش کرده است — +۱',
                              icon: const Icon(Icons.add_task, size: 19),
                              onPressed: () async {
                                await CodeDb.bumpInstalls(r['id'] as int, 1);
                                await _reload();
                              },
                            )),
                          ]),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _helpTab() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: const [
        Text('راهنمای فعال‌سازی خریدار', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        SizedBox(height: 12),
        Text(
          '۱) خریدار برنامه را نصب و ویزارد راه‌اندازی را کامل می‌کند.\n'
          '۲) برنامه صفحه «فعال‌سازی» را نشان می‌دهد؛ شناسه ۳۲ کاراکتری دستگاه را با دکمه «کپی شناسه دستگاه» کپی می‌کند و برای شما می‌فرستد (واتساپ/پیامک).\n'
          '۳) شما اینجا شناسه را وارد، تاریخ اعتبار و سقف نصب را تعیین و کد می‌سازید.\n'
          '۴) کد را برای خریدار می‌فرستید؛ او در صفحه فعال‌سازی وارد می‌کند و برنامه اجرا می‌شود.\n'
          '۵) برای خرید چند سیستم، برای هر شناسه یک کد جدا می‌سازید — همه با نام همان خریدار در تاریخچه ثبت می‌شوند.\n'
          '۶) با «ثبت نصب» در تاریخچه، نصب‌های گزارش‌شده هر کد را شمارش می‌کنید.\n\n'
          'امنیت:\n'
          '• کد فقط روی همان دستگاه کار می‌کند (اتصال به مادربورد + CPU).\n'
          '• عقب‌بردن تاریخ سیستم، اعتبار را طولانی نمی‌کند (نگهبان تاریخ).\n'
          '• پس از پایان اعتبار، برنامه با پیام تمدید قفل می‌شود.',
          style: TextStyle(fontSize: 13.5, height: 2),
        ),
      ],
    );
  }
}

