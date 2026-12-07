/// جزئیات سفارش — قطعات/خدمات، پرداخت‌ها، فاکتور، تحویل با اقرارنامه
library;

import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/models.dart';
import '../../core/repos.dart';
import '../../core/services/app_session.dart';
import '../../shared/widgets/perm.dart';
import '../../core/services/attach_service.dart';
import '../../core/services/customer_signature_service.dart'; // v3.6.5 — امضای مشتری
import '../../core/services/device_service.dart';
import '../attachments/desktop_camera_page.dart';
import '../../core/services/supervisor_service.dart';
import '../../core/services/delivery_service.dart';
import '../../core/services/reminder_service.dart';
import '../../core/services/warranty_guard_service.dart';
import '../../core/repos_accounting.dart';
import '../../core/utils.dart';
import '../../shared/widgets/attachment_viewer.dart';
import '../../shared/widgets/qr_box.dart';
import '../../shared/widgets/receive_money_dialog.dart';
import '../../shared/widgets/warehouse_item_picker.dart';
import '../orders/barcode_scanner.dart';
import '../../core/services/export_saver.dart';
import '../../core/services/xlsx_export_service.dart';
import '../orders/orders_page.dart' show printTicketReceipt, printTicketA5Sheets;

class TicketDetailPage extends StatefulWidget {
  final int ticketId;
  const TicketDetailPage({super.key, required this.ticketId});

  @override
  State<TicketDetailPage> createState() => _TicketDetailPageState();
}

class _TicketDetailPageState extends State<TicketDetailPage> {
  Ticket? t;
  Customer? c;
  Device? d;
  List<TicketItem> items = [];
  List<Payment> payments = [];
  List<Map<String, Object?>> log = [];
  Future<List<Map<String, Object?>>>? attachments;
  // فاز ۵b (بند ۱۰.۶۷) — شماره سند برای QR صفحه باز‌شده
  String invoiceNumber = '';

  final itemDesc = TextEditingController();
  final itemQty = TextEditingController(text: '1');
  final itemPrice = TextEditingController();
  // بند ۱۰.۶۹ — نوع قلم: قطعه/خدمت/تخفیف/خسارت
  String itemKind = 'service';
  final warrantyMonths = TextEditingController(text: '0');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [itemDesc, itemQty, itemPrice, warrantyMonths]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final ticket = await TicketRepo.byId(widget.ticketId);
    if (ticket == null) return;
    final customer = await CustomerRepo.byId(ticket.customerId);
    final device = await DeviceRepo.byId(ticket.deviceId);
    final i = await TicketItemRepo.byTicket(widget.ticketId);
    final p = await PaymentRepo.byTicket(widget.ticketId);
    final l = await TicketRepo.statusLog(widget.ticketId);
    // بند ۱۰.۶۷ — شماره سند برای QR
    final inv = await InvoiceRepo.mainForTicket(widget.ticketId);
    final invNo = ((inv?['number'] ?? '') as String);
    if (!mounted) return;
    setState(() {
      t = ticket;
      c = customer;
      d = device;
      items = i;
      payments = p;
      log = l;
      invoiceNumber = invNo;
      attachments = AttachService.list(widget.ticketId);
    });
  }

  // ── فاز ۸ (بند ۷ جدید) — اتچ عکس سلامت کالا ──
  /// بند ۱۰/۱۹ — قابلیت‌های موبایل (دوربین/اسکنر) فقط روی اندروید
  bool get _isMobile => !kIsWeb && Platform.isAndroid;

  Future<void> _attachFromFile() async {
    final err = await AttachService.attachFromFile(widget.ticketId);
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(err),
        backgroundColor: Colors.red,
      ));
      return;
    }
    setState(() {
      attachments = AttachService.list(widget.ticketId);
    });
  }

  /// دریافت عکس از گوشی روی وای‌فای — سرور محلی موقت
  Future<void> _wifiReceive() async {
    final server = WifiPhotoServer();
    final url = await server.start(widget.ticketId);
    if (!mounted) return;
    var received0 = 0;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('دریافت عکس از گوشی (وای‌فای)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '۱) گوشی را به همان وای‌فای رایانه وصل کنید.\n'
                '۲) در مرورگر گوشی آدرس زیر را باز کنید:\n',
                style: TextStyle(fontSize: 12.5, height: 1.7),
              ),
              SelectableText(url,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.bold, color: Colors.blue)),
              const SizedBox(height: 6),
              const Text(
                '۳) عکس بگیرید یا از گالری انتخاب و ارسال کنید — عکس مستقیم به همین سفارش اتچ می‌شود. بدون نیاز به اینترنت.',
                style: TextStyle(fontSize: 12, height: 1.7),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('پایان و بستن سرور')),
          ],
        ),
      ),
    );
    received0 = server.received;
    await server.stop();
    if (!mounted) return;
    if (received0 > 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            '${toPersianDigits('$received0')} عکس از گوشی دریافت و اتچ شد'),
      ));
    }
    setState(() {
      attachments = AttachService.list(widget.ticketId);
    });
  }

  // ── v0.15.1 — اتچ با دوربین رایانه (camera_windows) ──
  Future<void> _attachDesktopCamera() async {
    final path = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const DesktopCameraCapturePage()),
    );
    if (!mounted || path == null) return;
    String? err;
    try {
      err = await AttachService.attachFromCapturedFile(widget.ticketId, path);
    } catch (e) {
      err = 'خطا در ذخیره عکس: $e';
    }
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(err),
        backgroundColor: Colors.red,
      ));
      return;
    }
    setState(() {
      attachments = AttachService.list(widget.ticketId);
    });
  }

  // ── v0.15.1 — اتچ با اسکنر (دیالوگ WIA ویندوز) ──
  Future<void> _attachScanner() async {
    if (!DeviceService.isWindows) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('دیالوگ اسکنر ویندوز باز می‌شود — دستگاه و ناحیه را انتخاب کنید'),
    ));
    String? err;
    try {
      err = await AttachService.attachFromScanner(widget.ticketId);
    } catch (e) {
      err = '$e'.replaceFirst('Exception: ', '');
    }
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(err),
        backgroundColor: Colors.orange,
      ));
      return;
    }
    setState(() {
      attachments = AttachService.list(widget.ticketId);
    });
  }

  /// بند ۱۰/۱۹ — اتچ عکس با دوربین یا گالری گوشی (image_picker؛ فقط موبایل).
  /// روی رایانه UnsupportedError می‌آید: پیام + بازگشت به انتخاب فایل
  Future<void> _attachFromCamera({required bool fromGallery}) async {
    String? err;
    try {
      final path = await AttachService.attachFromCamera(widget.ticketId,
          fromGallery: fromGallery);
      if (path == null) return; // کاربر انصراف داد
    } on UnsupportedError {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('دوربین فقط روی گوشی/تبلت موجود است'),
        backgroundColor: Colors.orange,
      ));
      await _attachFromFile();
      return;
    } catch (e) {
      err = 'خطا در گرفتن عکس: $e';
    }
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(err),
        backgroundColor: Colors.red,
      ));
      return;
    }
    setState(() {
      attachments = AttachService.list(widget.ticketId);
    });
  }

  // ── بند ۱۰/۱۹ — اسکن بارکد از هدر سفارش ──
  Future<void> _scanBarcode() async {
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const BarcodeScannerPage()),
    );
    if (!mounted) return;
    final c = (code ?? '').trim();
    if (c.isEmpty) return;
    // اگر کد همین سفارش باشد نیازی به کار اضافه نیست — فقط نمایش نتیجه اسکن
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('بارکد اسکن‌شده: ${toPersianDigits(c)}'),
    ));
  }

  // ── بند ۱۰.۶۳ — کلیک روی عکس: نمایشگر تمام‌صفحه (زوم/حذف/چاپ) ──
  Future<void> _openAttachment(Map<String, Object?> a) async {
    final deleted = await AttachmentViewerPage.open(context, a);
    if (deleted == true && mounted) {
      setState(() {
        attachments = AttachService.list(widget.ticketId);
      });
    }
  }

  // بند ۱۰.۶۹ — قلم خسارت در جمع حساب نمی‌شود؛ تخفیف با قیمت منفی جمع را کم می‌کند
  int get itemsSum => items
      .where((i) => i.countsInTotal)
      .fold<int>(0, (s, i) => s + i.price * i.qty);
  int get paid => payments.fold<int>(0, (s, p) => s + p.amount);
  int get total => itemsSum > 0 ? itemsSum : (t?.estimateAmount ?? 0);
  int get remaining => total - paid;

  Future<void> _addItem() async {
    final amount = int.tryParse(toEnglishDigits(itemPrice.text)) ?? 0;
    // تخفیف/خسارت همیشه یک قلم با تعداد ۱ است (بند ۱۰.۶۹)
    final isDiscount = itemKind == 'discount';
    final isDamage = itemKind == 'damage';
    final qty = (isDiscount || isDamage)
        ? 1
        : int.tryParse(toEnglishDigits(itemQty.text)) ?? 1;
    // تخفیف با قیمت منفی ذخیره می‌شود تا از جمع کم شود
    final price = isDiscount ? -amount : amount;
    final months = (isDiscount || isDamage)
        ? 0
        : int.tryParse(toEnglishDigits(warrantyMonths.text)) ?? 0;
    if (itemDesc.text.trim().isEmpty || amount <= 0) return;
    // فاز ۹ (K-6) — هشدار «گارانتی ما > گارانتی فروشنده» با تایید کاربر + لاگ
    final monthsOut = months;
    if (await WarrantyGuardService.needsWarning(
        name: itemDesc.text.trim(), saleMonths: monthsOut)) {
      if (!mounted) return;
      final vendor = await WarrantyGuardService.vendorMonthsFor(
          name: itemDesc.text.trim());
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('هشدار گارانتی'),
            content: Text(
                'گارانتی ما (${toPersianDigits('$monthsOut')} ماه) بیشتر از '
                'گارانتی فروشنده (${toPersianDigits('${vendor ?? 0}')} ماه) '
                'برای «${itemDesc.text.trim()}» است.\n\n'
                'در صورت تایید، این انتخاب در لاگ حسابرسی ثبت می‌شود.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('اصلاح مدت')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('تایید و ادامه')),
            ],
          ),
        ),
      );
      if (ok != true) return;
      final me = AppSession.I.currentUser;
      await WarrantyGuardService.acknowledgeOverWarranty(
        ticketId: widget.ticketId,
        itemName: itemDesc.text.trim(),
        saleMonths: monthsOut,
        vendorMonths: vendor ?? 0,
        userId: me?.id ?? 0,
        userName: me?.username ?? 'کاربر #${me?.id ?? 0}',
      );
    }
    await TicketItemRepo.insert(TicketItem(
      ticketId: widget.ticketId,
      kind: itemKind == 'part' ? 'part' : 'service',
      type: itemKind,
      description: itemDesc.text.trim(),
      qty: qty,
      price: price,
      warrantyMonths: monthsOut,
      userId: AppSession.I.currentUser?.id,
    ));
    itemDesc.clear();
    itemPrice.clear();
    itemQty.text = '1';
    _load();
  }

  /// v2.2 (مورد ۴) — خروجی اکسل کامل سفارش از همین صفحه
  Future<void> _exportOrderExcel() async {
    final ticket = t;
    if (ticket == null) return;
    try {
      // v3.6.6 (آیتم ۵) — خروجی کامل سفارش: مشخصات مشتری/دستگاه/تاریخ‌ها
      // + جدول اقلام + مالی (پیش‌تر فقط اقلام بود)
      final customer = await CustomerRepo.byId(ticket.customerId);
      final device = await DeviceRepo.byId(ticket.deviceId);
      final shamsi = shamsiDate;
      final bytes = await XlsxExportService.buildAsync(
        'سفارش ${ticket.code}',
        ['بخش', 'مقدار', 'توضیح', 'تعداد/تاریخ', 'جمع'],
        [
          ['— مشخصات سفارش —', '', '', '', ''],
          ['کد سفارش', ticket.code, '', '', ''],
          ['مشتری', customer?.name ?? '', '', '', ''],
          ['تلفن مشتری', customer?.phone ?? '', '', '', ''],
          ['کد/شناسه ملی', customer?.nationalId ?? '', '', '', ''],
          ['دستگاه', device?.model ?? '', '', '', ''],
          ['شماره سریال', device?.serial ?? '', '', '', ''],
          ['عیب اعلامی', ticket.defect, '', '', ''],
          ['وضعیت ظاهری', ticket.phoneState, '', '', ''],
          ['تاریخ پذیرش', shamsi(ticket.intakeDate), '', '', ''],
          ['تاریخ‌وساعت تحویل',
              '${ticket.dueDate}'.isEmpty
                  ? 'اعلام می‌گردد'
                  : '${shamsi(ticket.dueDate)} — ${ticket.dueTime}',
              '', '', ''],
          ['بیعانه', '${ticket.depositAmount}', '', '', ''],
          ['برآورد', '${ticket.estimateAmount}', '', '', ''],
          ['— اقلام سفارش —', '', '', '', ''],
          for (final it in items)
            [
              it.description,
              it.type == 'discount'
                  ? 'تخفیف'
                  : it.type == 'damage'
                      ? 'خسارت'
                      : (it.type == 'piece' ? 'قطعه' : 'خدمت'),
              '',
              '${it.qty}',
              '${it.price * it.qty}',
            ],
          ['پرداخت‌شده', '', '', '', '$paid'],
          ['باقیمانده', '', '', '', '$remaining'],
        ],
      );
      final path = await ExportSaver.saveBytes(
          context, bytes, 'order-${ticket.code}.xlsx');
      if (path != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('اکسل سفارش ذخیره شد')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('خطا در ساخت اکسل: $e'),
        backgroundColor: Colors.red,
      ));
    }
  }

  /// v2.2 (مورد ۴/۹ گزارش کاربر) — افزودن قطعه فقط از مسیر انبار:
  /// انبار → کالای موجود → قیمت فروش (≥ قیمت خرید) + تخفیف قلم
  /// و خروج خودکار قطعه از همان انبار با بها تمام‌شده واقعی
  Future<void> _addPartFromWarehouse() async {
    final pick = await showDialog<WarehouseItemPick>(
      context: context,
      builder: (_) => const WarehouseItemPicker(),
    );
    if (pick == null) return;
    // قیمت موثر هر واحد = (قیمت فروش × تعداد − تخفیف) ÷ تعداد
    final effective = ((pick.unitPrice * pick.qty - pick.discount) / pick.qty)
        .round();
    // PROD-001 (v3.6.1) — اول خروج انبار (با گارد موجودی)، سپس ثبت قلم؛
    // خطای موجودی با پیام روشن نمایش می‌شود (قبلاً catch(_) ساکتش می‌کرد)
    try {
      await AccountingService.consumePart(
        partId: pick.partId,
        name: pick.name,
        qty: pick.qty,
        costPrice: pick.buyPrice,
        date: DateTime.now(),
        ticketId: widget.ticketId,
        warehouseId: pick.warehouseId,
        userId: AppSession.I.currentUser?.id,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('$e'),
        backgroundColor: Colors.red,
      ));
      return;
    }
    await TicketItemRepo.insert(TicketItem(
      ticketId: widget.ticketId,
      kind: 'part',
      type: 'piece',
      partId: pick.partId,
      description: pick.name,
      qty: pick.qty,
      price: effective,
      userId: AppSession.I.currentUser?.id,
    ));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
          '«${pick.name}» به سفارش اضافه شد — خروج از انبار ثبت شد (فروش ${moneyToman(pick.unitPrice * pick.qty - pick.discount)})'),
    ));
    _load();
  }

  /// v2.2 — دریافت وجه از مشتری (مورد ۵ گزارش کاربر):
  /// عنوان درست + انتخاب دقیق مقصد واریز (کدام صندوق/کدام پوز/کدام بانک)
  /// + شماره فیش — ثبت از مسیر حسابداری با همگام‌سازی خودکار موجودی منبع
  Future<void> _addPayment(String kind) async {
    final ticket = t;
    if (ticket == null) return;
    final customer = c;
    final remaining =
        kind == 'final' ? await DeliveryService.remainingOf(ticket) : 0;
    final res = await showDialog<ReceiveMoneyResult>(
      context: context,
      builder: (_) => ReceiveMoneyDialog(
        customerName: customer?.name ?? '-',
        prefillAmount: remaining,
        titleSuffix: kind == 'deposit' ? 'بیعانه' : 'پرداخت سفارش',
      ),
    );
    if (res == null) return;
    try {
      await AccountingService.receiveFromCustomer(
        customerId: customer?.id,
        customerName: customer?.name ?? '-',
        amount: res.amount,
        source: res.source,
        sourceId: res.sourceId,
        fishNo: res.fishNo,
        date: DateTime.now(),
        ticketId: ticket.id,
        note: 'سفارش ${ticket.code} — ${kind == 'deposit' ? 'بیعانه' : 'پرداخت'}',
        userId: AppSession.I.currentUser?.id,
        paymentKind: kind,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            'دریافت وجه ثبت شد — واریز به «${res.sourceName}»؛ موجودی همان منبع همگام شد'),
      ));
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('خطا در ثبت دریافت وجه: $e'),
        backgroundColor: Colors.red,
      ));
    }
  }

  Future<void> _deliver() async {
    // فاز ۳ (بند ۱۱): تحویل با تاییدیه و تسویه — پیش‌فاکتور → فاکتور
    final rem = await DeliveryService.remainingOf(t!);
    if (!mounted) return;
    DeliveryDecision? choice;
    if (rem > 0) {
      choice = await showDialog<DeliveryDecision>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تاییدیه تحویل'),
            content: Text(
                'باقیمانده تسویه: ${moneyToman(rem)}\n\n'
                'با تحویل، پیش‌فاکتور به فاکتور قطعی تبدیل می‌شود.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('انصراف')),
              TextButton(
                onPressed: () =>
                    Navigator.pop(ctx, DeliveryDecision.deliverWithDebt),
                child: const Text('تحویل با بدهی (تایید می‌کنم)',
                    style: TextStyle(color: Colors.red)),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(ctx, DeliveryDecision.settleAndDeliver),
                child: const Text('تسویه کامل و تحویل'),
              ),
            ],
          ),
        ),
      );
    } else {
      choice = DeliveryDecision.settleAndDeliver;
    }
    if (choice == null) return;
    // v2.2 (مورد ۶ گزارش کاربر) — «تسویه کامل و تحویل» یعنی اول وجه باقی‌مانده
    // در دیالوگ «دریافت وجه از مشتری» وصول شود؛ فقط اگر مانده صفر شد تحویل اجرا شود
    if (choice == DeliveryDecision.settleAndDeliver && rem > 0) {
      final ticketNow = t;
      if (ticketNow == null) return;
      final res = await showDialog<ReceiveMoneyResult>(
        context: context,
        builder: (_) => ReceiveMoneyDialog(
          customerName: c?.name ?? '-',
          prefillAmount: rem,
          titleSuffix: 'تسویه کامل سفارش',
        ),
      );
      if (res == null) return; // انصراف — تحویل انجام نمی‌شود
      try {
        await AccountingService.receiveFromCustomer(
          customerId: c?.id,
          customerName: c?.name ?? '-',
          amount: res.amount,
          source: res.source,
          sourceId: res.sourceId,
          fishNo: res.fishNo,
          date: DateTime.now(),
          ticketId: ticketNow.id,
          note: 'تسویه کامل سفارش ${ticketNow.code}',
          userId: AppSession.I.currentUser?.id,
          paymentKind: 'final',
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('خطا در ثبت تسویه: $e'),
          backgroundColor: Colors.red,
        ));
        return;
      }
      final remAfter = await DeliveryService.remainingOf(ticketNow);
      if (remAfter > 0) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'تسویه کامل نشد (مانده: ${moneyToman(remAfter)}) — تحویل انجام نشد'),
          backgroundColor: Colors.orange,
        ));
        _load();
        return;
      }
    }
    final result = await DeliveryService.deliver(t!, decision: choice);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(result.message),
    ));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    // RBAC-003 (v3.6.1) — گارد عمق مسیر fail-closed و چندکلیدی:
    // سند مشترک است (کارتابل/سفارشات/فاکتورها/پذیرش/تقویم/یادآوری/مشتری)؛
    // دارنده هر یک از دسترسی‌های سندی باز می‌شود؛ بدون نشست یا بدون هیچ
    // دسترسی سندی — حتی از میان‌بر دستیار — انکار می‌شود.
    // (قبلاً فقط view.orders چک می‌شد و کاربر بدون نشست رد می‌شد — بای‌پس null)
    return PermGuard.gateAny(
      user: AppSession.I.currentUser,
      pageKeys: const [
        'orders', 'invoices', 'board', 'intake', 'calendar', 'reminders', 'customers'
      ],
      sectionLabel: 'جزئیات سفارش کار',
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final ticket = t;
    if (ticket == null) {
      return const Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('سفارش ${toPersianDigits(ticket.code)}'),
          // بند ۱۰/۱۹ — اسکن بارکد کنار هدر کد سفارش (فقط موبایل)
          actions: [
            if (_isMobile)
              IconButton(
                tooltip: 'اسکن بارکد',
                icon: const Icon(Icons.qr_code_scanner),
                onPressed: _scanBarcode,
              ),
          ],
        ),
        body: Padding(
          padding: const EdgeInsets.all(14),
          child: ListView(
            children: [
              Wrap(spacing: 18, runSpacing: 4, children: [
                // بند ۱۰.۶۷ — QR سند در صفحه باز‌شده (کد سفارش + شماره فاکتور)
                QrBox(data: '${ticket.code} $invoiceNumber', size: 72),
                Text('مشتری: ${c?.name ?? '-'}'),
                Text('دستگاه: ${d?.model ?? '-'} — سریال: ${toPersianDigits(d?.serial ?? '')}'),
                Text('موعد: ${shamsiDateTime(DateTime(
                      ticket.dueDate.year,
                      ticket.dueDate.month,
                      ticket.dueDate.day,
                      int.tryParse(ticket.dueTime.split(':').first) ?? 18,
                    ))}'),
                Chip(label: Text(statusLabel(ticket.status))),
              ]),
              const Divider(height: 22),
              Text('خلاصه مالی', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              _kv('برآورد اولیه اعلامی', moneyToman(ticket.estimateAmount)),
              _kv('مبلغ افزوده نسبت به برآورد', moneyToman(ReminderService.addedOf(ticket, items))),
              _kv('جمع قطعات و خدمات', moneyToman(total)),
              _kv('پرداخت‌شده', moneyToman(paid)),
              _kv('باقیمانده قابل وصول', moneyToman(remaining), highlight: remaining > 0),
              const SizedBox(height: 10),
              Row(children: [
                FilledButton.icon(
                  onPressed: () => _addPayment('final'),
                  icon: const Icon(Icons.payment),
                  label: const Text('دریافت وجه از مشتری'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: ticket.status == TicketStatus.delivered ? null : _deliver,
                  icon: const Icon(Icons.local_shipping),
                  label: const Text('تحویل + اقرارنامه'),
                ),
              ]),
              // v2.2 (مورد ۴) — چاپ/PDF/اکسل رسید پذیرش از همین صفحه
              // نسخه ۴ فاز ۴ — همه دکمه‌های چاپ به دیالوگ «قالب و مقصد چاپ»
              // وصل شد (A4/A5/فیش ۵۸/۸۰ + چاپ مستقیم یا ذخیره PDF) و دو دکمه
              // «رسید تعهد مشتری» و «فرم تحویل کالا» که دکمه نداشتند اضافه شد.
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, children: [
                // v3.6.5 (آیتم ۴) — ثبت/تغییر امضای مشتری در هر لحظه
                OutlinedButton.icon(
                  onPressed: () async {
                    final res = await CustomerSignatureService.showCaptureSheet(
                      context,
                      ticketId: ticket.id!,
                      currentKind: ticket.signatureKind,
                      currentPath: ticket.signaturePath,
                    );
                    if (res != null && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('امضای مشتری ثبت شد — در چاپ‌ها استفاده می‌شود')));
                    }
                  },
                  icon: const Icon(Icons.draw_outlined, size: 18),
                  label: Text(
                      ticket.signaturePath.isEmpty
                          ? 'امضای مشتری (ثبت)'
                          : 'امضای مشتری (تغییر)',
                      style: const TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      printTicketReceipt(context, ticket, formKey: 'intake'),
                  icon: const Icon(Icons.print, size: 18),
                  label: const Text('چاپ رسید پذیرش', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: () => printTicketReceipt(context, ticket,
                      formKey: 'intake_commitment'),
                  icon: const Icon(Icons.fact_check, size: 18),
                  label: const Text('رسید تعهد مشتری', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: () => printTicketReceipt(context, ticket,
                      formKey: 'delivery'),
                  icon: const Icon(Icons.local_shipping, size: 18),
                  label: const Text('فرم تحویل کالا', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: () => printTicketA5Sheets(context, ticket),
                  icon: const Icon(Icons.picture_as_pdf, size: 18),
                  label: const Text('PDF رسید سه‌برگی A5', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: _exportOrderExcel,
                  icon: const Icon(Icons.table_view, size: 18),
                  label: const Text('خروجی اکسل سفارش', style: TextStyle(fontSize: 12)),
                ),
              ]),
              const Divider(height: 24),
              Text('قطعات تعویض‌شده و خدمات', style: Theme.of(context).textTheme.titleMedium),
              ...items.map(_itemTile),
              if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: Text('هنوز قلمی ثبت نشده است'),
                ),
              Card(
                margin: const EdgeInsets.only(top: 8),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(children: [
                    Row(children: [
                      // بند ۱۰.۶۹ — انتخاب نوع قلم: قطعه/خدمت/تخفیف/خسارت
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'part', label: Text('قطعه')),
                          ButtonSegment(value: 'service', label: Text('خدمت')),
                          ButtonSegment(
                              value: 'discount', label: Text('تخفیف')),
                          ButtonSegment(
                              value: 'damage', label: Text('خسارت')),
                        ],
                        selected: {itemKind},
                        onSelectionChanged: (v) =>
                            setState(() => itemKind = v.first),
                      ),
                      const SizedBox(width: 8),
                      if (itemKind == 'part')
                        const Expanded(
                          child: Text(
                            'قطعه فقط از انبار: انبار ← جستجوی کالا ← قیمت فروش (≥ قیمت خرید) + تخفیف',
                            style: TextStyle(fontSize: 11.5, height: 1.5),
                          ),
                        )
                      else
                        Expanded(
                          child: TextField(
                            controller: itemDesc,
                            decoration: const InputDecoration(
                                labelText: 'شرح قلم *'),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 8),
                    if (itemKind == 'part')
                      // v2.2 (مورد ۴/۹) — ثبت قطعه فقط با پیکر انبار
                      Row(children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _addPartFromWarehouse,
                            icon: const Icon(Icons.warehouse_outlined, size: 18),
                            label: const Text('افزودن قطعه از انبار'),
                          ),
                        ),
                      ])
                    else
                      Row(children: [
                        Expanded(child: TextField(
                          controller: itemQty,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'تعداد'),
                        )),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(
                          controller: itemPrice,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'قیمت واحد (تومان) *'),
                        )),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(
                          controller: warrantyMonths,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'گارانتی (ماه)'),
                        )),
                        IconButton.filled(
                          onPressed: _addItem,
                          icon: const Icon(Icons.add),
                          tooltip: 'افزودن قلم',
                        ),
                      ]),
                  ]),
                ),
              ),
              const Divider(height: 24),
              // فاز ۸ (بند ۷ جدید) — عکس‌های سلامت کالا؛
              // بند ۱۰/۱۹ — دکمه‌های دوربین و گالری (روی رایانه با پیام به فایل برمی‌گردد)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('عکس‌های سلامت کالا',
                      style: Theme.of(context).textTheme.titleMedium),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.photo_camera, size: 18),
                    label: const Text('از دوربین', style: TextStyle(fontSize: 12)),
                    onPressed: () => _attachFromCamera(fromGallery: false),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.photo_library, size: 18),
                    label: const Text('از گالری', style: TextStyle(fontSize: 12)),
                    onPressed: () => _attachFromCamera(fromGallery: true),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.add_photo_alternate, size: 18),
                    label: const Text('افزودن عکس', style: TextStyle(fontSize: 12)),
                    onPressed: _attachFromFile,
                  ),
                  if (!kIsWeb && Platform.isWindows) ...[
                    OutlinedButton.icon(
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      label: const Text('عکس با دوربین رایانه',
                          style: TextStyle(fontSize: 12)),
                      onPressed: _attachDesktopCamera,
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.document_scanner_outlined, size: 18),
                      label: const Text('اسکن با اسکنر',
                          style: TextStyle(fontSize: 12)),
                      onPressed: _attachScanner,
                    ),
                  ],
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.smartphone, size: 18),
                    label: const Text('از گوشی (وای‌فای)', style: TextStyle(fontSize: 12)),
                    onPressed: _wifiReceive,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              FutureBuilder<List<Map<String, Object?>>>(
                future: attachments,
                builder: (_, snap) {
                  final list = snap.data ?? [];
                  if (list.isEmpty) {
                    return const Text('عکسی اتچ نشده است',
                        style: TextStyle(fontSize: 12, color: Colors.blueGrey));
                  }
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final a in list)
                        GestureDetector(
                          // بند ۱۰.۶۳ — کلیک: نمایشگر تمام‌صفحه با زوم/حذف/چاپ
                          onTap: () => _openAttachment(a),
                          child: Tooltip(
                            message: 'نمایش — ${(a['created_at'] ?? '') as String}',
                            child: Container(
                              width: 84,
                              height: 84,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.grey.shade300),
                              ),
                              child: Image.file(
                                File((a['path'] ?? '') as String),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const Icon(Icons.broken_image, size: 26),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 6),
              const Divider(height: 24),
              Text('تاریخچه مراحل', style: Theme.of(context).textTheme.titleMedium),
              ...log.map((e) {
                // فاز ۲ — نمایش کاربر و دلیل هر تغییر (بند ۸)
                final uid = e['user_id'] as int?;
                final reason = ((e['reason'] ?? '') as String).trim();
                final note = ((e['note'] ?? '') as String).trim();
                final from = (e['from_status'] ?? '') as String;
                final to = (e['to_status'] ?? (e['status'] ?? '')) as String;
                final hasFrom = from.isNotEmpty && from != to;
                return FutureBuilder<String>(
                  future: uid == null || uid == 0
                      ? Future.value('سیستم')
                      : UserRepo.displayNameOf(uid),
                  builder: (_, snap) {
                    // v0.14.3 — نام سازنده هرگز در تاریخچه نمایش داده نمی‌شود
                    final who = (snap.data ?? '').isEmpty ? '—' : snap.data!;
                    return ListTile(
                    dense: true,
                    leading: const Icon(Icons.flag, size: 18),
                    title: Text(hasFrom
                        ? '${statusLabel(from)} ← ${statusLabel(to)}'
                        : statusLabel(to)),
                    subtitle: Text(
                      [
                        'کاربر: $who',
                        if (reason.isNotEmpty) 'دلیل: $reason',
                        if (note.isNotEmpty) note,
                        // بند ۱۸ نسخه ۳ — تاریخ شمسی در تاریخچه وضعیت‌ها
                        shamsiDateTime(
                            DateTime.tryParse('${e['created_at'] ?? ''}') ??
                                DateTime.now()),
                      ].join(' — '),
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    );
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _itemTile(TicketItem i) {
    // بند ۱۰.۶۹ — برچسب و آیکن نوع قلم
    final (icon, label, color) = switch (i.type) {
      'discount' => (
          Icons.percent,
          'تخفیف',
          Colors.orange
        ),
      'damage' => (Icons.report_problem, 'خسارت', Colors.red),
      _ => i.kind == 'part'
          ? (Icons.memory, 'قطعه', Colors.blueGrey)
          : (Icons.build, 'خدمت', Colors.teal),
    };
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 20, color: color),
      title: Text('$label: ${i.description} × ${toPersianDigits('${i.qty}')}'),
      subtitle: i.warrantyMonths > 0
          ? Text('گارانتی: ${toPersianDigits('${i.warrantyMonths}')} ماه',
              style: const TextStyle(color: Colors.green))
          : null,
      // v0.12.5 — ویرایش و حذف قلم ثبت‌شده (اصلاح اشتباه)
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(moneyToman(i.price * i.qty)),
        const SizedBox(width: 8),
        if (i.id != null) ...[
          IconButton(
              tooltip: 'ویرایش قلم',
              icon: const Icon(Icons.edit_outlined, size: 18),
              onPressed: () => _editItem(i)),
          IconButton(
              tooltip: 'حذف قلم',
              icon: const Icon(Icons.delete_outline,
                  size: 18, color: Colors.red),
              onPressed: () => _deleteItem(i)),
        ],
      ]),
    );
  }

  /// v0.12.5 — ویرایش شرح/تعداد/قیمت قلم
  Future<void> _editItem(TicketItem i) async {
    final descCtrl = TextEditingController(text: i.description);
    final qtyCtrl = TextEditingController(text: '${i.qty}');
    final priceCtrl = TextEditingController(text: '${i.price}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('ویرایش قلم'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: descCtrl,
                decoration: const InputDecoration(
                    labelText: 'شرح قلم', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(
                controller: qtyCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'تعداد', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(
                controller: priceCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'قیمت واحد (تومان)', border: OutlineInputBorder())),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('ذخیره')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final desc = descCtrl.text.trim();
    final qty = int.tryParse(toEnglishDigits(qtyCtrl.text.trim())) ?? i.qty;
    final price =
        int.tryParse(toEnglishDigits(priceCtrl.text.trim())) ?? i.price;
    if (desc.isEmpty || qty < 1 || price < 0) return;
    i.description = desc;
    i.qty = qty;
    i.price = price;
    await TicketItemRepo.update(i);
    await AuditRepo.log('item_edit',
        'ویرایش قلم #${i.id} سفارش #${widget.ticketId}');
    await _load();
  }

  /// v0.12.5 — حذف قلم با تأیید
  Future<void> _deleteItem(TicketItem i) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف قلم'),
          content: Text(
              '«${i.description} × ${i.qty}» حذف شود؟ این عملیات بازگشت‌ناپذیر است.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف')),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حذف')),
          ],
        ),
      ),
    );
    if (ok != true || i.id == null) return;
    await TicketItemRepo.delete(i.id!);
    await AuditRepo.log('item_delete',
        'حذف قلم #${i.id} (${i.description}) سفارش #${widget.ticketId}');
    await _load();
  }

  Widget _kv(String k, String v, {bool highlight = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            SizedBox(width: 200, child: Text(k, style: const TextStyle(color: Colors.blueGrey, fontSize: 13))),
            Text(v,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.bold,
                  color: highlight ? Colors.red : null,
                )),
          ],
        ),
      );
}
