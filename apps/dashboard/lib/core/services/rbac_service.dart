/// پرامپت 3.5 — فاز D: RBAC چهارگانه per-فرم + گروه‌های کاربری
/// کلیدهای مجوز چهارگانه: view.<page> | edit.<page> | delete.<page> | create.<page>
/// perms کاربر نهایی = مجوزهای خودش ∪ مجوز همه گروه‌هایش
/// مدیر (admin) و سازنده (creator) همه‌چیز دارند — بدون رکورد.
library;

import '../db/db.dart';
import 'package:sqflite_common/sqlite_api.dart' show ConflictAlgorithm;

/// فهرست مرجع صفحات برای مجوز فرم‌به‌فرم — تک‌منبع برای منو، گارد عمق و دستیار
class RbacPages {
  static const List<(String, String)> all = [
    ('home', 'خانه و داشبورد'),
    ('intake', 'پذیرش'),
    ('orders', 'سفارش‌ها'),
    ('board', 'کارتابل مراحل کار'),
    ('customers', 'مشتریان'),
    ('invoices', 'فاکتورهای فروش'),
    ('cashbox', 'صندوق و بانک'),
    ('calendar', 'تقویم'),
    ('reminders', 'یادآوری‌ها'),
    ('assistant', 'دستیار هوشمند'),
    ('warranty', 'گارانتی'),
    ('dbmanager', 'بک‌آپ و بازیابی'),
    ('users', 'کاربران و گروه‌ها'),
    ('settings', 'تنظیمات'),
    ('theme', 'تم و ظاهر'),
    ('support', 'پشتیبانی'),
    ('activity', 'گزارش فعالیت‌ها'),
    ('mobilelink', 'اتصال موبایل'),
    ('purchase', 'فاکتور خرید'),
    ('cashops', 'عملیات صندوق'),
    ('whreports', 'عملیات انبار'),
    ('definitions', 'تعاریف پایه'),
    ('parts', 'کالاها'),
    ('reportbuilder', 'گزارش‌ساز'),
    ('ledger', 'دفتر حساب'),
    ('debtors', 'بدهکاران و بستانکاران'),
    ('pnl', 'سود و زیان'),
  ];

  static String labelOf(String pageKey) => all
      .firstWhere((e) => e.$1 == pageKey, orElse: () => (pageKey, pageKey))
      .$2;

  static bool exists(String pageKey) => all.any((e) => e.$1 == pageKey);
}

/// چهار عمل مجاز روی هر فرم
class RbacActions {
  static const view = 'view';
  static const edit = 'edit';
  static const delete = 'delete';
  static const create = 'create';
  static const List<String> all = [view, edit, delete, create];

  static String key(String action, String page) => '$action.$page';

  static String actionLabelFa(String action) => switch (action) {
        view => 'نمایش در منو و مشاهده اطلاعات',
        edit => 'ویرایش اطلاعات',
        delete => 'حذف اطلاعات ثبت‌شده',
        create => 'ثبت اطلاعات و اقلام جدید',
        _ => action,
      };
}

class RbacService {
  // ── گروه‌ها ──
  static Future<List<Map<String, Object?>>> groups() async {
    final db = await Db.instance();
    return db.query('user_groups', orderBy: 'id ASC');
  }

  static Future<int> addGroup(String name, {String note = ''}) async {
    final db = await Db.instance();
    return db.insert('user_groups', {
      'name': name.trim(),
      'note': note,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  static Future<void> renameGroup(int id, String name) async {
    final db = await Db.instance();
    await db.update('user_groups', {'name': name.trim()},
        where: 'id=?', whereArgs: [id]);
  }

  static Future<void> deleteGroup(int id) async {
    final db = await Db.instance();
    // اعضا و مجوزهای گروه پاک می‌شوند — کاربران بدون گروه، فقط مجوز خودشان دارند
    await db.delete('group_permissions', where: 'group_id=?', whereArgs: [id]);
    await db.delete('user_group_members', where: 'group_id=?', whereArgs: [id]);
    await db.delete('user_groups', where: 'id=?', whereArgs: [id]);
  }

  // ── عضویت ──
  static Future<List<int>> memberUserIds(int groupId) async {
    final db = await Db.instance();
    final rows = await db.query('user_group_members',
        columns: ['user_id'], where: 'group_id=?', whereArgs: [groupId]);
    return rows.map((r) => r['user_id'] as int).toList();
  }

  static Future<List<int>> groupIdsOfUser(int userId) async {
    final db = await Db.instance();
    final rows = await db.query('user_group_members',
        columns: ['group_id'], where: 'user_id=?', whereArgs: [userId]);
    return rows.map((r) => r['group_id'] as int).toList();
  }

  static Future<void> addMember(int groupId, int userId) async {
    final db = await Db.instance();
    await db.insert('user_group_members',
        {'group_id': groupId, 'user_id': userId},
        conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Future<void> removeMember(int groupId, int userId) async {
    final db = await Db.instance();
    await db.delete('user_group_members',
        where: 'group_id=? AND user_id=?', whereArgs: [groupId, userId]);
  }

  // ── مجوزهای گروه ──
  static Future<Set<String>> groupPerms(int groupId) async {
    final db = await Db.instance();
    final rows = await db.query('group_permissions',
        columns: ['perm_key'], where: 'group_id=?', whereArgs: [groupId]);
    return rows.map((r) => '${r['perm_key']}').toSet();
  }

  static Future<void> setGroupPerms(int groupId, Set<String> keys) async {
    final db = await Db.instance();
    final batch = db.batch();
    batch.delete('group_permissions',
        where: 'group_id=?', whereArgs: [groupId]);
    for (final k in keys) {
      batch.insert('group_permissions', {'group_id': groupId, 'perm_key': k},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit();
  }

  /// مجوز مؤثر یک کاربر = خودش ∪ گروه‌هایش — برای بارگذاری هنگام ورود
  static Future<Set<String>> effectivePerms(
      int userId, Set<String> ownPerms) async {
    final db = await Db.instance();
    final rows = await db.rawQuery('''
      SELECT DISTINCT gp.perm_key FROM group_permissions gp
      JOIN user_group_members m ON m.group_id = gp.group_id
      WHERE m.user_id = ?
    ''', [userId]);
    return ownPerms.union(rows.map((r) => '${r['perm_key']}').toSet());
  }

  // ── بذر گروه‌های پیش‌فرض (فقط بار اول — ایده‌مپوتنت) ──
  static Future<void> ensureSeeded() async {
    final db = await Db.instance();
    await db.execute('''
      CREATE TABLE IF NOT EXISTS user_groups (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        note TEXT DEFAULT '',
        created_at TEXT
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS user_group_members (
        group_id INTEGER NOT NULL,
        user_id INTEGER NOT NULL,
        UNIQUE(group_id, user_id)
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS group_permissions (
        group_id INTEGER NOT NULL,
        perm_key TEXT NOT NULL,
        UNIQUE(group_id, perm_key)
      )''');

    // ماتریس نمونه مالک (K4): سه سناریوی بک‌آپ + گروه‌های شغلی
    final seeds = <(String, String, Set<String>)>[
      (
        'مدیران',
        'دسترسی کامل به همه فرم‌ها (مدیر واقعی نقش admin دارد و از این جدول عبور نمی‌کند)',
        {
          'view.dbmanager',
          'edit.dbmanager',
          'delete.dbmanager',
          'create.dbmanager',
        }
      ),
      // سناریو ۱ مالک: گروهی فقط بک‌آپ بگیرد
      (
        'پشتیبان (فقط بک‌آپ)',
        'فقط گرفتن بک‌آپ — بدون دیدن لیست و حذف',
        {'view.dbmanager', 'create.dbmanager'}
      ),
      // سناریو ۲ مالک: بک‌آپ بگیرد + لیست را ببیند + حذف کند
      (
        'پشتیبان کامل',
        'بک‌آپ بگیرد، لیست ببیند و حذف کند',
        {'view.dbmanager', 'create.dbmanager', 'delete.dbmanager'}
      ),
      // سناریو ۳ مالک: اصلا منوی بک‌آپ را نبیند → گروه بدون view.dbmanager
      (
        'کاربر ساده',
        'دسترسی به پذیرش و سفارش‌ها — منوی بک‌آپ نامرئی و ورود عمق مسیر بسته',
        {
          'view.home',
          'view.intake',
          'create.intake',
          'edit.intake',
          'view.orders',
          'view.board',
        }
      ),
      (
        'فروش',
        'فاکتور فروش، مشتریان، صندوق',
        {
          'view.home', 'view.intake', 'view.orders', 'view.board',
          'view.customers', 'create.customers', 'edit.customers',
          'view.invoices', 'create.invoices', 'edit.invoices',
          'view.cashbox', 'create.cashops',
        }
      ),
      (
        'خرید',
        'فاکتور خرید، کالاها، انبار',
        {
          'view.home', 'view.purchase', 'create.purchase', 'edit.purchase',
          'view.parts', 'create.parts', 'edit.parts',
          'view.whreports', 'view.definitions',
        }
      ),
      (
        'تعمیرکار',
        'کارتابل مراحل کار، سفارش‌ها، گارانتی',
        {
          'view.home', 'view.orders', 'view.board', 'view.warranty',
        }
      ),
      (
        'مالی-اداری',
        'دفتر حساب، بدهکاران/بستانکاران، سود و زیان، گزارش‌ساز',
        {
          'view.home', 'view.ledger', 'view.debtors', 'view.pnl',
          'view.reportbuilder', 'view.cashops', 'view.cashbox',
        }
      ),
    ];
    for (final (name, note, perms) in seeds) {
      final exist = await db.query('user_groups',
          where: 'name=?', whereArgs: [name], limit: 1);
      int gid;
      if (exist.isNotEmpty) {
        gid = exist.first['id'] as int;
      } else {
        gid = await db.insert('user_groups', {
          'name': name,
          'note': note,
          'created_at': DateTime.now().toIso8601String(),
        });
      }
      await setGroupPerms(gid, perms);
    }
  }
}
