/// لایه دسترسی به داده — ریپازیتوری‌های برنامه
library;

import 'db/db.dart';
import 'repos_accounting.dart' show AccountingService;
import 'services/warehouse_report_service.dart' show WarehouseReportService;
import 'models.dart';
import 'services/app_session.dart' show AppSession;
import 'services/auth_service.dart'
    show AuthUser, AuthService, kRoleCreator, kRoleAdmin, kRoleUser;
import 'services/supervisor_service.dart' show AuditRepo;
import 'services/sensitive_op_pin.dart' show SensitiveOpPin;
import 'package:shamsi_date/shamsi_date.dart' as j;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'utils.dart' show shamsiDate;

class SettingsRepo {
  static Future<Map<String, String>> all() async {
    final db = await Db.instance();
    final rows = await db.query('settings');
    return {
      for (final r in rows) (r['key'] as String): (r['value'] ?? '') as String,
    };
  }

  static Future<String> get(String key, [String def = '']) async {
    final db = await Db.instance();
    final rows = await db.query('settings', where: 'key = ?', whereArgs: [key]);
    if (rows.isEmpty) return def;
    return (rows.first['value'] ?? '') as String;
  }

  static Future<void> set(String key, String value) async {
    final db = await Db.instance();
    await db.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}

class CustomerRepo {
  static Future<int> insert(Customer c) async {
    final db = await Db.instance();
    return db.insert('customers', c.toMap());
  }

  static Future<void> update(Customer c) async {
    final db = await Db.instance();
    await db.update('customers', c.toMap(), where: 'id = ?', whereArgs: [c.id]);
  }

  static Future<List<Customer>> search(String q) async {
    final db = await Db.instance();
    final like = '%$q%';
    // بند ۱۰ — جستجو در همه فیلدهای مهم مشتری
    // v3.6.5 — برچسب‌های چندگانه (tags) و یادداشت (note) هم جستجو می‌شوند
    final rows = await db.query(
      'customers',
      where: q.isEmpty
          ? null
          : 'name LIKE ? OR phone LIKE ? OR national_id LIKE ? OR '
              'father_name LIKE ? OR tag LIKE ? OR tags LIKE ? OR '
              'address LIKE ? OR note LIKE ?',
      whereArgs:
          q.isEmpty ? null : [like, like, like, like, like, like, like, like],
      orderBy: 'id DESC',
      limit: 200,
    );
    return rows.map(Customer.fromMap).toList();
  }

  /// شمارش اسناد وابسته به مشتری (سفارش/فاکتور/پرداخت/گارانتی)
  static Future<int> docCountOf(int customerId) async {
    final db = await Db.instance();
    final rows = await db.rawQuery('''
      SELECT
        (SELECT COUNT(*) FROM tickets WHERE customer_id = ?) +
        (SELECT COUNT(*) FROM invoices i
          JOIN tickets t2 ON i.ticket_id = t2.id
          WHERE t2.customer_id = ?) AS n
    ''', [customerId, customerId]);
    return (rows.first['n'] ?? 0) as int;
  }

  /// v3.6.5 — حذف مشتری (آیتم ۳)
  /// مشتریِ دارای سند حذف نمی‌شود (فورس‌کی قدم‌ها FK دارد) — خطای روشن
  /// برمی‌گردد تا پیام روشن نمایش داده شود؛ مشتری بدون سند حذف می‌شود.
  static Future<bool> deleteIfNoDocs(int customerId) async {
    final db = await Db.instance();
    final docs = await docCountOf(customerId);
    if (docs > 0) return false;
    // دستگاه‌ها هم فرزند مشتری هستند — حذف آبشاری دستی قبل از والد
    await db
        .delete('devices', where: 'customer_id = ?', whereArgs: [customerId]);
    await db.delete('customers', where: 'id = ?', whereArgs: [customerId]);
    return true;
  }

  static Future<Customer?> byId(int id) async {
    final db = await Db.instance();
    final rows = await db.query('customers', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Customer.fromMap(rows.first);
  }

  /// نقشه id→نام همه مشتریان — برای کارتابل لیستی (قاعده ۱۱: یک کوئری به‌جای N+1)
  static Future<Map<int, String>> nameMap() async {
    final db = await Db.instance();
    final rows = await db.query('customers', columns: ['id', 'name']);
    return {
      for (final r in rows) (r['id'] as int): (r['name'] ?? '') as String,
    };
  }
}

class DeviceRepo {
  static Future<int> insert(Device d) async {
    final db = await Db.instance();
    return db.insert('devices', d.toMap());
  }

  static Future<Device?> byId(int id) async {
    final db = await Db.instance();
    final rows = await db.query('devices', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Device.fromMap(rows.first);
  }

  static Future<List<Device>> byCustomer(int customerId) async {
    final db = await Db.instance();
    final rows = await db.query('devices',
        where: 'customer_id = ?', whereArgs: [customerId], orderBy: 'id DESC');
    return rows.map(Device.fromMap).toList();
  }
}

class TicketRepo {
  static Future<int> insert(Ticket t) async {
    final db = await Db.instance();
    final id = await db.insert('tickets', t.toMap());
    return id;
  }

  static Future<void> update(Ticket t) async {
    t.updatedAt = DateTime.now().toIso8601String();
    final db = await Db.instance();
    await db.update('tickets', t.toMap(), where: 'id = ?', whereArgs: [t.id]);
  }

  /// v3.6.5 — ثبت امضای مشتری روی پذیرش (آیتم ۴)
  /// kind: '' خالی | image عکس | stylus قلم لمسی | fingerprint اثر انگشت
  static Future<void> updateSignature(int id, String path, String kind) async {
    final db = await Db.instance();
    await db.update(
      'tickets',
      {
        'signature_path': path,
        'signature_kind': kind,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// حذف کامل سفارش با وابستگی‌ها
  static Future<void> delete(int id) async {
    final db = await Db.instance();
    final t = await byId(id);
    if (t == null) return;
    final items = await db.query('ticket_items',
        columns: ['id'], where: 'ticket_id = ?', whereArgs: [id]);
    for (final it in items) {
      await db.delete('warranties',
          where: 'ticket_item_id = ?', whereArgs: [it['id']]);
    }
    await db.delete('invoices', where: 'ticket_id = ?', whereArgs: [id]);
    await db.delete('ticket_items', where: 'ticket_id = ?', whereArgs: [id]);
    await db.delete('payments', where: 'ticket_id = ?', whereArgs: [id]);
    await db
        .delete('ticket_status_log', where: 'ticket_id = ?', whereArgs: [id]);
    await db.delete('tickets', where: 'id = ?', whereArgs: [id]);
  }

  static Future<Ticket?> byId(int id) async {
    final db = await Db.instance();
    final rows = await db.query('tickets', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Ticket.fromMap(rows.first);
  }

  static Future<List<Ticket>> all({String? status}) async {
    final db = await Db.instance();
    final rows = await db.query('tickets',
        where: status == null ? null : 'status = ?',
        whereArgs: status == null ? null : [status],
        orderBy: 'id DESC');
    return rows.map(Ticket.fromMap).toList();
  }

  static Future<List<Ticket>> dueBetween(DateTime from, DateTime to) async {
    final db = await Db.instance();
    final rows = await db.query('tickets',
        where: 'due_date >= ? AND due_date < ? AND status != ?',
        whereArgs: [from.toIso8601String(), to.toIso8601String(), 'delivered'],
        orderBy: 'due_date ASC');
    return rows.map(Ticket.fromMap).toList();
  }

  static Future<String> nextCode() async {
    final db = await Db.instance();
    // بند ۱۲ نسخه ۳ — شماره رسید بر اساس تاریخ شمسی (مانند شماره فاکتور)
    // v3.6.6 (آیتم ۸) — بیشینه به‌جای شمارش: حذف سفارش‌ها دیگر شماره را
    // بازیافت نمی‌کند (سفارش جدید هرگز کد سفارش حذف‌شده را نگرفته و
    // تصادم UNIQUE رخ نمی‌دهد).
    final jd = j.Jalali.fromDateTime(DateTime.now());
    final prefix =
        'RCP-${jd.year}${jd.month.toString().padLeft(2, '0')}${jd.day.toString().padLeft(2, '0')}-';
    final rows = await db.rawQuery(
        "SELECT code FROM tickets WHERE code LIKE ? ORDER BY code DESC LIMIT 200",
        ['$prefix%']);
    var maxSeq = 0;
    for (final r in rows) {
      final code = (r['code'] ?? '') as String;
      final tail = code.substring(prefix.length);
      final n = int.tryParse(tail) ?? 0;
      if (n > maxSeq) maxSeq = n;
    }
    final n = maxSeq + 1;
    return '$prefix${n.toString().padLeft(3, '0')}';
  }

  /// تغییر وضعیت با ثبت کاربر، دلیل و واگذاری — فاز ۲ (بند ۸)
  /// userId = 0 یعنی سیستم (بدون کاربر — سازگاری با کدهای قبلی)
  static Future<void> changeStatus(int ticketId, String to,
      {int userId = 0,
      String reason = '',
      String note = '',
      int? assignTo}) async {
    final t = await byId(ticketId);
    if (t == null) return;
    final from = t.status;
    t.status = to;
    if (assignTo != null) {
      t.assignedTo = assignTo;
      t.assignedBy = userId;
      t.assignedAt = DateTime.now().toIso8601String();
    }
    await update(t);
    final db = await Db.instance();
    await db.insert('ticket_status_log', {
      'ticket_id': ticketId,
      'status': to, // ستون قدیمی — سازگاری با کد قبلی
      'from_status': from,
      'to_status': to,
      'reason': reason,
      'note': note,
      'user_id': userId,
      'assigned_to': assignTo,
      'created_at': DateTime.now().toIso8601String(),
    });
    await AuditRepo.log('status_change',
        'سفارش #$ticketId: $from ← $to — کاربر #$userId${reason.isEmpty ? '' : ' — دلیل: $reason'}');
  }

  static Future<List<Map<String, Object?>>> statusLog(int ticketId) async {
    final db = await Db.instance();
    return db.query('ticket_status_log',
        where: 'ticket_id = ?', whereArgs: [ticketId], orderBy: 'id ASC');
  }

  /// واگذاری بدون تغییر وضعیت — پذیرش‌کننده کار را به شخص خاص می‌سپارد (بند ۸)
  static Future<void> assign(int ticketId, int assignTo, int byUserId) async {
    final t = await byId(ticketId);
    if (t == null) return;
    t.assignedTo = assignTo;
    t.assignedBy = byUserId;
    t.assignedAt = DateTime.now().toIso8601String();
    await update(t);
    final db = await Db.instance();
    await db.insert('ticket_status_log', {
      'ticket_id': ticketId,
      'status': t.status,
      'from_status': t.status,
      'to_status': t.status,
      'reason': 'واگذاری سفارش به کاربر #$assignTo',
      'user_id': byUserId,
      'assigned_to': assignTo,
      'created_at': DateTime.now().toIso8601String(),
    });
    await AuditRepo.log('ticket_assign',
        'سفارش #$ticketId به کاربر #$assignTo واگذار شد — توسط #$byUserId');
  }

  /// قاعده بند ۸: برگشت وضعیت فقط توسط کاربری که آخرین تغییر را داده
  /// (مدیر و سازنده همیشه مجازند)
  static Future<bool> canRevert(int ticketId, AuthUser? u) async {
    if (u == null) return false;
    if (u.isAdmin) return true;
    final db = await Db.instance();
    final rows = await db.query('ticket_status_log',
        where: 'ticket_id = ?',
        whereArgs: [ticketId],
        orderBy: 'id DESC',
        limit: 1);
    if (rows.isEmpty) return false;
    return (rows.first['user_id'] ?? 0) == u.id;
  }

  /// گزارش عملکرد کاربران در بازه تاریخی (بند ۸ — مقایسه عملکرد)
  /// خروجی: نام، تعداد تغییر وضعیت، پذیرش، تحویل، وصولی، سهم درصدی
  /// v0.14.3 — اکانت سازنده در هیچ گزارشی نمایش داده نمی‌شود (بند ۱ نسخه ۳)
  static Future<List<Map<String, Object?>>> activityReport(
      String fromIso, String toIso) async {
    final db = await Db.instance();
    final rows = await db.rawQuery('''
      SELECT u.id, u.username, u.display_name, u.role,
        (SELECT COUNT(*) FROM ticket_status_log l
          WHERE l.user_id = u.id AND l.created_at >= ? AND l.created_at < ?
            AND l.from_status != l.to_status) AS changes,
        (SELECT COUNT(*) FROM ticket_status_log l
          WHERE l.user_id = u.id AND l.created_at >= ? AND l.created_at < ?
            AND l.to_status = 'intake') AS accepted,
        (SELECT COUNT(*) FROM ticket_status_log l
          WHERE l.user_id = u.id AND l.created_at >= ? AND l.created_at < ?
            AND l.to_status = 'delivered') AS delivered,
        (SELECT COUNT(*) FROM tickets t
          WHERE t.created_by = u.id AND t.created_at >= ? AND t.created_at < ?) AS intakes,
        (SELECT COALESCE(SUM(p.amount), 0) FROM payments p
          WHERE p.user_id = u.id AND p.created_at >= ? AND p.created_at < ?) AS collected
      FROM users u
      WHERE u.role != ?
      ORDER BY u.id ASC
    ''', [
      fromIso,
      toIso,
      fromIso,
      toIso,
      fromIso,
      toIso,
      fromIso,
      toIso,
      fromIso,
      toIso,
      kRoleCreator,
    ]);
    final total =
        rows.fold<int>(0, (s, r) => s + ((r['collected'] ?? 0) as int));
    return [
      for (final r in rows)
        {
          ...r,
          'share':
              total > 0 ? (((r['collected'] ?? 0) as int) * 100 / total) : 0.0,
        }
    ];
  }
}

/// ریپازیتوری کاربران و دسترسی‌ها — فاز ۲ (بند ۸ + قاعده ۱۲)
class UserRepo {
  /// فهرست کاربران — بدون هش رمز
  static Future<List<Map<String, Object?>>> list() async {
    final db = await Db.instance();
    return db.query('users',
        columns: [
          'id',
          'username',
          'display_name',
          'role',
          'is_active',
          'tags',
          'created_at',
          'updated_at',
        ],
        orderBy: 'id ASC');
  }

  /// v3.6.5 (آیتم ۲) — ثبت برچسب‌های کاربر/همکار (متن جدا با «،»)
  static Future<void> setTags(int id, List<String> tags) async {
    final db = await Db.instance();
    await db.update(
        'users',
        {
          'tags': tags.join('، '),
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id]);
  }

  static Future<Map<String, Object?>?> byUsernameRow(String username) async {
    final db = await Db.instance();
    final rows = await db.query('users',
        where: 'username = ?', whereArgs: [username.trim()], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  static Future<AuthUser?> byId(int id) async {
    final db = await Db.instance();
    final rows =
        await db.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    final r = rows.first;
    return AuthUser(
      id: r['id'] as int,
      username: (r['username'] ?? '') as String,
      displayName: (r['display_name'] ?? '') as String,
      role: (r['role'] ?? 'user') as String,
      isActive: ((r['is_active'] ?? 1) as int) == 1,
      perms: (await permsOf(id)).toSet(),
    );
  }

  /// نام نمایشی کاربر بر اساس شناسه — v0.14.3: برای اکانت سازنده رشته خالی
  /// برمی‌گردد تا نام «سازنده برنامه» در هیچ گزارش/تاریخچه‌ای ظاهر نشود
  /// (بند ۱ نسخه ۳؛ فراخوان‌ها به‌جای نام «—» یا «کاربر #N» نشان می‌دهند)
  static Future<String> displayNameOf(int id) async {
    final db = await Db.instance();
    final rows = await db.query('users',
        columns: ['username', 'display_name', 'role'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1);
    if (rows.isEmpty) return '';
    if ((rows.first['role'] ?? '') as String == kRoleCreator) return '';
    final dn = (rows.first['display_name'] ?? '') as String;
    return dn.isEmpty ? ((rows.first['username'] ?? '') as String) : dn;
  }

  /// افزودن کاربر — خروجی: (id یا null، پیام خطا)
  /// RBAC-002 (v3.6.1): actor غیرمدیر نمی‌تواند اکانت مدیر بسازد —
  /// حتی با مجوز page.users (بستن خود-ارتقای نقش از مسیر صفحه کاربران)
  static Future<(int?, String)> create({
    required String username,
    required String displayName,
    required String role,
    required String password,
    AuthUser? actor,
  }) async {
    final u = username.trim();
    if (u.isEmpty) return (null, 'نام کاربری الزامی است');
    if (password.length < 4) return (null, 'رمز عبور حداقل ۴ نویسه باشد');
    if (await byUsernameRow(u) != null) {
      return (null, 'این نام کاربری قبلاً ثبت شده است');
    }
    if (role == kRoleAdmin && actor != null && !actor.isAdmin) {
      await AuditRepo.log('rbac_escalation_blocked',
          'ایجاد اکانت مدیر توسط غیرمدیر (${actor.username}) رد شد — RBAC-002');
      return (null, 'ایجاد اکانت مدیر فقط توسط مدیر مجاز است');
    }
    final salt = AuthService.randomSalt();
    final db = await Db.instance();
    final now = DateTime.now().toIso8601String();
    final id = await db.insert('users', {
      'username': u,
      'display_name': displayName.trim(),
      'role': role,
      'salt': salt,
      // v2.5.1 — هاردنینگ: PBKDF2 برای همه کاربران جدید
      'password_hash': AuthService.strongHash(salt, password),
      'is_active': 1,
      'created_at': now,
      'updated_at': now,
    });
    await AuditRepo.log('user_create', 'کاربر "$u" با نقش $role ایجاد شد');
    return (id, '');
  }

  /// تغییر پروفایل — اکانت سازنده از بیرون قابل تغییر نیست (قاعده ۱۲)
  /// RBAC-002 (v3.6.1): تغییر نقش اکانت خود ممنوع است — کاربر دارای مجوز
  /// page.users نمی‌تواند خودش را مدیر کند (خود-ارتقا بسته شد)
  static Future<String?> updateProfile(
      {required int id,
      required String displayName,
      required String role,
      required bool isActive,
      required AuthUser? actor}) async {
    final db = await Db.instance();
    final rows =
        await db.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return 'کاربر یافت نشد';
    if ((rows.first['role'] ?? '') == kRoleCreator) {
      return 'اکانت سازنده قابل ویرایش نیست';
    }
    if (actor != null && actor.id == id && !isActive) {
      return 'نمی‌توانید اکانت خودتان را غیرفعال کنید';
    }
    final existingRole = (rows.first['role'] ?? kRoleUser) as String;
    if (actor != null && actor.id == id && role != existingRole) {
      await AuditRepo.log('rbac_escalation_blocked',
          'تغییر نقش اکانت خود توسط ${actor.username} رد شد — RBAC-002');
      return 'تغییر نقش اکانت خودتان مجاز نیست';
    }
    await db.update(
        'users',
        {
          'display_name': displayName.trim(),
          'role': role,
          'is_active': isActive ? 1 : 0,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id]);
    await AuditRepo.log('user_update', 'ویرایش کاربر #$id');
    return null;
  }

  /// تغییر نام کاربری — بند ۸: مدیر باید بتواند نام کاربری خودش را عوض کند
  static Future<String?> setUsername(
      {required int id,
      required String username,
      required AuthUser? actor}) async {
    final u = username.trim();
    if (u.isEmpty) return 'نام کاربری الزامی است';
    final db = await Db.instance();
    final rows =
        await db.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return 'کاربر یافت نشد';
    if ((rows.first['role'] ?? '') == kRoleCreator) {
      return 'نام کاربری اکانت سازنده قابل تغییر نیست';
    }
    final clash = await byUsernameRow(u);
    if (clash != null && (clash['id'] as int) != id) {
      return 'این نام کاربری قبلاً ثبت شده است';
    }
    await db.update(
        'users',
        {
          'username': u,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id]);
    await AuditRepo.log('user_rename',
        'تغییر نام کاربری #$id به «$u» — توسط ${actor?.username ?? '-'}');
    return null;
  }

  /// تغییر رمز — سازنده قابل تغییر نیست
  static Future<String?> setPassword(
      {required int id, required String password}) async {
    if (password.length < 4) return 'رمز عبور حداقل ۴ نویسه باشد';
    final db = await Db.instance();
    final rows =
        await db.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return 'کاربر یافت نشد';
    if ((rows.first['role'] ?? '') == kRoleCreator) {
      return 'رمز اکانت سازنده قابل تغییر نیست';
    }
    final salt = AuthService.randomSalt();
    await db.update(
        'users',
        {
          'salt': salt,
          // v2.5.1 — هاردنینگ: PBKDF2 برای تغییر رمز
          'password_hash': AuthService.strongHash(salt, password),
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id]);
    await AuditRepo.log('user_password', 'تغییر رمز کاربر #$id');
    return null;
  }

  /// حذف کاربر — سازنده هرگز حذف نمی‌شود (قاعده ۱۲)
  static Future<String?> delete(int id, {AuthUser? actor}) async {
    final db = await Db.instance();
    final rows =
        await db.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return 'کاربر یافت نشد';
    if ((rows.first['role'] ?? '') == kRoleCreator) {
      return 'اکانت سازنده قابل حذف نیست';
    }
    if (actor != null && actor.id == id) {
      return 'نمی‌توانید اکانت خودتان را حذف کنید';
    }
    await db.delete('user_permissions', where: 'user_id = ?', whereArgs: [id]);
    await db.delete('users', where: 'id = ?', whereArgs: [id]);
    await AuditRepo.log('user_delete', 'حذف کاربر #$id');
    return null;
  }

  static Future<List<String>> permsOf(int userId) async {
    final db = await Db.instance();
    final rows = await db.query('user_permissions',
        columns: ['perm_key'], where: 'user_id = ?', whereArgs: [userId]);
    return rows.map((r) => (r['perm_key'] ?? '') as String).toList();
  }

  static Future<void> setPerms(int userId, List<String> keys) async {
    final db = await Db.instance();
    await db
        .delete('user_permissions', where: 'user_id = ?', whereArgs: [userId]);
    for (final k in keys) {
      await db.insert('user_permissions', {'user_id': userId, 'perm_key': k});
    }
    await AuditRepo.log('user_perms',
        'دسترسی‌های کاربر #$userId به‌روزرسانی شد (${keys.length} کلید)');
  }
}

class TicketItemRepo {
  static Future<int> insert(TicketItem i) async {
    final db = await Db.instance();
    return db.insert('ticket_items', i.toMap());
  }

  static Future<List<TicketItem>> byTicket(int ticketId,
      [DatabaseExecutor? db]) async {
    // PKG-P1 (3.8.1) — پذیرش Executor: اجرای خواندن اقلام «درون» تراکنش صدور
    // فاکتور، نه روی اتصال مستقل (قاتل اتمیک بودن)
    final conn = db ?? await Db.instance();
    final rows = await conn.query('ticket_items',
        where: 'ticket_id = ?', whereArgs: [ticketId], orderBy: 'id ASC');
    return rows.map(TicketItem.fromMap).toList();
  }

  static Future<void> update(TicketItem i) async {
    // v0.12.5 — ویرایش قلم ثبت‌شده (اصلاح اشتباه)
    final db = await Db.instance();
    await db
        .update('ticket_items', i.toMap(), where: 'id = ?', whereArgs: [i.id]);
  }

  static Future<void> delete(int id) async {
    final db = await Db.instance();
    // PROD-002 (v3.6.1) — حذف قلم قطعه‌دار = برگشت موجودی به انبار؛
    // قبلاً قلم حذف می‌شد ولی حرکت خروج انبار باقی می‌ماند و کالا برگشت
    // نمی‌خورد (سکوت کامل). برگشت با همان قرارداد ترمیم بند ۲۱:
    // حذف نرم حرکت خروج مرجع + افزایش parts.qty — کارتکس/موجودی هم‌خوان
    // می‌مانند و ترمیم خودکار دوباره برنمی‌گرداند (بدون دوباره‌شماری).
    final rows = await db.query('ticket_items',
        where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return;
    final item = rows.first;
    final partId = item['part_id'] as int?;
    final ticketId = item['ticket_id'] as int?;
    final qty = ((item['qty'] ?? 0) as num).toInt();
    final itemName = '${item['description'] ?? ''}';
    int? stockReturned;
    await db.transaction((txn) async {
      await txn.delete('ticket_items', where: 'id = ?', whereArgs: [id]);
      if (partId != null && partId > 0 && qty > 0 && ticketId != null) {
        // حرکت خروج فروش متناظر همان قلم (آخرین حرکت با همان تعداد)
        final mv = await txn.query('inventory_moves',
            where:
                "part_id = ? AND ref_kind = 'sale' AND ref_id = ? AND kind = 'out' AND qty = ? AND COALESCE(is_deleted, 0) = 0",
            whereArgs: [partId, ticketId, qty],
            orderBy: 'id DESC',
            limit: 1);
        if (mv.isNotEmpty) {
          await txn.update('inventory_moves', {'is_deleted': 1},
              where: 'id = ?', whereArgs: [mv.first['id']]);
          await txn.rawUpdate(
              'UPDATE parts SET qty = COALESCE(qty, 0) + ? WHERE id = ?',
              [qty, partId]);
          stockReturned = mv.first['warehouse_id'] as int?;
        }
      }
    });
    if (stockReturned != null) {
      await AuditRepo.log(
          'item_delete_stock',
          'حذف قلم قطعه‌دار «$itemName» سفارش #$ticketId — $qty عدد به انبار '
              '#$stockReturned برگشت خورد (حذف نرم حرکت خروج — PROD-002)');
    }
  }

  /// جمع price*qty هر سفارش در یک کوئری — بهینه‌سازی عملکرد (قاعده ۱۱)
  static Future<Map<int, int>> sumsForAllTickets() async {
    final db = await Db.instance();
    final rows = await db.rawQuery(
        "SELECT ticket_id, COALESCE(SUM(price * qty), 0) AS s FROM ticket_items "
        "WHERE COALESCE(item_type, '') != 'damage' GROUP BY ticket_id");
    return {
      for (final r in rows) (r['ticket_id'] as int): (r['s'] as int),
    };
  }
}

class PaymentRepo {
  static Future<int> insert(Payment p) async {
    final db = await Db.instance();
    // v3.5 (BUG-04) — وجه وصولی از هر مسیر (بیعانه پذیرش، تسویه تحویل، تسویه صندوق)
    // باید به صندوق/بانک و دفتر حساب برسد؛ قبلا فقط ردیف payments ثبت می‌شد و
    // موجودی صندوق با واقعیت نمی‌خواند. receiveFromCustomer همه اثرها را
    // در یک تراکنش ثبت می‌کند (صندوق + account_ops + ledger + payments با op_id).
    final dest = (p.destKind.isNotEmpty ? p.destKind : p.method).trim();
    final isMoneyDest = dest == 'cashbox' || dest == 'bank' || dest == 'pos';
    if (isMoneyDest && p.ticketId > 0) {
      final t = await TicketRepo.byId(p.ticketId);
      var cname = '';
      int? custId;
      if (t != null) {
        custId = t.customerId;
        final c = await db.query('customers',
            columns: ['name'],
            where: 'id=?',
            whereArgs: [t.customerId],
            limit: 1);
        if (c.isNotEmpty) cname = '${c.first['name'] ?? ''}';
      }
      final opId = await AccountingService.receiveFromCustomer(
        customerId: custId,
        customerName: cname,
        amount: p.amount,
        source: dest,
        sourceId: p.destId,
        fishNo: p.fishNo,
        date: DateTime.now(),
        ticketId: p.ticketId,
        note: 'پرداخت ثبت‌شده از فرم سفارش',
        userId: p.userId,
        paymentKind: p.kind.isEmpty ? 'settle' : p.kind,
      );
      return opId;
    }
    if (isMoneyDest) {
      // دریافت وجه بدون سفارش — حرکت منبع + عملیات دستی + دفتر
      await AccountingService.receiveFromCustomer(
        customerId: null,
        customerName: '',
        amount: p.amount,
        source: dest,
        sourceId: p.destId,
        fishNo: p.fishNo,
        date: DateTime.now(),
        note: 'دریافت وجه بدون سفارش',
        userId: p.userId,
      );
      return 0;
    }
    return db.insert('payments', p.toMap());
  }

  static Future<List<Payment>> byTicket(int ticketId) async {
    final db = await Db.instance();
    final rows = await db.query('payments',
        where: 'ticket_id = ?', whereArgs: [ticketId], orderBy: 'id ASC');
    return rows.map(Payment.fromMap).toList();
  }

  static Future<int> paidSum(int ticketId, [DatabaseExecutor? db]) async {
    // PKG-P1 (3.8.1) — پذیرش Executor: خواندن پرداخت‌ها داخل تراکنش صدور فاکتور
    final conn = db ?? await Db.instance();
    final rows = await conn.rawQuery(
        'SELECT COALESCE(SUM(amount), 0) AS s FROM payments WHERE ticket_id = ?',
        [ticketId]);
    return (rows.first['s'] ?? 0) as int;
  }

  /// تجمیع یک‌باره برای همه سفارش‌ها — بهینه‌سازی عملکرد (قاعده ۱۱)
  static Future<Map<int, int>> paidSumForAll() async {
    final db = await Db.instance();
    final rows = await db.rawQuery(
        'SELECT ticket_id, COALESCE(SUM(amount), 0) AS s FROM payments GROUP BY ticket_id');
    return {
      for (final r in rows) (r['ticket_id'] as int): (r['s'] as int),
    };
  }
}

class ReminderRepo {
  static Future<int> insert(Reminder r) async {
    final db = await Db.instance();
    return db.insert('reminders', r.toMap());
  }

  static Future<List<Reminder>> pendingBefore(DateTime limit) async {
    final db = await Db.instance();
    final rows = await db.query('reminders',
        where: "status = 'pending' AND remind_at <= ?",
        whereArgs: [limit.toIso8601String()],
        orderBy: 'remind_at ASC');
    return rows.map(Reminder.fromMap).toList();
  }

  static Future<void> markShown(int id) async {
    final db = await Db.instance();
    await db.update('reminders', {'status': 'shown'},
        where: 'id = ?', whereArgs: [id]);
  }

  static Future<Reminder?> forTicket(int ticketId,
      {String type = 'delivery'}) async {
    final db = await Db.instance();
    final rows = await db.query('reminders',
        where: 'ticket_id = ? AND type = ?',
        whereArgs: [ticketId, type],
        limit: 1);
    return rows.isEmpty ? null : Reminder.fromMap(rows.first);
  }

  /// فاز ۹ — بند ۲۷: حذف یادآوری در انتظار از داخل برنامه
  static Future<void> delete(int id) async {
    final db = await Db.instance();
    await db.delete('reminders', where: 'id = ?', whereArgs: [id]);
  }
}

/// فاز ۹ — بند ۲۵: تنظیم قلم‌به‌قلم گارانتی (کاهش/ابطال/افزایش مدت)
/// هر تنظیم یک ردیف در warranty_adjusts؛ آخرین ردیف هر (ticket_id, item_id)
/// تاریخ پایان نمایشی را حاکم می‌کند. گارانتی سطح سفارش (warranty_records)
/// با itemId = null تنظیم می‌شود.
class WarrantyAdjustRepo {
  /// ثبت تنظیم + لاگ حسابرسی — خروجی: id ردیف
  static Future<int> add({
    required int ticketId,
    int? itemId,
    required DateTime oldEnd,
    required DateTime newEnd,
    required String action, // reduce | extend | void
    String reason = '',
    int userId = 0,
  }) async {
    final db = await Db.instance();
    final id = await db.insert(
      'warranty_adjusts',
      WarrantyAdjust(
        ticketId: ticketId,
        itemId: itemId,
        oldEnd: oldEnd,
        newEnd: newEnd,
        action: action,
        reason: reason,
        userId: userId == 0 ? null : userId,
      ).toMap(),
    );
    final target =
        itemId == null ? 'سفارش #$ticketId' : 'سفارش #$ticketId قلم #$itemId';
    final actFa = action == 'void'
        ? 'ابطال کامل'
        : action == 'extend'
            ? 'افزایش مدت'
            : 'کاهش مدت';
    await AuditRepo.log(
        'warranty_adjust',
        '$actFa گارانتی $target: ${shamsiDate(oldEnd)} ← ${shamsiDate(newEnd)}'
            '${reason.isEmpty ? '' : ' — دلیل: $reason'} — کاربر #$userId');
    return id;
  }

  /// آخرین تنظیم حاکم برای گارانتی سطح سفارش یا یک قلم خاص
  static Future<WarrantyAdjust?> latestFor(
      {required int ticketId, int? itemId}) async {
    final db = await Db.instance();
    final rows = await db.query(
      'warranty_adjusts',
      where: itemId == null
          ? 'ticket_id = ? AND item_id IS NULL'
          : 'ticket_id = ? AND item_id = ?',
      whereArgs: itemId == null ? [ticketId] : [ticketId, itemId],
      orderBy: 'id DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : WarrantyAdjust.fromMap(rows.first);
  }

  /// همه تنظیم‌های یک سفارش — برای زیرنویس ردیف‌ها
  static Future<List<WarrantyAdjust>> forTicket(int ticketId) async {
    final db = await Db.instance();
    final rows = await db.query('warranty_adjusts',
        where: 'ticket_id = ?', whereArgs: [ticketId], orderBy: 'id ASC');
    return rows.map(WarrantyAdjust.fromMap).toList();
  }
}

class LicenseRepo {
  static Future<LicenseState> load() async {
    final db = await Db.instance();
    final rows = await db.query('license_state', limit: 1);
    if (rows.isEmpty) {
      final fresh = LicenseState(
        firstRunAt: DateTime.now().toIso8601String(),
      );
      await db.insert('license_state', {
        'id': 1,
        'install_count': fresh.installCount,
        'first_run_at': fresh.firstRunAt,
        'report_status': 'pending',
      });
      return fresh;
    }
    return LicenseState.fromMap(rows.first);
  }

  static Future<void> save(LicenseState s) async {
    final db = await Db.instance();
    // UPSERT — رکورد ممکن است در نصب تازه هنوز ساخته نشده باشد
    await db.insert(
        'license_state',
        {
          'id': 1,
          'install_count': s.installCount,
          'fingerprint': s.fingerprint,
          'consented_at': s.consentedAt,
          'user_email': s.userEmail,
          'buyer_name': s.buyerName,
          'report_status': s.reportStatus,
          'report_sent_at': s.reportSentAt,
          'last_report_error': s.lastReportError,
          'hardware_report': s.hardwareReport,
          'first_run_at': s.firstRunAt,
          'activation_code': s.activationCode,
          'activation_expiry': s.activationExpiry,
          'activated_at': s.activatedAt,
          'last_seen_date': s.lastSeenDate,
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

/// ریپازیتوری فاکتور — فاز ۵ (بندهای ۱۲ و ۱۳)
/// شماره‌گذاری استاندارد: سال+روز ثبت (شمسی YYYYMMDD) + عدد افزاینده ۴ رقمی
/// که شروع آن در تنظیمات تعیین می‌شود؛ ابطال به‌جای حذف؛ حذف کامل فقط مدیر اصلی.
class InvoiceRepo {
  static const String kindPre = 'pre';
  static const String kindFinal = 'final';

  static Future<Map<int, Map<String, Object?>>> allByTicketMap() async {
    final db = await Db.instance();
    final rows = await db.query('invoices', orderBy: 'id DESC');
    return {for (final r in rows) (r['ticket_id'] as int): r};
  }

  /// شماره استاندارد — YYYYMMDD-#### (بند ۱۲)
  /// PKG-P1 (3.8.1) — پذیرش Executor: تولید شماره در محدوده تراکنش صدور،
  /// تا دو درخواست هم‌زمان هرگز شماره تکراری نگیرند.
  /// نکته قفل: خواندن تنظیمات هم «درون» همان Executor انجام می‌شود؛
  /// استفاده از Db.instance() داخل تراکنش = قفل مرگبار (قاتل قفل).
  static Future<String> nextNumber(String kind, [DatabaseExecutor? db]) async {
    final conn = db ?? await Db.instance();
    final now = DateTime.now();
    final jd = j.Jalali.fromDateTime(now);
    final datePrefix =
        '${jd.year}${jd.month.toString().padLeft(2, '0')}${jd.day.toString().padLeft(2, '0')}';
    final settingKey = kind == kindPre ? 'pre_invoice_start' : 'invoice_start';
    final settingRows = await conn.query('settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: [settingKey],
        limit: 1);
    final start = settingRows.isEmpty
        ? 1
        : (int.tryParse('${settingRows.first['value'] ?? '1'}') ?? 1);
    final rows = await conn.query('invoices',
        columns: ['number'],
        where: 'number LIKE ? AND kind = ?',
        whereArgs: ['$datePrefix-%', kind]);
    final maxSeq = rows.fold<int>(0, (mx, r) {
      final n = (r['number'] ?? '') as String;
      final seqPart = n.split('-').last;
      return mx < (int.tryParse(seqPart) ?? 0)
          ? (int.tryParse(seqPart) ?? 0)
          : mx;
    });
    final seq = start > maxSeq ? start : maxSeq + 1;
    return '$datePrefix-${seq.toString().padLeft(4, '0')}';
  }

  /// ساخت فاکتور از سفارش — پیش‌فاکتور یا قطعی
  /// فاز ۵b (بند ۱۲): پارامترهای اختیاری هزینه/تخفیف/خسارت + کاربر خسارت‌زننده
  /// و یادداشت سود — برای فاکتور قطعی از دیالوگ «صدور سند» پر می‌شود.
  ///
  /// PKG-P1 (3.8.1) — اتمیک‌سازی کامل: خواندن اقلام، محاسبه جمع، خواندن
  /// پرداخت‌ها، یافتن فاکتور موجود، تولید شماره یکتا، درج/به‌روزرسانی،
  /// محاسبه مانده و همگام‌سازی دفتر حساب — همه در «یک» تراکنش SQLite.
  /// قیدهای مالی: kind فقط pre/final، تخفیف و مبلغ منفی ممنوع، قلم خسارت
  /// اطلاعاتی از جمع فروش کنار، مانده با فرمول remainingOf (برگشت از فروش).
  static Future<int> createFromTicket({
    required Ticket ticket,
    required String kind,
    // R1-FIN-006 (4.0.1) — null = حفظ تخفیف موجود (فراخواننده‌هایی که
    // تخفیف پاس نمی‌دهند مثل پذیرش)؛ 0 = صفر کردن صریح تخفیف (بازصدور)
    int? discount,
    String note = '',
    int? cost,
    int? damage,
    int? damageUserId,
    String? profitNote,
  }) async {
    if (kind != kindPre && kind != kindFinal) {
      throw ArgumentError.value(
          kind, 'kind', 'نوع فاکتور فقط pre یا final است');
    }
    if ((discount ?? 0) < 0) {
      throw ArgumentError.value(discount, 'discount', 'تخفیف منفی مجاز نیست');
    }
    if (ticket.id == null || ticket.id! <= 0) {
      throw ArgumentError.value(ticket.id, 'ticket.id', 'سفارش ذخیره‌نشده');
    }
    final db = await Db.instance();
    int createdOrUpdatedInvoiceId = 0;
    String auditNumber = '';
    String auditKindLabel = '';
    await db.transaction((txn) async {
      // ۱) اعتبارسنجی سفارش + خواندن اقلام داخل تراکنش
      final trows = await txn.query('tickets',
          columns: ['id', 'estimate_amount'],
          where: 'id = ?',
          whereArgs: [ticket.id!],
          limit: 1);
      if (trows.isEmpty) {
        throw StateError('سفارش #${ticket.id} برای صدور فاکتور یافت نشد');
      }
      final items = await TicketItemRepo.byTicket(ticket.id!, txn);
      // قلم «خسارت» اطلاعاتی است و در جمع حساب نمی‌شود (بند ۱۰.۶۹)
      final sum = items
          .where((i) => i.countsInTotal)
          .fold<int>(0, (s, i) => s + i.price * i.qty);
      final total = sum > 0 ? sum : ticket.estimateAmount;
      if (total < 0) {
        throw StateError('مبلغ کل فاکتور منفی مجاز نیست (جمع اقلام: $sum)');
      }
      // ۲) پرداخت‌های سفارش داخل همان تراکنش
      final paid = await PaymentRepo.paidSum(ticket.id!, txn);
      // ۳) فاکتور موجود برای همین سفارش + همین نوع
      final existing = await txn.query('invoices',
          where: 'ticket_id = ? AND kind = ?',
          whereArgs: [ticket.id!, kind],
          limit: 1);
      if (existing.isNotEmpty) {
        // فاز ۵ — سند موجود به‌روز می‌شود (جمع/پرداخت/مانده) نه تکراری
        final id = existing.first['id'] as int;
        final disc =
            discount ?? (existing.first['discount'] ?? 0) as int;
        final upd = <String, Object?>{
          'total': total,
          // نسخه ۲.۵.۱ — رفع باگ حسابداری: تخفیفِ پاس‌شده در شاخه به‌روزرسانی
          // فقط برای محاسبه مانده به‌کار می‌رفت و هرگز در سند ذخیره نمی‌شد؛
          // نتیجه: پیش‌فاکتورِ موجود تخفیف را نشان نمی‌داد و مبلغ نهایی غلط بود
          'discount': disc,
          'paid': paid,
          // نسخه ۴ — مانده با لحاظ برگشت‌های ثبت‌شده
          'remaining': InvoiceRepo.remainingOf(
              total: total,
              discount: disc,
              paid: paid,
              returned: ((existing.first['returned'] ?? 0) as num).toInt(),
              refunded: ((existing.first['refunded'] ?? 0) as num).toInt()),
        };
        if (cost != null) upd['cost'] = cost;
        if (damage != null) {
          upd['damage'] = damage;
          if (damageUserId != null) upd['damage_user'] = damageUserId;
        }
        if (profitNote != null && profitNote.isNotEmpty) {
          upd['profit_note'] = profitNote;
        }
        upd['updated_at'] = DateTime.now().toIso8601String();
        await txn.update('invoices', upd, where: 'id = ?', whereArgs: [id]);
        // v3.5 (BUG-01) — sync بدهکاری دفتر حساب با مبلغ جدید فاکتور قطعی
        // FIN-009 (v3.6.1) — بدهکاری = خالص (کل − تخفیف) — دفتر با فاکتور سازگار
        if (kind == kindFinal) {
          await InvoiceRepo._syncSaleLedger(
            txn: txn,
            invoiceId: id,
            ticketId: ticket.id!,
            customerId: ticket.customerId,
            customerName:
                await InvoiceRepo._customerNameOf(ticket.customerId, txn),
            netAmount: total - disc,
          );
        }
        createdOrUpdatedInvoiceId = id;
        auditNumber = '${existing.first['number'] ?? ''}';
      } else {
        // ۴) تولید شماره یکتا در محدوده تراکنش + درج
        final number = await nextNumber(kind, txn);
        final id = await txn.insert('invoices', {
          'ticket_id': ticket.id!,
          'number': number,
          'total': total,
          'discount': discount ?? 0,
          'paid': paid,
          'remaining': (total - (discount ?? 0)) - paid,
          'issued_at': DateTime.now().toIso8601String(),
          'pdf_path': '',
          'kind': kind,
          'status': 'active',
          'cancelled_at': '',
          'cancel_reason': '',
          'note': note,
          'cost': cost ?? 0,
          'damage': damage ?? 0,
          if (damageUserId != null) 'damage_user': damageUserId,
          'profit_note': profitNote ?? '',
          'updated_at': DateTime.now().toIso8601String(),
        });
        // v3.5 (BUG-01) — بدهکاریِ فروش قطعی به دفتر حساب مشتری پست می‌شود
        // FIN-009 (v3.6.1) — بدهکاری = خالص (کل − تخفیف)
        if (kind == kindFinal) {
          await InvoiceRepo._syncSaleLedger(
            txn: txn,
            invoiceId: id,
            ticketId: ticket.id!,
            customerId: ticket.customerId,
            customerName:
                await InvoiceRepo._customerNameOf(ticket.customerId, txn),
            netAmount: total - (discount ?? 0),
          );
        }
        createdOrUpdatedInvoiceId = id;
        auditNumber = number;
      }
      auditKindLabel = kind == kindPre ? 'پیش‌فاکتور' : 'فاکتور';
    });
    // فقط پس از Commit موفق — رویداد حسابرسی خارج از تراکنش (قاعده پروژه)
    await AuditRepo.log('invoice_create',
        '$auditKindLabel $auditNumber برای سفارش #${ticket.id} ثبت شد (تراکنش اتمیک PKG-P1)');
    return createdOrUpdatedInvoiceId;
  }

  /// v3.5 — نام مشتری برای ردیف دفتر حساب
  /// PKG-P1 (3.8.1) — پذیرش Executor برای اجرای درون تراکنش
  static Future<String> _customerNameOf(int? customerId,
      [DatabaseExecutor? db]) async {
    if (customerId == null || customerId == 0) return '';
    final conn = db ?? await Db.instance();
    final r = await conn.query('customers',
        columns: ['name'], where: 'id=?', whereArgs: [customerId], limit: 1);
    return r.isNotEmpty ? '${r.first['name'] ?? ''}' : '';
  }

  /// سود خالص فاکتور (بند ۱۲) — جمع منهای تخفیف، هزینه و خسارت
  static int netProfitOf(Map<String, Object?> inv) =>
      ((inv['total'] ?? 0) as int) -
      ((inv['discount'] ?? 0) as int) -
      ((inv['cost'] ?? 0) as int) -
      ((inv['damage'] ?? 0) as int);

  /// v3.5 (BUG-01) — سیم‌کشی دفتر حساب: بدهکاریِ فاکتور فروش قطعی به ledger پست می‌شود
  /// (قبلا postSaleInvoice مرده بود و مشتری بدهکارِ واقعی «طلبکار» دیده می‌شد).
  /// ایده‌مپوتنت: ردیف ref_kind='sale' برای همین فاکتور موجود است؟ فقط مبلغ sync می‌شود.
  /// PKG-P1 (3.8.1) — پذیرش Executor: اگر txn داده شود همگام‌سازی «درون»
  /// تراکنش صدور انجام می‌شود؛ بدون txn، مسیر مستقل قبلی (پس از تراکنش).
  static Future<void> _syncSaleLedger({
    DatabaseExecutor? txn,
    required int invoiceId,
    required int ticketId,
    required int? customerId,
    required String customerName,
    required int netAmount, // FIN-009 — بدهکاری = خالص (کل − تخفیف)
  }) async {
    final args = (
      customerId: customerId,
      customerName: customerName,
      netAmount: netAmount,
      date: DateTime.now(),
      ticketId: ticketId,
      invoiceId: invoiceId,
    );
    if (txn != null) {
      await AccountingService.postSaleInvoiceInside(txn,
          customerId: args.customerId,
          customerName: args.customerName,
          netAmount: args.netAmount,
          date: args.date,
          ticketId: args.ticketId,
          invoiceId: args.invoiceId);
    } else {
      await AccountingService.postSaleInvoice(
          customerId: args.customerId,
          customerName: args.customerName,
          netAmount: args.netAmount,
          date: args.date,
          ticketId: args.ticketId,
          invoiceId: args.invoiceId);
    }
  }

  /// FIN-009 (v3.6.1) — مشتریِ سفارش برای sync دفتر پس از تغییر تخفیف
  static Future<int?> _customerIdOfTicket(int ticketId) async {
    if (ticketId <= 0) return null;
    final db = await Db.instance();
    final r = await db.query('tickets',
        columns: ['customer_id'],
        where: 'id=?',
        whereArgs: [ticketId],
        limit: 1);
    return r.isEmpty ? null : (r.first['customer_id'] as int?);
  }

  /// FIN-009 (v3.6.1) — نام مشتریِ سفارش برای sync دفتر
  static Future<String> _customerNameOfTicket(int ticketId) async {
    final cid = await _customerIdOfTicket(ticketId);
    return _customerNameOf(cid);
  }

  /// مانده واقعی فاکتور — نسخه ۴ (فاز ۲): با لحاظ برگشت از فروش
  /// مانده = (جمع - تخفیف - ارزش اقلام برگشتی) - (پرداختی - وجه بازگشتی)
  /// بدون برگشت همان فرمول قدیمی است (returned/refunded صفر) — سازگاری کامل.
  static int remainingOf({
    required int total,
    required int discount,
    required int paid,
    int returned = 0,
    int refunded = 0,
  }) =>
      (total - discount - returned) - (paid - refunded);

  /// مانده از ردیف دیتابیس فاکتور (ستون‌های returned/refunded اختیاری —
  /// بانک‌های قدیمی بدون مهاجرت هم کار می‌کنند)
  static int remainingOfRow(Map<String, Object?> inv) => remainingOf(
        total: ((inv['total'] ?? 0) as num).toInt(),
        discount: ((inv['discount'] ?? 0) as num).toInt(),
        paid: ((inv['paid'] ?? 0) as num).toInt(),
        returned: ((inv['returned'] ?? 0) as num).toInt(),
        refunded: ((inv['refunded'] ?? 0) as num).toInt(),
      );

  /// اصلاح مبالغ فاکتور — بند ۱۲: هر تغییر با لاگ قدیمی/جدید برای مدیر سیستم
  static Future<void> updateFinancials(
    int id, {
    required int cost,
    required int discount,
    required int damage,
    int? damageUserId,
    String profitNote = '',
    int userId = 0,
  }) async {
    final db = await Db.instance();
    final rows =
        await db.query('invoices', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return;
    final r = rows.first;
    final total = (r['total'] ?? 0) as int;
    final paid = (r['paid'] ?? 0) as int;
    final oldCost = (r['cost'] ?? 0) as int;
    final oldDiscount = (r['discount'] ?? 0) as int;
    final oldDamage = (r['damage'] ?? 0) as int;
    await db.update(
        'invoices',
        {
          'cost': cost,
          'discount': discount,
          'damage': damage,
          if (damageUserId != null) 'damage_user': damageUserId,
          'profit_note': profitNote,
          // نسخه ۴ — مانده با فرمول فاز ۲ (برگشت از فروش لحاظ می‌شود) —
          // قبلاً فرمول قدیم برگشتی/وجه برگشتی را از مانده پاک می‌کرد
          'remaining': remainingOf(
            total: total,
            discount: discount,
            paid: paid,
            returned: ((r['returned'] ?? 0) as num).toInt(),
            refunded: ((r['refunded'] ?? 0) as num).toInt(),
          ),
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id]);
    await AuditRepo.log(
        'invoice_cost_edit',
        'فاکتور #$id — قبلی: هزینه $oldCost، تخفیف $oldDiscount، خسارت $oldDamage / '
            'جدید: هزینه $cost، تخفیف $discount، خسارت $damage — کاربر #$userId');
  }

  /// فقط فاکتورهای فعال (غیر ابطالی) به‌ازای هر سفارش — بند ۲۳:
  /// فاکتور ابطالی نباید در صندوق/تسویه دیده شود.
  static Future<Map<int, Map<String, Object?>>> activeByTicketMap() async {
    final db = await Db.instance();
    final rows = await db.query('invoices',
        where: "COALESCE(status, '') != 'cancelled'", orderBy: 'id DESC');
    return {for (final r in rows) (r['ticket_id'] as int): r};
  }

  /// ابطال — هیچ فاکتوری حذف نمی‌شود (بند ۱۳)
  ///
  /// PKG-P2 (3.8.1) — تراکنشی + ایده‌مپوتنت (فاز ۲ پرامپت ممیزی):
  /// ۱) همه گام‌ها در یک تراکنش SQLite — شکست هر گام = Rollback کامل.
  /// ۲) سند غایب → false؛ سند قبلاً ابطالی → false بدون هیچ سند معکوس جدید.
  /// ۳) تغییر وضعیت با CAS شرطی (`WHERE status != 'cancelled'`) درون تراکنش؛
  ///    وارون‌سازی فقط پس از موفقیت CAS — دو درخواست هم‌زمان هرگز دوبار
  ///    موجودی را برنمی‌گرداند و ردیف معکوس تکراری نمی‌سازد.
  /// ۴) هر سند معکوس کلید یکتا و قطعی به‌ازای «ردیف منبع» می‌گیرد:
  ///    `invoice_cancel:{invoiceId}:m{moveId}` / `:l{ledgerId}` — ستون
  ///    reverse_of + ایندکس پارشیال یکتا (مهاجرت PKG-P2) جلوی وارون دوبلهٔ
  ///    همان ردیف را حتی از مسیر دیگر می‌گیرد و ردیابی کامل به سند اصلی دارد.
  /// ۵) ردیف منبعی که قبلاً وارونِ زنده دارد (سابقه ابطال+restore) دوباره
  ///    وارون نمی‌شود — وارون قبلی در بانک معتبر است؛ دوباره‌برگشت ممنوع.
  /// ۶) فقط گردش‌های خروج زنده (`is_deleted=0`) وارون می‌شوند؛ گردش‌های
  ///    حذف‌شده (حذف نرم قلم — PROD-002) دوباره به انبار برنمی‌گردند.
  /// برگشت: true = ابطال این فراخوانی انجام شد؛ false = غایب/قبلاً ابطالی.
  static Future<bool> cancel(int id, String reason, {int userId = 0}) async {
    final db = await Db.instance();
    var cancelledHere = false;
    await db.transaction((txn) async {
      final rows =
          await txn.query('invoices', where: 'id=?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) return; // سند وجود ندارد — نتیجه مشخص
      final inv = rows.first;
      final st0 = "${inv['status'] ?? 'active'}";
      // PKG-P9 (فاز ۹ — JSH-FIN-002): سند superseded (مهاجرت 002) هم قابل
      // ابطال نیست — گارد قدیمی فقط cancelled را می‌شناخت
      if (st0 == 'cancelled' || st0 == 'superseded') {
        return; // قبلاً باطل/جایگزین‌شده — بدون سند معکوس جدید
      }
      final cancelledAt = DateTime.now().toIso8601String();
      final changed = await txn.update(
          'invoices',
          {
            'status': 'cancelled',
            'cancelled_at': cancelledAt,
            'cancel_reason': reason,
          },
          where: "id = ? AND COALESCE(status, '') != 'cancelled'",
          whereArgs: [id]);
      if (changed != 1) return; // درخواست هم‌زمان این‌طرف ابطال کرد
      cancelledHere = true;
      // وارون گردش‌های خروج انبار فروشِ سفارشِ همین فاکتور
      final tid = inv['ticket_id'] as int?;
      if (tid != null) {
        final moves = await txn.query('inventory_moves',
            where:
                "kind='out' AND ref_kind='sale' AND ref_id=? AND COALESCE(is_deleted, 0) = 0",
            whereArgs: [tid]);
        final touched = <int>{};
        // R7-PERF-003 (4.0.2) — N+1 حذف شد: کلیدهای وارونِ موجود یکجا
        // (پرس‌وجوی هر ردیف در حلقه = ده‌ها پرس‌وجو در ابطال)
        final rkeys = [
          for (final mv in moves) 'invoice_cancel:$id:m${mv['id']}',
        ];
        final existingReverses = <String>{};
        for (var i = 0; i < rkeys.length; i += 500) {
          final chunk = rkeys.sublist(
              i, i + 500 > rkeys.length ? rkeys.length : i + 500);
          final ph = List.filled(chunk.length, '?').join(',');
          final er = await txn.query('inventory_moves',
              columns: ['reverse_of'],
              where: 'reverse_of IN ($ph)',
              whereArgs: chunk);
          existingReverses.addAll(er.map((r) => '${r['reverse_of']}'));
        }
        for (final mv in moves) {
          final moveId = mv['id'] as int;
          final key = 'invoice_cancel:$id:m$moveId';
          // وارونِ زنده قبلی برای همین ردیف؟ (سابقه ابطال+restore) — skip
          if (existingReverses.contains(key)) continue;
          final m = Map<String, Object?>.from(mv)..remove('id');
          m['kind'] = 'in';
          m['note'] = 'ابطال فاکتور #$id — وارون خروج انبار';
          m['date'] = cancelledAt;
          m['reverse_of'] = key;
          await txn.insert('inventory_moves', m);
          final pid = mv['part_id'] as int?;
          if (pid != null) touched.add(pid);
        }
        for (final pid in touched) {
          await WarehouseReportService.recalcPartQty(txn, pid);
        }
      }
      // وارون ردیف‌های بدهکاری دفتر حساب فروش همین فاکتور
      // PKG-P9 (فاز ۹ — JSH-FIN-001): فقط بدهکاری اصلی فاکتور وارون شود؛
      // قلم‌های credit (دریافت/پرداخت) زیر ref_kind='sale' با refId
      // متفاوت ثبت می‌شوند و نباید با ابطال فاکتور خنثی شوند
      final lrows = await txn.query('ledger',
          where: "ref_kind='sale' AND ref_id=? AND COALESCE(debit,0) > 0",
          whereArgs: [id]);
      for (final l in lrows) {
        final key = 'invoice_cancel:$id:l${l['id']}';
        final already = await txn.query('ledger',
            where: 'reverse_of = ?', whereArgs: [key], limit: 1);
        if (already.isNotEmpty) continue; // وارون قبلی معتبر است
        await txn.insert('ledger', {
          'party_type': l['party_type'],
          'party_id': l['party_id'],
          'party_name': l['party_name'],
          'date': cancelledAt,
          'debit': l['credit'],
          'credit': l['debit'],
          'description': 'ابطال فاکتور #$id — وارون ${l['description']}',
          'ref_kind': 'sale_cancel',
          'ref_id': id,
          'reverse_of': key,
          'user_id': userId,
          'created_at': cancelledAt,
        });
      }
    });
    if (cancelledHere) {
      // رویداد حسابرسی پس از Commit موفق (خارج از تراکنش)
      await AuditRepo.log('invoice_cancel',
          'ابطال فاکتور #$id با دلیل: $reason — کاربر #$userId');
    }
    return cancelledHere;
  }

  /// بازگردانی از ابطال — برای اشتباه ابطال
  /// v2.2 (مورد ۱۰) — انتقال سند قطعی به پیش‌فاکتور + برگشت سفارش به
  /// «آماده تحویل» با لاگ حسابرسی
  static Future<void> convertToPre(int id, {int userId = 0}) async {
    final db = await Db.instance();
    final rows =
        await db.query('invoices', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) throw Exception('سند یافت نشد');
    final inv = rows.first;
    final ticketId = inv['ticket_id'] as int;
    // PKG-P1 (3.8.1) — تبدیل به پیش‌فاکتور نباید با پیش‌فاکتور فعالِ همان
    // سفارش تزاحم یکتایی (ticket_id, kind) بسازد
    if ((inv['kind'] ?? '') != kindPre) {
      final dup = await db.query('invoices',
          where:
              "ticket_id = ? AND kind = ? AND id != ? AND COALESCE(status, '') != 'cancelled'",
          whereArgs: [ticketId, kindPre, id],
          limit: 1);
      if (dup.isNotEmpty) {
        throw StateError(
            'پیش‌فاکتور فعال #${dup.first['id']} برای این سفارش موجود است — انتقال مجاز نیست');
      }
    }
    await db.update('invoices',
        {'kind': kindPre, 'updated_at': DateTime.now().toIso8601String()},
        where: 'id = ?', whereArgs: [id]);
    await TicketRepo.changeStatus(ticketId, 'ready',
        userId: userId, reason: 'انتقال فاکتور به پیش‌فاکتور');
    await AuditRepo.log('invoice_to_pre',
        'فاکتور #$id سفارش #$ticketId به پیش‌فاکتور منتقل شد — کاربر #$userId');
  }

  /// بازگردانی از ابطال — برای اشتباه ابطال
  /// v2.2 (مورد ۱۰) — برگشت سند به فعال؛ PKG-P1 (3.8.1) گارد تزاحم.
  /// PKG-P1 (3.8.1) — برگشت null = موفق؛ پیام خطا = رد عملیات (قرارداد deleteFully)
  ///
  /// R10/FIN-004 (4.2.0) — مکانیزم «وارونِ وارون‌ها» (reversals-of-reversals):
  /// پیش از این، بازگردانی وضعیت را فعال می‌کرد ولی اثر مالی سند صفر می‌ماند
  /// (سند فعالِ بی‌اثر — یافتهٔ FIN-004 ممیزی). حالا بازگردانی، به‌جای دست‌زدن
  /// به ردیف‌های ابطالِ موجود (که بازگردانی دوبل انبار/دفتر می‌سازد)، برای هر
  /// ردیف وارونِ زندهٔ ابطال یک «وارونِ وارون» با کلید یکتا درج می‌کند — اثر
  /// مالی/انباری سند برمی‌گردد و دفتر متوازن می‌ماند:
  ///   ledger:    ردیف‌های ref_kind='sale_cancel' این فاکتور → سطر معکوس
  ///              (بدهکار↔بستانکار) با reverse_of='invoice_uncancel:{id}:l{rowId}'
  ///   انبار:     گردش‌های وارون ابطال (reverse_of LIKE 'invoice_cancel:{id}:m%'
  ///              و is_deleted=0) → گردش out آینه‌ای با
  ///              reverse_of='invoice_uncancel:{id}:m{moveId}' + بازمحاسبه موجودی
  /// قواعد: همه در یک تراکنش + CAS (فقط گذار cancelled→active وارونِ وارون
  /// می‌سازد) + ایده‌مپوتنت در چرخهٔ ابطال↔بازگردانی مکرر (کلیدها یکتا؛
  /// ایندکس جزئی reverse_of پشتیبان است) + وارونِ حذف‌شده (is_deleted=1) دوباره
  /// اعمال نمی‌شود.
  static Future<void> restore(int id, {int userId = 0}) async {
    final db = await Db.instance();
    var restoredHere = false;
    var reappliedLedger = 0;
    var reappliedMoves = 0;
    await db.transaction((txn) async {
      final rows =
          await txn.query('invoices', where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) return;
      final r = rows.first;
      final kind = (r['kind'] ?? '') as String;
      final ticketId = (r['ticket_id'] ?? 0) as int;
      if (kind == kindPre || kind == kindFinal) {
        // قید یکتایی فعال به‌ازای (سفارش، نوع) — بازگردانی نباید سند فعال
        // دیگری از همان نوع بسازد (تخلف از ایندکس PKG-P1)
        final dup = await txn.query('invoices',
            where:
                "ticket_id = ? AND kind = ? AND id != ? AND COALESCE(status, '') != 'cancelled'",
            whereArgs: [ticketId, kind, id],
            limit: 1);
        if (dup.isNotEmpty) {
          await AuditRepo.log('invoice_restore_rejected',
              'بازگردانی فاکتور #$id رد شد — سند فعال #${dup.first['id']} از همین نوع برای سفارش #$ticketId موجود است');
          throw StateError(
              'سند فعال دیگری از همین نوع برای این سفارش موجود است — بازگردانی مجاز نیست');
        }
      }
      // CAS — فقط گذار واقعی cancelled→active وارونِ وارون می‌سازد؛ دو درخواست
      // هم‌زمان دقیقا یکی اثر مالی می‌گذارد
      final changed = await txn.update(
          'invoices',
          {
            'status': 'active',
            'cancelled_at': '',
            'cancel_reason': '',
          },
          where: "id = ? AND COALESCE(status, '') = 'cancelled'",
          whereArgs: [id]);
      if (changed != 1) return; // فعال/جایگزین‌شده/غایب — هیچ اثر مالی ساخته نمی‌شود
      restoredHere = true;
      final now = DateTime.now().toIso8601String();

      // ── وارونِ وارون‌های دفتر (ردیف‌هایی که ابطال ساخته بود) ──
      final cancelLedger = await txn.query('ledger',
          where: "ref_kind = 'sale_cancel' AND ref_id = ?", whereArgs: [id]);
      for (final l in cancelLedger) {
        final key = 'invoice_uncancel:$id:l${l['id']}';
        final already = await txn.query('ledger',
            where: 'reverse_of = ?', whereArgs: [key], limit: 1);
        if (already.isNotEmpty) continue; // چرخهٔ مکرر — وارونِ وارون معتبر است
        final debit = ((l['credit'] ?? 0) as num).toInt();
        final credit = ((l['debit'] ?? 0) as num).toInt();
        if (debit == 0 && credit == 0) continue; // ردیف بی‌اثر — وارونی ندارد
        await txn.insert('ledger', {
          'party_type': l['party_type'],
          'party_id': l['party_id'],
          'party_name': l['party_name'],
          'date': now,
          'debit': debit,
          'credit': credit,
          'description': 'بازگردانی از ابطال فاکتور #$id — وارونِ «${l['description']}»',
          'ref_kind': 'sale_uncancel',
          'ref_id': id,
          'reverse_of': key,
          'user_id': userId,
          'created_at': now,
        });
        reappliedLedger++;
      }

      // ── وارونِ وارون‌های انبار (گردش‌های برگشتیِ زندهٔ ابطال) ──
      final cancelMoves = await txn.query('inventory_moves',
          where:
              "reverse_of LIKE 'invoice_cancel:$id:m%' AND COALESCE(is_deleted, 0) = 0");
      final touched = <int>{};
      for (final mv in cancelMoves) {
        final key = 'invoice_uncancel:$id:m${mv['id']}';
        final already = await txn.query('inventory_moves',
            where: 'reverse_of = ?', whereArgs: [key], limit: 1);
        if (already.isNotEmpty) continue; // چرخهٔ مکرر
        final m = Map<String, Object?>.from(mv)..remove('id');
        m['kind'] = 'out'; // آینهٔ گردش برگشتیِ ابطال
        m['note'] = 'بازگردانی از ابطال فاکتور #$id — وارونِ وارون خروج انبار';
        m['date'] = now;
        m['reverse_of'] = key;
        m['is_deleted'] = 0;
        await txn.insert('inventory_moves', m);
        final pid = mv['part_id'] as int?;
        if (pid != null) touched.add(pid);
        reappliedMoves++;
      }
      for (final pid in touched) {
        await WarehouseReportService.recalcPartQty(txn, pid);
      }
    });
    if (restoredHere) {
      // رویداد حسابرسی پس از Commit موفق (خارج از تراکنش)
      await AuditRepo.log('invoice_restore',
          'بازگردانی فاکتور #$id از ابطال — کاربر #$userId — وارونِ وارون: $reappliedLedger ردیف دفتر، $reappliedMoves گردش انبار');
    }
  }

  /// حذف کامل — فقط مدیر اصلی برنامه (بند ۱۳)
  /// همه ردپاهای سفارش مرتبط هم پاک می‌شوند: قلم‌ها، پرداخت‌ها، یادآورها،
  /// گارانتی‌ها، تاریخچه وضعیت و عکس‌های اتچ‌شده (بند ۲۳ — حذف کامل).
  static Future<String?> deleteFully(int id,
      {AuthUser? actor, String? sensitivePin}) async {
    // فاز ۸ Commercial 3.0 — رمز دوم عملیات حساس (اگر فعال باشد)
    try {
      if (await SensitiveOpPin.isEnabled() &&
          !await SensitiveOpPin.verify(sensitivePin ?? '')) {
        await AuditRepo.log('sensitive_pin_denied',
            'حذف کامل فاکتور #$id بدون رمز دوم درست رد شد');
        return 'رمز دوم نادرست است — عملیات حذف انجام نشد';
      }
    } catch (_) {}
    if (actor == null || !(actor.isAdmin)) {
      return 'حذف کامل فاکتور فقط توسط مدیر اصلی مجاز است';
    }
    final db = await Db.instance();
    final rows =
        await db.query('invoices', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    final ticketId = (rows.first['ticket_id'] ?? 0) as int;
    // فاز ۸ (K-5) — سند «تسویه‌شده و تحویل‌شده» حذف نمی‌شود؛
    // مسیر قانونی: برگشت تحویل با مجوز + لاگ دلیل، سپس حذف در مراحل قبل
    final t = await TicketRepo.byId(ticketId);
    if (t != null && t.status == 'delivered') {
      final paid = await PaymentRepo.paidSum(ticketId);
      final tItems = await TicketItemRepo.byTicket(ticketId);
      final total = tItems.fold<int>(0, (s, i) => s + i.price * i.qty);
      if (total > 0 && paid >= total) {
        return 'این سند «تسویه‌شده و تحویل‌شده» است و حذف آن مجاز نیست — '
            'ابتدا تحویل را با مجوز و ثبت دلیل برگشت بزنید (فاز ۸)';
      }
    }
    // FIN-011 (v3.6.1) — حذف کامل اتمیک شد + وارون مالی: عملیات صندوق متصل
    // به پرداخت‌های سفارش وارون می‌شود (منبع + دفتر + ops) و بدهکاری دفترِ
    // فاکتور پاک می‌شود — دیگر «پول جمع شده، دفتر بدهکار مانده» وجود ندارد
    return db.transaction((txn) async {
      final items = await txn.query('ticket_items',
          columns: ['id'], where: 'ticket_id = ?', whereArgs: [ticketId]);
      for (final it in items) {
        await txn.delete('warranties',
            where: 'ticket_item_id = ?', whereArgs: [it['id']]);
      }
      await txn.delete('warranty_records',
          where: 'ticket_id = ?', whereArgs: [ticketId]);
      await txn
          .delete('attachments', where: 'ticket_id = ?', whereArgs: [ticketId]);
      await txn
          .delete('reminders', where: 'ticket_id = ?', whereArgs: [ticketId]);
      await txn.delete('ticket_status_log',
          where: 'ticket_id = ?', whereArgs: [ticketId]);
      await txn.delete('ticket_items',
          where: 'ticket_id = ?', whereArgs: [ticketId]);
      // وارون عملیات صندوق متصل به پرداخت‌های این سفارش (قبل از حذف payments)
      final pays = await txn
          .query('payments', where: 'ticket_id = ?', whereArgs: [ticketId]);
      for (final p in pays) {
        final opId = p['op_id'];
        if (opId == null) continue;
        final ops = await txn.query('account_ops',
            where: 'id = ?', whereArgs: [opId], limit: 1);
        if (ops.isNotEmpty) {
          await AccountingService.reverseOpInside(txn, ops.first);
        }
      }
      // پرداخت‌های بدون op — فقط حذف ردیف (اثر صندوق نداشته‌اند)
      await txn
          .delete('payments', where: 'ticket_id = ?', whereArgs: [ticketId]);
      // بدهکاری دفترِ فاکتور فروش — پاک می‌شود
      await txn.delete('ledger',
          where: "ref_kind='sale' AND ref_id=?", whereArgs: [id]);
      await txn.delete('invoices', where: 'id = ?', whereArgs: [id]);
      // لاگ حسابرسی بیرون از تراکنش — AuditRepo از Db.instance می‌خواند و
      // داخل تراکنش قفل مرگبار می‌سازد
      return null;
    }).then((_) async {
      await AuditRepo.log('invoice_delete',
          'حذف کامل فاکتور #$id و همه اثرهای سفارش #$ticketId (وارون مالی کامل — FIN-011) — توسط ${actor.username}');
    });
  }

  /// افزودن قلم به فاکتور سفارش (صندوق — بند ۱۴) و به‌روزرسانی جمع
  static Future<void> refreshForTicket(int ticketId) async {
    final db = await Db.instance();
    final rows = await db
        .query('invoices', where: 'ticket_id = ?', whereArgs: [ticketId]);
    final ticket = await TicketRepo.byId(ticketId);
    if (ticket == null) return;
    final items = await TicketItemRepo.byTicket(ticketId);
    // قلم «خسارت» در جمع حساب نمی‌شود (بند ۱۰.۶۹)
    final sum = items
        .where((i) => i.countsInTotal)
        .fold<int>(0, (s, i) => s + i.price * i.qty);
    final total = sum > 0 ? sum : ticket.estimateAmount;
    final paid = await PaymentRepo.paidSum(ticketId);
    for (final r in rows) {
      if ((r['status'] ?? '') == 'cancelled') continue;
      await db.update(
          'invoices',
          {
            'total': total,
            'paid': paid,
            // نسخه ۴ — برگشت‌های ثبت‌شده این فاکتور در مانده لحاظ می‌شود
            // (total/paid جدید با returned/refunded همان سند)
            'remaining': InvoiceRepo.remainingOf(
                total: total,
                discount: (r['discount'] ?? 0) as int,
                paid: paid,
                returned: ((r['returned'] ?? 0) as num).toInt(),
                refunded: ((r['refunded'] ?? 0) as num).toInt()),
          },
          where: 'id = ?',
          whereArgs: [r['id']]);
    }
  }

  /// اعمال تخفیف نقدی یا درصدی (بند ۱۴)
  /// نسخه ۳ — فاز ۹ (بند ۱۷): ثبت هم‌زمان «تاییدیه تخفیف» با کاربر تاییدکننده؛
  /// فراخوانی‌های قدیمی (بدون recordApproval) رفتار قبلی را حفظ می‌کنند.
  static Future<void> applyDiscount(int invoiceId,
      {int amount = 0,
      double percent = 0,
      int? ticketId,
      String? note,
      bool recordApproval = true,
      String? userName}) async {
    final db = await Db.instance();
    final rows = await db.query('invoices',
        where: 'id = ?', whereArgs: [invoiceId], limit: 1);
    if (rows.isEmpty) return;
    final r = rows.first;
    final total = (r['total'] ?? 0) as int;
    final newDiscount =
        percent > 0 ? ((total * percent / 100).round()) : amount;
    // v3.5 (BUG-14) — گارد تخفیف: بیش از مبلغ فاکتور مجاز نیست (مانده منفی نمی‌سازد)
    if (newDiscount > total) {
      throw ArgumentError(
          'تخفیف نمی‌تواند بیشتر از مبلغ فاکتور باشد — کل: $total، تخفیف: $newDiscount');
    }
    final paid = (r['paid'] ?? 0) as int;
    final prevDiscount = (r['discount'] ?? 0) as int;
    await db.update(
        'invoices',
        {
          'discount': newDiscount,
          // نسخه ۴ — مانده با لحاظ برگشت‌های ثبت‌شده
          'remaining': InvoiceRepo.remainingOf(
              total: total,
              discount: newDiscount,
              paid: paid,
              returned: ((r['returned'] ?? 0) as num).toInt(),
              refunded: ((r['refunded'] ?? 0) as num).toInt()),
        },
        where: 'id = ?',
        whereArgs: [invoiceId]);
    // FIN-009 (v3.6.1) — تخفیف فروش به دفتر هم پست می‌شود: بدهکاری ردیف
    // دفتر با مبلغ خالص جدید (کل − تخفیف) sync می‌شود تا سه نما (فاکتور،
    // دفتر حساب، گزارش سود) دیگر ناسازگار نباشند — فقط فاکتور قطعی
    if ((r['kind'] ?? '') == 'final') {
      await _syncSaleLedger(
          invoiceId: invoiceId,
          ticketId: ticketId ?? ((r['ticket_id'] ?? 0) as int),
          customerId: await _customerIdOfTicket((r['ticket_id'] ?? 0) as int),
          customerName:
              await _customerNameOfTicket((r['ticket_id'] ?? 0) as int),
          netAmount: total - newDiscount);
    }
    await AuditRepo.log(
        'invoice_discount', 'تخفیف $newDiscount تومان روی فاکتور #$invoiceId');
    if (recordApproval) {
      await db.insert('discount_approvals', {
        'ticket_id': ticketId,
        'invoice_id': invoiceId,
        'kind': percent > 0 ? 'percent' : 'cash',
        'amount': percent > 0 ? newDiscount : amount,
        'percent': percent > 0 ? percent : 0,
        'prev_discount': prevDiscount,
        'note': note ?? '',
        'user_id': AppSession.I.currentUser?.id,
        'user_name': userName ?? AppSession.I.currentUser?.bestName ?? '',
        'created_at': DateTime.now().toIso8601String(),
      });
      await AuditRepo.log(
          'discount_approval',
          'تاییدیه تخفیف ${percent > 0 ? '$percent٪' : '$newDiscount تومان'} '
              'روی فاکتور #$invoiceId توسط ${userName ?? AppSession.I.currentUser?.bestName ?? '—'} ثبت شد');
    }
  }

  // ═══ نسخه ۳ — فاز ۹ (بند ۱۷): تاییدیه تخفیف — نمایش/اصلاح/حذف ═══

  /// فهرست تاییدیه‌های تخفیف (جدیدترین اول) با نام سفارش
  static Future<List<Map<String, Object?>>> listDiscountApprovals(
      {int? ticketId}) async {
    final db = await Db.instance();
    final where = ticketId != null ? 'WHERE d.ticket_id = ?' : '';
    final args = ticketId != null ? [ticketId] : null;
    return db.rawQuery('''
      SELECT d.*, t.code AS ticket_code, i.number AS invoice_number
      FROM discount_approvals d
      LEFT JOIN tickets t ON t.id = d.ticket_id
      LEFT JOIN invoices i ON i.id = d.invoice_id
      $where ORDER BY d.id DESC LIMIT 500
    ''', args);
  }

  /// اصلاح تاییدیه: مبلغ/درصد جدید روی فاکتور دوباره اعمال می‌شود + لاگ
  static Future<void> updateDiscountApproval(int approvalId,
      {int? amount, double? percent, String? note}) async {
    final db = await Db.instance();
    final rows = await db.query('discount_approvals',
        where: 'id = ?', whereArgs: [approvalId], limit: 1);
    if (rows.isEmpty) return;
    final a = rows.first;
    final invoiceId = a['invoice_id'] as int?;
    if (invoiceId == null) return;
    final inv = await db.query('invoices',
        where: 'id = ?', whereArgs: [invoiceId], limit: 1);
    if (inv.isEmpty) return;
    final total = (inv.first['total'] ?? 0) as int;
    final newPercent = (percent ?? ((a['percent'] ?? 0) as num)).toDouble();
    final newAmount = amount ?? ((a['amount'] ?? 0) as num).toInt();
    final kind = newPercent > 0 ? 'percent' : 'cash';
    final finalDiscount =
        newPercent > 0 ? ((total * newPercent / 100).round()) : newAmount;
    // اصلاح = اعمال دوباره با حفظ ارجاع به همان رکورد (بدون ثبت رکورد تازه)
    await applyDiscount(invoiceId,
        amount: newAmount, percent: newPercent, recordApproval: false);
    await db.update(
        'discount_approvals',
        {
          'kind': kind,
          'amount': newAmount,
          'percent': newPercent,
          if (note != null) 'note': note,
        },
        where: 'id = ?',
        whereArgs: [approvalId]);
    await AuditRepo.log('discount_approval_edit',
        'تاییدیه تخفیف #$approvalId اصلاح شد — تخفیف جدید $finalDiscount تومان روی فاکتور #$invoiceId');
  }

  /// حذف تاییدیه: تخفیف فاکتور از «آخرین تاییدیه باقی‌مانده» بازمحاسبه می‌شود
  /// (اگر تاییدیه‌ای نماند → صفر)؛ همیشه سازگار با ترتیب ثبت + لاگ حسابرسی.
  /// (فقط برای اسناد قفل‌نشده — گارد UI قبل از فراخوانی است)
  static Future<void> deleteDiscountApproval(int approvalId) async {
    final db = await Db.instance();
    final rows = await db.query('discount_approvals',
        where: 'id = ?', whereArgs: [approvalId], limit: 1);
    if (rows.isEmpty) return;
    final a = rows.first;
    final invoiceId = a['invoice_id'] as int?;
    await db
        .delete('discount_approvals', where: 'id = ?', whereArgs: [approvalId]);
    if (invoiceId != null) {
      final inv = await db.query('invoices',
          where: 'id = ?', whereArgs: [invoiceId], limit: 1);
      if (inv.isNotEmpty) {
        final total = (inv.first['total'] ?? 0) as int;
        final paid = (inv.first['paid'] ?? 0) as int;
        // آخرین تاییدیه باقی‌مانده — مرجع مقدار تخفیف است
        final rest = await db.query('discount_approvals',
            where: 'invoice_id = ?',
            whereArgs: [invoiceId],
            orderBy: 'id DESC',
            limit: 1);
        int newDiscount = 0;
        if (rest.isNotEmpty && '${rest.first['kind']}' == 'percent') {
          newDiscount =
              ((total * ((rest.first['percent'] ?? 0) as num) / 100).round());
        } else if (rest.isNotEmpty) {
          newDiscount = ((rest.first['amount'] ?? 0) as num).toInt();
        }
        await db.update(
            'invoices',
            {
              'discount': newDiscount,
              // نسخه ۴ — مانده با لحاظ برگشت‌های ثبت‌شده
              'remaining': InvoiceRepo.remainingOf(
                  total: total,
                  discount: newDiscount,
                  paid: paid,
                  returned: ((inv.first['returned'] ?? 0) as num).toInt(),
                  refunded: ((inv.first['refunded'] ?? 0) as num).toInt()),
            },
            where: 'id = ?',
            whereArgs: [invoiceId]);
        await AuditRepo.log(
            'discount_approval_delete',
            'تاییدیه تخفیف #$approvalId حذف شد — تخفیف فاکتور به '
                '$newDiscount تومان بازمحاسبه شد (آخرین تاییدیه معتبر)');
      }
    }
    await AuditRepo.log('discount_approval_delete',
        'تاییدیه تخفیف #$approvalId حذف شد (بدون سند مالی متصل)');
  }

  /// تسویه مانده (صندوق — بند ۱۴) — با کاربر وصول‌کننده
  static Future<void> settle(int invoiceId, int ticketId,
      {int? amount, int? userId}) async {
    final db = await Db.instance();
    final rows = await db.query('invoices',
        where: 'id = ?', whereArgs: [invoiceId], limit: 1);
    if (rows.isEmpty) return;
    final r = rows.first;
    final remaining = (r['remaining'] ?? 0) as int;
    final pay = amount ?? (remaining > 0 ? remaining : 0);
    if (pay <= 0) return;
    await PaymentRepo.insert(Payment(
      ticketId: ticketId,
      amount: pay,
      kind: 'final',
      userId: userId,
    ));
    await refreshForTicket(ticketId);
    await AuditRepo.log('settle', 'تسویه $pay تومان فاکتور #$invoiceId');
  }

  /// جستجو با شماره فاکتور یا کد سفارش — باز کردن سند (بند ۶ جدید)
  static Future<Map<String, Object?>?> findByNumberOrCode(String q) async {
    final db = await Db.instance();
    final like = '%${q.trim()}%';
    final rows = await db.rawQuery('''
      SELECT i.* FROM invoices i
      LEFT JOIN tickets t ON t.id = i.ticket_id
      WHERE i.number LIKE ? OR t.code LIKE ?
      ORDER BY i.id DESC LIMIT 1
    ''', [like, like]);
    return rows.isEmpty ? null : rows.first;
  }

  /// آخرین سند یک سفارش — برای نمایش QR در صفحه جزئیات (بند ۱۰.۶۷)
  static Future<Map<String, Object?>?> mainForTicket(int ticketId) async {
    final db = await Db.instance();
    final rows = await db.query('invoices',
        where: 'ticket_id = ?', whereArgs: [ticketId], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  /// فاز ۹ — بند ۲۶: اسناد ابطال‌شده در بازه زمانی (بر پایه cancelled_at)
  /// خروجی ردیف خام invoices است: number، kind، cancel_reason، cancelled_at.
  /// تقویم، هر سند را در روز صدور آن (issued_at) نشان می‌دهد و دیالوگ،
  /// زمان ابطال را جدا گزارش می‌کند.
  static Future<List<Map<String, Object?>>> cancelledInRange(
      DateTime from, DateTime to) async {
    final db = await Db.instance();
    return db.query(
      'invoices',
      where: "status = 'cancelled' AND cancelled_at IS NOT NULL "
          "AND cancelled_at != '' AND cancelled_at >= ? AND cancelled_at < ?",
      whereArgs: [from.toIso8601String(), to.toIso8601String()],
      orderBy: 'cancelled_at ASC',
    );
  }
}
