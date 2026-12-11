/// v3.7.1 — گارد باگ «خطا هنگام زدن دکمه اجرا در گزارش‌ساز»
///
/// ریشه: منبع‌های گزارش ORDER BY داخلی دارند؛ وقتی فیلتری ست نشده بود
/// زیرکوئری ساخته نمی‌شد و مرتب‌سازی کاربر به ORDER BY منبع می‌چسبید:
///   `… ORDER BY i.id DESC ORDER BY "number" DESC LIMIT 2000`
///   → SqliteException: near "ORDER": syntax error (گزارش فاکتورها)
/// گارد: SQL ترکیبی موتور ReportSql باید همیشه روی SQLite واقعی اجرا شود —
/// بدون فیلتر، با فیلتر، با مرتب‌سازی و ترکیب هر دو.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/report_sql.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

/// منبع «فاکتورها و پیش‌فاکتورها» — عین تعریف report_builder_page
const kInvoicesSourceSql = '''
        SELECT i.number, i.kind, i.total, i.discount, i.paid, i.remaining, i.issued_at
        FROM invoices i WHERE COALESCE(i.status,'') <> 'cancelled'
        ORDER BY i.id DESC''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late Database db;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('jsh_v371');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    db = await Db.instance();
    // جدول فاکتور با ستون‌های منبع گزارش (حداقلی)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS invoices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        number TEXT, kind TEXT, total INTEGER DEFAULT 0,
        discount INTEGER DEFAULT 0, paid INTEGER DEFAULT 0,
        remaining INTEGER DEFAULT 0, issued_at TEXT, status TEXT
      )''');
    // زنجیره پیش‌نیاز فاکتور (FK فعال است): مشتری → دستگاه → سفارش
    final custId = await CustomerRepo.insert(Customer(name: 'مشتری گزارش'));
    final devId =
        await DeviceRepo.insert(Device(customerId: custId, model: 'X371'));
    final tid = await TicketRepo.insert(Ticket(
      code: await TicketRepo.nextCode(),
      customerId: custId,
      deviceId: devId,
      intakeDate: DateTime(2026, 12, 9),
      dueDate: DateTime(2026, 12, 16),
    ));
    // PKG-P1 (فاز ۱) — قید یکتای فاکتور فعال: هر (ticket, kind) فقط یک
    // فعال — فیکسچر قدیمی دو final روی یک ticket می‌کاشت؛ اکنون روی سه
    // ticket جدا (قصد تست گزارش، نه دو فاکتور فعال روی یک سفارش)
    final tids = <int>[tid];
    for (var i = 0; i < 2; i++) {
      tids.add(await TicketRepo.insert(Ticket(
        code: await TicketRepo.nextCode(),
        customerId: custId,
        deviceId: devId,
        intakeDate: DateTime(2026, 12, 9),
        dueDate: DateTime(2026, 12, 16),
      )));
    }
    final tidFor = {'1001': tids[0], '1002': tids[1], '1003': tids[2]};
    for (final n in ['1001', '1002', '1003']) {
      await db.insert('invoices', {
        'ticket_id': tidFor[n],
        'number': n,
        'kind': n == '1003' ? 'pre' : 'final',
        'total': 500000,
        'discount': 0,
        'paid': 100000,
        'remaining': 400000,
        'issued_at': '2026-12-09T10:00:00.000',
        'status': '',
      });
    }
    // یک فاکتور ابطال‌شده — نباید در گزارش بیاید
    await db.insert('invoices', {
      'ticket_id': tid,
      'number': '9999',
      'kind': 'final',
      'total': 1,
      'discount': 0,
      'paid': 0,
      'remaining': 0,
      'issued_at': '2026-12-09T10:00:00.000',
      'status': 'cancelled',
    });
  });

  test('باگ اصلی — بدون فیلتر + مرتب‌سازی کاربر: اجرای واقعی بدون syntax error',
      () async {
    final (sql, args) = ReportSql.compose(
      sourceSql: kInvoicesSourceSql,
      conds: const [],
      args: const [],
      sortCol: 'number',
      sortAsc: false,
    );
    // ساختار: زیرکوئری + دقیقاً یک ORDER BY بیرونی
    expect(sql, startsWith('SELECT * FROM ('));
    expect('ORDER BY'.allMatches(sql.toUpperCase()).length, 2,
        reason: 'یکی داخل منبع، یکی مرتب‌سازی کاربر — دو ORDER BY هم‌سطح ممنوع');
    expect(sql, contains('ORDER BY "number" DESC'));
    final rows = await db.rawQuery(sql, args);
    expect(rows, hasLength(3), reason: 'فاکتور ابطال‌شده نباید بیاید');
    expect('${rows.first['number']}', '1003',
        reason: 'مرتب‌سازی نزولی کاربر باید اعمال شود');
  });

  test('همان مسیر با فیلتر تاریخ + مرتب‌سازی (مسیر قبلاً-کارا هم سالم)', () async {
    final (sql, args) = ReportSql.compose(
      sourceSql: kInvoicesSourceSql,
      conds: const ["i.issued_at >= ?", "i.issued_at < ?"],
      args: const ['2026-12-01T00:00:00.000', '2026-12-10T00:00:00.000'],
      sortCol: 'total',
      sortAsc: true,
    );
    // v3.7.1 — صاحب‌ستون‌ها در لایه بیرونی بازنویسی می‌شوند (ستون خروجی منبع)
    expect(sql, contains('WHERE issued_at >= ? AND issued_at < ?'));
    expect(sql, contains('ORDER BY "total" ASC'));
    final rows = await db.rawQuery(sql, args);
    expect(rows, hasLength(3));
    expect((rows.first['total'] as int) <= (rows.last['total'] as int), isTrue);
  });

  test('بدون مرتب‌سازی — فقط LIMIT بیرونی و ترتیب پیش‌فرض منبع', () async {
    final (sql, args) = ReportSql.compose(
      sourceSql: kInvoicesSourceSql, conds: const [], args: const []);
    expect(sql, endsWith('LIMIT 2000'));
    expect('ORDER BY'.allMatches(sql.toUpperCase()).length, 1,
        reason: 'فقط ORDER BY منبع داخل زیرکوئری');
    final rows = await db.rawQuery(sql, args);
    expect('${rows.first['number']}', '1003',
        reason: 'ترتیب منبع (id DESC) حفظ شود');
  });

  test('همه منبع‌های نمونه — SQL ترکیبی معتبر است (بدون دو ORDER BY هم‌سطح)',
      () async {
    // نمونه منابع با ORDER BY داخلی — الگوی باگ باید برای همه سالم باشد
    final sources = [
      "SELECT t.code, t.status FROM tickets t ORDER BY t.id DESC",
      "SELECT pi.number FROM purchase_invoices pi ORDER BY pi.id DESC",
    ];
    for (final s in sources) {
      final (sql, args) = ReportSql.compose(
        sourceSql: s, conds: const [], args: const [], sortCol: 'code');
      final ok = 'ORDER BY'.allMatches(sql.toUpperCase()).length == 2;
      expect(ok, isTrue, reason: 'منبع: $s');
      // اجرا فقط برای جدول‌های موجود در این دیتابیس آزمون معنی‌دار است
      if (s.contains('tickets')) {
        expect((await db.rawQuery(sql, args)), isA<List<dynamic>>());
      }
    }
  });
}
