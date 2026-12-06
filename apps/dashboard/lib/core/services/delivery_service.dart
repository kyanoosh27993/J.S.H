/// سرویس تحویل — فاز ۳ (بند ۱۱)
/// تغییر وضعیت «آماده تحویل» به «تحویل داده شده» فقط با تاییدیه انجام می‌شود؛
/// اگر تسویه نشده باشد، کاربر انتخاب می‌کند: تسویه کامل و تحویل، یا تحویل با
/// بدهی با تایید صریح. پس از تحویل، رکورد فاکتور سفارش در جدول invoices
/// ساخته می‌شود (پیش‌فاکتور → فاکتور) و همه‌چیز با کاربر و تاریخ ثبت می‌شود.
/// شماره‌گذاری استاندارد فاکتور در فاز ۵ جایگزین شماره موقت می‌شود.
library;

import '../models.dart';
import '../db/db.dart';
import '../repos.dart';
import '../utils.dart' show statusLabel;
import '../warranty.dart';
import 'app_session.dart';
import 'supervisor_service.dart' show AuditRepo;

enum DeliveryDecision {
  /// تسویه کامل باقیمانده و سپس تحویل
  settleAndDeliver,

  /// تحویل با بدهی — تایید صریح کاربر
  deliverWithDebt,
}

class DeliveryResult {
  final bool ok;
  final String message; // پیام فارسی برای اسنک‌بار
  final int invoiceId;
  const DeliveryResult(this.ok, this.message, {this.invoiceId = 0});
}

class DeliveryService {
  /// جمع فاکتور سفارش: اقلام ثبت‌شده یا برآورد اولیه
  static Future<int> totalOf(Ticket t) async {
    final items = await TicketItemRepo.byTicket(t.id!);
    final sum = items.fold<int>(0, (s, i) => s + i.price * i.qty);
    return sum > 0 ? sum : t.estimateAmount;
  }

  /// باقیمانده تسویه سفارش
  static Future<int> remainingOf(Ticket t) async {
    // v3.5 (BUG-05) — فرمول مانده نسخه ۴: تخفیف و برگشت لحاظ می‌شود
    final db = await Db.instance();
    final inv = await db.query('invoices',
        where: 'ticket_id=? AND kind=?',
        whereArgs: [t.id!, 'final'],
        orderBy: 'id DESC',
        limit: 1);
    if (inv.isNotEmpty) return InvoiceRepo.remainingOfRow(inv.first);
    final paid = await PaymentRepo.paidSum(t.id!);
    return (await totalOf(t)) - paid;
  }

  /// ساخت/به‌روزرسانی رکورد فاکتور سفارش تحویل‌شده — پیش‌فاکتور → فاکتور
  static Future<int> ensureInvoice(Ticket t, int userId) async {
    // فاز ۵ — شماره‌گذاری استاندارد سال+روز+۴رقمی از طریق InvoiceRepo
    return InvoiceRepo.createFromTicket(ticket: t, kind: InvoiceRepo.kindFinal);
  }

  /// انجام تحویل — تصمیم را ثبت‌کننده UI می‌گیرد (دیالوگ تاییدیه)
  /// اگر settleAndDeliver باشد، باقیمانده به‌عنوان پرداخت نهایی با کاربر
  /// وصول‌کننده ثبت و سپس تحویل انجام می‌شود.
  static Future<DeliveryResult> deliver(
    Ticket t, {
    required DeliveryDecision decision,
  }) async {

    final me = AppSession.I.currentUser;
    final userId = me?.id ?? 0;
    final remaining = await remainingOf(t);

    if (remaining > 0 && decision == DeliveryDecision.settleAndDeliver) {
      await PaymentRepo.insert(Payment(
        ticketId: t.id!,
        amount: remaining,
        kind: 'final',
        userId: me?.id,
      ));
      await AuditRepo.log('settle',
          'تسویه کامل سفارش #${t.id} به مبلغ $remaining — کاربر #$userId');
    }

    // تغییر وضعیت با ثبت کاربر و دلیل (بند ۱۱ + بند ۸)
    await TicketRepo.changeStatus(
      t.id!,
      'delivered',
      userId: userId,
      reason: decision == DeliveryDecision.settleAndDeliver
          ? 'تحویل با تاییدیه و تسویه کامل حساب'
          : (remaining > 0
              ? 'تحویل با بدهی $remaining تومان — تایید صریح کاربر'
              : 'تحویل با تاییدیه — حساب تسویه است'),
      note: 'تاییدیه تحویل ثبت شد',
    );

    // گارانتی خودکار هنگام تحویل
    try {
      final months = await WarrantyRepo.defaultMonths();
      await WarrantyRepo.upsertForTicket(t.id!, months);
    } catch (_) {}

    // پیش‌فاکتور → فاکتور
    final invId = await ensureInvoice(t, userId);

    return DeliveryResult(
      true,
      remaining > 0 && decision == DeliveryDecision.settleAndDeliver
          ? 'تسویه کامل و تحویل ثبت شد — فاکتور صادر شد'
          : 'تحویل ثبت شد — فاکتور صادر شد',
      invoiceId: invId,
    );
  }

  /// فاز ۸ (K-5) — برگشت تحویل با مجوز + لاگ دلیل.
  /// «تسویه‌شده و تحویل‌شده» حذف/تغییر نمی‌شود؛ مسیر قانونی، برگشت تحویل است:
  /// فقط کاربر دارای مجوز «برگشت وضعیت»، با ثبت دلیل الزامی؛ وضعیت به مرحله
  /// قبل از تحویل (از لاگ وضعیت‌ها) برمی‌گردد و در audit_log هم ثبت می‌شود.
  static Future<DeliveryResult> undoDeliver(
    Ticket t, {
    required String reason,
  }) async {
    final me = AppSession.I.currentUser;
    if (me == null || !me.can('action.status.revert')) {
      return const DeliveryResult(
          false, 'دسترسی «برگشت وضعیت به مرحله قبل» برای شما مجاز نیست');
    }
    if (t.status != 'delivered') {
      return const DeliveryResult(false, 'سفارش در وضعیت «تحویل داده شده» نیست');
    }
    if (reason.trim().isEmpty) {
      return const DeliveryResult(false, 'دلیل برگشت تحویل الزامی است');
    }
    // مرحله قبل از تحویل — از تاریخچه وضعیت‌ها (نخستین گذار به delivered)
    final log = await TicketRepo.statusLog(t.id!);
    String prev = 'ready';
    for (final row in log) {
      if ('${row['to_status']}' == 'delivered' &&
          '${row['from_status']}'.isNotEmpty &&
          '${row['from_status']}' != 'delivered') {
        prev = '${row['from_status']}';
        break;
      }
    }
    await TicketRepo.changeStatus(
      t.id!,
      prev,
      userId: me.id,
      reason: 'برگشت تحویل — دلیل: ${reason.trim()}',
      note: 'برگشت تحویل با مجوز و ثبت دلیل (فاز ۸)',
    );
    await AuditRepo.log('delivery_rollback',
        'برگشت تحویل سفارش #${t.id} به «${statusLabel(prev)}» — کاربر #${me.id} — دلیل: ${reason.trim()}');
    return DeliveryResult(
        true, 'تحویل برگشت خورد — وضعیت: ${statusLabel(prev)}');
  }
}
