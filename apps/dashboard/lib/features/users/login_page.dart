/// صفحه ورود کاربر — فاز ۲ (بند ۸) + اصلاحات v3.6.6 (آیتم‌های ۳، ۴ و ۶)
///
/// آیتم ۳ — پیش‌پر کردن admin/admin فقط تا وقتی رمز پیش‌فرض عوض نشده؛
///           پس از تغییر رمز در اولین ورود، فرم خالی می‌آید و hint پیش‌فرض
///           حذف می‌شود + گزینه «ذخیره رمز عبور» برای ورود سریع بعدی.
/// آیتم ۴ — کلید کنار «نام کاربری»: فهرست جستجودار کاربران ثبت‌شده
///           (اکانت سازنده هرگز در این فهرست نشان داده نمی‌شود).
/// آیتم ۶ — پیام قفل با زمان باقی‌مانده (دقیقه/ثانیه).
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/repos.dart';
import '../../core/services/app_session.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/saved_login_service.dart';
import '../../shared/widgets/app_text.dart';
import '../../shared/widgets/searchable_pick.dart';

class LoginPage extends StatefulWidget {
  final AppSession session;
  final VoidCallback onLoggedIn;
  const LoginPage({super.key, required this.session, required this.onLoggedIn});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final TextEditingController userCtrl;
  late final TextEditingController passCtrl;
  bool busy = false;
  String error = '';
  bool obscure = true;
  // آیتم ۳ — ذخیره رمز
  bool remember = false;
  bool remembered = false; // آیا ورود ذخیره‌شده بازیابی شده است؟
  bool adminDefault = false; // رمز پیش‌فرض هنوز عوض نشده؟
  // آیتم ۶ — تایمر نمایش زمان باقی‌مانده قفل
  Timer? _lockTimer;
  String lockLeft = '';

  @override
  void initState() {
    super.initState();
    userCtrl = TextEditingController();
    passCtrl = TextEditingController();
    _prefill();
  }

  Future<void> _prefill() async {
    // آیتم ۳ — اول رمز ذخیره‌شده (اگر کاربر تیک زده باشد)، بعد پیش‌فرض
    final saved = await SavedLoginService.load();
    if (saved != null) {
      userCtrl.text = saved.$1;
      passCtrl.text = saved.$2;
      setState(() {
        remembered = true;
        remember = true;
      });
      return;
    }
    // بند ۸ قدیمی — فقط تا وقتی admin هنوز روی رمز پیش‌فرض است
    final stillDefault = await AuthService.adminStillDefault();
    if (!mounted) return;
    setState(() {
      adminDefault = stillDefault;
      if (stillDefault) {
        userCtrl.text = AuthService.defaultAdminUsername;
        passCtrl.text = AuthService.defaultAdminPassword;
      }
    });
  }

  @override
  void dispose() {
    _lockTimer?.cancel();
    userCtrl.dispose();
    passCtrl.dispose();
    super.dispose();
  }

  void _startLockTicker() {
    _lockTimer?.cancel();
    _lockTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      final left = AuthService.lockRemainingText();
      setState(() => lockLeft = left);
      if (left.isEmpty) t.cancel();
    });
  }

  /// آیتم ۴ — فهرست جستجودار کاربران برای انتخاب نام کاربری
  Future<void> _pickUser() async {
    List<Map<String, Object?>> rows;
    try {
      rows = (await UserRepo.list())
          .where((r) => ((r['is_active'] ?? 1) as int) == 1)
          .toList();
    } catch (_) {
      rows = [];
    }
    if (!mounted) return;
    // آیتم ۴ — نام کاربری سازنده هرگز در فهرست نیست
    final options = <PickOption>[
      for (final r in rows)
        if ((r['role'] ?? '') as String != kRoleCreator)
          PickOption(
            value: '${r['username']}',
            title: '${r['username']}',
            subtitle: '${(r['display_name'] ?? '')}',
          ),
    ];
    if (options.isEmpty) {
      setState(() => error =
          'هیچ کاربر ثبت‌شده‌ای برای انتخاب نیست — نام کاربری را تایپ کنید');
      return;
    }
    final picked = await showSearchablePickDialog(
      context,
      title: 'انتخاب کاربر',
      options: options,
      searchHint: 'جستجوی نام کاربری یا نام…',
    );
    if (picked == null || !mounted) return;
    setState(() {
      userCtrl.text = picked.value;
      error = '';
    });
    // فوکوس روی رمز عبور — کاربر فقط رمز را وارد می‌کند
    passCtrl.clear();
  }

  Future<void> _login() async {
    setState(() {
      busy = true;
      error = '';
    });
    final err = await widget.session.loginWith(userCtrl.text, passCtrl.text);
    if (!mounted) return;
    if (err != null) {
      // آیتم ۶ — اگر قفل شد تایمر شمارش معکوس ببینیم؛ وگرنه هم برای اطمینان
      setState(() {
        busy = false;
        error = err;
      });
      _startLockTicker();
      return;
    }
    // آیتم ۳ — ذخیره یا پاک کردن رمز بر اساس تیک کاربر
    if (remember) {
      await SavedLoginService.save(userCtrl.text.trim(), passCtrl.text);
    } else {
      await SavedLoginService.clear();
    }
    if (!mounted) return;
    // فاز ۱ Commercial 3.0 — تغییر اجباری پس از ورود با رمز پیش‌فرض
    // v3.7 بند ۱ — اکنون هم نام‌کاربری و هم رمز باید تغییر کند
    if (widget.session.mustChangePassword) {
      final changed = await _forceChangeUsernameAndPassword();
      if (!changed) {
        // بدون تغییر ادامه ممکن نیست — خروج از نشست و پیام
        await widget.session.logout();
        if (!mounted) return;
        setState(() {
          busy = false;
          error = 'ادامه برنامه فقط با تغییر نام‌کاربری و رمز پیش‌فرض ممکن است.';
        });
        return;
      }
      widget.session.mustChangePassword = false;
    }
    if (!mounted) return;
    setState(() => busy = false);
    widget.onLoggedIn();
  }

  /// دیالوغ غیرقابل‌بستن تغییر اجباری نام‌کاربری و رمز — خروجی true فقط پس از تغییر موفق
  /// v3.7 بند ۱ — پیش‌تر فقط رمز اجباری بود؛ اکنون مدیر باید نام‌کاربری admin
  /// را هم عوض کند تا «admin» به‌کلی از سیستم حذف شود.
  Future<bool> _forceChangeUsernameAndPassword() async {
    final c0 = TextEditingController();
    final c1 = TextEditingController();
    final c2 = TextEditingController();
    String? dlgErr;
    var dlgBusy = false;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black87,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        Future<void> doChange() async {
          if (dlgBusy) return; // ضد ثبت چندباره
          final u = c0.text.trim();
          final p1 = c1.text.trim();
          final p2 = c2.text.trim();
          if (p1.length < 6) {
            setD(() => dlgErr = 'رمز باید حداقل ۶ نویسه باشد');
            return;
          }
          if (p1 != p2) {
            setD(() => dlgErr = 'تکرار رمز مطابقت ندارد');
            return;
          }
          setD(() => dlgBusy = true);
          final err = await AuthService.changeUsernameAndPassword(
              userId: widget.session.currentUser!.id,
              newUsername: u,
              newPassword: p1);
          setD(() => dlgBusy = false);
          if (err != null) {
            setD(() => dlgErr = err);
            return;
          }
          // هم‌گام‌سازی نشست جاری با نام‌کاربری جدید
          final old = widget.session.currentUser!;
          widget.session.currentUser = AuthUser(
              id: old.id,
              username: u,
              displayName: old.displayName,
              role: old.role,
              isActive: old.isActive,
              perms: old.perms);
          Navigator.of(ctx).pop(true);
        }

        final p = Theme.of(ctx).colorScheme;
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تغییر اجباری نام کاربری و رمز'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('شما با نام‌کاربری/رمز پیش‌فرض وارد شده‌اید؛ برای امنیت '
                    'فروشگاه باید هر دو را تغییر دهید تا ادامه دهید.',
                    style: TextStyle(fontSize: 12.5, color: p.outline)),
                const SizedBox(height: 12),
                TextField(
                  controller: c0,
                  autofillHints: const [],
                  decoration: const InputDecoration(
                      labelText: 'نام کاربری جدید (انگلیسی، حداقل ۳ نویسه)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: c1,
                  obscureText: true,
                  decoration: const InputDecoration(
                      labelText: 'رمز جدید (حداقل ۶ نویسه)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: c2,
                  obscureText: true,
                  decoration:
                      const InputDecoration(labelText: 'تکرار رمز جدید'),
                ),
                if (dlgErr != null) ...[
                  const SizedBox(height: 8),
                  Text(dlgErr!,
                      style: const TextStyle(color: Colors.red, fontSize: 12)),
                ],
              ],
            ),
            actions: [
              FilledButton.icon(
                onPressed: dlgBusy ? null : doChange,
                icon: dlgBusy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.lock_reset),
                label: const Text('تغییر و ادامه'),
              ),
            ],
          ),
        );
      }),
    );
    // v3.5 — controllerهای دیالوگ دیسپوز صریح نمی‌شوند: حین انیمیشن خروج دیالوگ،
    // TextField هنوز از آنها استفاده می‌کند (use-after-dispose) و تایمر تأخیری هم
    // در تست ویجت «pending timer» می‌گیرد — جمع‌آوری به GC واگذار می‌شود
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final p = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                elevation: 4,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18)),
                child: Padding(
                  padding: const EdgeInsets.all(26),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(Icons.build_circle, size: 54, color: p.primary),
                      const SizedBox(height: 8),
                      AppText(AppInfo.appName,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.bold)),
                      AppText('ورود به حساب کاربری',
                          textAlign: TextAlign.center,
                          style:
                              TextStyle(fontSize: 12.5, color: p.outline)),
                      const SizedBox(height: 20),
                      // آیتم ۴ — کلید فهرست کاربران کنار نام کاربری
                      TextField(
                        controller: userCtrl,
                        decoration: InputDecoration(
                          labelText: 'نام کاربری',
                          prefixIcon: const Icon(Icons.person_outline),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip: 'فهرست کاربران (جستجو و انتخاب)',
                            icon: const Icon(Icons.supervised_user_circle_outlined,
                                size: 22),
                            onPressed: _pickUser,
                          ),
                        ),
                        onSubmitted: (_) => _login(),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: passCtrl,
                        obscureText: obscure,
                        decoration: InputDecoration(
                          labelText: 'رمز عبور',
                          prefixIcon: const Icon(Icons.lock_outline),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            icon: Icon(obscure
                                ? Icons.visibility_off
                                : Icons.visibility),
                            onPressed: () =>
                                setState(() => obscure = !obscure),
                          ),
                        ),
                        onSubmitted: (_) => _login(),
                      ),
                      const SizedBox(height: 4),
                      // آیتم ۳ — گزینه ذخیره رمز عبور
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text('ذخیره رمز عبور (ورود سریع در اجرای بعدی)',
                            style: TextStyle(
                                fontSize: 12.5,
                                color: Theme.of(context)
                                    .textTheme
                                    .bodyLarge
                                    ?.color)),
                        value: remember,
                        onChanged: (v) =>
                            setState(() => remember = v ?? false),
                      ),
                      const SizedBox(height: 6),
                      if (error.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: AppText(error,
                              style: const TextStyle(
                                  color: Colors.red, fontSize: 12.5)),
                        ),
                      // آیتم ۶ — شمارش معکوس قفل
                      if (lockLeft.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: AppText('زمان باقی‌مانده قفل: $lockLeft',
                              style: TextStyle(
                                  color: Colors.orange.shade800,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                        ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 44,
                        child: FilledButton.icon(
                          onPressed: busy ? null : _login,
                          icon: busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.login),
                          label: Text(remembered
                              ? 'ورود (رمز ذخیره‌شده)'
                              : 'ورود'),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Divider(color: p.outline.withValues(alpha: 0.3)),
                      // آیتم ۳ — hint پیش‌فرض فقط تا وقتی رمز پیش‌فرض عوض نشده
                      if (adminDefault) ...[
                        AppText(
                          'ورود پیش‌فرض: admin / admin — پس از ورود، از بخش «کاربران» رمز خود را عوض کنید.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 11.5, color: p.outline, height: 1.7),
                        ),
                        const SizedBox(height: 4),
                      ] else if (remembered) ...[
                        AppText(
                          'رمز ذخیره‌شده از اجرای قبل بازیابی شد — برای ورود فقط «ورود» را بزنید.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 11.5, color: p.outline, height: 1.7),
                        ),
                        const SizedBox(height: 4),
                      ],
                      AppText(
                        '${VendorInfo.companyName} — ${VendorInfo.phoneDisplay}',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11, color: p.outline),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
