/// UX-109 (v3.6.1) — وضعیت خالی عمومی برای همه لیست‌ها و جدول‌ها
/// قبلاً جدول بدون ردیف فقط سربرگ را نشان می‌داد و بدنه کاملاً خالی می‌ماند؛
/// اکنون یک پیام روشن با آیکن و راهنمای اختیاری نمایش داده می‌شود.
library;

import 'package:flutter/material.dart';

/// وضعیت خالی عمومی — آیکن + عنوان + راهنمای اختیاری
/// استاندارد نمایش «هیچ داده‌ای برای نمایش نیست» در همه بخش‌های برنامه
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? hint;
  final EdgeInsets padding;

  const EmptyState({
    super.key,
    this.icon = Icons.inbox_outlined,
    this.title = 'موردی برای نمایش نیست',
    this.hint,
    this.padding = const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: padding,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 34, color: cs.outline),
            const SizedBox(height: 10),
            Text(title,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurfaceVariant)),
            if (hint != null && hint!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(hint!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 11.5, color: cs.outline)),
            ],
          ],
        ),
      ),
    );
  }
}
