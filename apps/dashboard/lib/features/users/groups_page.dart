/// v3.5 (فاز D) — مدیریت گروه‌های کاربری و ماتریس مجوز چهارگانه per-فرم
/// ۱)نمایش در منو+اطلاعات ۲)ویرایش ۳)حذف ۴)ثبت جدید — به تفکیک هر فرم
library;

import 'package:flutter/material.dart';

import '../../core/db/db.dart';
import '../../core/services/app_session.dart';
import '../../core/services/rbac_service.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/perm.dart';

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
      _selected ??= g.isNotEmpty ? '${g.first['name']}' : null;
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

  Future<void> _togglePerm(String key) async {
    final g = _groups.firstWhere((x) => '${x['name']}' == _selected!);
    final gid = g['id'] as int;
    final next = {..._perms};
    next.contains(key) ? next.remove(key) : next.add(key);
    setState(() => _perms = next);
    await RbacService.setGroupPerms(gid, next);
  }

  Future<void> _toggleMember(int userId) async {
    final g = _groups.firstWhere((x) => '${x['name']}' == _selected!);
    final gid = g['id'] as int;
    if (_members.contains(userId)) {
      await RbacService.removeMember(gid, userId);
    } else {
      await RbacService.addMember(gid, userId);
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
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.group_work_rounded, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: AppText('گروه‌های کاربری و مجوز چهارگانه فرم‌ها',
                    style: Theme.of(context).textTheme.titleLarge),
              ),
              FilledButton.icon(
                onPressed: _addGroupDialog,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('گروه جدید'),
              ),
            ]),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final g in _groups)
                  ChoiceChip(
                    label: Text('${g['name']}'),
                    selected: _selected == '${g['name']}',
                    onSelected: (_) => _loadGroup('${g['name']}'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (_selected != null) ...[
              // ── اعضا ──
              Text('اعضای گروه (${_members.length} نفر):',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final u in _users)
                    FilterChip(
                      label: Text('${u['display_name'] ?? u['username']}'),
                      selected: _members.contains(u['id']),
                      onSelected: (_) => _toggleMember(u['id'] as int),
                    ),
                ],
              ),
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
                      final g = _groups
                          .firstWhere((x) => '${x['name']}' == _selected!);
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
    );
  }
}
