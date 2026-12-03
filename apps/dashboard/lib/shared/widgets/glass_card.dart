/// فاز E (پرامپت 3.1 §۸) — کارت آماده روی GlassSurface
/// جایگزین ساختاری Card برای کارت‌های محتوای برنامه.
library;

import 'package:flutter/material.dart';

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
    return GlassSurface(
      padding: padding,
      radius: radius,
      child: child,
    );
  }
}
