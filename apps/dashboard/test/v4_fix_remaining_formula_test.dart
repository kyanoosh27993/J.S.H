/// بازبینی ۰تا۱۰۰ — باگ فرمول قدیم مانده: ویرایش مالی فاکتور (بند ۱۲)
/// باید مانده را با فرمول نسخه ۴ بنویسد، نه فرمول قدیمی که برگشت‌ها را
/// از مانده پاک می‌کرد. سناریو: فاکتور با پرداخت جزئی + برگشت از فروش
/// → ویرایش هزینه/تخفیف → مانده باید (کل−تخفیف−برگشتی)−(پرداختی−وجه‌برگشتی) بماند.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:jsh_service_dashboard/core/db/db.dart';
import 'package:jsh_service_dashboard/core/models.dart';
import 'package:jsh_service_dashboard/core/repos.dart';
import 'package:jsh_service_dashboard/core/repos_returns.dart';

class _FakePP extends PathProviderPlatform {
  final String base;
  _FakePP(this.base);
  @override
  Future<String?> getApplicationSupportPath() async => '$base/support';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$base/docs';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('jsh_fix_remaining');
    PathProviderPlatform.instance = _FakePP(tempDir.path);
    await Db.instance();
  });

  tearDownAll(() async {
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  test('ویرایش مالی فاکتور با برگشت فعال — مانده نسخه ۴ حفظ می‌شود', () async {
    final db = await Db.instance();
    final admin = await UserRepo.byUsernameRow('admin');
    final adminId = admin!['id'] as int;

    final cId = await CustomerRepo.insert(Customer(name: 'مشتری فیکس مانده'));
    final dId = await DeviceRepo.insert(Device(customerId: cId, model: 'X'));
    final t = Ticket(
      code: 'T-FIX-1',
      customerId: cId,
      deviceId: dId,
      intakeDate: DateTime.now(),
      dueDate: DateTime.now(),
      createdBy: adminId,
    );
    t.id = await TicketRepo.insert(t);
    await TicketItemRepo.insert(TicketItem(
      ticketId: t.id!,
      kind: 'service',
      description: 'خدمت',
      qty: 1,
      price: 9900000,
    ));
    final invId = await InvoiceRepo.createFromTicket(
        ticket: t, kind: InvoiceRepo.kindFinal);
    await db.update('invoices', {'paid': 6000000},
        where: 'id = ?', whereArgs: [invId]);

    // برگشت اعتباری از فروش — ستون‌های returned/refunded فاکتور پر می‌شوند
    await SalesReturnRepo.create(
      ticketId: t.id!,
      invoiceId: invId,
      customerId: cId,
      customerName: 'مشتری فیکس مانده',
      reason: 'انصراف از خدمت',
      date: DateTime.now(),
      refundKind: 'credit',
      items: [
        SalesReturnItemInput(
            ticketItemId: null,
            partId: null,
            name: 'خدمت',
            qty: 1,
            price: 700000),
      ],
    );
    final before =
        (await db.query('invoices', where: 'id = ?', whereArgs: [invId])).first;
    final returned = (before['returned'] ?? 0) as int;
    final refunded = (before['refunded'] ?? 0) as int;
    expect(returned, 700000, reason: 'برگشت ثبت‌شده باید در فاکتور ثبت شده باشد');

    // مانده درست پس از برگشت (بدون ویرایش)
    // (9900000 - 0 - 700000) - (6000000 - 0) = 3200000
    expect(before['remaining'], 3200000,
        reason: 'مانده پس از برگشت باید ۳٬۲۰۰٬۰۰۰ باشد');

    // ویرایش مالی (بند ۱۲) — قبلاً این مسیر مانده را با فرمول قدیم بازنویسی
    // می‌کرد و برگشتی را پاک می‌کرد (۳٬۹۰۰٬۰۰۰ اشتباه)
    await InvoiceRepo.updateFinancials(invId,
        cost: 1000000, discount: 200000, damage: 0, userId: adminId);
    final after =
        (await db.query('invoices', where: 'id = ?', whereArgs: [invId])).first;
    // (9900000 - 200000 - 700000) - (6000000 - 0) = 3000000
    expect(after['remaining'], 3000000,
        reason: 'ویرایش مالی باید با فرمول نسخه ۴ مانده بنویسد (برگشت حفظ شود)');
    expect((after['returned'] ?? 0) as int, 700000);
    expect((after['refunded'] ?? 0) as int, 0);
    expect(after['discount'], 200000);
    expect(after['cost'], 1000000);
  });

  test('remainingOf و remainingOfRow — ریاضی فرمول نسخه ۴', () {
    expect(
        InvoiceRepo.remainingOf(
            total: 9900000, discount: 200000, paid: 6000000),
        3700000); // بدون برگشت = فرمول قدیم
    expect(
        InvoiceRepo.remainingOf(
            total: 9900000,
            discount: 200000,
            paid: 6000000,
            returned: 700000,
            refunded: 300000),
        3300000); // (9900000-200000-700000)-(6000000-300000)
    expect(
        InvoiceRepo.remainingOfRow({
          'total': 5000,
          'discount': 1000,
          'paid': 6000,
          'returned': 0,
          'refunded': 0,
        }),
        -2000); // پرداخت اضافه — منفی مجاز در سطح فرمول
  });
}
