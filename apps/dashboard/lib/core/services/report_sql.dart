/// v3.7.1 — موتور ترکیب SQL گزارش‌ساز (خالص و تست‌پذیر)
///
/// ریشه باگ «خطا هنگام زدن دکمه اجرا»:
/// منبع‌های گزارش همگی در انتهای SQL خود ORDER BY دارند؛ پیش‌تر فقط وقتی
/// فیلتر تاریخ/متن ست شده بود زیرکوئری ساخته می‌شد، پس با مرتب‌سازی کاربر
/// روی گزارشِ بدون فیلتر، دو ORDER BY پشت هم ساخته می‌شد:
///   `… ORDER BY i.id DESC ORDER BY "number" DESC LIMIT 2000`
/// و SQLite خطای `near "ORDER": syntax error` می‌داد.
///
/// راه‌حل: منبع **همیشه** زیرکوئری می‌شود؛ سپس WHERE فیلترها، ORDER BY
/// مرتب‌سازی کاربر و LIMIT به‌صورت لایه بیرونی اضافه می‌شود — همیشه
/// دقیقاً یک ORDER BY فعال و چیدمان پایدار.
class ReportSql {
  /// ترکیب نهایی SQL گزارش از منبع + فیلترها + مرتب‌سازی + سقف ردیف
  /// [args] به‌ترتیب جای ?های [conds] پر می‌شود (خروجی جفت بایند).
  ///
  /// نکته: در لایه بیرونیِ زیرکوئری، ستون‌ها بدون صاحب‌جدول‌اند (خروجی
  /// SELECT منبع)؛ پس ارجاع‌های `i.issued_at`-مانند در فیلترها به نام
  /// ستون خروجی (`issued_at`) بازنویسی می‌شوند — وگرنه «no such column».
  static (String sql, List<Object?> args) compose({
    required String sourceSql,
    required List<String> conds,
    required List<Object?> args,
    String sortCol = '',
    bool sortAsc = false,
    int limit = 2000,
  }) {
    var sql = 'SELECT * FROM ($sourceSql)';
    if (conds.isNotEmpty) {
      final outer = conds
          .map((c) => c.replaceAllMapped(
              RegExp(r'\b[A-Za-z_]\w*\.([A-Za-z_]\w*)'), (m) => m.group(1)!))
          .join(' AND ');
      sql += ' WHERE $outer';
    }
    if (sortCol.trim().isNotEmpty) {
      sql += ' ORDER BY "$sortCol" ${sortAsc ? 'ASC' : 'DESC'}';
    }
    sql += ' LIMIT $limit';
    return (sql, args);
  }
}
