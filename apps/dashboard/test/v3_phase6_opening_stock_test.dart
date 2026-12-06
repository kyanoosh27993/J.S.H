/// تست‌های نسخه ۳ — فاز ۶ (بند ۱۲ و ۱۳ و بازترمیم بند ۲۱ گزارش کاربر):
/// ۱) موجودی اولیه — حرکت in با ref_kind='opening' + لحاظ شدن در کارتکس/موجودی
/// ۲) ترمیم حرکت‌های بی‌سر — کالای گمشده با کسر قلم به انبار برمی‌گردد (بند ۲۱)
/// ۳) سناریوی واقعی بک‌آپ کاربر: خرید → مصرف در سفارش → کسر قلم → کالا گم شده → ترمیم
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_accounting.dart';
import 'package:jsh_service_dashboard/core/services/warehouse_report_service.dart';

class _FakePathProvider extends PathProviderPlatform {
  final String base;
  _FakePathProvider(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_v3_phase6');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('بند ۱۳ — موجودی اولیه ثبت و در کارتکس و موجودی لحاظ می‌شود', () async {
    final db = await Db.instance();
    final partId = await db.insert('parts', {
      'name': 'آی‌سی شارژ',
      'barcode': '',
      'buy_price': 0,
      'sell_price': 500000,
      'qty': 0,
      'min_qty': 0,
      'tags': '',
      'reorder_point': 0,
      'reorder_note': '',
    });
    final whId = await AccountingRepo.defaultCentralWarehouse();

    final moveId = await WarehouseReportService.recordOpeningStock(
      partId: partId,
      itemName: 'آی‌سی شارژ',
      qty: 5,
      unitCost: 120000,
      warehouseId: whId,
      date: DateTime(2026, 12, 1),
      note: 'شمارش اول دوره',
    );
    expect(moveId, greaterThan(0));

    // حرکت درست ثبت شده
    final mv = await db.query('inventory_moves', where: 'id = ?', whereArgs: [moveId]);
    expect(mv.first['kind'], 'in');
    expect(mv.first['ref_kind'], 'opening');
    expect(mv.first['cost_price'], 120000);
    expect(mv.first['note'], contains('موجودی اولیه'));

    // بانک قطعات به‌روز شد + فی خرید پر شد
    final part = await db.query('parts', where: 'id = ?', whereArgs: [partId]);
    expect(part.first['qty'], 5);
    expect(part.first['buy_price'], 120000,
        reason: 'بهای تمام‌شده اولیه در فی خرید صفر می‌نشیند');

    // کارتکس موجودی اولیه را لحاظ می‌کند — ابتدای دوره/مانده پایانی
    final k = await WarehouseReportService.kardex(
      partId: partId,
      from: DateTime(2026, 12, 1),
      to: DateTime(2026, 12, 31),
    );
    expect(k['opening'], 0);
    expect(k['total_in'], 5);
    expect(k['ending'], 5);
    final kinds = (k['rows'] as List).map((r) => r['doc_kind']).toList();
    expect(kinds, contains('موجودی اولیه'));

    // گزارش موجودی ریالی هم مقدار اولیه را دارد
    final stock = await WarehouseReportService.stockReport(
      from: DateTime(2026, 12, 1),
      to: DateTime(2026, 12, 31),
    );
    final row = stock.firstWhere((r) => r['row_key'] == partId);
    expect(row['in_qty'], 5);
    expect(row['net_qty'], 5);
  });

  test('بند ۲۱ — سناریوی کامل گم شدن کالا و ترمیم خودکار', () async {
    final db = await Db.instance();
    // فروشنده + خرید یک باتری (مطابق بک‌آپ واقعی کاربر)
    final vId = await AccountingRepo.addVendor({'name': 'فروشنده ترمیم'});
    // کالا اول در تعاریف ثبت می‌شود و در فاکتور خرید با partId ارجاع می‌یابد
    final partId = await db.insert('parts', {
      'name': 'باتری ۵۲۰۰',
      'barcode': '',
      'buy_price': 0,
      'sell_price': 4000000,
      'qty': 0,
      'min_qty': 0,
      'tags': '',
      'reorder_point': 0,
      'reorder_note': '',
    });
    final invId = await AccountingService.createPurchaseInvoice(
      number: 'PI-REPAIR-1',
      vendorId: vId,
      vendorName: 'فروشنده ترمیم',
      date: DateTime.now(),
      items: [
        {
          'name': 'باتری ۵۲۰۰',
          'qty': 1,
          'unitId': null,
          'unitName': 'عدد',
          'unitCost': 2500000,
          'partId': partId,
        },
      ],
    );
    final part = (await db.query('parts', where: 'id = ?', whereArgs: [partId])).first;
    expect(part['qty'], 1);

    // مشتری + سفارش + مصرف قطعه در سفارش (افزودن قلم)
    final custId = await CustomerRepo.insert(Customer(
      name: 'مشتری ترمیم', phone: '09357770000',
      fatherName: '', nationalId: '', address: '', tag: '', note: ''));
    final devId = await DeviceRepo.insert(Device(
      customerId: custId, model: 'A10', category: 'موبایل', serial: 'S1'));
    final tid = await TicketRepo.insert(Ticket(
      code: 'RCP-14050910-901',
      customerId: custId,
      deviceId: devId,
      intakeDate: DateTime.now(),
      dueDate: DateTime.now().add(const Duration(days: 3)),
      status: 'intake',
    ));
    await AccountingService.consumePart(
      partId: partId,
      name: 'باتری ۵۲۰۰',
      qty: 1,
      costPrice: 2500000,
      date: DateTime.now(),
      ticketId: tid,
      warehouseId: await AccountingRepo.defaultCentralWarehouse(),
    );
    // در مسیر واقعی «افزودن قطعه از انبار»، قلم هم ثبت می‌شود
    await TicketItemRepo.insert(TicketItem(
      ticketId: tid,
      kind: 'part',
      description: 'باتری ۵۲۰۰',
      qty: 1,
      price: 4000000,
      partId: partId,
    ));
    // کالا مصرف شد — انبار صفر
    var p = (await db.query('parts', where: 'id = ?', whereArgs: [partId])).first;
    expect(p['qty'], 0);

    // کسر قلم — PROD-002 (v3.6.1): خودِ مسیر حذف قلم قطعه‌دار برگشت انبار می‌زند
    final qlem = await db.query('ticket_items',
        where: 'ticket_id = ? AND kind = ?', whereArgs: [tid, 'part']);
    await TicketItemRepo.delete(qlem.first['id'] as int);

    // برگشت بلافاصله توسط حذف قلم — نه با ترمیم
    p = (await db.query('parts', where: 'id = ?', whereArgs: [partId])).first;
    expect(p['qty'], 1, reason: 'حذف قلم قطعه‌دار کالا را به انبار برمی‌گرداند');
    // حرکت خروج فروش حذف نرم شد (همان قرارداد ترمیم)
    final moves = await db.query('inventory_moves',
        where: 'part_id = ? AND kind = ? AND ref_kind = ?',
        whereArgs: [partId, 'out', 'sale']);
    expect(moves.every((m) => m['is_deleted'] == 1), isTrue,
        reason: 'حرکت خروج مرجع حذف نرم می‌شود');
    // ترمیم خودکار چیزی برای ترمیم ندارد — دوباره‌شماری ممنوع
    // (یتیم‌های احتمالی تست‌های قبلی همین فایل با اجرای پایه پاک می‌شوند)
    await WarehouseReportService.repairOrphanStockMoves();
    final repaired = await WarehouseReportService.repairOrphanStockMoves();
    expect(repaired, 0,
        reason: 'PROD-002 برگشت را انجام داده — ترمیم یتیمی نمی‌بیند');
    p = (await db.query('parts', where: 'id = ?', whereArgs: [partId])).first;
    expect(p['qty'], 1, reason: 'بدون برگشت دوم');
    // کارتکس پایان دوره = خرید ۱ (خروج حذف نرم)
    final k = await WarehouseReportService.kardex(
      partId: partId,
      from: DateTime(2026, 1, 1),
      to: DateTime(2026, 12, 31),
    );
    expect(k['ending'], 1);
    // لاگ حسابرسی برگشت با حذف قلم ثبت شده
    final logs = await db.query('audit_log',
        where: 'action = ?', whereArgs: ['item_delete_stock']);
    expect(logs, isNotEmpty);

    // سناریوی میراث — خروج واقعی + حذف خام قلم (روش قبل از v3.6.1) = یتیم
    await AccountingService.consumePart(
      partId: partId,
      name: 'باتری ۵۲۰۰',
      qty: 1,
      costPrice: 2500000,
      date: DateTime.now(),
      ticketId: tid,
      warehouseId: await AccountingRepo.defaultCentralWarehouse(),
    );
    final rawItem = await TicketItemRepo.insert(TicketItem(
      ticketId: tid,
      kind: 'part',
      type: 'piece',
      partId: partId,
      description: 'باتری ۵۲۰۰',
      qty: 1,
      price: 1,
    ));
    // حذف خام بدون برگشت انبار — همان باگ قدیمی بند ۲۱
    await db.delete('ticket_items', where: 'id = ?', whereArgs: [rawItem]);
    p = (await db.query('parts', where: 'id = ?', whereArgs: [partId])).first;
    expect(p['qty'], 0, reason: 'یتیم میراث موجودی را کم کرده (شبیه‌سازی)');
    final repairedLegacy =
        await WarehouseReportService.repairOrphanStockMoves();
    expect(repairedLegacy, 1, reason: 'ترمیم خودکار یتیم میراث را برمی‌گرداند');
    p = (await db.query('parts', where: 'id = ?', whereArgs: [partId])).first;
    expect(p['qty'], 1);
    final repairLogs = await db.query('audit_log',
        where: 'action = ?', whereArgs: ['stock_repair']);
    expect(repairLogs, isNotEmpty);
  });
}
