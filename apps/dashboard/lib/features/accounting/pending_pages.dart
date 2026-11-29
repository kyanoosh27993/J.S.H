/// صفحات در حال ساخت حسابداری (نسخه ۰.۱۵) — جایگزینی فاز‌به‌فاز
/// فاکتور خرید → فاز ۴ | عملیات صندوق → فاز ۶ | دفتر حساب/بدهکاران/سود → فاز ۷
library;

import 'package:flutter/material.dart';

/// صفحه موقت با توضیح فاز در دست ساخت — تا تکمیل فاز مربوطه
class PendingPage extends StatelessWidget {
  final String title;
  final String phaseNote;
  final IconData icon;

  const PendingPage({
    super.key,
    required this.title,
    required this.phaseNote,
    this.icon = Icons.construction,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 42, color: Colors.blueGrey.shade300),
          const SizedBox(height: 12),
          Text(title,
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(phaseNote,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 12.5, color: Colors.blueGrey.shade400)),
        ]),
      ),
    );
  }
}

/// v0.15.1 — صفحه انکار دسترسی: اگر کاربری از داخل فرم دیگری به منوی بدون
/// اجازه ارجاع داده شود، به‌جای محتوا این صفحه با پیام روشن نمایش داده می‌شود
class DeniedPage extends StatelessWidget {
  const DeniedPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.lock_outline_rounded,
              size: 44, color: Colors.red.shade300),
          const SizedBox(height: 14),
          Text('شما حق دسترسی به این منو را ندارید',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
              'این بخش برای حساب کاربری شما محدود شده است.\n'
              'برای دریافت دسترسی با مدیر سیستم تماس بگیرید.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 12.5,
                  height: 1.8,
                  color: Colors.blueGrey.shade400)),
        ]),
      ),
    );
  }
}
