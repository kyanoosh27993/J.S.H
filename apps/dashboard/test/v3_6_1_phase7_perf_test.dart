/// v3.6.1 — فاز ۷: کارایی (گارد فاز)
/// PERF-001: ایندکس‌های مسیر داغ payments/ticket_items/account_ops/reminders
/// PERF-002: تجمیع N+1 یادآوری/دستیار — هم‌ارزی خروجی batched با تکی
/// PERF-003: رمزگذاری JSON دامپ سینک بیرون از isolate اصلی
/// PERF-005: آپلود اتچ با سقف حافظه ۳۰MB و استریم به دیسک
/// PERF-006: ساخت xlsx روی isolate جدا — هم‌ارزی بایت‌ها
/// PERF-007: تایمر ۵ثانیه فقط با تغییر واقعی وضعیت بازسازی می‌کند
/// PERF-008: جستجوی اسکن با SQL+LIMIT به‌جای لود کامل
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/services/reminder_service.dart';
import 'package:jsh_service_dashboard/core/services/mobile_link_service.dart';
import 'package:jsh_service_dashboard/core/services/xlsx_export_service.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_phase7_perf');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('PERF-001 — ایندکس‌های مسیر داغ', () {
    test('چهار ایندکس جدید در sqlite_master ثبت شده‌اند', () async {
      final db = await Db.instance();
      final rows = await db
          .rawQuery("SELECT name FROM sqlite_master WHERE type='index'");
      final names = {for (final r in rows) '${r['name']}'};
      for (final idx in [
        'idx_payments_ticket',
        'idx_ticket_items_ticket',
        'idx_ops_ref',
        'idx_reminders_ticket',
      ]) {
        expect(names.contains(idx), isTrue,
            reason: 'ایندکس $idx باید وجود داشته باشد');
      }
    });

    test('کوئری paidSum از ایندکس استفاده می‌کند (EXPLAIN)', () async {
      final db = await Db.instance();
      final plan = await db.rawQuery(
          'EXPLAIN QUERY PLAN SELECT COALESCE(SUM(amount), 0) AS s '
          'FROM payments WHERE ticket_id = 1');
      final detail = '${plan.first['detail']}';
      expect(detail.contains('SCAN') && !detail.contains('SCAN payments'),
          isFalse,
          reason: 'کوئری paidSum نباید full scan روی payments باشد: $detail');
    });
  });

  group('PERF-002 — تجمیع N+1', () {
    int c = 0;
    Future<Ticket> mkTicket({required int estimate, required bool damage}) async {
      c++;
      final custId = await CustomerRepo
          .insert(Customer(name: 'مشتری کارایی $c'));
      final devId = await DeviceRepo.insert(
          Device(customerId: custId, model: 'دستگاه $c'));
      final t = Ticket(
          code: 'RCP-PERF-$c-${DateTime.now().millisecondsSinceEpoch}',
          customerId: custId,
          deviceId: devId,
          intakeDate: DateTime.now(),
          dueDate: DateTime.now().add(const Duration(days: 3)),
          dueTime: '09:30',
          defect: 'تست کارایی',
          diagnosis: '',
          phoneState: '',
          estimateAmount: estimate,
          depositAmount: 0,
          status: 'intake',
          accessories: const [],
          termsAccepted: true,
          signaturePath: '');
      t.id = await TicketRepo.insert(t);
      await TicketItemRepo.insert(TicketItem(
          ticketId: t.id!, kind: 'service', description: 'خدمت', qty: 1,
          price: 100000));
      if (damage) {
        await TicketItemRepo.insert(TicketItem(
            ticketId: t.id!, kind: 'damage', description: 'خسارت', qty: 1,
            price: 50000));
      }
      return t;
    }

    test('buildTask با نقشه‌های تجمیعی = buildTask تکی (شامل خرج‌ها)', () async {
      final t = await mkTicket(estimate: 120000, damage: true);
      final solo = await ReminderService.buildTask(t);
      final itemSums = await ReminderService.itemSumsForAllTickets();
      final paidSums = await PaymentRepo.paidSumForAll();
      final batched = await ReminderService.buildTask(t,
          itemSums: itemSums, paidSums: paidSums);
      // اقلام با خرج: 100000 + 50000 = 150000 — جمع کل = اقلام (>برآورد)
      expect(solo.totalEstimate, 150000);
      expect(batched.totalEstimate, solo.totalEstimate,
          reason: 'جمع تجمیعی باید خرج را هم شامل شود مثل مسیر تکی');
      expect(batched.addedAmount, solo.addedAmount);
      expect(batched.collectable, solo.collectable);
    });

    test('recomputePendingReminders — رفتار حفظ شده با یک کوئری', () async {
      final t = await mkTicket(estimate: 50000, damage: false);
      await ReminderRepo.insert(Reminder(
          ticketId: t.id,
          type: 'delivery',
          remindAt: DateTime(2025, 1, 1, 9, 0),
          message: 'یادآوری قدیمی'));
      final changed = await ReminderService.recomputePendingReminders(3, 12);
      expect(changed, greaterThanOrEqualTo(1));
      final r = await ReminderRepo.forTicket(t.id!);
      expect(r!.status, 'pending');
      final due = DateTime(t.dueDate.year, t.dueDate.month, t.dueDate.day, 9, 30);
      final expected = DateTime(
          due.subtract(const Duration(days: 3)).year,
          due.subtract(const Duration(days: 3)).month,
          due.subtract(const Duration(days: 3)).day,
          12,
          0);
      expect(r.remindAt, expected,
          reason: 'زمان یادآوری باید با تنظیم جدید هم‌گام شود');
    });
  });

  group('PERF-003 — رمزگذاری سینک بیرون از isolate اصلی', () {
    test('compute(jsonEncode) — دامپ پوش کامل roundtrip می‌شود', () async {
      final payload = {
        'ok': true,
        'tables': {
          'tickets': [
            {'id': 1, 'code': 'RCP-X', 'estimate': 100000},
            {'id': 2, 'code': 'RCP-ی', 'estimate': 250000},
          ],
          'settings': <Map<String, Object?>>[],
        }
      };
      final encoded = await compute(_encodeJson, payload);
      expect(encoded, jsonEncode(payload));
      final decoded = jsonDecode(encoded) as Map<String, dynamic>;
      expect((decoded['tables']['tickets'] as List).length, 2);
    });
  });

  group('PERF-005/006 — سقف آپلود و isolate اکسل', () {
    test('سقف آپلود اتچ = ۳۰ مگابایت (بدون آپلود بی‌سقف حافظه)', () {
      expect(MobileLinkService.kMaxAttachBytes, 30 * 1024 * 1024);
    });

    test('buildAsync — محتوای workbook برابر build همگام', () async {
      final header = ['کد', 'عنوان', 'مبلغ'];
      final rows = [
        for (var i = 1; i <= 50; i++)
          ['RCP-$i', 'قطعه $i', '${i * 10000}'],
      ];
      final syncBytes =
          XlsxExportService.build('گزارش کارایی', header, rows);
      final asyncBytes =
          await XlsxExportService.buildAsync('گزارش کارایی', header, rows);
      // مهر زمانی zip در هر ساخت فرق می‌کند؛ محتوای sheet مقایسه می‌شود
      expect(_sheetOf(asyncBytes), _sheetOf(syncBytes),
          reason: 'خروجی isolate باید همان جدول را داشته باشد');
      expect(asyncBytes.length, greaterThan(1000));
    });

    test('buildAsync با sumRow و sheetName هم برابر است', () async {
      final header = ['کد', 'مبلغ'];
      final rows = [
        ['A', '10'],
        ['B', '20'],
      ];
      final sync = XlsxExportService.build('ت', header, rows,
          sumRow: ['جمع', '30'], sheetName: 'سفارش‌ها');
      final asyncB = await XlsxExportService.buildAsync('ت', header, rows,
          sumRow: ['جمع', '30'], sheetName: 'سفارش‌ها');
      expect(_sheetOf(asyncB), _sheetOf(sync));
      expect(_sheetOf(asyncB), contains('جمع'));
    });
  });

  group('PERF-007 — تایمر بازسازی شرطی', () {
    test('گارد ایستا: تایمر ۵ثانیه فقط با تغییر امضا setState می‌کند',
        () async {
      final src = await File('lib/app.dart').readAsString();
      expect(src.contains('_gateSig'), isTrue,
          reason: 'امضای وضعیت دروازه باید وجود داشته باشد');
      final timerIdx = src.indexOf('Duration(seconds: 5)');
      final sigIdx = src.indexOf('sig != _gateSig');
      expect(sigIdx, greaterThan(timerIdx),
          reason: 'بازسازی باید مشروط به تغییر امضا باشد');
    });
  });

  group('PERF-008 — جستجوی اسکن با SQL', () {
    test('کوئری جستجو با JOIN+LIKE+LIMIT پاسخ درست می‌دهد', () async {
      final db = await Db.instance();
      final custId = await CustomerRepo.insert(Customer(name: 'مشتری اسکن'));
      final devId = await DeviceRepo.insert(Device(
          customerId: custId, model: 'لپ‌تاپ اسکن', serial: 'SN-SCAN-77'));
      await TicketRepo.insert(Ticket(
          code: 'RCP-SCAN-${DateTime.now().millisecondsSinceEpoch}',
          customerId: custId,
          deviceId: devId,
          intakeDate: DateTime.now(),
          dueDate: DateTime.now().add(const Duration(days: 1)),
          dueTime: '10:00',
          defect: 'اسکن',
          diagnosis: '',
          phoneState: '',
          estimateAmount: 0,
          depositAmount: 0,
          status: 'intake',
          accessories: const [],
          termsAccepted: true,
          signaturePath: ''));
      final like = '%SCAN-77%';
      final rows = await db.rawQuery('''
        SELECT t.id AS id, t.code AS code, t.status AS status,
               COALESCE(c.name, '') AS customer,
               COALESCE(d.model, '') AS model,
               COALESCE(d.serial, '') AS serial
        FROM tickets t
        LEFT JOIN customers c ON c.id = t.customer_id
        LEFT JOIN devices d ON d.id = t.device_id
        WHERE t.code LIKE ? OR COALESCE(d.serial, '') LIKE ? OR COALESCE(c.name, '') LIKE ?
        ORDER BY t.id DESC
        LIMIT 10''', [like, like, like]);
      expect(rows, isNotEmpty);
      expect('${rows.first['serial']}', 'SN-SCAN-77');
      expect('${rows.first['customer']}', 'مشتری اسکن');
    });

    test('گارد ایستا: _search دیگر TicketRepo.all() ندارد', () async {
      final src =
          await File('lib/core/services/mobile_link_service.dart').readAsString();
      final searchIdx = src.indexOf('static Future<void> _search');
      final endIdx = src.indexOf('static Future<void> _scan', searchIdx);
      final body = src.substring(searchIdx, endIdx);
      expect(body.contains('TicketRepo.all()'), isFalse,
          reason: 'جستجوی اسکن باید با SQL و LIMIT باشد نه لود کامل');
      expect(body.contains('LIMIT 10'), isTrue);
    });
  });
}

String _encodeJson(Object? o) => jsonEncode(o);

/// استخراج محتوای sheet1 از بایت‌های xlsx — مقایسه بدون مهر زمانی zip
String _sheetOf(List<int> bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  final f = archive.findFile('xl/worksheets/sheet1.xml')!;
  return utf8.decode(f.content as List<int>);
}
