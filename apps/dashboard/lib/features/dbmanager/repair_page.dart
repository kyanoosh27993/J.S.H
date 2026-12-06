/// v3.5 (فاز E) — صفحه «تکمیل اطلاعات ناقص» پس از بازیابی بک‌آپ قدیمی
/// لیست خطاها با کلیک-رفع + progress «X از Y» + خروج خودکار سطر از لیست.
/// تا پاکسازی کامل لیست، این صفحه تنها بخش قابل دسترس برنامه است (repair-mode).
library;

import 'package:flutter/material.dart';

import '../../core/services/repair_service.dart';
import '../../core/services/app_session.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/perm.dart';

class RepairPage extends StatefulWidget {
  final VoidCallback? onDone;
  const RepairPage({super.key, this.onDone});
  @override
  State<RepairPage> createState() => _RepairPageState();
}

class _RepairPageState extends State<RepairPage> {
  List<RepairItem> items = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => loading = true);
    final list = await RepairService.scanIncomplete();
    if (!mounted) return;
    setState(() {
      items = list;
      loading = false;
    });
  }

  Future<void> _fixItem(RepairItem it) async {
    // دیالوغ تکمیل فیلدهای اجباری همین سطر
    final controllers = {
      for (final f in it.missing) f.column: TextEditingController(),
    };
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('رفع خطا — ${it.title}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final f in it.missing)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: controllers[f.column],
                    autofocus: f == it.missing.first,
                    decoration: InputDecoration(
                        labelText: '${f.labelFa} (اجباری) *'),
                  ),
                ),
              const Text('بعد از ذخیره، این سطر خودکار از لیست خطاها خارج می‌شود.',
                  style: TextStyle(fontSize: 12, color: Colors.grey)),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('بعداً')),
            FilledButton(
                onPressed: () {
                  // همه فیلدها باید پر شوند
                  final ok = controllers.values
                      .every((c) => c.text.trim().isNotEmpty);
                  if (!ok) return;
                  Navigator.pop(ctx, true);
                },
                child: const Text('ذخیره و رفع خطا')),
          ],
        ),
      ),
    );
    if (saved == true) {
      for (final f in it.missing) {
        final c = controllers[f.column]!;
        final v = int.tryParse(c.text.trim()) ?? c.text.trim();
        await RepairService.fixField(it.table, it.rowId, f.column, v);
      }
      await _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    // RBAC-003 (v3.6.1) — گارد عمق مسیر fail-closed: تکمیل پس از بازیابی
    // عملیات حساس دیتابیس است — فقط دارنده دسترسی بک‌آپ و بازیابی.
    return PermGuard.gate(
      user: AppSession.I.currentUser,
      pageKey: 'dbmanager',
      sectionLabel: 'تکمیل اطلاعات ناقص پس از بازیابی',
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('تکمیل اطلاعات ناقص پس از بازیابی'),
        ),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  // ── هشدار و progress ──
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    color: Colors.orange.shade50,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('⚠️ اطلاعات بازیابی‌شده قدیمی است؛ الزامات اجباری '
                            'نسخه فعلی را باید تکمیل کنید.',
                            style: TextStyle(
                                fontSize: 13, color: Colors.orange.shade900)),
                        const SizedBox(height: 6),
                        Text(
                            '${items.length} خطا باقی مانده — تا پاکسازی کامل '
                            'این لیست، سایر بخش‌های برنامه قفل است.',
                            style: const TextStyle(fontSize: 13)),
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                            value: items.isEmpty
                                ? 1
                                : null,
                            minHeight: 6),
                        if (items.isNotEmpty)
                          Text('باقی: ${items.length} خطا',
                              style: const TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
                  // ── لیست خطاها ──
                  Expanded(
                    child: items.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.verified_rounded,
                                    size: 48, color: Colors.teal),
                                const SizedBox(height: 8),
                                const AppText('همه اطلاعات ناقص تکمیل شد ✅'),
                                const SizedBox(height: 12),
                                FilledButton.icon(
                                  onPressed: () async {
                                    await RepairService.setRepairMode(false);
                                    widget.onDone?.call();
                                  },
                                  icon: const Icon(Icons.check_circle),
                                  label: const Text(
                                      'پایان تکمیل — ورود به برنامه'),
                                ),
                              ],
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(10),
                            itemCount: items.length,
                            itemBuilder: (ctx, i) {
                              final it = items[i];
                              return Card(
                                margin:
                                    const EdgeInsets.symmetric(vertical: 3),
                                child: ListTile(
                                  leading: CircleAvatar(
                                      radius: 6,
                                      backgroundColor: Colors.red.shade400),
                                  title: Text(it.title,
                                      style: const TextStyle(fontSize: 13.5)),
                                  subtitle: Text(
                                      'ناقص: ${it.missing.map((f) => f.labelFa).join('، ')}',
                                      style: const TextStyle(fontSize: 12)),
                                  trailing: FilledButton.tonalIcon(
                                    onPressed: () => _fixItem(it),
                                    icon: const Icon(Icons.build_circle,
                                        size: 17),
                                    label: const Text('رفع خطا'),
                                  ),
                                  onTap: () => _fixItem(it),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
      ),
    );
  }

}
