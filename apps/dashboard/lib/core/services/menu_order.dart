/// ترتیب شناور منوها و زیرمنوها — v2.3 (گزارش کاربر، مورد ۱)
/// کاربر می‌تواند ترتیب منوها و زیرمنوها را عوض کند؛ ترتیب در تنظیمات ذخیره
/// می‌شود و شل هنگام باز شدن با ترتیب شخصی رندر می‌کند.
library;

import 'dart:convert';

import '../repos.dart';

class MenuOrder {
  static List<String> order = [];
  static Map<String, List<String>> sections = {};
  static const _key = 'menu_order_v1';

  static Future<void> load() async {
    try {
      final raw = await SettingsRepo.get(_key);
      if (raw.isEmpty) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      order = [for (final e in (j['order'] ?? []) as List) '$e'];
      sections = {
        for (final e in ((j['sections'] ?? {}) as Map).entries)
          '${e.key}': [for (final s in (e.value as List)) '$s'],
      };
    } catch (_) {}
  }

  static Future<void> save(
      List<String> newOrder, Map<String, List<String>> newSections) async {
    order = newOrder;
    sections = newSections;
    await SettingsRepo.set(
        _key, jsonEncode({'order': order, 'sections': sections}));
  }

  static int _pos(List<String> saved, String s) {
    final i = saved.indexOf(s);
    return i < 0 ? 999 : i;
  }

  /// اعمال ترتیب ذخیره‌شده روی فهرست آیتم‌های شل (برچسب‌ها + زیرمنوها)
  static void applyTo<T>(List<T> items, String Function(T) labelOf,
      List<String> Function(T) sectionsOf) {
    if (order.isEmpty) return;
    items.sort((a, b) {
      final pa = _pos(order, labelOf(a));
      final pb = _pos(order, labelOf(b));
      return pa.compareTo(pb);
    });
    for (final it in items) {
      final sec = sections[labelOf(it)];
      if (sec == null || sec.isEmpty) continue;
      final cur = sectionsOf(it);
      if (cur.isEmpty) continue;
      cur.sort((a, b) => _pos(sec, a).compareTo(_pos(sec, b)));
    }
  }
}
