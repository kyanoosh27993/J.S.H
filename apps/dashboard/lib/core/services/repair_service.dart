/// v3.5 (فاز E) — سرویس ترمیم پس از بازیابی بک‌آپ قدیمی
/// بعد از بازیابی، رکوردهایی که الزامات اجباری نسخه فعلی را ندارند اسکن و
/// لیست می‌شوند؛ کاربر با کلیک روی هر سطر فیلدها را تکمیل می‌کند و سطر خودکار
/// از لیست خارج می‌شود. تا خالی شدن لیست، برنامه در repair-mode قفل است.
library;

import '../db/db.dart';
import '../repos.dart' show SettingsRepo;

/// تعریف یک الزام اجباری نسخه فعلی
class RequiredField {
  final String table;
  final String column;
  final String labelFa;
  const RequiredField(this.table, this.column, this.labelFa);
}

/// الزامات اجباری فعلی برنامه — مرجع هم برای فرم‌ها هم برای اسکن پس از بازیابی
const List<RequiredField> kRequiredFields = [
  RequiredField('customers', 'name', 'نام مشتری'),
  RequiredField('customers', 'phone', 'شماره تماس مشتری'),
  RequiredField('devices', 'model', 'مدل دستگاه'),
  RequiredField('tickets', 'code', 'شماره رسید سفارش'),
  RequiredField('tickets', 'defect', 'شرح عیب دستگاه'),
  RequiredField('invoices', 'number', 'شماره فاکتور'),
  RequiredField('invoices', 'total', 'مبلغ فاکتور'),
];

/// یک ردیف ناقص برای نمایش و رفع
class RepairItem {
  final String table;
  final int rowId;
  final String title; // برچسب سطر برای کاربر
  final List<RequiredField> missing;
  const RepairItem({
    required this.table,
    required this.rowId,
    required this.title,
    required this.missing,
  });
}

class RepairService {
  // ── پرچم repair-mode در settings ──
  static Future<bool> isRepairMode() async =>
      (await SettingsRepo.get('repair_mode')) == '1';

  static Future<void> setRepairMode(bool on, {String source = ''}) async {
    await SettingsRepo.set('repair_mode', on ? '1' : '0');
    await SettingsRepo.set('repair_source', source);
  }

  /// رکوردهای ناقص را از الزامات kRequiredFields اسکن می‌کند
  static Future<List<RepairItem>> scanIncomplete() async {
    final db = await Db.instance();
    final out = <RepairItem>[];
    // مشتریان
    final custs = await db.query('customers', orderBy: 'id ASC');
    for (final c in custs) {
      final missing = <RequiredField>[];
      final name = '${c['name'] ?? ''}'.trim();
      final phone = '${c['phone'] ?? ''}'.trim();
      if (name.isEmpty) {
        missing.add(kRequiredFields[0]);
      } else if (phone.isEmpty) {
        missing.add(kRequiredFields[1]);
      }
      if (missing.isNotEmpty) {
        out.add(RepairItem(
            table: 'customers',
            rowId: c['id'] as int,
            title: 'مشتری: ${name.isEmpty ? '(بی‌نام)' : name} — رکورد #${c['id']}',
            missing: missing));
      }
    }
    // دستگاه‌ها
    final devs = await db.query('devices');
    for (final d in devs) {
      if ('${d['model'] ?? ''}'.trim().isEmpty) {
        out.add(RepairItem(
            table: 'devices',
            rowId: d['id'] as int,
            title: 'دستگاه #${d['id']} — مدل ثبت نشده',
            missing: [kRequiredFields[2]]));
      }
    }
    // سفارش‌ها
    final tickets = await db.query('tickets');
    for (final t in tickets) {
      final missing = <RequiredField>[];
      if ('${t['code'] ?? ''}'.trim().isEmpty) missing.add(kRequiredFields[3]);
      if ('${t['defect'] ?? ''}'.trim().isEmpty) missing.add(kRequiredFields[4]);
      if (missing.isNotEmpty) {
        out.add(RepairItem(
            table: 'tickets',
            rowId: t['id'] as int,
            title: 'سفارش #${t['id']} — رسید/عیب ناقص',
            missing: missing));
      }
    }
    // فاکتورها
    final invs = await db.query('invoices');
    for (final i in invs) {
      final missing = <RequiredField>[];
      if ('${i['number'] ?? ''}'.trim().isEmpty) missing.add(kRequiredFields[5]);
      final total = ((i['total'] ?? 0) as num).toInt();
      if (total == 0) missing.add(kRequiredFields[6]);
      if (missing.isNotEmpty) {
        out.add(RepairItem(
            table: 'invoices',
            rowId: i['id'] as int,
            title: 'فاکتور #${i['id']} — شماره/مبلغ ناقص',
            missing: missing));
      }
    }
    return out;
  }

  /// تکمیل یک فیلد رکورد ناقص (رفع با کلیک)
  static Future<void> fixField(
      String table, int rowId, String column, Object? value) async {
    final db = await Db.instance();
    await db.update(table, {column: value},
        where: 'id=?', whereArgs: [rowId]);
  }
}
