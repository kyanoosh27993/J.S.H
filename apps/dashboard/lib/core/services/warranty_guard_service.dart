/// گارد گارانتی — فاز ۹ (K-6)
/// هشدار «گارانتی ما > گارانتی فروشنده»: هنگام ثبت قلم گارانتی‌دار فروش،
/// مدت گارانتی فروشنده از آخرین خرید همان کالا (تطبیق part_id وگرنه نام)
/// پیدا می‌شود؛ اگر گارانتی ما بیشتر بود، هشدار با تایید کاربر نمایش داده
/// می‌شود و تایید در audit_log با قالب «هشدار توسط [کاربر] در [تاریخ شمسی]
/// تایید شد» ثبت می‌شود.
library;

import '../db/db.dart';
import '../repos.dart';
import '../utils.dart';
import 'supervisor_service.dart' show AuditRepo;

class WarrantyGuardService {
  /// گارانتی فروشنده برای یک کالا — آخرین خرید گارانتی‌دار
  /// تطبیق: اول part_id؛ اگر نداشت یا پیدا نشد، نام دقیق کالا
  static Future<int?> vendorMonthsFor({
    int? partId,
    required String name,
  }) async {
    final db = await Db.instance();
    final n = name.trim();
    if (n.isEmpty) return null;
    if (partId != null) {
      final rows = await db.rawQuery(
          'SELECT warranty_months FROM purchase_items '
          'WHERE part_id = ? AND has_warranty = 1 AND warranty_months > 0 '
          'ORDER BY id DESC LIMIT 1',
          [partId]);
      if (rows.isNotEmpty) {
        return ((rows.first['warranty_months'] ?? 0) as num).toInt();
      }
    }
    final rows2 = await db.rawQuery(
        'SELECT warranty_months FROM purchase_items '
        "WHERE has_warranty = 1 AND warranty_months > 0 AND TRIM(name) = ? "
        'ORDER BY id DESC LIMIT 1',
        [n]);
    if (rows2.isEmpty) return null;
    return ((rows2.first['warranty_months'] ?? 0) as num).toInt();
  }

  /// آیا هشدار لازم است؟ (گارانتی ما > گارانتی فروشنده)
  static Future<bool> needsWarning({
    int? partId,
    required String name,
    required int saleMonths,
  }) async {
    if (saleMonths <= 0) return false;
    final vendor = await vendorMonthsFor(partId: partId, name: name);
    if (vendor == null) return false;
    return saleMonths > vendor;
  }

  /// ثبت تایید هشدار — قالب بند ۱۳ پرامپت:
  /// «هشدار توسط [کاربر] در [تاریخ شمسی] تایید شد»
  static Future<void> acknowledgeOverWarranty({
    required int ticketId,
    required String itemName,
    required int saleMonths,
    required int vendorMonths,
    required int userId,
    required String userName,
  }) async {
    await AuditRepo.log(
        'warranty_warning_ack',
        'گارانتی ما (${toPersianDigits('$saleMonths')} ماه) بیشتر از گارانتی '
        'فروشنده (${toPersianDigits('$vendorMonths')} ماه) برای «$itemName» '
        'سفارش #$ticketId — هشدار توسط $userName در '
        '${shamsiDate(DateTime.now())} تایید شد');
  }
}
