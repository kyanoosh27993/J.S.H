# نمونه‌کدهای اصلاح (الگو — باید با API واقعی تطبیق یابد)
## FIN-003 — پست مالی pushRows موبایل (اسکلت)
```dart
// در تراکنش push، پس از درج invoice با kind='final':
await AccountingService.postSaleInvoiceInside(txn, invoiceId: id, ticketId: tid, ...);
// و برای payments: دلتای صندوق/بانک + قلم credit دفتر داخل همان txn
```
## SEC-001 — سیم‌کشی UI (اسکلت)
```dart
final pass = await _askBackupPassphrase(context); // دو بار تأیید
await BackupService.manualBackup(passphrase: pass);
```
## DB-006 — GC استارتاپی
```dart
// هنگام باز شدن برنامه: حذف *.dec_tmp_* و *.verify_tmp کنار پوشه بک‌آپ
```
## PRN-003 — kill isolate
```dart
final iso = await Isolate.spawn(renderEntry, payload);
final res = await port.first.timeout(120s, onTimeout: () { iso.kill(priority: Isolate.immediate); throw TimeoutException(...); });
```
