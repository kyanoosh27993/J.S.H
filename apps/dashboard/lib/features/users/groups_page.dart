/// v3.5 (فاز D) — مدیریت گروه‌های کاربری و ماتریس مجوز چهارگانه per-فرم
/// ۱)نمایش در منو+اطلاعات ۲)ویرایش ۳)حذف ۴)ثبت جدید — به تفکیک هر فرم
///
/// v3.6.6 (آیتم ۲ گزارش صاحب برنامه) — رفع کرش فرم گروه‌ها:
///  ۱) صفحه قبلاً بدون Scaffold/AppBar با MaterialPageRoute تمام‌صفحه پوشانده
///     می‌شد → نه دکمه برگشت بود (برنامه قفل می‌شد) و نه Material برای
///     دکمه‌ها (کرش build). اکنون Scaffold+AppBar کامل دارد و برگشت درست است.
///  ۲) انتخاب گروه و انتخاب اعضا جستجودار شد (دیالوگ جستجوی عمومی برنامه) —
///     با زیاد شدن تعداد گروه‌ها یا کاربران دیگر کمبود جا و اورفلو نداریم.
///  ۳) هر سه firstWhere بدون orElse (StateError پنهان) ایمن شدند.
library;

import 'package:flutter/material.dart';

import '../../core/db/db.dart';
import '../../core/services/app_session.dart';
import '../../core/services/rbac_service.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/perm.dart';
import '../../shared/widgets/searchable_pick.dart';

class GroupsPage extends StatefulWidget {
  const GroupsPage({super.key});
  @override
  State<GroupsPage> createState() => _GroupsPageState();
}

class _GroupsPageState extends State<GroupsPage> {
  List<Map<String, Object?>> _groups = [];
  String? _selected;
  Set<String> _perms = {};
  List<int> _members = [];
  List<Map<String, Object?>> _users = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => loading = true);
    final g = await RbacService.groups();
    final db = await Db.instance();
    final u = await db.query('users',
        columns: ['id', 'username', 'display_name'],
        where: 'is_active=1',
        orderBy: 'id ASC');
    if (!mounted) return;
    setState(() {
      _groups = g;
      _users = u;
      loading = false;
      // v3.6.6 — گروه حذف‌شده دیگر انتخاب نیست؛ در غیر این صورت اولین گروه
      if (_selected == null ||
          !_groups.any((x) => '${x['name']}' == _selected)) {
        _selected = g.isNotEmpty ? '${g.first['name']}' : null;
      }
    });
    if (_selected != null) await _loadGroup(_selected!);
  }

  Future<void> _loadGroup(String name) async {
    final g = _groups.firstWhere((x) => '${x['name']}' == name,
        orElse: () => {});
    if (g.isEmpty) return;
    final gid = g['id'] as int;
    final perms = await RbacService.groupPerms(gid);
    final members = await RbacService.memberUserIds(gid);
    if (!mounted) return;
    setState(() {
      _perms = perms;
      _members = members;
      _selected = name;
    });
  }

  /// آیتم ۲ — انتخاب گروه با جستجو (به‌جای Wrap چیپ‌ها که اورفلو می‌داد)
  Future<void> _pickGroup() async {
    final options = <PickOption>[
      for (final g in _groups)
        PickOption(
          value: '${g['name']}',
          title: '${g['name']}',
          subtitle: 'گروه کاری',
        ),
    ];
    final picked = await showSearchablePickDialog(
      context,
      title: 'انتخاب گروه کاربری',
      options: options,
      searchHint: 'جستجوی گروه…',
      initial: _selected == null
          ? null
          : PickOption(value: _selected!, title: _selected!),
    );
    if (picked == null) return;
    await _loadGroup(picked.value);
  }

  Future<void> _togglePerm(String key) async {
    final g = _groups.firstWhere((x) => '${x['name']}' == _selected!,
        orElse: () => {});
    if (g.isEmpty) return; // آیتم ۲ — StateError قبلی اینجا بود
    final gid = g['id'] as int;
    final next = {..._perms};
    next.contains(key) ? next.remove(key) : next.add(key);
    setState(() => _perms = next);
    await RbacService.setGroupPerms(gid, next);
  }

  /// آیتم ۲ — انتخاب اعضا با جستجو (دیالوگ چندگزینه‌ای؛ تفاوت‌ها اعمال می‌شود)
  Future<void> _pickMembers() async {
    final g = _groups.firstWhere((x) => '${x['name']}' == _selected!,
        orElse: () => {});
    if (g.isEmpty) return;
    final gid = g['id'] as int;
    final opts = <String>[
      for (final u in _users) '${u['display_name'] ?? u['username']}'
    ];
    final current = <String>[
      for (final u in _users)
        if (_members.contains(u['id']))
          '${u['display_name'] ?? u['username']}'
    ];
    final picked = await showMultiPickDialog(
      context,
      title: 'انتخاب اعضای «${g['name']}»',
      options: opts,
      initial: current,
      searchHint: 'جستجوی کاربر…',
    );
    if (picked == null) return;
    // تفاوت‌ها اعمال می‌شود — انتخاب‌ها فقط با جستجو و تیک
    final pickedIds = <int>{
      for (final u in _users)
        if (picked.contains('${u['display_name'] ?? u['username']}'))
          u['id'] as int
    };
    for (final id in _members.toList()) {
      if (!pickedIds.contains(id)) await RbacService.removeMember(gid, id);
    }
    for (final id in pickedIds) {
      if (!_members.contains(id)) await RbacService.addMember(gid, id);
    }
    final members = await RbacService.memberUserIds(gid);
    if (!mounted) return;
    setState(() => _members = members);
  }

  Future<void> _addGroupDialog() async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('گروه کاربری جدید'),
          content: TextField(
            controller: c,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'نام گروه'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('ثبت')),
          ],
        ),
      ),
    );
    if (ok == true && c.text.trim().isNotEmpty) {
      await RbacService.addGroup(c.text.trim());
      await _reload();
    }
  }

  String _memberNames(int max) {
    final names = <String>[];
    for (final u in _users) {
      if (_members.contains(u['id'])) {
        names.add('${u['display_name'] ?? u['username']}');
        if (names.length >= max) break;
      }
    }
    return names.join('، ');
  }

  @override
  Widget build(BuildContext context) {
    // RBAC-003 (v3.6.1) — گارد عمق مسیر fail-closed: مدیریت گروه‌ها بدون
    // دسترسی کاربران، حتی از مسیر مستقیم، انکار می‌شود.
    return PermGuard.gate(
      user: AppSession.I.currentUser,
      pageKey: 'users',
      sectionLabel: 'گروه‌های کاربری',
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('گروه‌های کاربری و مجوز چهارگانه فرم‌ها',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        ),
        body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.group_work_rounded, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: AppText('گروه‌ها (${_groups.length})',
                    style: Theme.of(context).textTheme.titleMedium),
              ),
              OutlinedButton.icon(
                onPressed: _pickGroup,
                icon: const Icon(Icons.search, size: 18),
                label: const Text('جستجو و انتخاب گروه'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _addGroupDialog,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('گروه جدید'),
              ),
            ]),
            const SizedBox(height: 8),
            // آیتم ۲ — گروه فعلی + انتخاب جستجودار (جای Wrap چیپ‌ها)
            Row(children: [
              Text('گروه فعلی: ',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Chip(
                avatar: const Icon(Icons.group_work_outlined, size: 16),
                label: Text(_selected ?? '— گروهی انتخاب نشده —'),
              ),
            ]),
            const SizedBox(height: 8),
            if (_selected != null) ...[
              // ── اعضا ──
              Row(children: [
                Text('اعضای گروه (${_members.length} نفر):',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: _pickMembers,
                  icon: const Icon(Icons.person_search_outlined, size: 18),
                  label: const Text('جستجو و انتخاب اعضا'),
                ),
              ]),
              const SizedBox(height: 6),
              if (_members.isEmpty)
                Text('عضوی ثبت نشده — با «جستجو و انتخاب اعضا» کاربر اضافه کنید',
                    style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.outline))
              else
                Text(_memberNames(8) + (_members.length > 8 ? ' و …' : ''),
                    style: const TextStyle(fontSize: 12.5, height: 1.6)),
              const SizedBox(height: 10),
              // ── ماتریس مجوز چهارگانه ──
              Expanded(
                child: ListView.builder(
                  itemCount: RbacPages.all.length,
                  itemBuilder: (ctx, i) {
                    final (pk, plabel) = RbacPages.all[i];
                    return Card(
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(plabel,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13)),
                            Wrap(
                              spacing: 4,
                              runSpacing: 0,
                              children: [
                                for (final a in RbacActions.all)
                                  FilterChip(
                                    label: Text(
                                        a == 'view'
                                            ? 'نمایش در منو'
                                            : a == 'edit'
                                                ? 'ویرایش'
                                                : a == 'delete'
                                                    ? 'حذف'
                                                    : 'ثبت جدید',
                                        style: const TextStyle(fontSize: 11.5)),
                                    selected: _perms
                                        .contains(RbacActions.key(a, pk)),
                                    onSelected: (_) =>
                                        _togglePerm(RbacActions.key(a, pk)),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 6),
              // ── حذف گروه ──
              if (_groups.length > 1)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () async {
                      final g = _groups.firstWhere(
                          (x) => '${x['name']}' == _selected!,
                          orElse: () => {});
                      if (g.isEmpty) return;
                      await RbacService.deleteGroup(g['id'] as int);
                      setState(() => _selected = null);
                      await _reload();
                    },
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('حذف این گروه'),
                  ),
                ),
            ],
          ],
        ),
        ),
      ),
    );
  }
}
