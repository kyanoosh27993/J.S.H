### پاسخ فنی: معماری بازیابی بک‌آپ و مدیریت خطاها در SQLite

#### 1. معماری بازیابی بک‌آپ قدیمی‌تر از schema فعلی

```mermaid
sequenceDiagram
    participant U as کاربر
    participant A as App
    participant S as Stage Table
    participant D as Database
    U->>A: انتخاب فایل بک‌آپ
    A->>A: بررسی نسخه بک‌آپ
    A->>D: ایجاد جدول temp_backup
    A->>D: import داده‌ها به temp_backup
    A->>D: ایجاد جدول schema_diff
    A->>D: مقایسه schema فعلی با temp_backup
    A->>S: مپ ستون‌ها و insert داده‌ها به stage
    A->>D: اعمال تغییرات schema مرحله‌به‌مرحله
    A->>D: انتقال داده‌ها از stage به جداول اصلی
    A->>D: حذف جدول‌های موقت
```

#### 2. تعریف الزامات اجباری و قالب خطا

**تعریف الزامات اجباری:**
در `lib/core/models/base_model.dart`:
```dart
abstract class BaseModel {
  final List<String> requiredFields = [];
  final Map<String, String> fieldLabels = {};
  
  Map<String, dynamic> toMap();
  void fromMap(Map<String, dynamic> map);
}

// مثال برای مدل مشتری
class Customer extends BaseModel {
  @override
  List<String> requiredFields = ['name', 'nationalCode'];
  @override
  Map<String, String> fieldLabels = {
    'name': 'نام مشتری',
    'nationalCode': 'کد ملی'
  };
}
```

**قالب رکورد خطا:**
```dart
class ValidationError {
  final String tableName;
  final int rowId;
  final String fieldName;
  final String message;
  final String fixPath;
  
  ValidationError({
    required this.tableName,
    required this.rowId,
    required this.fieldName,
    required this.message,
    required this.fixPath,
  });
}
```

#### 3. قفل برنامه و repair-mode

**تعریف فلگ:**
در جدول `settings`:
```dart
class AppSettings {
  bool isRepairMode = false;
  String? backupFilePath;
}
```

**نقاط ورود (Route Guards):**
```dart
class RouteGuard {
  static Widget guard(BuildContext context, Widget child) {
    final settings = Provider.of<AppSettings>(context);
    if (settings.isRepairMode) {
      final currentRoute = ModalRoute.of(context)!.settings.name;
      if (currentRoute != '/repair-errors') {
        return const RepairErrorPage();
      }
    }
    return child;
  }
}
```

**صفحات مجاز در repair-mode:**
- `/repair-errors` (صفحه اصلی خطاها)
- `/repair-fix/[errorId]` (صفحه رفع خطا)

#### 4. رفع خطا با کلیک - الگوی State

```dart
class RepairErrorProvider extends ChangeNotifier {
  List<ValidationError> errors = [];
  
  void removeError(int index) {
    errors.removeAt(index);
    notifyListeners();
  }
  
  void updateError(int index, ValidationError newError) {
    errors[index] = newError;
    notifyListeners();
  }
}
```

**دیالوگ ویرایش:**
```dart
void _showFixDialog(BuildContext context, ValidationError error) {
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('رفع خطا: ${error.fieldName}'),
      content: EditFieldDialog(
        initialValue: error.currentValue,
        onSave: (newValue) {
          // ذخیره تغییر
          Provider.of<RepairErrorProvider>(context, listen: false)
              .updateError(errorIndex, error.copyWith(newValue));
        },
      ),
    ),
  );
}
```

#### 5. همگام‌سازی شماره‌گذاری‌ها/کاونترها

```dart
class CounterService {
  static Future<void> syncCountersAfterRestore() async {
    final db = await DatabaseHelper.instance.database;
    
    // دریافت حداکثر شماره‌های موجود در هر جدول
    final maxInvoice = await _getMaxNumber(db, 'invoices');
    final maxTicket = await _getMaxNumber(db, 'tickets');
    // ... سایر جداول
    
    // به‌روزرسانی جدول counters
    await db.update(
      'counters',
      {'value': maxInvoice},
      where: 'name = ?',
      whereArgs: ['invoice_number'],
    );
    // ... سایر کاونترها
  }
  
  static Future<int> _getMaxNumber(Database db, String tableName) async {
    final result = await db.rawQuery(
      'SELECT MAX(number) as max_num FROM $tableName'
    );
    return result.first['max_num'] as int ?? 0;
  }
}
```

**اجرای پس از بازیابی:**
```dart
class BackupRestoreService {
  static Future<void> restoreBackup(File backupFile) async {
    // ... مراحل بازیابی
    
    // بعد از اتمام بازیابی
    await CounterService.syncCountersAfterRestore();
    
    // بررسی خطاهای اجباری
    final errors = await ValidationService.validateAllData();
    if (errors.isNotEmpty) {
      Provider.of<AppSettings>(context, listen: false).isRepairMode = true;
      Provider.of<RepairErrorProvider>(context, listen: false).setErrors(errors);
    }
  }
}
```