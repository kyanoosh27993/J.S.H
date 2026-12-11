/// باز کردن و ساخت پایگاه‌داده SQLite محلی (آفلاین‌محور — F-02)
library;

import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint;
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// فاز ۸ — بند ۰: مسیر پایه داده‌ها با حالت پرتابل نصب‌کننده (portable.marker)
import '../services/install_paths.dart';
import '../services/auth_service.dart' show AuthSeed;
import '../services/rbac_service.dart' show RbacService;
import '../services/report_template_seed.dart' show ReportTemplateSeed;

/// v0.14.2 — استثنای روشن برای خطای باز کردن بانک:
/// پیام کاربرپسند + مسیر + دلیل فنی، به‌جای استثنای خام SqliteFfiException
/// (خطای SQLite کد ۱۴ = SQLITE_CANTOPEN یعنی پوشه/فایل بانک قابل ساخت نیست)
class DbOpenException implements Exception {
  /// مسیری که تلاش شد بانک در آن باز شود
  final String path;

  /// توضیح تصمیم مسیر (پرتابل/fallback/عادی)
  final String note;

  /// متن فنی استثنای اصلی (برای پشتیبانی)
  final String technical;

  DbOpenException(
      {required this.path, required this.note, required this.technical});

  @override
  String toString() =>
      'باز کردن پایگاه‌داده ممکن نشد (خطای SQLite کد ۱۴ — دسترسی نوشتن به پوشه داده‌ها).\n'
      'مسیر داده‌ها: $path\n'
      '$note\n'
      'جزئیات فنی: $technical';
}

/// DDL کامل — جدول‌های فازهای بعدی هم از الان ساخته می‌شوند تا مهاجرت لازم نباشد.
const String kSchema = '''
CREATE TABLE IF NOT EXISTS settings (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS customers (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  father_name TEXT DEFAULT '',
  national_id TEXT DEFAULT '',
  phone TEXT DEFAULT '',
  address TEXT DEFAULT '',
  tag TEXT DEFAULT '',
  tags TEXT DEFAULT '',
  note TEXT DEFAULT '',
  created_at TEXT NOT NULL
);
-- v3.6.5 — مدیریت متمرکز برچسب‌ها (مشتری/فروشنده/کاربر/کالا)
CREATE TABLE IF NOT EXISTS labels (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  scope TEXT NOT NULL DEFAULT 'customer',
  note TEXT DEFAULT '',
  created_at TEXT NOT NULL
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_labels_scope_title ON labels(scope, title);
CREATE TABLE IF NOT EXISTS devices (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  customer_id INTEGER NOT NULL REFERENCES customers(id),
  model TEXT NOT NULL,
  category TEXT DEFAULT 'موبایل',
  serial TEXT DEFAULT '',
  note TEXT DEFAULT ''
);
CREATE TABLE IF NOT EXISTS tickets (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  code TEXT NOT NULL UNIQUE,
  customer_id INTEGER NOT NULL REFERENCES customers(id),
  device_id INTEGER NOT NULL REFERENCES devices(id),
  intake_date TEXT NOT NULL,
  due_date TEXT NOT NULL,
  due_time TEXT DEFAULT '18:00',
  defect TEXT DEFAULT '',
  diagnosis TEXT DEFAULT '',
  phone_state TEXT DEFAULT '',
  estimate_amount INTEGER DEFAULT 0,
  deposit_amount INTEGER DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'intake',
  accessories TEXT DEFAULT '[]',
  terms_accepted INTEGER DEFAULT 0,
  signature_path TEXT DEFAULT '',
  signature_kind TEXT DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS ticket_status_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ticket_id INTEGER NOT NULL REFERENCES tickets(id),
  status TEXT NOT NULL,
  note TEXT DEFAULT '',
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS ticket_items (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ticket_id INTEGER NOT NULL REFERENCES tickets(id),
  kind TEXT NOT NULL DEFAULT 'service',
  description TEXT NOT NULL,
  qty INTEGER DEFAULT 1,
  price INTEGER DEFAULT 0,
  part_id INTEGER,
  warranty_months INTEGER DEFAULT 0,
  item_type TEXT DEFAULT '',
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS payments (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ticket_id INTEGER NOT NULL REFERENCES tickets(id),
  amount INTEGER NOT NULL,
  method TEXT DEFAULT 'cash',
  kind TEXT DEFAULT 'deposit',
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS invoices (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ticket_id INTEGER NOT NULL REFERENCES tickets(id),
  number TEXT NOT NULL,
  total INTEGER NOT NULL,
  discount INTEGER DEFAULT 0,
  paid INTEGER DEFAULT 0,
  remaining INTEGER DEFAULT 0,
  issued_at TEXT NOT NULL,
  pdf_path TEXT DEFAULT '',
  cost INTEGER DEFAULT 0,
  damage INTEGER DEFAULT 0,
  damage_user INTEGER,
  profit_note TEXT DEFAULT '',
  updated_at TEXT DEFAULT ''
);
-- نسخه ۴ — فاز ۲: فاکتور برگشت از فروش — یکپارچگی انبار/دفتر/صندوق/فاکتور
CREATE TABLE IF NOT EXISTS sales_returns (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ticket_id INTEGER NOT NULL REFERENCES tickets(id),
  invoice_id INTEGER,
  customer_id INTEGER,
  customer_name TEXT DEFAULT '',
  number TEXT DEFAULT '',
  goods_amount INTEGER DEFAULT 0,
  refund_kind TEXT DEFAULT 'credit',
  refund_amount INTEGER DEFAULT 0,
  refund_source TEXT DEFAULT 'cashbox',
  refund_source_id INTEGER,
  fish_no TEXT DEFAULT '',
  reason TEXT NOT NULL,
  date TEXT NOT NULL,
  status TEXT DEFAULT 'active',
  cancelled_at TEXT DEFAULT '',
  cancel_reason TEXT DEFAULT '',
  created_by INTEGER,
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS sales_return_items (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  return_id INTEGER NOT NULL REFERENCES sales_returns(id),
  ticket_item_id INTEGER,
  part_id INTEGER,
  name TEXT NOT NULL,
  qty INTEGER DEFAULT 1,
  price INTEGER DEFAULT 0,
  warehouse_id INTEGER,
  unit_name TEXT DEFAULT 'عدد',
  cost_price INTEGER DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_sales_return_items_return ON sales_return_items(return_id);
-- نسخه ۴ — فاز ۳: فاکتور برگشت از خرید — یکپارچگی انبار/دفتر فروشنده/صندوق
CREATE TABLE IF NOT EXISTS purchase_returns (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  invoice_id INTEGER NOT NULL REFERENCES purchase_invoices(id),
  vendor_id INTEGER,
  vendor_name TEXT DEFAULT '',
  number TEXT DEFAULT '',
  goods_amount INTEGER DEFAULT 0,
  refund_kind TEXT DEFAULT 'credit',
  refund_amount INTEGER DEFAULT 0,
  refund_source TEXT DEFAULT 'cashbox',
  refund_source_id INTEGER,
  fish_no TEXT DEFAULT '',
  reason TEXT NOT NULL,
  date TEXT NOT NULL,
  status TEXT DEFAULT 'active',
  cancelled_at TEXT DEFAULT '',
  cancel_reason TEXT DEFAULT '',
  created_by INTEGER,
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS purchase_return_items (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  return_id INTEGER NOT NULL REFERENCES purchase_returns(id),
  purchase_item_id INTEGER,
  part_id INTEGER,
  name TEXT NOT NULL,
  qty INTEGER DEFAULT 1,
  price INTEGER DEFAULT 0,
  warehouse_id INTEGER,
  unit_name TEXT DEFAULT 'عدد',
  cost_price INTEGER DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_purchase_return_items_return ON purchase_return_items(return_id);
CREATE TABLE IF NOT EXISTS warranties (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ticket_item_id INTEGER NOT NULL REFERENCES ticket_items(id),
  invoice_id INTEGER,
  start_date TEXT NOT NULL,
  end_date TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'active'
);
CREATE TABLE IF NOT EXISTS parts (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  barcode TEXT DEFAULT '',
  buy_price INTEGER DEFAULT 0,
  sell_price INTEGER DEFAULT 0,
  qty INTEGER DEFAULT 0,
  min_qty INTEGER DEFAULT 0,
  tags TEXT DEFAULT '',
  reorder_point INTEGER DEFAULT 0,
  reorder_note TEXT DEFAULT ''
);
CREATE TABLE IF NOT EXISTS reminders (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ticket_id INTEGER REFERENCES tickets(id),
  type TEXT NOT NULL DEFAULT 'delivery',
  remind_at TEXT NOT NULL,
  message TEXT DEFAULT '',
  status TEXT NOT NULL DEFAULT 'pending',
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS email_queue (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  to_addr TEXT NOT NULL,
  subject TEXT NOT NULL,
  body TEXT NOT NULL,
  attachment_path TEXT DEFAULT '',
  ics_content TEXT DEFAULT '',
  status TEXT NOT NULL DEFAULT 'pending',
  attempts INTEGER DEFAULT 0,
  last_error TEXT DEFAULT '',
  created_at TEXT NOT NULL,
  sent_at TEXT
);
CREATE TABLE IF NOT EXISTS license_state (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  fingerprint TEXT NOT NULL DEFAULT '',
  install_count INTEGER NOT NULL DEFAULT 1,
  first_run_at TEXT NOT NULL DEFAULT '',
  consented_at TEXT NOT NULL DEFAULT '',
  user_email TEXT NOT NULL DEFAULT '',
  buyer_name TEXT NOT NULL DEFAULT '',
  report_status TEXT NOT NULL DEFAULT 'pending',
  report_sent_at TEXT,
  last_report_error TEXT DEFAULT '',
  hardware_report TEXT DEFAULT '',
  activation_code TEXT DEFAULT '',
  activation_expiry TEXT DEFAULT '',
  activated_at TEXT DEFAULT '',
  last_seen_date TEXT DEFAULT ''
);
CREATE TABLE IF NOT EXISTS warranty_records (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ticket_id INTEGER UNIQUE NOT NULL,
  start_date TEXT NOT NULL,
  end_date TEXT NOT NULL,
  months INTEGER NOT NULL DEFAULT 6,
  status TEXT NOT NULL DEFAULT 'active',
  created_at TEXT NOT NULL
);
-- فاز ۹ — بند ۲۵: تنظیمات قلم‌به‌قلم گارانتی (کاهش/ابطال/افزایش مدت)
-- چون warranty_records برای هر سفارش یکتاست، هر تغییر به‌صورت ردیف
-- جداگانه اینجا ذخیره می‌شود؛ آخرین ردیف هر (ticket_id, item_id) حاکم است.
CREATE TABLE IF NOT EXISTS warranty_adjusts (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ticket_id INTEGER NOT NULL REFERENCES tickets(id),
  item_id INTEGER,
  old_end TEXT NOT NULL,
  new_end TEXT NOT NULL,
  action TEXT NOT NULL DEFAULT 'reduce',
  reason TEXT DEFAULT '',
  user_id INTEGER,
  created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_warranty_adjusts_ticket ON warranty_adjusts(ticket_id);
CREATE TABLE IF NOT EXISTS report_templates (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  config TEXT NOT NULL,
  created_by INTEGER,
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS audit_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  action TEXT NOT NULL,
  detail TEXT DEFAULT '',
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS discount_approvals (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ticket_id INTEGER,
  invoice_id INTEGER,
  kind TEXT NOT NULL DEFAULT 'cash',
  amount INTEGER DEFAULT 0,
  percent REAL DEFAULT 0,
  prev_discount INTEGER DEFAULT 0,
  note TEXT DEFAULT '',
  user_id INTEGER,
  user_name TEXT DEFAULT '',
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS users (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  username TEXT NOT NULL UNIQUE,
  display_name TEXT NOT NULL DEFAULT '',
  role TEXT NOT NULL DEFAULT 'user',
  salt TEXT NOT NULL DEFAULT '',
  password_hash TEXT NOT NULL DEFAULT '',
  is_active INTEGER NOT NULL DEFAULT 1,
  tags TEXT DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS attachments (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ticket_id INTEGER NOT NULL REFERENCES tickets(id),
  path TEXT NOT NULL,
  kind TEXT NOT NULL DEFAULT 'photo',
  note TEXT DEFAULT '',
  created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_attachments_ticket ON attachments(ticket_id);
CREATE TABLE IF NOT EXISTS user_permissions (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id INTEGER NOT NULL REFERENCES users(id),
  perm_key TEXT NOT NULL,
  UNIQUE(user_id, perm_key)
);
CREATE INDEX IF NOT EXISTS idx_tickets_customer ON tickets(customer_id);
CREATE INDEX IF NOT EXISTS idx_tickets_status ON tickets(status);
CREATE INDEX IF NOT EXISTS idx_reminders_status ON reminders(status, remind_at);
CREATE INDEX IF NOT EXISTS idx_email_status ON email_queue(status);
CREATE INDEX IF NOT EXISTS idx_statuslog_ticket ON ticket_status_log(ticket_id);

-- ═══ نسخه ۰.۱۵ — حسابداری سبک و انبارداری ═══
CREATE TABLE IF NOT EXISTS units (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS vendors (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  phone TEXT DEFAULT '',
  national_id TEXT DEFAULT '',
  tags TEXT DEFAULT '',
  note TEXT DEFAULT '',
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS warehouses (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  kind TEXT NOT NULL DEFAULT 'central',
  note TEXT DEFAULT ''
);
CREATE TABLE IF NOT EXISTS cashboxes (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  opening_balance INTEGER DEFAULT 0,
  balance INTEGER DEFAULT 0,
  note TEXT DEFAULT ''
);
CREATE TABLE IF NOT EXISTS bank_accounts (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  owner TEXT DEFAULT '',
  account_no TEXT DEFAULT '',
  sheba TEXT DEFAULT '',
  card_no TEXT DEFAULT '',
  opening_balance INTEGER DEFAULT 0,
  balance INTEGER DEFAULT 0,
  note TEXT DEFAULT ''
);
CREATE TABLE IF NOT EXISTS purchase_invoices (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  number TEXT NOT NULL,
  vendor_id INTEGER REFERENCES vendors(id),
  vendor_name TEXT DEFAULT '',
  date TEXT NOT NULL,
  total INTEGER DEFAULT 0,
  discount INTEGER DEFAULT 0,
  paid INTEGER DEFAULT 0,
  overhead_total INTEGER DEFAULT 0,
  status TEXT DEFAULT 'open',
  note TEXT DEFAULT '',
  created_by INTEGER,
  created_at TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS purchase_items (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  invoice_id INTEGER NOT NULL REFERENCES purchase_invoices(id),
  part_id INTEGER,
  name TEXT NOT NULL,
  qty INTEGER DEFAULT 1,
  unit_id INTEGER,
  unit_name TEXT DEFAULT 'عدد',
  unit_cost INTEGER DEFAULT 0,
  has_warranty INTEGER DEFAULT 0,
  warranty_months INTEGER DEFAULT 0,
  cost_price INTEGER DEFAULT 0,
  warehouse_id INTEGER,
  note TEXT DEFAULT ''
);
CREATE INDEX IF NOT EXISTS idx_purchase_items_invoice ON purchase_items(invoice_id);
CREATE TABLE IF NOT EXISTS overhead_costs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  invoice_id INTEGER NOT NULL REFERENCES purchase_invoices(id),
  title TEXT NOT NULL,
  amount INTEGER DEFAULT 0,
  pay_from TEXT DEFAULT 'cashbox',
  source_id INTEGER,
  source_name TEXT DEFAULT '',
  payee TEXT DEFAULT '',
  date TEXT NOT NULL,
  fish_no TEXT DEFAULT '',
  note TEXT DEFAULT '',
  user_id INTEGER
);
CREATE INDEX IF NOT EXISTS idx_overhead_invoice ON overhead_costs(invoice_id);
CREATE TABLE IF NOT EXISTS account_ops (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kind TEXT NOT NULL,
  party_type TEXT DEFAULT 'other',
  party_id INTEGER,
  party_name TEXT DEFAULT '',
  amount INTEGER NOT NULL,
  date TEXT NOT NULL,
  fish_no TEXT DEFAULT '',
  source TEXT DEFAULT 'cashbox',
  source_id INTEGER,
  source_name TEXT DEFAULT '',
  ref_kind TEXT DEFAULT 'manual',
  ref_id INTEGER,
  note TEXT DEFAULT '',
  user_id INTEGER,
  created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_ops_party ON account_ops(party_type, party_id);
CREATE TABLE IF NOT EXISTS ledger (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  party_type TEXT NOT NULL,
  party_id INTEGER NOT NULL,
  party_name TEXT DEFAULT '',
  date TEXT NOT NULL,
  debit INTEGER DEFAULT 0,
  credit INTEGER DEFAULT 0,
  description TEXT DEFAULT '',
  ref_kind TEXT DEFAULT '',
  ref_id INTEGER,
  op_id INTEGER,
  user_id INTEGER,
  created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_ledger_party ON ledger(party_type, party_id);
CREATE TABLE IF NOT EXISTS inventory_moves (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  warehouse_id INTEGER NOT NULL,
  kind TEXT NOT NULL DEFAULT 'in',
  part_id INTEGER,
  item_name TEXT DEFAULT '',
  qty INTEGER DEFAULT 1,
  unit_name TEXT DEFAULT 'عدد',
  cost_price INTEGER DEFAULT 0,
  date TEXT NOT NULL,
  ref_kind TEXT DEFAULT '',
  ref_id INTEGER,
  note TEXT DEFAULT '',
  user_id INTEGER,
  is_deleted INTEGER DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_moves_part ON inventory_moves(part_id);
-- DB-011 (v3.6.1) — رجیستری مهاجرت‌های اعمال‌شده: هر تغییر شماتیک یک
-- شناسه یکتا ثبت می‌کند تا شناسه‌های سنگین فقط یک‌بار اجرا شوند و تاریخچه
-- شماتیک هر نصب قابل ردیابی باشد.
CREATE TABLE IF NOT EXISTS schema_migrations (
  id TEXT PRIMARY KEY,
  applied_at TEXT NOT NULL
);
-- SEC-007 (3.8.1) — قفل پایدار ورود سوپروایزر: منبع حقیقت در SQLite است و
-- با ری‌استارت برنامه پاک نمی‌شود (قبلاً فقط متغیر static بود). رکورد یگانه id=1.
CREATE TABLE IF NOT EXISTS supervisor_security (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  failed_attempts INTEGER NOT NULL DEFAULT 0,
  locked_until TEXT NOT NULL DEFAULT '',
  updated_at TEXT NOT NULL DEFAULT ''
);
''';

/// DB-005 (v3.6.1) — نسخه شماتیک بانک؛ با OpenDatabaseOptions(version: 1)
/// هم‌خوان است. بازیابی بک‌آپِ ساخته‌شده روی شماتیک جدیدتر باید صریحاً رد شود.
const int kDbSchemaVersion = 1;

class Db {
  static Database? _db;

  static Future<Database> instance() async {
    if (_db != null) return _db!;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // فاز ۸ — بند ۰: در حالت پرتابل، بانک در پوشه نصب ساخته می‌شود
    // v0.14.2: اگر پوشه نصب بدون مجوز نوشتن باشد، InstallPaths به‌صورت خودکار
    // به مسیر امن کاربر برمی‌گردد (رفع خطای SQLite کد ۱۴)
    final baseDir = await InstallPaths.resolveBaseDir();
    // اطمینان از وجود پوشه پایه (پروب نصب‌کننده ممکن است فایل‌ساز نباشد)
    try {
      final d = Directory(baseDir);
      if (!await d.exists()) await d.create(recursive: true);
    } catch (_) {}
    final path = p.join(baseDir, 'jsh_dashboard.db');
    // DB-004 (v3.6.1) — خودترمیمی پنجره rename بازیابی: اگر ترمیم وسط
    // «دو مرحله‌ای rename» قطع شده باشد (برق/کرش)، بانک اصلی غایب است؛
    // نسخه قبلی سالم (restore_old) یا نسخه تاییدشده (restore_tmp) بازگردانده
    // می‌شود تا برنامه هرگز بدون بانک بالا نیاید.
    try {
      final mainFile = File(path);
      final oldFile = File('$path.restore_old');
      final tmpFile = File('$path.restore_tmp');
      if (!await mainFile.exists() && await oldFile.exists()) {
        await oldFile.rename(path);
      } else if (!await mainFile.exists() && await tmpFile.exists()) {
        await tmpFile.rename(path);
      }
    } catch (_) {
      // خودترمیمی هرگز باز شدن عادی بانک را نمی‌شکند
    }
    final Database db;
    try {
      db = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 1),
      );
    } catch (e) {
      throw DbOpenException(
        path: path,
        note: InstallPaths.lastNote,
        technical: e.toString(),
      );
    }
    await db.execute('PRAGMA foreign_keys = ON');
    await db.execute(kSchema);
    // SEC-007 (3.8.1) — بذر رکورد یگانه قفل سوپروایزر (ایده‌مپوتنت؛ مهاجرت
    // نصب‌های قدیمی هم خودکار پوشش داده می‌شود چون kSchema هر بار اجرا می‌شود)
    await db.execute(
        "INSERT OR IGNORE INTO supervisor_security(id, failed_attempts, locked_until, updated_at) VALUES(1, 0, '', '')");
    await _migrate(db);
    _db = db;
    // فاز ۲: بذر اکانت مدیر پیش‌فرض و اکانت سازنده (قاعده ۱۲)
    await AuthSeed.ensure();
    // نسخه ۳ — فاز ۸ (بند ۱۵): بذر قالب‌های پیش‌فرض گزارش‌ساز (فقط بار اول)
    await ReportTemplateSeed.ensure(db);
    // v3.5 (فاز D) — بذر گروه‌های کاربری و ماتریس مجوز چهارگانه
    try {
      await RbacService.ensureSeeded();
    } catch (_) {}
    return db;
  }

  /// v2.5.2 — حسابرسی عمیق: پاک‌سازی بذرهای تکراری انبار/صندوق که توسط
  /// «INSERT OR IGNORE بدون UNIQUE» در هر اجرای قبلی ساخته شده بودند.
  /// مراجع نرم (inventory_moves/purchase_items/sales_return_items/
  /// purchase_return_items → warehouse_id و payments/account_ops/برگشت‌ها →
  /// صندوق) به ردیف اصلی (کمترین id) منتقل می‌شوند؛ سپس شاخص یکتا ساخته
  /// می‌شود تا دیگر هرگز تکراری‌ای ساخته نشود. هر جمله در گارد خودش —
  /// خطای یکی مانع بقیه نمی‌شود.
  /// v3.6.5 — بذر و هم‌گامی برچسب‌ها (سازگاری کامل با بک‌آپ نسخه‌های قبلی)
  /// ۱) برچسب‌های تک‌مقداری قدیمی مشتری (ستون tag) → ستون tags حفظ می‌شود.
  /// ۲) فهرست مدیریت‌شدهٔ قدیمی «customer_tags» در تنظیمات → جدول labels.
  /// ۳) برچسب‌های کالا (parts.tags) → جدول labels (scope=part).
  /// اجرای ایده‌مپوتنت: هر بار فقط مقادیر خالی/ناموجود پر می‌شوند.
  /// عمومی است تا گارد تست پس از درج داده قدیمی هم بتواند اجرا کند.
  static Future<void> runLabelSeeds(Database db) async {
    try {
      await db.execute(
          "UPDATE customers SET tags = tag WHERE TRIM(IFNULL(tag,'')) != '' AND TRIM(IFNULL(tags,'')) = ''");
      final ctRaw = await db
          .query('settings', where: 'key = ?', whereArgs: ['customer_tags']);
      if (ctRaw.isNotEmpty) {
        final dec = jsonDecode(ctRaw.first['value'] as String);
        if (dec is List) {
          for (final t in dec) {
            final s = t.toString().trim();
            if (s.isEmpty) continue;
            await db.insert(
                'labels',
                {
                  'title': s,
                  'scope': 'customer',
                  'note': '',
                  'created_at': DateTime.now().toIso8601String(),
                },
                conflictAlgorithm: ConflictAlgorithm.ignore);
          }
        }
      }
      // برچسب‌های کالا — مقادیر جدا با ویرگول/«،» به ردیف جدا
      final ptRows = await db.rawQuery(
          "SELECT DISTINCT tags FROM parts WHERE TRIM(IFNULL(tags,'')) != ''");
      for (final r in ptRows) {
        for (final t in (r['tags'] as String).split(RegExp(r'[,،]'))) {
          final s = t.trim();
          if (s.isEmpty) continue;
          await db.insert(
              'labels',
              {
                'title': s,
                'scope': 'part',
                'note': '',
                'created_at': DateTime.now().toIso8601String(),
              },
              conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }
      // برچسب‌های تک‌مقداری ثبت‌شدهٔ قبلی مشتری هم به فهرست مدیریت بیایند
      final cTagRows = await db.rawQuery(
          "SELECT DISTINCT TRIM(tag) AS t FROM customers WHERE TRIM(IFNULL(tag,'')) != ''");
      for (final r in cTagRows) {
        final s = (r['t'] as String).trim();
        if (s.isEmpty) continue;
        await db.insert(
            'labels',
            {
              'title': s,
              'scope': 'customer',
              'note': '',
              'created_at': DateTime.now().toIso8601String(),
            },
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      try {
        await db.insert('schema_migrations', {
          'id': '002_labels_seed',
          'applied_at': DateTime.now().toIso8601String(),
        });
      } catch (_) {}
    } catch (_) {}
  }

  static Future<void> _dedupDefaultSeeds(Database db) async {
    const keptOf = 'SELECT MIN(w2.id) FROM {T} w2 WHERE w2.name = '
        '(SELECT w1.name FROM {T} w1 WHERE w1.id = {REF})';
    Future<void> exec(String sql) async {
      try {
        await db.execute(sql);
      } catch (_) {}
    }

    // ── انبارها — انتقال مراجع انبار به ردیف اصلی ──
    for (final t in [
      'inventory_moves',
      'purchase_items',
      'sales_return_items',
      'purchase_return_items',
    ]) {
      await exec(
          'UPDATE $t SET warehouse_id = (${keptOf.replaceAll('{T}', 'warehouses').replaceAll('{REF}', '$t.warehouse_id')}) '
          'WHERE warehouse_id IS NOT NULL');
    }
    await exec(
        'DELETE FROM warehouses WHERE id > (${keptOf.replaceAll('{T}', 'warehouses').replaceAll('{REF}', 'warehouses.id')})');
    await exec(
        'CREATE UNIQUE INDEX IF NOT EXISTS idx_warehouses_name ON warehouses(name)');

    // ── صندوق‌ها — تجمیع موجودی به ردیف اصلی + انتقال مراجع ──
    await exec("UPDATE cashboxes SET balance = "
        '(SELECT COALESCE(SUM(c2.balance),0) FROM cashboxes c2 WHERE c2.name = cashboxes.name), '
        'opening_balance = '
        '(SELECT COALESCE(SUM(c2.opening_balance),0) FROM cashboxes c2 WHERE c2.name = cashboxes.name) '
        'WHERE id = (SELECT MIN(c3.id) FROM cashboxes c3 WHERE c3.name = cashboxes.name)');
    for (final pair in [
      ('payments', 'dest_id', "dest_kind IN ('cashbox','pos')"),
      ('account_ops', 'source_id', "source IN ('cashbox','pos')"),
      (
        'sales_returns',
        'refund_source_id',
        "refund_source IN ('cashbox','pos')"
      ),
      (
        'purchase_returns',
        'refund_source_id',
        "refund_source IN ('cashbox','pos')"
      ),
    ]) {
      final (tbl, col, guard) = pair;
      await exec(
          'UPDATE $tbl SET $col = (${keptOf.replaceAll('{T}', 'cashboxes').replaceAll('{REF}', '$tbl.$col')}) WHERE $col IS NOT NULL AND $guard');
    }
    await exec(
        'DELETE FROM cashboxes WHERE id > (${keptOf.replaceAll('{T}', 'cashboxes').replaceAll('{REF}', 'cashboxes.id')})');
    await exec(
        'CREATE UNIQUE INDEX IF NOT EXISTS idx_cashboxes_name ON cashboxes(name)');
  }

  /// مهاجرت افزایشی — افزودن ستون‌های جدید به نصب‌های قدیمی (ایده‌مپوتنت)
  static Future<void> _migrate(Database db) async {
    // ستون‌های متنی
    final textCols = <String, List<String>>{
      // v3.6.5 — ستون برچسب‌های چندگانه (سازگاری بک‌آپ قدیمی: ALTER ایده‌مپوتنت)
      'customers': [
        'tags',
      ],
      'vendors': [
        'tags',
      ],
      'users': [
        'tags',
      ],
      // فاز ۱۰-الف — K-3: برچسب/نقطه سفارش کالا (گزارش برچسب‌ها و نقطه سفارش)
      'parts': [
        'tags',
        'reorder_note',
      ],
      'license_state': [
        'activation_code',
        'activation_expiry',
        'activated_at',
        'last_seen_date',
      ],
      // فاز ۲ — واگذاری سفارش | فاز ۴ — پترن قفل (بند ۷) | v3.6.5 — نوع اخذ امضای مشتری
      // v3.6.6 (آیتم ۱۰) — created_at/updated_at هم به نصب‌های قدیمی اضافه
      // می‌شوند: دیتابیس‌های ساخته‌شده با نسخه‌های اول این ستون‌ها را نداشتند
      // و گزارش‌ساز با «no such column: t.created_at» کرش می‌کرد.
      'tickets': [
        'assigned_at',
        'lock_pattern',
        // v3.7 بند ۱۳ — کد/رمز دستگاه بدون پترن | بند ۱۱ — پترن گرافیکی (base64)
        'device_password',
        'lock_pattern_png',
        'signature_kind',
        'created_at',
        'updated_at',
      ],
      // فاز ۲ — تاریخچه وضعیت با کاربر و دلیل
      'ticket_status_log': [
        'from_status',
        'to_status',
        'reason',
      ],
      // فاز ۵ — فاکتور: نوع/وضعیت ابطال + دلیل (بند ۱۳)
      'invoices': [
        'kind',
        'status',
        'cancelled_at',
        'cancel_reason',
        'note',
      ],
      // فاز ۵b — بند ۱۲: نوع قلم سفارش (قطعه/خدمت/تخفیف/خسارت)
      'ticket_items': [
        'item_type',
      ],
    };
    // نسخه ۳ — فاز ۴ (بند ۲۶): شناسه یکتای client_uuid برای سینک بدون تداخل
    final uuidCols = <String, List<String>>{
      'customers': ['client_uuid'],
      'devices': ['client_uuid'],
      'tickets': ['client_uuid'],
      'ticket_items': ['client_uuid'],
      'payments': ['client_uuid'],
      'reminders': ['client_uuid'],
      'account_ops': ['client_uuid'],
      // v3.6.6 (آیتم ۸) — فاکتور و برگشت‌ها هم از گوشی پوش می‌شوند؛
      // هم‌گامی idempotent به client_uuid/synced نیاز دارد
      'invoices': ['client_uuid'],
      'sales_returns': ['client_uuid'],
      'purchase_returns': ['client_uuid'],
    };
    for (final e in uuidCols.entries) {
      for (final col in e.value) {
        try {
          await db.execute(
              'ALTER TABLE ${e.key} ADD COLUMN $col TEXT DEFAULT \'\';');
        } catch (_) {}
      }
    }

    // ستون‌های عددی/NULL
    final intCols = <String, List<String>>{
      // v2.3 — کاربر ثبت‌کننده برای LOGFILE و جزئیات دفتر حساب
      'audit_log': [
        'user_id',
      ],
      // نسخه ۳ — فاز ۴ (بند ۲۶): فلگ sync برای ردیف‌های گوشی
      'customers': ['synced'],
      'devices': ['synced'],
      'ticket_items': ['synced', 'user_id'],
      'payments': [
        'synced',
        'op_id',
        'user_id',
        'dest_kind',
        'dest_id',
        'dest_name',
        'fish_no'
      ],
      'reminders': ['synced'],
      'account_ops': ['synced'],
      // v3.6.6 (آیتم ۸) — فلگ sync برای جداول جدید پوش
      'sales_returns': ['synced'],
      'purchase_returns': ['synced'],
      // v3.6.5 — ستون‌های فاز ۲ با فلگ sync ادغام شدند (رفع کلید تکراری)
      'tickets': [
        'synced',
        'created_by',
        'assigned_to',
        'assigned_by',
        'due_unknown',
      ],
      'ticket_status_log': [
        'user_id',
        'assigned_to',
      ],
      // نسخه ۴ — فاز ۲: برگشت از فروش — ارزش اقلام برگشتی و وجه بازگشتی
      // فاز ۵b — هزینه/خسارت/کاربر خسارت (ادغام DB-002 — کلید تکراری حذف شد)
      'invoices': [
        'cost',
        'damage',
        'damage_user',
        'returned',
        'refunded',
        // v3.6.6 (آیتم ۸) — پوش فاکتور از گوشی idempotent
        'synced',
      ],
      // نسخه ۴ — فاز ۳: برگشت از خرید — ارزش اقلام برگشتی و وجه دریافتی از فروشنده
      'purchase_invoices': [
        'returned',
        'refunded',
      ],
      // فاز ۱۰-الف — K-3: نقطه سفارش کالا + حذف نرم گردش انبار (قاعده ۱۱)
      'parts': [
        'reorder_point',
      ],
      'inventory_moves': [
        'is_deleted',
      ],
      // فاز ۶-بقایا — K-1: انبار مقصد هر قلم فاکتور خرید (inventory_moves ردیفی)
      'purchase_items': [
        'warehouse_id',
      ],
    };
    for (final e in textCols.entries) {
      try {
        final rows = await db.rawQuery('PRAGMA table_info(${e.key})');
        final existing = rows.map((r) => r['name'] as String).toSet();
        for (final c in e.value) {
          if (!existing.contains(c)) {
            await db.execute(
                'ALTER TABLE ${e.key} ADD COLUMN $c TEXT DEFAULT \'\'');
          }
        }
      } catch (_) {
        // جدول تازه ساخته شده و ستون‌ها در اسکیما هستند
      }
    }
    // v3.5 (BUG-04/07) — لینک ردیف پرداخت به عملیات صندوق برای وارون‌پذیری
    try {
      final pc = await db.rawQuery('PRAGMA table_info(payments)');
      if (!pc.any((r) => r['name'] == 'op_id')) {
        await db.execute('ALTER TABLE payments ADD COLUMN op_id INTEGER');
      }
    } catch (_) {}
    // v3.5 (BUG-11) — قید یکتایی شماره برگشت‌ها با پاکسازی تکراری‌های تاریخی
    try {
      await db.execute(
          "UPDATE sales_returns SET number = number || '-D' || id WHERE id NOT IN (SELECT MIN(id) FROM sales_returns GROUP BY number)");
      await db.execute(
          'CREATE UNIQUE INDEX IF NOT EXISTS idx_sales_returns_number_uq ON sales_returns(number)');
      await db.execute(
          "UPDATE purchase_returns SET number = number || '-D' || id WHERE id NOT IN (SELECT MIN(id) FROM purchase_returns GROUP BY number)");
      await db.execute(
          'CREATE UNIQUE INDEX IF NOT EXISTS idx_purchase_returns_number_uq ON purchase_returns(number)');
    } catch (_) {}
    for (final e in intCols.entries) {
      try {
        final rows = await db.rawQuery('PRAGMA table_info(${e.key})');
        final existing = rows.map((r) => r['name'] as String).toSet();
        for (final c in e.value) {
          if (!existing.contains(c)) {
            await db.execute('ALTER TABLE ${e.key} ADD COLUMN $c INTEGER');
          }
        }
      } catch (_) {
        // جدول تازه ساخته شده و ستون‌ها در اسکیما هستند
      }
    }
    // ═══ فاز ۱ Commercial 3.0 — امنیت: قفل پایدار ورود + زنجیره هش audit ═══
    final secTextCols = <String, List<String>>{
      'users': ['locked_until'],
      'audit_log': ['prev_hash', 'row_hash'],
    };
    final secIntCols = <String, List<String>>{
      'users': ['failed_attempts'],
    };
    for (final e in secTextCols.entries) {
      try {
        final rows = await db.rawQuery('PRAGMA table_info(${e.key})');
        final existing = rows.map((r) => r['name'] as String).toSet();
        for (final c in e.value) {
          if (!existing.contains(c)) {
            await db.execute(
                'ALTER TABLE ${e.key} ADD COLUMN $c TEXT DEFAULT \'\'');
          }
        }
      } catch (_) {}
    }
    for (final e in secIntCols.entries) {
      try {
        final rows = await db.rawQuery('PRAGMA table_info(${e.key})');
        final existing = rows.map((r) => r['name'] as String).toSet();
        for (final c in e.value) {
          if (!existing.contains(c)) {
            await db.execute(
                'ALTER TABLE ${e.key} ADD COLUMN $c INTEGER DEFAULT 0');
          }
        }
      } catch (_) {}
    }
    // شاخص واگذاری — فقط بعد از افزودن ستون‌های فاز ۲ قابل ساخت است
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_tickets_assigned ON tickets(assigned_to)');

    // ═══ فاز ۷ Commercial 3.0 — ایندکس‌های عملکردی جداول داغ ═══
    // داشبورد/گزارش‌ها روی issued_at فاکتور قطعی و تاریخ عملیات‌ها می‌چرخند
    try {
      await db.execute(
          "CREATE INDEX IF NOT EXISTS idx_invoices_issued ON invoices(kind, issued_at)");
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_moves_date ON inventory_moves(date, kind)');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_ops_date ON account_ops(date, kind)');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_audit_created ON audit_log(created_at)');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_returns_date ON sales_returns(date, status)');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_ptickets_date ON purchase_invoices(date, status)');
    } catch (_) {}

    // ═══ PERF-001 (v3.6.1) — ایندکس‌های مسیر داغ مالی/سفارش/یادآوری ═══
    // paidSum/sumsForAllTickets/forTicket/برگشت‌های ref_id در هر بارگذاری
    // صفحه و هر گزارش اجرا می‌شوند؛ بدون ایندکس = full scan روی جداول بزرگ.
    try {
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_payments_ticket ON payments(ticket_id)');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_ticket_items_ticket ON ticket_items(ticket_id)');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_ops_ref ON account_ops(ref_kind, ref_id)');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_reminders_ticket ON reminders(ticket_id)');
      // R3-PERF-002 (4.0.1) — وارون ابطال/حذف روی (ref_kind, ref_id)
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_moves_ref ON inventory_moves(ref_kind, ref_id)');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_ledger_ref ON ledger(ref_kind, ref_id)');
    } catch (_) {}

    // ═══ نسخه ۰.۱۵ — داده‌های پیش‌فرض حسابداری/انبار ═══
    // v2.5.2 — حسابرسی عمیق: این بلوک در هر اجرای برنامه اجرا می‌شد اما
    // warehouses/cashboxes شاخص UNIQUE نداشتند؛ «INSERT OR IGNORE» بدون
    // UNIQUE هیچ‌چیز را IGNORE نمی‌کند و در هر اجرا ۳ انبار + ۱ صندوق
    // تکراری می‌ساخت. اصلاح: پاک‌سازی تکراری‌های قدیمی + انتقال مراجع +
    // شاخص یکتا (تضمین همیشگی) — گارد: test/audit_deep_v252_test.dart
    try {
      await _dedupDefaultSeeds(db);
      // DB-011 (v3.6.1) — ثبت مهاجرت سنگین پاک‌سازی تکراری‌ها (فقط بار اول)
      try {
        await db.insert('schema_migrations', {
          'id': '001_dedup_default_seeds',
          'applied_at': DateTime.now().toIso8601String(),
        });
      } catch (_) {}
      await db.execute(
          "INSERT OR IGNORE INTO warehouses(name, kind, note) VALUES('انبار مرکزی','central','')");
      await db.execute(
          "INSERT OR IGNORE INTO warehouses(name, kind, note) VALUES('انبار جانبی','side','')");
      await db.execute(
          "INSERT OR IGNORE INTO warehouses(name, kind, note) VALUES('انبار ضایعات','scrap','')");
      await db.execute(
          "INSERT OR IGNORE INTO cashboxes(name, note) VALUES('صندوق پیش‌فرض','')");
      for (final u in ['عدد', 'دستگاه', 'جعبه', 'کیلو', 'گرم', 'متر', 'لیتر']) {
        await db.execute('INSERT OR IGNORE INTO units(name) VALUES(?)', [u]);
      }
    } catch (_) {}

    try {
      await runLabelSeeds(db);
    } catch (_) {}

    // بند ۱۷ نسخه ۳ — فاکتورهای قدیمی kind='' دارند و در هیچ سربرگی دیده نمی‌شوند
    // (همه فاکتورهای قبل از فاز ۵ نسخه ۲ فاکتور قطعی بودند)
    try {
      await db.execute(
          "UPDATE invoices SET kind = 'final' WHERE kind = '' OR kind IS NULL");
    } catch (_) {}

    // بند ۱۷ نسخه ۳ — شماره فاکتور باید به‌ازای هر kind یکتا باشد نه سراسری،
    // وگرنه پیش‌فاکتور و فاکتور قطعیِ یک روز با شماره یکسان کرش می‌دهند.
    // نصب‌های قدیمی محدودیت UNIQUE(number) سراسری دارند → بازسازی جدول.
    try {
      final idxRows = await db.rawQuery('PRAGMA index_list(invoices)');
      final legacy = idxRows.any((r) =>
          r['origin'] == 'u' &&
          r['unique'] != 0 &&
          r['name'].toString().startsWith('sqlite_autoindex'));
      if (legacy) {
        final cols = (await db
                .rawQuery('PRAGMA index_info(sqlite_autoindex_invoices_1)'))
            .map((r) => r['name'].toString())
            .toList();
        if (cols.length == 1 && cols.first == 'number') {
          // R7-DB-003 (4.0.2) — بازسازی چهارمرحله‌ای درون تراکنش است؛
          // کرش بین مراحل قبلاً بانک را نیمه‌بازسازی رها می‌کرد
          await db.transaction((txn) async {
          await txn.execute('ALTER TABLE invoices RENAME TO invoices_legacy');
          await db.execute('''
CREATE TABLE invoices (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  ticket_id INTEGER NOT NULL REFERENCES tickets(id),
  number TEXT NOT NULL,
  total INTEGER NOT NULL,
  discount INTEGER DEFAULT 0,
  paid INTEGER DEFAULT 0,
  remaining INTEGER DEFAULT 0,
  issued_at TEXT NOT NULL,
  pdf_path TEXT DEFAULT '',
  kind TEXT DEFAULT 'pre',
  status TEXT DEFAULT '',
  cancelled_at TEXT,
  cancel_reason TEXT DEFAULT '',
  note TEXT DEFAULT '',
  cost INTEGER DEFAULT 0,
  damage INTEGER DEFAULT 0,
  damage_user INTEGER,
  profit_note TEXT DEFAULT '',
  updated_at TEXT DEFAULT ''
)''');
          await txn.execute('''
INSERT INTO invoices (id, ticket_id, number, total, discount, paid, remaining, issued_at, pdf_path, kind, status, cancelled_at, cancel_reason, note, cost, damage, damage_user, profit_note, updated_at)
SELECT id, ticket_id, number, total, discount, paid, remaining, issued_at, pdf_path, kind, status, cancelled_at, cancel_reason, note, cost, damage, damage_user, profit_note, updated_at FROM invoices_legacy''');
          await txn.execute('DROP TABLE invoices_legacy');
          });
        }
      }
      await db.execute(
          'CREATE UNIQUE INDEX IF NOT EXISTS idx_invoices_number_kind ON invoices(number, kind)');
    } catch (e, st) {
      // R8-FIN-005 (4.0.3) — شکست بازسازی legacy/ایندکس هرگز بی‌صدا
      // بلعیده نمی‌شود (الگوی R1-FIN-005): trace + audit_log
      debugPrint('invoices legacy rebuild FAILED: $e\n$st');
      try {
        await db.insert('audit_log', {
          'action': 'db_migration_error',
          'details': 'invoices_legacy_rebuild: $e',
          'created_at': DateTime.now().toIso8601String(),
        });
      } catch (_) {}
    }

    // ═══ PKG-P1 (3.8.1) — فاز ۱ پرامپت ممیزی: قید یکتایی فاکتور فعال ═══
    // R1-FIN-005 (4.0.1) — شکست مهاجرت هرگز بی‌صدا نیست: trace + audit_log
    try {
      await migrateInvoiceUniqueness(db);
    } catch (e, st) {
      debugPrint('migrateInvoiceUniqueness FAILED: $e\n$st');
      try {
        await db.insert('audit_log', {
          'action': 'db_migration_error',
          'details': 'migrateInvoiceUniqueness: $e',
          'created_at': DateTime.now().toIso8601String(),
        });
      } catch (_) {}
    }

    // ═══ PKG-P2 (3.8.1) — فاز ۲ پرامپت ممیزی: ردیابی + یکتایی سند معکوس ═══
    // هر سند معکوس (گردش انبار/ردیف دفتر)ِ ابطال فاکتور، کلید رخداد یکتا
    // (invoice_cancel:{id}:{millis}) می‌گیرد؛ ایندکس پارشیال یکتا جلوی
    // درج دوباره همان وارون را می‌گیرد — حتی باگ احتمالی مسیر دیگر.
    try {
      final imc = await db.rawQuery('PRAGMA table_info(inventory_moves)');
      if (!imc.any((r) => r['name'] == 'reverse_of')) {
        await db.execute(
            "ALTER TABLE inventory_moves ADD COLUMN reverse_of TEXT DEFAULT ''");
      }
      final lc = await db.rawQuery('PRAGMA table_info(ledger)');
      if (!lc.any((r) => r['name'] == 'reverse_of')) {
        await db.execute(
            "ALTER TABLE ledger ADD COLUMN reverse_of TEXT DEFAULT ''");
      }
      await db.execute(
          "CREATE UNIQUE INDEX IF NOT EXISTS idx_moves_reverse_of ON inventory_moves(reverse_of) WHERE reverse_of != ''");
      await db.execute(
          "CREATE UNIQUE INDEX IF NOT EXISTS idx_ledger_reverse_of ON ledger(reverse_of) WHERE reverse_of != ''");
    } catch (_) {}
  }

  /// PKG-P1 (3.8.1) — قید یکتایی فاکتور فعال به‌ازای هر سفارش و هر نوع.
  /// عمومی برای تست واقعی مهاجرت (گارد v3_8_1_invoice_atomicity_guard_test).
  /// هیچ سند مالی خودکار حذف نمی‌شود: ردیف‌های فعالِ تکراری قدیمی با
  /// «ابطال مهاجرتی» غیرفعال می‌شوند (status='superseded'، دلیل روشن،
  /// سوابق کامل حفظ) و گزارش تعارض در schema_migrations ثبت می‌گردد.
  /// ایندکس پارشیال است تا سندهای ابطالی/مهاجرتی تاریخ‌شان از دست نرود.
  static Future<void> migrateInvoiceUniqueness(Database db) async {
    final dupGroups = await db.rawQuery('''
SELECT ticket_id, kind, COUNT(*) AS c, MAX(id) AS keep_id
FROM invoices
WHERE kind IN ('pre', 'final') AND COALESCE(status, '') IN ('', 'active')
GROUP BY ticket_id, kind HAVING c > 1''');
    int conflictCount = 0;
    for (final g in dupGroups) {
      final keepId = (g['keep_id'] ?? 0) as int;
      final tid = (g['ticket_id'] ?? 0) as int;
      final kd = '${g['kind'] ?? ''}';
      final rows = await db.query('invoices',
          columns: ['id'],
          where:
              "ticket_id = ? AND kind = ? AND COALESCE(status, '') IN ('', 'active') AND id != ?",
          whereArgs: [tid, kd, keepId]);
      for (final row in rows) {
        final dupId = (row['id'] ?? 0) as int;
        await db.update(
            'invoices',
            {
              'status': 'superseded',
              'cancelled_at': DateTime.now().toIso8601String(),
              'cancel_reason':
                  'مهاجرت PKG-P1 — ردیف تکراری فعال (سفارش #$tid، نوع $kd)؛ سند مرجع #$keepId حفظ شد',
            },
            where: 'id = ?',
            whereArgs: [dupId]);
        conflictCount++;
      }
    }
    await db.execute('''
CREATE UNIQUE INDEX IF NOT EXISTS idx_invoices_ticket_kind
ON invoices(ticket_id, kind)
WHERE kind IN ('pre', 'final') AND COALESCE(status, '') IN ('', 'active')''');
    if (conflictCount > 0 &&
        !await hasMigration(db, '002_invoice_ticket_kind_unique')) {
      await recordMigration(db, '002_invoice_ticket_kind_unique');
      try {
        await db.insert('audit_log', {
          'action': 'db_migration',
          'detail':
              'PKG-P1 قید یکتایی فاکتور فعال — ${dupGroups.length} گروه تعارض، $conflictCount سند به superseded منتقل شد',
          'created_at': DateTime.now().toIso8601String(),
        });
      } catch (_) {}
    }
  }

  static Future<String> dbPath() async {
    // فاز ۸ — بند ۰: همان منطق resolveBaseDir (پرتابل → پوشه نصب)
    final dir = await InstallPaths.resolveBaseDir();
    return p.join(dir, 'jsh_dashboard.db');
  }

  /// DB-011 (v3.6.1) — آیا مهاجرت با این شناسه قبلاً اعمال شده؟
  static Future<bool> hasMigration(Database db, String id) async {
    try {
      final r = await db.query('schema_migrations',
          where: 'id = ?', whereArgs: [id], limit: 1);
      return r.isNotEmpty;
    } catch (_) {
      return false; // جدول نبود = اعمال نشده
    }
  }

  /// DB-011 (v3.6.1) — ثبت مهاجرت اعمال‌شده (ایده‌مپوتنت)
  static Future<void> recordMigration(Database db, String id) async {
    try {
      await db.insert('schema_migrations', {
        'id': id,
        'applied_at': DateTime.now().toIso8601String(),
      });
    } catch (_) {}
  }

  /// بستن بانک برای بازیابی/جایگزینی فایل
  static Future<void> reset() async {
    final db = _db;
    _db = null;
    try {
      await db?.close();
    } catch (_) {}
  }

  /// پشتیبان دستی ساده به مسیر دلخواه (توسعه S-19 در فاز ۴)
  ///
  /// v0.14.2 — اسنپ‌شات یکپارچه: ابتدا `VACUUM INTO` اجرا می‌شود که
  /// کپی‌ای سازگار (consistent) حتی حین اتصال فعال می‌سازد و همه تراکنش‌های
  /// ثبت‌شده را قطعی شامل است؛ اگر SQLite/مسیر اجازه نداد، به روش کپی فایل
  /// برمی‌گردیم (رفتار قبلی).
  static Future<String> backupTo(String targetPath) async {
    final db = _db;
    if (db != null) {
      try {
        final target = File(targetPath);
        if (await target.exists()) await target.delete();
        // VACUUM INTO روی مسیر موجود خطا می‌دهد — ابتدا پاک می‌کنیم
        final safe = targetPath.replaceAll("'", "''");
        await db.execute("VACUUM INTO '$safe'");
        return targetPath;
      } catch (_) {
        // افتادن به کپی فایل (رفتار قبلی)
      }
    }
    final src = await dbPath();
    final srcFile = File(src);
    if (!await srcFile.exists()) throw Exception('بانک اطلاعاتی یافت نشد');
    await srcFile.copy(targetPath);
    return targetPath;
  }
}
