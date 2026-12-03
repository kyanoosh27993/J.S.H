import 'package:flutter/material.dart';

import 'app.dart';
import 'core/services/supervisor_service.dart';
import 'core/services/app_session.dart';
import 'core/services/font_service.dart';
import 'core/theme/theme_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // فاز ۷ Commercial 3.0 — هر خطای فریم‌ورک در audit_log ثبت می‌شود
  // تا پشتیبانی بتواند عیب‌یابی کند (خطاها هرگز بی‌صدا از بین نمی‌روند)
  FlutterError.onError = (details) {
    try {
      AuditRepo.log('flutter_error',
          '${details.library ?? ''} :: ${details.exception}');
    } catch (_) {}
    FlutterError.presentError(details);
  };
  final session = AppSession.I;
  // مقاوم‌سازی: حتی اگر راه‌اندازی اولیه خطا داد، UI بالا می‌آید تا کاربر
  // همیشه چیزی ببیند (نه صفحه سیاه) و پیام خطا نمایش داده شود
  Object? bootError;
  try {
    await session.init();
  } catch (e) {
    bootError = e;
  }
  try {
    // شخصی‌سازی: بارگذاری پیکربندی تم و فونت‌های انتخابی کاربر
    await ThemeConfig.load();
    final cfg = ThemeConfig.notifier.value;
    if (cfg.textFontPath.isNotEmpty) {
      await FontService.loadDynamicFont(cfg.textFontFamily, cfg.textFontPath);
    }
    if (cfg.numberFontPath.isNotEmpty) {
      await FontService.loadDynamicFont(cfg.numberFontFamily, cfg.numberFontPath);
    }
  } catch (_) {}
  // v0.15.1 — خطای ساخت ویجت هرگز صفحه خاکستری بی‌توضیح نمی‌دهد؛
  // متن خطا نمایش داده می‌شود تا کاربر بتواند گزارش بدهد و عیب‌یابی سریع باشد
  ErrorWidget.builder = (details) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        color: const Color(0xFFFDF3F3),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(children: [
                  Icon(Icons.error_outline, color: Color(0xFFB3261E)),
                  SizedBox(width: 8),
                  Text('خطای نمایش — این بخش بارگذاری نشد',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFB3261E))),
                ]),
                const SizedBox(height: 10),
                SelectableText(
                  '${details.exception}',
                  style: const TextStyle(fontSize: 12.5, height: 1.7),
                ),
                const SizedBox(height: 10),
                const Text(
                  'لطفاً از این صفحه عکس بگیرید و به پشتیبانی ارسال کنید.',
                  style: TextStyle(fontSize: 12, color: Colors.blueGrey),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  };
  runApp(JshDashboardApp(session: session, bootError: bootError));
}
