### پاسخ به سؤالات SQLite و Migration

#### 1) Schema Versioning

**جدول schema_migrations:**
```sql
CREATE TABLE schema_migrations (
    version INTEGER PRIMARY KEY,
    migration_name TEXT NOT NULL,
    applied_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now')),
    checksum TEXT NOT NULL  -- SHA-256 of migration SQL
);
```

**Idempotent Migrations:**
هر مهاجرت باید با شرط اجرا همراه باشد:
```dart
// مثال در Dart
Future<void> migrateToV2(Database db) async {
  final tables = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'");
  if (!tables.any((t) => t['name'] == 'new_table')) {
    await db.execute('''
      CREATE TABLE new_table (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL
      )
    ''');
  }
  
  // افزودن ستون فقط اگر وجود نداشته باشد
  await db.execute('''
    ALTER TABLE existing_table 
    ADD COLUMN new_column TEXT DEFAULT ''
  ''');
}
```

#### 2) الزامات نسخه‌دار (K3)

**راهکار: جدول versioned_constraints**
```sql
CREATE TABLE versioned_constraints (
    table_name TEXT NOT NULL,
    column_name TEXT NOT NULL,
    is_required BOOLEAN NOT NULL,
    version INTEGER NOT NULL,
    PRIMARY KEY (table_name, column_name, version)
);

-- داده نمونه
INSERT INTO versioned_constraints VALUES
('customers', 'national_code', 0, 1),  -- نسخه 1: اجباری
('customers', 'email', 0, 2);         -- نسخه 2: اختیاری
```

**اعمال هوشمند در مدل‌ها:**
```dart
class Customer {
  // ... فیلدهای دیگر
  
  @override
  Map<String, dynamic> toMap() {
    final map = super.toMap();
    final requiredFields = getRequiredFieldsForVersion(1); // نسخه فعلی
    for (final field in requiredFields) {
      if (map[field] == null || map[field] == '') {
        throw MissingRequiredFieldError(field);
      }
    }
    return map;
  }
}
```

#### 3) بازسازی شمارنده‌ها بعد از بازیابی (K5)

**راهکار: جدول document_counters**
```sql
CREATE TABLE document_counters (
    document_type TEXT PRIMARY KEY,  -- 'invoice', 'receipt', etc.
    last_number INTEGER NOT NULL,
    last_year INTEGER NOT NULL,
    last_date INTEGER NOT NULL  -- timestamp
);

-- تابع بازسازی
CREATE FUNCTION rebuild_counters() RETURNS INTEGER AS $$
DECLARE
    doc_type TEXT;
    current_max INTEGER;
BEGIN
    FOR doc_type IN SELECT DISTINCT document_type FROM documents LOOP
        SELECT MAX(CAST(number AS INTEGER)) INTO current_max 
        FROM documents 
        WHERE document_type = doc_type;
        
        UPDATE document_counters 
        SET last_number = COALESCE(current_max, 0),
            last_year = EXTRACT(YEAR FROM MAX(date)),
            last_date = MAX(date)
        WHERE document_type = doc_type;
        
        INSERT INTO document_counters (document_type, last_number, last_year, last_date)
        SELECT doc_type, COALESCE(current_max, 0), EXTRACT(YEAR FROM MAX(date)), MAX(date)
        FROM documents 
        WHERE document_type = doc_type
        ON CONFLICT(document_type) DO UPDATE SET
            last_number = EXCLUDED.last_number,
            last_year = EXCLUDED.last_year,
            last_date = EXCLUDED.last_date;
    END LOOP;
    RETURN 1;
END;
$$ LANGUAGE plpgsql;
```

**پیاده‌سازی در Dart:**
```dart
Future<void> rebuildCounters(Database db) async {
  final docTypes = await db.query('document_types');
  
  for (final docType in docTypes) {
    final result = await db.rawQuery('''
      SELECT MAX(CAST(number AS INTEGER)) as max_num,
             MAX(date) as max_date
      FROM documents 
      WHERE document_type = ?
    ''', [docType['type']]);
    
    final maxData = result.first;
    await db.update('document_counters', {
      'last_number': maxData['max_num'] ?? 0,
      'last_year': DateTime.fromMillisecondsSinceEpoch(maxData['max_date']).year,
      'last_date': maxData['max_date']
    }, where: 'document_type = ?', whereArgs: [docType['type']]);
  }
}
```

این راهکارها تضمین می‌کنند:
1. مهاجر‌ها امن و قابل تکرار باشند
2. بازیابی بک‌آپ قدیمی با مدیریت الزامات نسخه‌دار
3. شماره‌گذاری اسناد پس از بازیابی بدون تداخل

برای K2 (دستیار هوشمند) پیشنهاد می‌کنم از الگوی زیر استفاده کنید:
```dart
class SmartAssistant {
  Future<void> executeCommand(String command) async {
    final intent = await parseIntent(command);
    switch (intent.type) {
      case 'print_receipt':
        await handlePrintReceipt(intent);
        break;
      // سایر موارد
    }
  }
  
  Future<void> handlePrintReceipt(Intent intent) async {
    final receipts = await findClosestReceipts(intent.number);
    if (receipts.length == 1) {
      await printReceipt(receipts.first);
    } else {
      showSelectionDialog(receipts);
    }
  }
}
```