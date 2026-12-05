/// کاشی تعاملی — بازخورد بصری حرکت موس روی آیکن‌ها و کارت‌ها (طراحی پویا)
/// پرامپت 3.4 فاز D — تأکید hover زیر کلید `hoverMotionEnabled` و نور
/// تم‌آگاه زیر کلید `lightingEnabled`؛ خاموش = فقط رنگ حالت فعال (اطلاعاتی).
library;

import 'package:flutter/material.dart';

import '../../core/theme/motion_tokens.dart';
import '../../core/theme/theme_config.dart';
import '../motion/motion_widgets.dart' show motionOf;

/// هاور: بزرگ‌شدگی ملایم + پس‌زمینه pill + فعال‌سازی با رنگ تاکیدی تم
class HoverTile extends StatefulWidget {
  final Widget child;
  final bool active;
  final double radius;
  final Color hoverColor;
  final Color activeColor;
  final bool animate;
  final VoidCallback? onTap;
  final double hoverScale;

  const HoverTile({
    super.key,
    required this.child,
    this.active = false,
    required this.radius,
    required this.hoverColor,
    required this.activeColor,
    this.animate = true,
    this.onTap,
    this.hoverScale = 1.02,
  });

  @override
  State<HoverTile> createState() => _HoverTileState();
}

class _HoverTileState extends State<HoverTile> {
  bool hovering = false;

  @override
  Widget build(BuildContext context) {
    // پرامپت 3.4 — کلید تفکیکی hover + نور تم‌آگاه از توکن‌های حرکت
    final cfg = AppThemeScope.of(context);
    final tokens = motionOf(context);
    final hoverOn = widget.animate && cfg.hoverMotionEnabled;
    final glowOn = hoverOn && cfg.lightingEnabled;
    return MouseRegion(
      onEnter: (_) => setState(() => hovering = true),
      onExit: (_) => setState(() => hovering = false),
      cursor: widget.onTap == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: hovering && hoverOn ? widget.hoverScale : 1.0,
          duration: Duration(milliseconds: tokens.navMs),
          curve: tokens.hoverCurve,
          child: AnimatedContainer(
            duration: Duration(milliseconds: tokens.navMs),
            curve: tokens.hoverCurve,
            decoration: BoxDecoration(
              color: widget.active
                  ? widget.activeColor
                  : hovering && hoverOn
                      ? widget.hoverColor
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(widget.radius),
              border: widget.active
                  ? Border.all(
                      color: hovering
                          ? widget.hoverColor
                          : Colors.transparent)
                  : null,
              // نور تم‌آگاه — BoxShadow ارزان از توکن تم (قاعده ۱۱)
              boxShadow: [
                BoxShadow(
                  color: tokens.glowColor.withValues(
                      alpha: glowOn && hovering
                          ? tokens.glowAlphaHover
                          : 0),
                  blurRadius: glowOn && hovering ? tokens.glowBlur : 0,
                  spreadRadius: glowOn && hovering
                      ? tokens.glowSpread
                      : 0,
                ),
              ],
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
