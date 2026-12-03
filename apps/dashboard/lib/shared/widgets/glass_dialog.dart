/// پرامپت 3.1 §۱۳ — دیالوگ شیشه‌ای اختصاصی
/// ClipRRect + BackdropFilter + DecoratedBox از GlassTokens؛
/// در تم غیرشیشه‌ای دیالوگ ماتِ استاندارد.
library;

import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme/glass_tokens.dart';

Future<T?> showGlassDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final tokens = Theme.of(context).extension<GlassTokens>();
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      // هیچ تم سطحی‌ای قربانی نمی‌شود: در تم مات، DialogTheme پیش‌فرض
      child: _GlassDialogShell(child: builder(ctx)),
    ),
  );
}

class _GlassDialogShell extends StatelessWidget {
  final Widget child;
  const _GlassDialogShell({required this.child});

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GlassTokens>();
    final glass = tokens != null && tokens.enabled;

    if (!glass) {
      // تم استاندارد: دیالوگ با تم خود برنامه (DialogTheme)
      return Dialog(child: child);
    }

    final sigma = tokens!.blurSigma.clamp(0.0, 24.0);
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(tokens.radius * 0.9),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [tokens.fillTop, tokens.fillBottom],
              ),
              borderRadius:
                  BorderRadius.circular(tokens.radius * 0.9),
              border: Border.all(color: tokens.border, width: tokens.borderWidth),
              boxShadow: [
                BoxShadow(
                  color: tokens.shadow,
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
