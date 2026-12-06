/// v3.5 (فاز D) — پوش گاردشده: ورود عمق مسیر از میان‌برها هم از گیت view می‌گذرد
/// بدون مجوز → صفحه «دسترسی غیرمجاز» با نام دقیق فرم و راهنما
library;

import 'package:flutter/material.dart';

import '../../core/services/app_session.dart';
import 'perm.dart';

Future<T?> gatedPush<T>({
  required BuildContext context,
  required AppSession session,
  required String pageKey,
  String? sectionLabel,
  required WidgetBuilder builder,
}) async {
  final me = session.currentUser;
  final allowed = me != null &&
      (me.isAdmin || me.canView(pageKey) || me.can('page.$pageKey'));
  if (!allowed) {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PermGuard.deniedPage(
            label: sectionLabel ?? pageKey)));
    return null;
  }
  return Navigator.of(context).push<T>(MaterialPageRoute(builder: builder));
}
