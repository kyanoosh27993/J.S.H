/// v3.8 (فاز ۴) — سرویس کلیدهای میانبر منوها (منو ۹، بند گزارش صاحب برنامه)
/// جدول SQLite menu_shortcuts + دیسپچر سراسری Ctrl/Shift/Alt + کلید انگلیسی/F
library;

import '../db/db.dart';

class MenuShortcut {
  final String menuLabel;
  final bool ctrl;
  final bool shift;
  final bool alt;
  final String key; // حرف بزرگ انگلیسی یا F1..F12
  const MenuShortcut({
    required this.menuLabel,
    required this.ctrl,
    required this.shift,
    required this.alt,
    required this.key,
  });

  /// رشته نمایشی: «Ctrl+Alt+F10»
  String get display =>
      [
        if (ctrl) 'Ctrl',
        if (shift) 'Shift',
        if (alt) 'Alt',
        key,
      ].join('+');

  /// شناسه یکتا ترکیب — برای تشخیص تضاد
  String get comboId => '${ctrl ? 1 : 0}${shift ? 1 : 0}${alt ? 1 : 0}+$key';

  Map<String, Object?> toRow() => {
        'menu_label': menuLabel,
        'ctrl': ctrl ? 1 : 0,
        'shift': shift ? 1 : 0,
        'alt': alt ? 1 : 0,
        'key': key,
      };
}

class MenuShortcutsService {
  MenuShortcutsService._();

  static const _table = 'menu_shortcuts';

  /// مهاجرت idempotent — در باز شدن بانک هم امن است
  static Future<void> migrate() async {
    final db = await Db.instance();
    await db.execute(
      'CREATE TABLE IF NOT EXISTS $_table ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'menu_label TEXT NOT NULL, '
      'ctrl INTEGER NOT NULL DEFAULT 0, '
      'shift INTEGER NOT NULL DEFAULT 0, '
      'alt INTEGER NOT NULL DEFAULT 0, '
      'key TEXT NOT NULL, '
      'created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, '
      'UNIQUE(menu_label), UNIQUE(ctrl, shift, alt, key))',
    );
  }

  static MenuShortcut? _fromRow(Map<String, Object?> r) {
    if (r['menu_label'] == null || r['key'] == null) return null;
    return MenuShortcut(
      menuLabel: '${r['menu_label']}',
      ctrl: (r['ctrl'] as int? ?? 0) == 1,
      shift: (r['shift'] as int? ?? 0) == 1,
      alt: (r['alt'] as int? ?? 0) == 1,
      key: '${r['key']}',
    );
  }

  static Future<List<MenuShortcut>> all() async {
    final db = await Db.instance();
    final rows = await db.rawQuery('SELECT * FROM $_table ORDER BY menu_label');
    return [for (final r in rows) if (_fromRow(r) != null) _fromRow(r)!];
  }

  /// ثبت/به‌روزرسانی میانبر یک منو — خطا اگر ترکیب برای منوی دیگری است
  static Future<void> save(MenuShortcut s) async {
    await migrate();
    final db = await Db.instance();
    final dup = await db.rawQuery(
        'SELECT menu_label FROM $_table WHERE ctrl=? AND shift=? AND alt=? AND key=? AND menu_label<>?',
        [s.ctrl ? 1 : 0, s.shift ? 1 : 0, s.alt ? 1 : 0, s.key, s.menuLabel]);
    if (dup.isNotEmpty) {
      throw Exception('این ترکیب برای منوی «${dup.first['menu_label']}» ثبت شده است');
    }
    await db.rawDelete('DELETE FROM $_table WHERE menu_label=?', [s.menuLabel]);
    await db.insert(_table, s.toRow());
  }

  static Future<void> remove(String menuLabel) async {
    await migrate();
    final db = await Db.instance();
    await db.rawDelete('DELETE FROM $_table WHERE menu_label=?', [menuLabel]);
  }

  /// میانبر منوی خاص — null اگر ندارد
  static Future<MenuShortcut?> of(String menuLabel) async {
    await migrate();
    final db = await Db.instance();
    final rows = await db
        .rawQuery('SELECT * FROM $_table WHERE menu_label=?', [menuLabel]);
    return rows.isEmpty ? null : _fromRow(rows.first);
  }

  /// همه منوهای دارای میانبر برای دیسپچر — map: comboId → menuLabel
  static Future<Map<String, String>> dispatchMap() async {
    final list = await all();
    return {for (final s in list) s.comboId: s.menuLabel};
  }
}
