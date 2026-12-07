/// نسخه ۳ — فاز ۴ (بند ۲۶ گزارش کاربر — قانون طلایی سینک):
/// ---------------------------------------------------------------------------
/// ویندوز مرجع داده است؛ هنگام ورود/جفت‌سازی اندروید کل داده ویندوز روی گوشی
/// می‌آید و هر ثبتِ گوشی با شناسه یکتای client_uuid به ویندوز تجمیع می‌شود —
/// بدون تداخل، بدون نادیده گرفتن، بدون هم‌پوشانی و بدون ثبت تکراری.
///
/// طراحی بدون گم شدن داده:
///  ۱) push اول: ردیف‌های محلیِ گوشی که client_uuid دارند و هنوز sync نشده‌اند
///     به PC می‌روند؛ PC بر اساس client_uuid idempotent ثبت می‌کند (INSERT یا
///     UPDATE — هیچ‌گاه تکراری نمی‌سازد) و شناسه‌های قطعی + ردیف‌های کامل را
///     برمی‌گرداند. گوشی ردیف موقت خودش را حذف و نسخه قطعی PC را می‌نشیند؛
///     به همین دلیل هیچ‌گاه id محلی با id سرور تصادم نمی‌کند.
///  ۲) pull دوم: کل جداول سرور به گوشی می‌آید و جایگزین می‌شود (به‌جز ردیف‌های
///     در انتظار push). ترتیب حذف فرزند→والد است تا FK هرگز نشکند.
///  ۳) زمان‌بندی: بعد از جفت‌سازی/ورود، هر ۳ دقیقه، و بعد از ثبت پذیرش.
library;

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../db/db.dart';
import '../repos.dart';
import 'mobile_link_service.dart';
import 'pair_service.dart';

/// وضعیت سینک برای UI
class SyncStatus {
  final DateTime? lastSync;
  final bool running;
  final String lastError;
  final int pendingCount;
  const SyncStatus({
    this.lastSync,
    this.running = false,
    this.lastError = '',
    this.pendingCount = 0,
  });
}

/// جداولی که گوشی می‌سازد و به PC پوش می‌شوند — با temp_id برای نگاشت FK
/// v3.6.6 (آیتم ۸) — پوش کامل شد: کالا، فروشنده، فاکتور و برگشت‌ها هم؛
/// «هر کاری در برنامه اندروید انجام می‌شود فقط و فقط روی دیتابیس ویندوز
/// ذخیره می‌شود» — شماره تکراری هم روی PC تخصیص تازه می‌گیرد (ضدتداخل).
const List<String> kSyncPushTables = [
  'parts',
  'vendors',
  'customers',
  'devices',
  'tickets',
  'ticket_items',
  'invoices',
  'sales_returns',
  'sales_return_items',
  'purchase_returns',
  'purchase_return_items',
  'payments',
  'reminders',
  'account_ops',
];

/// جداولی که کامل از PC کشیده می‌شوند (PC مرجع) — ترتیب حذف فرزند→والد
/// SEC-001 (v3.6.1): جدول users حذف شد — سرور دیگر users نمی‌فرستد و گوشی
/// هم دیگر users خود را در pull پاک نمی‌کند (ورود محلی گوشی سالم می‌ماند
/// و هش رمز کاربران PC هرگز به گوشی نمی‌رسد)
const List<String> kSyncPullTables = [
  'sales_return_items',
  'purchase_return_items',
  'ticket_items',
  'payments',
  'ticket_status_log',
  'invoices',
  'sales_returns',
  'purchase_returns',
  'reminders',
  'warranties',
  'warranty_records',
  'ledger',
  'account_ops',
  'overhead_costs',
  'purchase_items',
  'inventory_moves',
  'attachments',
  'tickets',
  'purchase_invoices',
  'devices',
  'customers',
  'parts',
  'units',
  'vendors',
  'warehouses',
  'cashboxes',
  'bank_accounts',
];

/// کلیدهای تنظیمات که از PC به گوشی می‌آیند — SEC-001: تک‌منبع در
/// MobileLinkService.kSyncSettingKeys (سرور فقط همین‌ها را می‌فرستد؛
/// فیلتر گوشی لایه دوم دفاعی است)
const List<String> kSyncSettingKeys = MobileLinkService.kSyncSettingKeys;

class SyncService {
  SyncService._();

  static final ValueNotifier<SyncStatus> status =
      ValueNotifier(const SyncStatus());

  static Timer? _timer;
  static bool _loopStarted = false;

  /// UUID یکتای محلی برای ردیف‌های ساخته‌شده روی گوشی
  static String newClientUuid() {
    final rnd = math.Random.secure();
    final hex = List.generate(16, (_) => rnd.nextInt(16).toRadixString(16)).join();
    return 'm${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}$hex';
  }

  /// زمان‌بندی خودکار — فقط اندروید: هر ۳ دقیقه + بعد از ثبت پذیرش
  /// در محیط تست (FLUTTER_TEST) لوپ نمی‌شود تا تایمر معلق نماند؛
  /// تست‌ها مستقیماً syncNow را صدا می‌زنند.
  static void startLoop() {
    if (_loopStarted) return;
    if (Platform.environment['FLUTTER_TEST'] == 'true') return;
    _loopStarted = true;
    _timer = Timer.periodic(const Duration(minutes: 3), (_) => syncNow());
  }

  static void stopLoop() {
    _timer?.cancel();
    _timer = null;
    _loopStarted = false;
  }

  static Future<void> _setStatus({
    bool? running,
    DateTime? lastSync,
    String lastError = '',
  }) async {
    final pending = await pendingCount();
    status.value = SyncStatus(
      running: running ?? status.value.running,
      lastSync: lastSync ?? status.value.lastSync,
      lastError: lastError,
      pendingCount: pending,
    );
  }

  /// تعداد ردیف‌های محلی در انتظار پوش
  static Future<int> pendingCount() async {
    final db = await Db.instance();
    var n = 0;
    for (final t in kSyncPushTables) {
      try {
        final r = await db.rawQuery(
            "SELECT COUNT(*) c FROM $t WHERE COALESCE(client_uuid,'') <> '' "
            "AND COALESCE(synced,0) = 0");
        n += (r.first['c'] ?? 0) as int;
      } catch (_) {}
    }
    return n;
  }

  /// نسخه ۳ — اختم client_uuid روی همه ردیف‌های محلیِ ساخته‌شده در گوشی —
  /// هر مسیر ثبت (پذیرش/صندوق/قلم‌ها/حواله…) پوشش داده می‌شود؛
  /// ردیف‌های کشیده‌شده از PC (synced=1) هرگز اختم نمی‌شوند تا
  /// برگشت تکراری به PC رخ ندهد (قانون بدون تداخل/تکرار).
  static Future<int> _stampPending() async {
    final db = await Db.instance();
    var n = 0;
    for (final t in kSyncPushTables) {
      try {
        final rows = await db.rawQuery(
            "SELECT id FROM $t WHERE COALESCE(client_uuid,'') = '' "
            "AND COALESCE(synced,0) = 0");
        for (final r in rows) {
          await db.update(t,
              {'client_uuid': newClientUuid(), 'synced': 0},
              where: 'id = ?', whereArgs: [r['id']]);
          n++;
        }
      } catch (_) {}
    }
    return n;
  }

  /// سینک کامل — push ردیف‌های محلی + pull کامل PC
  /// خروجی: پیام نتیجه برای UI
  static Future<String> syncNow({bool manual = false}) async {
    final host = await PairService.host();
    final token = await PairService.token();
    if (host == null || token == null) {
      return 'گوشی جفت‌سازی نشده است';
    }
    await _setStatus(running: true);
    try {
      await _stampPending();
      final pushed = await _pushPending(host, token);
      final pulled = await _pullAll(host, token);
      await SettingsRepo.set('last_sync_at',
          DateTime.now().toIso8601String());
      await _setStatus(running: false, lastSync: DateTime.now(), lastError: '');
      return 'سینک شد — ارسال: $pushed • دریافت: $pulled';
    } catch (e) {
      await _setStatus(running: false, lastError: '$e');
      return 'سینک ناموفق: $e';
    }
  }

  /// پوش ردیف‌های محلی — خروجی: تعداد ردیف ارسالی
  static Future<int> _pushPending(String host, String token) async {
    final db = await Db.instance();
    final pending = <String, List<Map<String, Object?>>>{};
    var total = 0;
    for (final t in kSyncPushTables) {
      try {
        final rows = await db.rawQuery(
            "SELECT * FROM $t WHERE COALESCE(client_uuid,'') <> '' "
            "AND COALESCE(synced,0) = 0");
        if (rows.isNotEmpty) {
          // temp_id = شناسه محلی — سرور نگاشت می‌کند
          pending[t] = [
            for (final r in rows)
              {...r, 'temp_id': r['id'], 'table': t}
          ];
          total += rows.length;
        }
      } catch (_) {}
    }
    if (total == 0) return 0;

    // فاز ۳ Commercial — پوش از کانال امن (پاکت AES-GCM با شمارنده)
    final res = await PairService.secureOp('sync/push', {'rows': pending});
    if (!res['ok']) {
      throw Exception(res['error'] ?? 'پوش ناموفق');
    }
    final ids = (res['ids'] ?? {}) as Map<String, dynamic>;
    final canonical = (res['canonical'] ?? {}) as Map<String, dynamic>;

    // جایگزینی ردیف‌های موقت با نسخه قطعی PC — در یک تراکنش
    // DB-003 (v3.6.1): PRAGMA foreign_keys=OFF همیشه در finally به ON برمی‌گردد —
    // شکست تراکنش هرگز اتصال را با FK خاموش رها نمی‌کند.
    await db.execute('PRAGMA foreign_keys = OFF');
    try {
      await db.transaction((txn) async {
        for (final t in kSyncPushTables) {
          final map = (ids[t] ?? {}) as Map<String, dynamic>;
          if (map.isEmpty) continue;
          // حذف نسخه محلی موقت
          for (final temp in map.keys) {
            await txn.delete(t, where: 'id = ?', whereArgs: [int.tryParse(temp)]);
          }
          // درج نسخه قطعی سرور
          for (final r in ((canonical[t] ?? []) as List)) {
            final row = Map<String, Object?>.from(r as Map);
            row['synced'] = 1;
            await txn.insert(t, row,
                conflictAlgorithm: ConflictAlgorithm.replace);
          }
        }
      });
    } finally {
      await db.execute('PRAGMA foreign_keys = ON');
    }
    return total;
  }

  /// pull کامل — جایگزینی همه جداول مرجع PC روی گوشی
  static Future<int> _pullAll(String host, String token) async {
    // فاز ۳ Commercial — pull از کانال امن
    final res = await PairService.secureOp('sync/pull');
    if (!res['ok']) {
      throw Exception(res['error'] ?? 'دریافت داده از PC ناموفق');
    }
    final tables = (res['tables'] ?? {}) as Map<String, dynamic>;
    final db = await Db.instance();
    var count = 0;
    // DB-003 (v3.6.1): بازگشت تضمینی foreign_keys=ON با finally
    await db.execute('PRAGMA foreign_keys = OFF');
    try {
      await db.transaction((txn) async {
        // حذف فرزند→والد؛ ردیف‌های منتظر push حفظ می‌شوند
        for (final t in kSyncPullTables) {
          try {
            final isPushTable = kSyncPushTables.contains(t);
            if (isPushTable) {
              await txn.execute(
                  "DELETE FROM $t WHERE NOT (COALESCE(client_uuid,'') <> '' "
                  "AND COALESCE(synced,0) = 0)");
            } else {
              await txn.execute('DELETE FROM $t');
            }
          } catch (_) {}
        }
        // درج ردیف‌های سرور به همان ترتیب فرزند→والد
        for (final t in kSyncPullTables) {
          final rows = (tables[t] ?? []) as List;
          for (final r in rows) {
            final row = Map<String, Object?>.from(r as Map);
            try {
              // ردیف‌های PC با synced=1 ثبت می‌شوند تا در اختم بعدی
              // به‌عنوان محلی اختم نشوند (بدون برگشت تکراری به PC)
              if (kSyncPushTables.contains(t) && row['synced'] == null) {
                row['synced'] = 1;
              }
              await txn.insert(t, row,
                  conflictAlgorithm: ConflictAlgorithm.replace);
              count++;
            } catch (_) {}
          }
        }
        // تنظیمات همگام — فقط کلیدهای مجاز
        final settings = (tables['settings'] ?? []) as List;
        for (final s in settings) {
          final row = Map<String, Object?>.from(s as Map);
          final key = row['key']?.toString() ?? '';
          if (kSyncSettingKeys.contains(key)) {
            await txn.insert('settings', row,
                conflictAlgorithm: ConflictAlgorithm.replace);
          }
        }
      });
    } finally {
      await db.execute('PRAGMA foreign_keys = ON');
    }
    return count;
  }
}
