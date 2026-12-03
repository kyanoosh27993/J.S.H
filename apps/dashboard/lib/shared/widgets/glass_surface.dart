/// فاز E (پرامپت 3.1 §۶) — سطح شیشه‌ای واقعی با BackdropFilter
/// ClipRRect محدوده بلور را کنترل می‌کند؛ لایه انعکاس IgnorePointer است.
library;

import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme/glass_tokens.dart';

class GlassSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadiusGeometry? borderRadius;
  final double? blurSigma;
  final bool forceGlass;
  final double? radius;

  const GlassSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius,
    this.blurSigma,
    this.forceGlass = false,
    this.radius,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = theme.extension<GlassTokens>();

    if (tokens == null) {
      return Padding(
        padding: padding,
        child: child,
      );
    }

    final glassEnabled = tokens.enabled || forceGlass;

    final r = radius ?? tokens.radius;
    final shape = borderRadius ?? BorderRadius.circular(r);

    final sigma = (blurSigma ?? tokens.blurSigma).clamp(0.0, 30.0);

    final decoration = BoxDecoration(
      borderRadius: shape,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          tokens.fillTop,
          tokens.fillBottom,
        ],
      ),
      border: Border.all(
        color: tokens.border,
        width: tokens.borderWidth,
      ),
      boxShadow: [
        if (glassEnabled)
          BoxShadow(
            color: tokens.shadow,
            blurRadius: 24,
            spreadRadius: 0,
            offset: const Offset(0, 9),
          ),
      ],
    );

    if (!glassEnabled) {
      return DecoratedBox(
        decoration: decoration,
        child: Padding(
          padding: padding,
          child: child,
        ),
      );
    }

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: sigma > 0
              ? ImageFilter.blur(
                  sigmaX: sigma,
                  sigmaY: sigma,
                )
              : ImageFilter.matrix(
                  Matrix4.identity().storage,
                ),
          blendMode: BlendMode.srcOver,
          child: DecoratedBox(
            decoration: decoration,
            child: Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: shape,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            tokens.highlight.withValues(alpha: 0.18),
                            Colors.transparent,
                            tokens.accentGlow.withValues(alpha: 0.08),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: padding,
                  child: child,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
