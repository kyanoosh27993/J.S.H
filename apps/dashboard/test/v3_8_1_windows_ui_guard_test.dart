/// گارد ۴ مورد UI ویندوز — PKG-W4 (پرامپت جامع صاحب برنامه، هم‌بند ۱..۴)
/// سطح سرویس/ویجت روی هارنس واقعی Flutter (بدون Mock):
///   بند ۱ — مینی‌مایز واقعی پنجره‌های درون‌برنامه‌ای
///   بند ۳ — F4: بستن پنجره فعال با گارد فرم ذخیره‌نشده
///   بند ۴ — ریسایز پایین‌چپ: درگ چپ/پایین = بزرگ‌تر به سمت چپ/پایین
///   بند ۲ (تعریف میانبرهای سیستمی) — در ویجت ShortcutsPage (هشدارهای
///   رزروشده‌ها) پیاده شد؛ تست runtime کلیدهای سیستمی = ویندوز واقعی.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jsh_service_dashboard/core/services/dirty_form_registry.dart';
import 'package:jsh_service_dashboard/core/theme/theme_config.dart';
import 'package:jsh_service_dashboard/features/windows/window_host.dart';
import 'package:jsh_service_dashboard/features/windows/window_service.dart';

AppWindow _win(String id) => AppWindow(
      id: id,
      title: 'پنجره $id',
      icon: Icons.window,
      menuIndex: 0,
    );

Widget _hostWrap(AppWindow w, {Size size = const Size(1200, 900)}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: ThemeConfigScope(
        child: Scaffold(
          body: SizedBox(
            width: size.width,
            height: size.height,
            child: Stack(children: [
              WindowHost(
                  key: ValueKey('win-${w.id}'),
                  window: w,
                  child: const Placeholder()),
            ]),
          ),
        ),
      ),
    ),
  );
}

/// ThemeConfigScope اگر در تم برنامه نیست — WindowHost از AppThemeScope.of
/// استفاده می‌کند؛ در تست با fallback پیش‌فرض کار می‌کند
class ThemeConfigScope extends StatelessWidget {
  final Widget child;
  const ThemeConfigScope({super.key, required this.child});
  @override
  Widget build(BuildContext context) => child;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    WindowService.I.resetForTest();
    DirtyFormRegistry.reset();
  });

  test('W4-۱ — مینی‌مایز واقعی: از لایه حذف ولی در فهرست باز می‌ماند',
      () async {
    final svc = WindowService.I;
    svc.open(id: 'w1', title: 'مشتریان', icon: Icons.people, menuIndex: 1);
    expect(svc.isMinimized('w1'), isFalse);
    svc.minimize('w1');
    expect(svc.isMinimized('w1'), isTrue,
        reason: 'بعد از مینی‌مایز، پنجره در حالت حداقل است');
    expect(svc.byId('w1'), isNotNull,
        reason: 'پنجره حداقل‌شده بسته نمی‌شود — باز می‌ماند');
    svc.restore('w1');
    expect(svc.isMinimized('w1'), isFalse,
        reason: 'بازگرداندن پنجره را بالا می‌آورد');
    // بستن، وضعیت حداقل را هم پاک می‌کند
    svc.minimize('w1');
    svc.closeSilently('w1');
    expect(svc.byId('w1'), isNull);
    expect(svc.isMinimized('w1'), isFalse);
  });

  test('W4-۱ب — کلیک دوباره منو (open موجود) پنجره حداقل‌شده را برمی‌گرداند',
      () async {
    final svc = WindowService.I;
    svc.open(id: 'w1', title: 'مشتریان', icon: Icons.people, menuIndex: 1);
    svc.minimize('w1');
    svc.open(id: 'w1', title: 'مشتریان', icon: Icons.people, menuIndex: 1);
    expect(svc.isMinimized('w1'), isFalse,
        reason: 'open روی پنجره موجود باید حداقل را بردارد');
  });

  testWidgets('W4-۴ — ریسایز پایین‌چپ: درگ چپ/پایین = بزرگ‌تر به چپ/پایین',
      (tester) async {
    final w = _win('rz');
    final svc = WindowService.I;
    // پنجره در قاب آزمونی ۸۰۰×۶۰۰ کامل دیده شود (دستگیره زیر قاب نرود)
    final opened = svc.open(
        id: w.id,
        title: w.title,
        icon: w.icon,
        menuIndex: 0,
        position: const Offset(100, 50),
        size: const Size(600, 400));
    // ویجت باید با همان هندسه سرویس ساخته شود (host از widget.window می‌خواند)
    await tester.pumpWidget(_hostWrap(opened));
    await tester.pumpAndSettle();
    // دستگیره پایین-چپ — آیکن جنوب‌غرب
    final handle = find.byIcon(Icons.south_west_rounded);
    expect(handle, findsOneWidget);
    final before = svc.byId('rz')!;
    expect(before.size, const Size(600, 400));
    expect(before.position.dx, 100);
    // درگ به سمت چپ (dx منفی) و پایین (dy مثبت)
    debugPrint('W4 handleCenter=${tester.getCenter(handle)}');
    final mats = find.byType(Material);
    debugPrint('W4 materials=${mats.evaluate().length} rects=${[
      for (final m in mats.evaluate().take(3))
        tester.getRect(find.byWidget(m.widget))
    ]}');
    debugPrint('W4 winSvc=${WindowService.I.byId('rz')}');
    await tester.dragFrom(tester.getCenter(handle), const Offset(-60, 40));
    await tester.pumpAndSettle();
    final after = svc.byId('rz')!;
    expect(after.size.width, 660,
        reason: 'درگ چپ باید پنجره را پهن‌تر کند (۶۰۰+۶۰)');
    expect(after.size.height, 440,
        reason: 'درگ پایین باید پنجره را بلندتر کند (۴۰۰+۴۰)');
    expect(after.position.dx, 40,
        reason: 'لبه چپ باید همراه دستگیره به چپ برود (۱۰۰−۶۰)');
    expect(after.position.dy, 50,
        reason: 'بالا ثابت می‌ماند — رشد به سمت پایین');
  });

  testWidgets('W4-۳ — F4/بستن گارد‌دار: فرم ذخیره‌نشده → دیالوگ سه‌گزینه‌ای',
      (tester) async {
    final w = _win('f4');
    WindowService.I.open(
        id: w.id,
        title: w.title,
        icon: w.icon,
        menuIndex: 0,
        position: const Offset(100, 100));
    DirtyFormRegistry.markDirty(w.id, 'فرم مشتری تست');
    bool closed = false;
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: FilledButton(
                onPressed: () async {
                  // همان مسیری که شل برای F4 صدا می‌زند
                  await closeWindowGuarded(ctx, w.id);
                  closed = WindowService.I.byId(w.id) == null;
                },
                child: const Text('F4'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('F4'));
    await tester.pumpAndSettle();
    // دیالوگ سه‌گزینه‌ای ظاهر می‌شود
    expect(find.text('فرم ذخیره‌نشده'), findsOneWidget);
    expect(find.text('لغو دستور بستن'), findsOneWidget);
    expect(find.text('بدون ذخیره ببند'), findsOneWidget);
    expect(find.text('ذخیره و بستن'), findsOneWidget);
    // «لغو» → پنجره باز می‌ماند
    await tester.tap(find.text('لغو دستور بستن'));
    await tester.pumpAndSettle();
    expect(WindowService.I.byId('f4'), isNotNull);
    expect(closed, isFalse);
    // دوباره → «بدون ذخیره ببند» → بسته می‌شود
    await tester.tap(find.text('F4'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('بدون ذخیره ببند'));
    await tester.pumpAndSettle();
    expect(WindowService.I.byId('f4'), isNull,
        reason: 'بستن بدون ذخیره باید پنجره را ببندد');
    expect(closed, isTrue);
  });
}
