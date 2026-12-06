/// فاز E (پرامپت 3.1 §۸) — کارت آماده روی GlassSurface
/// جایگزین ساختاری Card برای کارت‌های محتوای برنامه.
/// پرامپت 3.4 فاز D — تأکید hover کارت‌ها (مرز + نور تم‌آگاه + شیفت ۲px)
/// زیر کلید `hoverMotionEnabled`؛ خاموش = کارت کاملاً ساکن مثل قبل.
library;

import 'package:flutter/material.dart';

import '../../core/theme/theme_config.dart';
import '../motion/motion_widgets.dart';
import 'glass_surface.dart';

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double? radius;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius,
  });

  @override
  Widget build(BuildContext context) {
    final cfg = AppThemeScope.of(context);
    return MotionHover(
      enabled: cfg.hoverMotionEnabled,
      duration: const Duration(milliseconds: 150),
      radius: BorderRadius.circular(radius ?? cfg.baseRadius),
      child: GlassSurface(
        padding: padding,
        radius: radius,
        child: child,
      ),
    );
  }
}
