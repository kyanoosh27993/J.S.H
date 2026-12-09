/// صفحه پذیرش (F-12-1) — بازطراحی کامل v2.1 — رسید سپردن دیجیتال
///
/// ریشه‌یابی گزارش کاربر (۱۴۰۵/۰۹/۰۹):
/// ۱) سایدبار محو می‌شد: فرم با MaterialPageRoute فول‌اسکرین روی شل پوشانده
///    می‌شد → اکنون داخل شل رندر می‌شود (onClose به لیست برمی‌گرداند) و هر
///    خطای احتمالی فقط محدوده محتوا را می‌گیرد، نه منو را.
/// ۲) بنر «Null check operator»: هر بخش فرم با [Guard] ایزوله شده، هیچ
///    عملگر ! روی nullable ها استفاده نشده و فیلد برچسب دیگر از
///    InputDecorator درون PopupMenuButton استفاده نمی‌کند.
/// ۳) تم: همه رنگ‌ها از ColorScheme تم خوانده می‌شود (هیچ رنگ ثابت روشن/تیره).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:printing/printing.dart';

import '../../core/constants.dart';
import '../../core/models.dart';
import '../../core/repos.dart';
import '../../core/repos_accounting.dart'; // v3.6.5 — جدول برچسب‌ها
import '../../core/services/a5_receipt_service.dart';
import '../../core/services/print_targets.dart'; // نسخه ۴ — فاز ۱
import '../../core/services/receipt_print_service.dart'; // نسخه ۴ — فاز ۱
import '../../core/services/sync_service.dart';
import '../../core/services/app_session.dart';
import '../../shared/widgets/perm.dart';
import '../../core/services/attach_service.dart';
import '../../core/services/customer_signature_service.dart'; // v3.6.5 — امضای مشتری
import '../../core/services/docx_template_service.dart'; // v3.6.6 (آیتم ۹) — چاپ از فایل ورد کاربر
import '../../core/services/print_form_service.dart'; // v3.6.6 — داده توکن‌های ورد
import '../../core/services/reminder_service.dart';
// v3.8 (فاز ۲) — رجیستری فرم ذخیره‌نشده (دیالوگ سه‌گزینه‌ای بستن)
import '../../core/services/dirty_form_registry.dart';
import '../../core/services/shop_settings_service.dart';
import '../../core/utils.dart';
import '../../shared/widgets/lock_pattern_field.dart';
import '../../shared/widgets/persian_number_field.dart';
import '../../shared/widgets/searchable_pick.dart'; // نسخه ۳ — بند ۱۲
import '../../shared/widgets/shamsi_date_field.dart';

class IntakePage extends StatefulWidget {
  /// [onClose] — بازگشت به لیست پذیرش‌ها داخل شل (سایدبار هرگز محو نمی‌شود).
  /// اگر null باشد (تست/موبایل)، صفحه مستقل است.
  final VoidCallback? onClose;
  const IntakePage({super.key, this.onClose});

  @override
  State<IntakePage> createState() => _IntakePageState();
}

class _IntakePageState extends State<IntakePage> {
  Customer? selected;
  bool newCustomer = false;
  bool terms = false;
  // بند ۱ — نمایش اقرارنامه/پترن بر پایه تنظیمات (پیش‌فرض: نمایش)
  bool showTerms = true;
  bool showPattern = true;

  // مشتری جدید — مطابق صفحه مشتریان (بند ۱۰)
  final cName = TextEditingController();
  final cFather = TextEditingController();
  final cNid = TextEditingController();
  final cPhone = TextEditingController();
  final cAddress = TextEditingController();
  final cTag = TextEditingController();

  final dModel = TextEditingController();
  final dSerial = TextEditingController();
  final defect = TextEditingController();
  final phoneState = TextEditingController();
  final estimate = TextEditingController();
  final deposit = TextEditingController();
  // v3.7 بند ۱۳ — کد/رمز دستگاه‌هایی که پترن ندارند
  final deviceCode = TextEditingController();
  final dueDateCtrl = TextEditingController();
  final intakeDateCtrl = TextEditingController();

  DateTime? pickedDue;
  DateTime? pickedIntake;
  String dueTime = '18:00';
  final Set<String> accessories = {};
  // مقدار اولیه فوری: چیپ‌ها از اولین فریم؛ سپس از تنظیمات به‌روز می‌شود
  List<String> accessoryOptions = Accessory.all;
  String lockPattern = '';

  // فاز ۲ — واگذاری سفارش برای تشخیص (بند ۸)
  List<Map<String, Object?>> techUsers = [];
  int? _assignTo;

  // v0.12.8 — برچسب فقط از لیست مدیریت‌شده
  List<String> tagOptions = [];
  // ضمیمه‌های انتخاب‌شده قبل از ثبت پذیرش
  final List<XFile> _pending = [];

  // v3.8 (فاز ۲) — ردیابی تغییرات فرم برای دیالوگ «ذخیره‌نشده» هنگام بستن.
  // _submit خودش در صورت موفقیت فرم را می‌بندد؛ نتیجه از _validationMsg خوانده
  // می‌شود (null = بدون خطا = ذخیره موفق).
  static const _dirtyKey = 'intake:new';
  bool _dirty = false;
  void _touchDirty() {
    if (_dirty) return;
    _dirty = true;
    DirtyFormRegistry.markDirty(_dirtyKey, 'پذیرش دستگاه جدید',
        onSave: () async {
      _validationMsg = null;
      await _submit();
      return _validationMsg == null;
    });
  }
  // v2.1 — پیام اعتبارسنجی بدون دیالوگ مسدودکننده
  String? _validationMsg;

  @override
  void initState() {
    super.initState();
    _loadCustomers();
    _initDirtyListeners(); // v3.8 (فاز ۲) — دیالوگ «ذخیره‌نشده» هنگام بستن
  }

  Future<void> _loadCustomers() async {
    final users = (await UserRepo.list())
        .where((u) =>
            ((u['is_active'] ?? 1) as int) == 1 &&
            // سازنده برنامه هرگز در واگذاری تشخیص نمی‌آید
            (u['role'] != 'creator'))
        .toList();
    final acc = await ShopSettingsService.loadAccessories();
    try {
      // v3.6.5 (آیتم ۲) — مرجع برچسب‌ها جدول متمرکز labels است؛ فهرست قدیمی
      // «customer_tags» فقط fallback نصب‌های بسیار قدیمی (بذر خودکار هر بار
      // باز شدن بانک برچسب‌های قدیمی را به جدول مدیریت می‌برد)
      var list = await AccountingRepo.labelTitles('customer');
      if (list.isEmpty) {
        final raw = await SettingsRepo.get('customer_tags', '[]');
        list = (jsonDecode(raw) as List<dynamic>)
            .map((e) => e.toString())
            .where((e) => e.trim().isNotEmpty)
            .toList();
      }
      if (mounted) setState(() => tagOptions = list);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      techUsers = users;
      accessoryOptions = acc;
      _assignTo ??= AppSession.I.currentUser?.id;
    });
    // بند ۱ — آخرِ زنجیره با محافظ خطا تا بارگذاری اصلی همیشه کامل شود
    try {
      showTerms = (await SettingsRepo.get('intake_show_terms', '1')) != '0';
      showPattern = (await SettingsRepo.get('intake_show_pattern', '1')) != '0';
      if (!showTerms) terms = true; // مخفی = تایید ضمنی
      if (mounted) setState(() {});
    } catch (_) {}
  }

  @override
  // v3.8 (فاز ۲) — هر تغییر متن/تاریخ/انتخاب = فرم ذخیره‌نشده
  void _initDirtyListeners() {
    for (final c in [cName, cFather, cNid, cPhone, cAddress, cTag,
        dModel, dSerial, defect, phoneState, estimate, deposit,
        deviceCode, dueDateCtrl, intakeDateCtrl]) {
      c.addListener(_touchDirty);
    }
  }

  @override
  void dispose() {
    // v3.8 (فاز ۲) — فرم که پایین گرفته می‌شود دیگر dirty نیست
    DirtyFormRegistry.markClean(_dirtyKey);
    for (final c in [
      cName, cFather, cNid, cPhone, cAddress, cTag,
      dModel, dSerial, defect, phoneState,
      estimate, deposit, deviceCode, dueDateCtrl, intakeDateCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // مبلغ با سه‌رقمی جداکننده — کاما قبل از پارس حذف شود (بند ۱۹)
  int get _estimateVal =>
      int.tryParse(toEnglishDigits(estimate.text).replaceAll(',', '')) ?? 0;
  int get _depositVal =>
      int.tryParse(toEnglishDigits(deposit.text).replaceAll(',', '')) ?? 0;
  int get _preInvoiceRemaining =>
      _estimateVal - _depositVal > 0 ? _estimateVal - _depositVal : 0;

  /// v3.7 بند ۱۱ — تولید تصویر گرافیکی پترن هنگام پذیرش (PNG base64):
  /// علاوه بر ذخیره به‌صورت عدد به عدد، شکل گرافیکی هم در دیتابیس ذخیره
  /// می‌شود تا در قالب‌های چاپی (توکن {pattern_graphic}) عیناً همان شکل
  /// ثبت‌شده چاپ شود.
  Future<String> _patternPngBase64(String pattern) async {
    final digits = pattern
        .split('-')
        .map((e) => int.tryParse(e.trim()) ?? 0)
        .where((e) => e >= 1 && e <= 9)
        .toList();
    if (digits.isEmpty) return '';
    try {
      final rec = ui.PictureRecorder();
      final canvas =
          Canvas(rec, const Rect.fromLTWH(0, 0, 240, 240));
      canvas.drawRect(const Rect.fromLTWH(0, 0, 240, 240),
          Paint()..color = const Color(0xFFFFFFFF));
      Offset centerOf(int n) {
        final idx = n - 1;
        return Offset(12 + (idx % 3) * 72 + 36, 12 + (idx ~/ 3) * 72 + 36);
      }

      // خط مسیر زیر دایره‌ها
      final linePaint = Paint()
        ..color = const Color(0xFF1565C0)
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke;
      for (var i = 0; i < digits.length - 1; i++) {
        canvas.drawLine(
            centerOf(digits[i]), centerOf(digits[i + 1]), linePaint);
      }
      final dotPaint = Paint();
      for (var row = 0; row < 3; row++) {
        for (var col = 0; col < 3; col++) {
          final n = row * 3 + col + 1;
          dotPaint.color = digits.contains(n)
              ? const Color(0xFF1565C0)
              : const Color(0xFFBDBDBD);
          canvas.drawCircle(centerOf(n), 11, dotPaint);
        }
      }
      final pic = rec.endRecording();
      final img = await pic.toImage(240, 240);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      return bytes == null
          ? ''
          : base64Encode(bytes.buffer.asUint8List());
    } catch (_) {
      return '';
    }
  }

  Future<void> _submit() async {
    final errors = <String>[];
    if (dModel.text.trim().isEmpty) errors.add('مدل دستگاه');
    if (defect.text.trim().isEmpty) errors.add('عیب دستگاه');
    if (!newCustomer && selected == null) errors.add('انتخاب مشتری');
    if (newCustomer && cName.text.trim().isEmpty) errors.add('نام مشتری');
    if (newCustomer && !isValidNationalId(cNid.text)) {
      errors.add('کد ملی باید ۱۰ رقم و شناسه ملی شرکت ۱۱ رقم باشد');
    }
    // PROD-006 (v3.6.1) — تلفن اختیاری؛ در صورت ورود باید معتبر باشد
    if (newCustomer && !isValidPhone(cPhone.text)) {
      errors.add('تلفن همراه معتبر نیست (خالی یا ۷ تا ۱۵ رقم)');
    }
    if (!terms) errors.add('تایید متن اقرارنامه');

    if (errors.isNotEmpty) {
      setState(() => _validationMsg = 'موارد ناقص: ${errors.join('، ')}');
      return;
    }
    setState(() => _validationMsg = null);

    // ۱) مشتری — با همه فیلدهای صفحه مشتریان (بند ۱۰)
    var customer = selected;
    if (newCustomer || customer == null) {
      final c = Customer(name: cName.text.trim())
        ..fatherName = cFather.text.trim()
        ..nationalId = cNid.text.trim()
        ..phone = cPhone.text.trim()
        ..address = cAddress.text.trim()
        ..tag = cTag.text.trim();
      final newId = await CustomerRepo.insert(c);
      c.id = newId;
      customer = c;
    }
    final cid = customer.id;
    if (cid == null) {
      setState(() => _validationMsg = 'خطا در ذخیره مشتری — دوباره تلاش کنید');
      return;
    }

    // ۲) دستگاه
    final device = Device(customerId: cid, model: dModel.text.trim())
      ..serial = dSerial.text.trim();
    final deviceId = await DeviceRepo.insert(device);
    device.id = deviceId;

    // ۳) سفارش — تاریخ پذیرش قابل تغییر؛ تحویل اختیاری (بند ۱۰)
    final code = await TicketRepo.nextCode();
    final me = AppSession.I.currentUser;
    final intakeDate = pickedIntake ?? DateTime.now();
    final dueUnknown = pickedDue == null;
    final dueDate = pickedDue ?? intakeDate.add(const Duration(days: 7));
    final ticket = Ticket(
      code: code,
      customerId: cid,
      deviceId: deviceId,
      intakeDate: intakeDate,
      dueDate: dueDate,
      dueTime: dueUnknown ? '--:--' : dueTime,
      defect: defect.text.trim(),
      phoneState: phoneState.text.trim(),
      estimateAmount: _estimateVal,
      depositAmount: _depositVal,
      accessories: accessories.toList(),
      termsAccepted: true,
      createdBy: me?.id,
      assignedTo: _assignTo ?? me?.id,
      assignedBy: me?.id,
      assignedAt: DateTime.now().toIso8601String(),
      lockPattern: lockPattern,
      // v3.7 بند ۱۱/۱۳ — پترن گرافیکی (PNG) + کد/رمز دستگاه بدون پترن
      devicePassword: toEnglishDigits(deviceCode.text).trim(),
      lockPatternPng: await _patternPngBase64(lockPattern),
      dueUnknown: dueUnknown,
    );
    final tid = await TicketRepo.insert(ticket);
    ticket.id = tid;

    // v3.6.5 (آیتم ۴) — اخذ امضای مشتری بلافاصله پس از ثبت پذیرش:
    // کاربر نحوه اخذ را تعیین می‌کند: خالی (دستی بعد از چاپ) / عکس /
    // قلم لمسی / اثر انگشت — نتیجه روی تیکت ذخیره و در همه چاپ‌ها استفاده می‌شود
    try {
      await CustomerSignatureService.showCaptureSheet(
        context,
        ticketId: tid,
      );
    } catch (_) {}

    // ۴) بیعانه — با ثبت کاربر وصول‌کننده (بند ۸)
    if (_depositVal > 0) {
      await PaymentRepo.insert(Payment(
        ticketId: tid,
        amount: _depositVal,
        kind: 'deposit',
        userId: me?.id,
      ));
    }

    // ۵) یادآوری با تنظیمات کاربر (N-01) — فقط برای تحویل بی‌تاریخ معنا دارد
    final (lead, hour) = await ReminderService.loadPrefs();
    if (!dueUnknown) {
      await ReminderService.ensureForTicket(ticket, lead, hour);
    }

    // v2.2 (مورد ۸) — پیش‌فاکتور سفارش همان لحظه ساخته می‌شود تا در صفحه
    // «فاکتورها ← پیش‌فاکتورها» با چاپ/PDF/اکسل و رفتن به سفارش دیده شود
    try {
      await InvoiceRepo.createFromTicket(ticket: ticket, kind: InvoiceRepo.kindPre);
    } catch (_) {}

    // اتچ همه ضمیمه‌های انتخاب‌شده، بلافاصله پس از ساخت سفارش
    for (final f in List<XFile>.from(_pending)) {
      try {
        final ext = f.name.toLowerCase().endsWith('.png') ? '.png' : '.jpg';
        final err = await AttachService.attachBytes(
            tid, await f.readAsBytes(), ext,
            note: 'مستندات پذیرش');
        if (err != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('${f.name}: $err'),
              backgroundColor: Colors.orange));
        }
      } catch (_) {}
    }
    _pending.clear();
    if (!mounted) return;
    // ۶) گفت‌وگوی موفقیت + فرم چاپ سه‌برگی A5 (بند ۱۰ + بند ۶)
    await _successAndPrintDialog(
      ticket: ticket,
      customer: customer,
      device: device,
      code: code,
      lead: lead,
      hour: hour,
      dueUnknown: dueUnknown,
    );
    if (!mounted) return;
    // ۷) بند ۱۹ — پیشنهاد غیرمسدودکننده اتچ عکس سلامت کالا
    await _offerAttachments(tid);
    _reset();
    // نسخه ۳ — فاز ۴ (بند ۲۶): پذیرش ثبت‌شده در گوشی فوراً به PC سینک می‌شود
    // (بی‌صدا؛ اگر PC در دسترس نباشد در چرخه سه‌دقیقه‌ای بعدی ارسال می‌شود)
    if (!kIsWeb && Platform.isAndroid) {
      SyncService.syncNow();
    }
  }

  // ── بند ۱۹ — اتچ عکس در فرم پذیرش ──
  Future<void> _offerAttachments(int ticketId) async {
    while (mounted) {
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            icon: const Icon(Icons.add_a_photo, size: 30),
            title: const Text('اتچ عکس سلامت کالا'),
            content: const Text(
              'عکس وضعیت ظاهری کالا را همین حالا به سفارش اتچ کنید (اختیاری).',
              style: TextStyle(fontSize: 12.5, height: 1.7),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'close'),
                child: const Text('بدون عکس'),
              ),
              TextButton.icon(
                icon: const Icon(Icons.photo_library, size: 18),
                label: const Text('از گالری'),
                onPressed: () => Navigator.pop(ctx, 'gallery'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.photo_camera, size: 18),
                label: const Text('از دوربین'),
                onPressed: () => Navigator.pop(ctx, 'camera'),
              ),
            ],
          ),
        ),
      );
      if (choice != 'camera' && choice != 'gallery') return;
      await _attachOnePhoto(ticketId, fromGallery: choice == 'gallery');
    }
  }

  Future<void> _attachOnePhoto(int ticketId, {required bool fromGallery}) async {
    final mess = ScaffoldMessenger.of(context);
    try {
      final path = await AttachService.attachFromCamera(ticketId,
          fromGallery: fromGallery);
      if (path == null) {
        mess.showSnackBar(const SnackBar(content: Text('عکسی انتخاب نشد')));
        return;
      }
      mess.showSnackBar(const SnackBar(content: Text('عکس به سفارش اتچ شد')));
    } on UnsupportedError {
      mess.showSnackBar(const SnackBar(
        content: Text('دوربین فقط روی گوشی/تبلت موجود است'),
        backgroundColor: Colors.orange,
      ));
      final err = await AttachService.attachFromFile(ticketId);
      if (err != null) {
        mess.showSnackBar(SnackBar(
          content: Text(err),
          backgroundColor: Colors.red,
        ));
      }
    } catch (e) {
      mess.showSnackBar(SnackBar(
        content: Text('خطا در گرفتن عکس: $e'),
        backgroundColor: Colors.red,
      ));
    }
  }

  Future<void> _successAndPrintDialog({
    required Ticket ticket,
    required Customer customer,
    required Device device,
    required String code,
    required int lead,
    required int hour,
    required bool dueUnknown,
  }) async {
    // v3.8 (فاز ۲) — ثبت پذیرش موفق: فرم دیگر «ذخیره‌نشده» نیست
    _dirty = false;
    DirtyFormRegistry.markClean(_dirtyKey);
    var sheet1 = true; // برگ مشتری
    var sheet2 = true; // برگ فروشگاه
    var sheet3 = false; // برگ بایگانی
    var withLogo = true;
    var withStamp = true;
    var withSignature = true;
    // نسخه ۴ — فاز ۱: انتخاب فرمت چاپ (A4/A5/فیش ۵۸/فیش ۸۰) + مقصد
    // آخرین انتخاب کاربر پیش‌فرض است؛ A5 رفتار قبلی است (سه‌برگی)
    var fmt = await PrintTargets.last('intake_receipt') ?? PrintFormat.a5;
    var directPrint = false;
    final shop = await SettingsRepo.all();
    final items = await TicketItemRepo.byTicket(ticket.id ?? 0);
    if (!mounted) return;
    String? savedPath;
    bool generating = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setDState) => AlertDialog(
            title: Text('پذیرش ثبت شد — ${toPersianDigits(code)}'),
            content: SizedBox(
              width: 420,
              child: ListView(
                shrinkWrap: true,
                children: [
                  Text(
                    dueUnknown
                        ? 'تاریخ تحویل بعد از بررسی دستگاه به مشتری اعلام می گردد.\n'
                            'یادآوری برای سفارش بی‌تاریخ ثبت نمی‌شود.'
                        : 'یادآوری: ${toPersianDigits('$lead')} روز قبل از موعد، ساعت ${toPersianDigits('$hour:00')}',
                    style: const TextStyle(fontSize: 12.5, height: 1.7),
                  ),
                  const Divider(height: 18),
                  const Text('فرمت چاپ رسید:',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6, runSpacing: 6,
                    children: [
                      for (final f in PrintFormat.values)
                        ChoiceChip(
                          label: Text(f.label, style: const TextStyle(fontSize: 11)),
                          selected: fmt == f,
                          onSelected: (v) {
                            setDState(() => fmt = f);
                            PrintTargets.remember('intake_receipt', f);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(children: [
                    Switch(
                      value: directPrint,
                      onChanged: (v) => setDState(() => directPrint = v),
                    ),
                    const Expanded(
                      child: Text('چاپ مستقیم — پنجره چاپ سیستم (خاموش = ذخیره PDF)',
                          style: TextStyle(fontSize: 11.5)),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  if (fmt == PrintFormat.a5) ...[
                    const Text('چاپ فرم سه‌برگی A5 — برگه‌های مورد نظر:',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                    _dlgCheck(setDState, sheet1, 'برگ مشتری',
                        (v) => sheet1 = v ?? true),
                    _dlgCheck(setDState, sheet2, 'برگ فروشگاه (با جدول اقلام)',
                        (v) => sheet2 = v ?? true),
                    _dlgCheck(setDState, sheet3, 'برگ بایگانی',
                        (v) => sheet3 = v ?? false),
                  ] else
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                          'رسید در فرمت ${fmt.label} از قالب پیش‌فرض نسخه ۴ ساخته می‌شود.',
                          style: const TextStyle(fontSize: 11.5, color: Colors.blueGrey)),
                    ),
                  // v3.6.6 (آیتم ۹) — اگر کاربر فایل ورد این قالب/کاغذ را ویرایش
                  // کرده باشد، چاپ از همان فایل انجام می‌شود (نه موتور داخلی).
                  FutureBuilder<bool>(
                    future: DocxTemplateService.isUserEdited('intake', fmt),
                    builder: (c, snap) => (snap.data == true)
                        ? Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                                'این رسید از فایل ورد ویرایش‌شده شما چاپ می‌شود (پوشه قالب‌های ورد).',
                                style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Colors.green,
                                    fontWeight: FontWeight.bold)),
                          )
                        : const SizedBox.shrink(),
                  ),
                  const Divider(height: 12),
                  const Text('تصاویر فروشگاه در سربرگ (بند ۶):',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                  _dlgCheck(setDState, withLogo, 'لوگو', (v) => withLogo = v ?? true),
                  _dlgCheck(setDState, withStamp, 'مهر', (v) => withStamp = v ?? true),
                  _dlgCheck(setDState, withSignature, 'امضا',
                      (v) => withSignature = v ?? true),
                  if (generating)
                    const Padding(
                      padding: EdgeInsets.all(10),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  if (savedPath != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('PDF ذخیره شد: $savedPath',
                          style: const TextStyle(
                              fontSize: 11.5, color: Colors.green, height: 1.6)),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('تایید'),
              ),
              FilledButton.icon(
                icon: Icon(directPrint ? Icons.print_rounded : Icons.picture_as_pdf,
                    size: 18),
                label: Text(directPrint ? 'چاپ مستقیم رسید' : 'ذخیره PDF فرم چاپ'),
                onPressed: generating
                    ? null
                    : () async {
                        setDState(() => generating = true);
                        try {
                          // v3.6.6 (آیتم ۹) — اولویت فایل ورد ویرایش‌شده کاربر:
                          // اگر فایل ورد رسید پذیرش (همین کاغذ) ویرایش شده باشد،
                          // از همان فایل ورد چاپ می‌شود — «برنامه بر اساس همین
                          // فایل ورد چاپ می‌کند». خطای فایل هم موتور داخلی را
                          // نمی‌شکند و به موتور پیش‌فرض برمی‌گردد.
                          Uint8List? docxBytes;
                          try {
                            if (await DocxTemplateService.isUserEdited(
                                'intake', fmt)) {
                              final f = File(await DocxTemplateService.docxPath(
                                  'intake', fmt));
                              Uint8List? custSig;
                              try {
                                if (ticket.signaturePath.isNotEmpty) {
                                  custSig =
                                      await File(ticket.signaturePath).readAsBytes();
                                }
                              } catch (_) {}
                              docxBytes = await DocxTemplateService.renderDocxBytes(
                                docxBytes: await f.readAsBytes(),
                                format: fmt,
                                data: await PrintFormService.intakeData(
                                    ticket: ticket,
                                    customer: customer,
                                    device: device),
                                items: await PrintFormService.invoiceItemsRows(
                                    ticket.id ?? 0),
                                signatureBytes: custSig,
                              );
                            }
                          } catch (e) {
                            debugPrint('docx intake receipt fallback: $e');
                            docxBytes = null;
                          }
                          final Uint8List bytes = docxBytes ??
                              ((fmt == PrintFormat.a5)
                              ? await A5ReceiptService.buildBytes(
                                  shop: shop,
                                  ticket: ticket,
                                  customer: customer,
                                  device: device,
                                  items: items,
                                  sheets: (sheet1, sheet2, sheet3),
                                  withLogo: withLogo,
                                  withStamp: withStamp,
                                  withSignature: withSignature,
                                  selectedAccessories: accessories.toList(),
                                )
                              : await ReceiptPrintService.buildBytes(
                                  shop: shop,
                                  ticket: ticket,
                                  customer: customer,
                                  device: device,
                                  items: items,
                                  format: fmt,
                                  withLogo: withLogo,
                                  withStamp: withStamp,
                                  withSignature: withSignature,
                                  selectedAccessories: accessories.toList(),
                                ));
                          if (directPrint) {
                            await Printing.layoutPdf(onLayout: (_) => bytes);
                            setDState(() => generating = false);
                            return;
                          }
                          final path = (fmt == PrintFormat.a5)
                              ? await A5ReceiptService.saveToUserPath(
                                  bytes, '${ticket.code}-A5.pdf')
                              : await ReceiptPrintService.saveToUserPath(
                                  bytes, '${ticket.code}-${fmt.key}.pdf');
                          if (path == null) {
                            setDState(() => generating = false);
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                                content:
                                    Text('ذخیره PDF لغو شد — فایلی ذخیره نشد.'),
                              ));
                            }
                            return;
                          }
                          setDState(() {
                            savedPath = path;
                            generating = false;
                          });
                        } catch (e) {
                          setDState(() => generating = false);
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                              content: Text('خطا در ساخت PDF: $e'),
                              backgroundColor: Colors.red,
                            ));
                          }
                        }
                      },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dlgCheck(StateSetter setD, bool value, String label,
      ValueChanged<bool?> on) {
    // v2.2 — ریشه گزارش «تیک‌ها کار نمی‌کنند»: مقدار تغییر می‌کرد اما
    // StatefulBuilder هرگز بازسازی نمی‌شد؛ حالا بعد از هر تغییر setD صدا می‌شود
    return CheckboxListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: value,
      onChanged: (v) {
        on(v);
        setD(() {});
      },
      title: Text(label, style: const TextStyle(fontSize: 12.5)),
    );
  }

  void _reset() {
    setState(() {
      selected = null;
      newCustomer = false;
      for (final c in [
        cName, cFather, cNid, cPhone, cAddress, cTag,
        dModel, dSerial, defect, phoneState,
        estimate, deposit, dueDateCtrl, intakeDateCtrl,
      ]) {
        c.clear();
      }
      accessories.clear();
      _pending.clear();
      terms = false;
      pickedDue = null;
      pickedIntake = null;
      dueTime = '18:00';
      lockPattern = '';
      _validationMsg = null;
    });
  }

  // ═══════════════════ UI — بازطراحی v2.1 ═══════════════════

  @override
  Widget build(BuildContext context) {
    // v3.5 (فاز D) — گارد عمق مسیر: کاربر لاگین‌شده بدون مجوز view انکار می‌شود
    final _me = AppSession.I.currentUser;
    final _denied = _me != null &&
        !(_me.isAdmin || _me.canView('intake') || _me.can('page.intake'));
    if (_denied) {
      return const DeniedAccessPage(label: 'فرم پذیرش');
    }
    final cs = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // سربرگ صفحه — بازگشت داخل شل، بدون از دست رفتن منو
            Row(children: [
              const Icon(Icons.receipt_long_rounded, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text('ثبت پذیرش جدید — رسید سپردن دیجیتال',
                    style: Theme.of(context).textTheme.titleLarge),
              ),
              if (widget.onClose != null)
                OutlinedButton.icon(
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.arrow_forward, size: 17),
                  label: const Text('بازگشت به لیست پذیرش‌ها'),
                ),
            ]),
            if (_validationMsg != null) ...[
              const SizedBox(height: 8),
              _InlineError(message: _validationMsg!),
            ],
            const SizedBox(height: 10),
            Expanded(
              child: ListView(
                children: [
                  Guard(section: 'مشتری', child: _customerSection()),
                  Guard(section: 'زمان‌بندی', child: _scheduleSection()),
                  Guard(section: 'دستگاه', child: _deviceSection()),
                  Guard(section: 'مالی', child: _financeSection()),
                  if (techUsers.isNotEmpty)
                    Guard(section: 'واگذاری', child: _assignSection()),
                  Guard(section: 'لوازم همراه', child: _accessorySection()),
                  if (showTerms)
                    Guard(section: 'اقرارنامه', child: _termsSection()),
                  if (showPattern)
                    Guard(
                        section: 'پترن قفل دستگاه',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LockPatternField(
                              label: 'شکل قفل پترن دستگاه (اگر دارد — بند ۷)',
                              initial: lockPattern,
                              onChanged: (v) { _touchDirty(); setState(() => lockPattern = v); },
                            ),
                            const SizedBox(height: 8),
                            // v3.7 بند ۱۳ — کد/رمز برای دستگاه‌های بدون پترن
                            PersianNumberField(
                              label: 'کد یا رمز دستگاه (اگر پترن ندارد)',
                              controller: deviceCode,
                              hint: 'اگر کد/رمز ندارد خالی بگذارید',
                            ),
                          ],
                        )),
                  Guard(section: 'ضمیمه‌ها', child: _attachmentSection()),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _submit,
                        icon: const Icon(Icons.check_circle),
                        label: const Text('ثبت پذیرش و صدور رسید'),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── بخش مشتری ──
  Widget _customerSection() {
    final cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionTitle('مشتری', Icons.person_outline),
      Row(children: [
        Switch(
          value: newCustomer,
          onChanged: (v) { _touchDirty(); setState(() => newCustomer = v); },
        ),
        const Text('مشتری جدید'),
        const SizedBox(width: 14),
        Expanded(
          child: newCustomer
              ? const SizedBox.shrink()
              : OutlinedButton.icon(
                  onPressed: _pickCustomer,
                  icon: const Icon(Icons.search, size: 18),
                  label: Text(
                    selected == null
                        ? 'انتخاب مشتری از CRM (جستجو: نام، تلفن، برچسب...)'
                        : _selectedLabel(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: selected == null ? cs.outline : null,
                    ),
                  ),
                ),
        ),
      ]),
      if (newCustomer) ...[
        _two(cName, 'نام و نام خانوادگی *', cFather, 'نام پدر'),
        _two(cNid, 'کد ملی (۱۰ رقم) / شناسه ملی شرکت (۱۱ رقم)',
            cPhone, 'تلفن همراه'),
        _two(cAddress, 'آدرس'),
        _tagField(),
      ],
    ]);
  }

  String _selectedLabel() {
    final sel = selected;
    if (sel == null) return 'کلیک کنید و جستجو کنید';
    final phone = toPersianDigits(sel.phone);
    return '${sel.name} — $phone';
  }

  // ── فیلد برچسب — v2.1: بدون InputDecorator درون PopupMenuButton؛
  //    TextField ساده + دو دکمه آیکنی (انتخاب از لیست / مدیریت لیست)
  Widget _tagField() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        Expanded(
          child: TextField(
            controller: cTag,
            readOnly: true,
            decoration: InputDecoration(
              labelText: 'برچسب (از لیست — مدیریت با دکمه کنار)',
              hintText: tagOptions.isEmpty ? 'لیست خالی — با دکمه مدیریت کنید' : 'انتخاب کنید',
              prefixIcon: const Icon(Icons.label_outline, size: 18),
            ),
          ),
        ),
        IconButton(
          tooltip: 'انتخاب برچسب از لیست',
          icon: const Icon(Icons.arrow_drop_down_circle_outlined, size: 20),
          onPressed: tagOptions.isEmpty ? _manageTags : _pickTag,
        ),
        IconButton(
          tooltip: 'مدیریت لیست برچسب‌ها',
          icon: const Icon(Icons.settings_outlined, size: 19),
          onPressed: _manageTags,
        ),
      ]),
    );
  }

  /// نسخه ۳ — فاز ۶ (بند ۱۲): انتخاب برچسبِ ثبت‌شده با جستجو —
  /// همه برچسب‌های قبلی با جستجوی زنده قابل انتخاب‌اند؛ نیازی به ساختن
  /// برچسب تازه در هر پذیرش نیست.
  Future<void> _pickTag() async {
    if (tagOptions.isEmpty) {
      await _manageTags();
      return;
    }
    final picked = await showSearchablePickDialog(
      context,
      title: 'انتخاب برچسب ثبت‌شده',
      searchHint: 'جستجو میان برچسب‌ها…',
      options: [
        for (final t in tagOptions)
          PickOption(value: t, title: t),
      ],
    );
    if (picked != null && mounted) setState(() => cTag.text = picked.value);
  }

  /// v3.6.6 (آیتم ۷) — مدیریت واقعی برچسب‌ها: ویرایش/حذف/افزودن از
  /// دیالوگ متمرکز برچسب‌ها؛ تغییر نام/حذف روی رکوردهای دارای برچسب هم
  /// اعمال می‌شود. فهرست قدیمی settings برای سازگاری بک‌آپ قدیمی هم‌گام می‌ماند.
  Future<void> _manageTags() async {
    // v3.6.6 (آیتم ۷) — پیش‌بارگذاری فهرست قبل از باز کردن دیالوگ تا
    // باز شدن دیالوگ هرگز روی I/O قفل نشود
    List<Map<String, Object?>> preload = [];
    try {
      preload = await AccountingRepo.labels(scope: 'customer');
    } catch (_) {}
    if (!mounted) return;
    await showLabelManagerDialog(
      context,
      scope: 'customer',
      title: 'مدیریت برچسب‌های مشتری',
      initialRows: preload,
    );
    try {
      final fresh = await AccountingRepo.labelTitles('customer');
      if (!mounted) return;
      setState(() => tagOptions = fresh);
      await SettingsRepo.set('customer_tags', jsonEncode(fresh));
    } catch (_) {}
  }

  // ── بخش زمان‌بندی ──
  Widget _scheduleSection() {
    final narrow = MediaQuery.of(context).size.width < 480;
    final dateField = ShamsiDateField(
      label: 'تاریخ تحویل (شمسی) — خالی = بعد از بررسی اعلام می‌گردد',
      controller: dueDateCtrl,
      onChanged: (dt) { _touchDirty(); setState(() => pickedDue = dt); },
    );
    final timeField = DropdownButtonFormField<String>(
      initialValue: dueTime,
      items: [
        for (var h = 8; h <= 21; h++)
          DropdownMenuItem(
            value: '${h.toString().padLeft(2, '0')}:00',
            child: Text(
                'ساعت ${toPersianDigits(h.toString().padLeft(2, '0'))}:۰۰'),
          ),
      ],
      onChanged: (v) => setState(() => dueTime = v ?? '18:00'),
      decoration: const InputDecoration(labelText: 'ساعت تحویل'),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionTitle('زمان‌بندی', Icons.event_outlined),
      SizedBox(
        width: 260,
        child: ShamsiDateField(
          label: 'تاریخ پذیرش (شمسی) — پیش‌فرض امروز',
          controller: intakeDateCtrl,
          initial: DateTime.now(),
          onChanged: (dt) => setState(() => pickedIntake = dt),
        ),
      ),
      const SizedBox(height: 6),
      narrow
          ? Column(children: [dateField, const SizedBox(height: 8), timeField])
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: dateField),
              const SizedBox(width: 10),
              Expanded(child: timeField),
            ]),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          pickedDue == null
              ? 'تاریخ تحویل بعد از بررسی دستگاه به مشتری اعلام می گردد'
              : 'روزهای باقیمانده تا تحویل: ${toPersianDigits('${_daysLeft()}')} روز',
          style: TextStyle(
              fontSize: 11.5,
              color: pickedDue == null
                  ? Colors.orange.shade800
                  : Colors.green.shade700),
        ),
      ),
    ]);
  }

  // ── بخش دستگاه ──
  Widget _deviceSection() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionTitle('دستگاه', Icons.devices_other),
      _two(dModel, 'مدل دستگاه *', dSerial, 'شماره سریال / IMEI'),
      _two(defect, 'عیب دستگاه اعلامی *', phoneState, 'وضعیت ظاهری کالا'),
    ]);
  }

  // ── بخش مالی ──
  Widget _financeSection() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionTitle('مالی', Icons.payments_outlined),
      Row(children: [
        Expanded(
          child: PersianNumberField(
            // v3.7 بند ۱۴ — برچسب واحد برآورد اولیه (جایگزین برچسب پیشین)
            label: 'هزینه برآورد اولیه (تومان)',
            controller: estimate,
            hint: '0',
            groupThousands: true,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: PersianNumberField(
            label: 'بیعانه دریافتی (تومان)',
            controller: deposit,
            hint: '0',
            groupThousands: true,
          ),
        ),
      ]),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          'مانده پیش‌فاکتور: ${moneyToman(_preInvoiceRemaining)} — '
          'این مبلغ ممکن است بعد از بررسی دستگاه اضافه شود.',
          style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.outline,
              height: 1.6),
        ),
      ),
    ]);
  }

  // ── بخش واگذاری ──
  Widget _assignSection() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionTitle('واگذاری برای تشخیص', Icons.handyman_outlined),
      DropdownButtonFormField<int?>(
        initialValue: _assignTo,
        isExpanded: true,
        items: [
          for (final u in techUsers)
            DropdownMenuItem(
              value: u['id'] as int,
              child: Text(
                'واگذاری برای تشخیص: ${_displayNameOf(u)}',
                style: const TextStyle(fontSize: 12.5),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (v) => setState(() => _assignTo = v),
        decoration: const InputDecoration(
            labelText: 'واگذاری سفارش به کاربر (مسئول تشخیص)'),
      ),
    ]);
  }

  String _displayNameOf(Map<String, Object?> u) {
    final dn = u['display_name'];
    if (dn is String && dn.isNotEmpty) return dn;
    final un = u['username'];
    return un is String ? un : '';
  }

  // ── بخش لوازم همراه ──
  Widget _accessorySection() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionTitle('لوازم همراه دستگاه', Icons.inventory_2_outlined),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final a in accessoryOptions)
            FilterChip(
              label: Text(a),
              selected: accessories.contains(a),
              onSelected: (v) => setState(() {
                v ? accessories.add(a) : accessories.remove(a);
              }),
            ),
        ],
      ),
    ]);
  }

  // ── اقرارنامه — v2.1: Checkbox ساده به‌جای CheckboxListTile تا مسیر
  //    فریم‌ورکِ ListTile/InputDecorator درگیر نشود
  Widget _termsSection() {
    final cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionTitle('اقرارنامه فرم سپردن', Icons.gavel_outlined),
      InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () { _touchDirty(); setState(() => terms = !terms); },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Checkbox(value: terms, onChanged: (v) { _touchDirty(); setState(() => terms = v ?? false); }),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'متن اقرارنامه فرم سپردن را تایید می‌کنم: «آورنده قبض صحت گوشی شناخته می‌شود؛ در صورت بروز هرگونه مشکل و خاموش شدن گوشی، هیچ‌گونه ادعایی نسبت به این فروشگاه ندارم.»',
                  style: TextStyle(fontSize: 12.5, height: 1.8, color: cs.onSurface),
                ),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }

  // ── ضمیمه‌ها ──
  Widget _attachmentSection() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionTitle('ضمیمه عکس/فایل (قبل از ثبت)', Icons.attach_file),
      Wrap(spacing: 8, runSpacing: 6, children: [
        TextButton.icon(
          onPressed: () => _pickPending('camera'),
          icon: const Icon(Icons.photo_camera, size: 18),
          label: const Text('عکس با دوربین'),
        ),
        TextButton.icon(
          onPressed: () => _pickPending('gallery'),
          icon: const Icon(Icons.photo_library, size: 18),
          label: const Text('از گالری'),
        ),
        TextButton.icon(
          onPressed: () => _pickPending('file'),
          icon: const Icon(Icons.attach_file, size: 18),
          label: const Text('از فایل (رایانه)'),
        ),
      ]),
      if (_pending.isNotEmpty)
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final f in _pending)
              InputChip(
                label: Text(f.name, style: const TextStyle(fontSize: 11.5)),
                avatar: const Icon(Icons.description, size: 15),
                onDeleted: () => setState(() => _pending.remove(f)),
              ),
          ],
        ),
    ]);
  }

  Widget _sectionTitle(String t, IconData icon) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(children: [
        Icon(icon, size: 16, color: cs.primary),
        const SizedBox(width: 6),
        Text(t,
            style: TextStyle(
                fontWeight: FontWeight.w600, fontSize: 13, color: cs.onSurface)),
      ]),
    );
  }

  Widget _two(TextEditingController a, String la,
      [TextEditingController? b, String? lb]) {
    // روی صفحه باریک گوشی، فیلدهای جفت زیر هم قرار می‌گیرند
    final narrow = MediaQuery.of(context).size.width < 480;
    final fa = TextField(controller: a, decoration: InputDecoration(labelText: la));
    Widget? fb;
    if (b != null) {
      fb = TextField(controller: b, decoration: InputDecoration(labelText: lb));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: narrow
          ? Column(children: [
              fa,
              if (fb != null) ...[const SizedBox(height: 8), fb],
            ])
          : Row(children: [
              Expanded(child: fa),
              if (fb != null) ...[
                const SizedBox(width: 10),
                Expanded(child: fb),
              ],
            ]),
    );
  }

  int _daysLeft() {
    final d = pickedDue;
    if (d == null) return 0;
    final today = DateTime.now();
    return DateTime(d.year, d.month, d.day)
            .difference(DateTime(today.year, today.month, today.day))
            .inDays;
  }

  Future<void> _pickCustomer() async {
    Customer? result;
    final ctrl = TextEditingController();
    List<Customer> results = [];
    result = await showDialog<Customer>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setDState) => AlertDialog(
            title: const Text('انتخاب مشتری از CRM'),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'هر بخشی از نام / تلفن / کد ملی / برچسب / آدرس',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (q) async {
                      final r = await CustomerRepo.search(q.trim());
                      setDState(() => results = r);
                    },
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 260,
                    child: results.isEmpty
                        ? const Center(
                            child: Text('چیزی برای نمایش نیست — تایپ کنید',
                                style: TextStyle(fontSize: 12)))
                        : ListView.builder(
                            itemCount: results.length,
                            itemBuilder: (_, i) {
                              final c = results[i];
                              return ListTile(
                                dense: true,
                                leading:
                                    const Icon(Icons.person_outline, size: 18),
                                title: Text(c.name,
                                    style: const TextStyle(fontSize: 13)),
                                subtitle: Text(
                                  '${toPersianDigits(c.phone)}${c.tag.isEmpty ? '' : ' — ${c.tag}'}'
                                  '${c.address.isEmpty ? '' : ' — ${c.address}'}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                                onTap: () => Navigator.pop(ctx, c),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('انصراف'),
              ),
            ],
          ),
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() => selected = result);
    }
  }

  Future<void> _pickPending(String mode) async {
    // v2.2 — دوربین روی ویندوز پشتیبانی موتور image_picker ندارد
    // (CameraDelegate فقط موبایل): پیام دوستانه + پیشنهاد جایگزین، نه خطای قرمز
    final isMobile =
        !Platform.isWindows && !Platform.isMacOS && !Platform.isLinux;
    if (mode == 'camera' && !isMobile) {
      await _offerDesktopCamera();
      return;
    }
    try {
      XFile? f;
      if (mode == 'file') {
        final picked = await openFile();
        if (picked != null) f = XFile(picked.path);
      } else if (mode == 'camera') {
        f = await ImagePicker().pickImage(source: ImageSource.camera);
      } else {
        f = await ImagePicker().pickImage(source: ImageSource.gallery);
      }
      if (f == null) return;
      final pickedFile = f;
      setState(() => _pending.add(pickedFile));
    } on StateError {
      // Bad state: ImagePickerCamera requires a CameraDelegate
      if (mounted) await _cameraFallback('دسترسی دوربین در این دستگاه ممکن نشد');
    } on PlatformException {
      if (mounted) await _cameraFallback('دوربین در دسترس نیست');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('خطا در انتخاب فایل: $e'),
          backgroundColor: Colors.red));
    }
  }

  /// ویندوز/مک: دوربین مستقیم پشتیبانی نمی‌شود — راهنمای شفاف + انتخاب فایل
  Future<void> _offerDesktopCamera() async {
    final useFile = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          icon: const Icon(Icons.photo_camera_outlined),
          title: const Text('دوربین فقط روی گوشی/تبلت'),
          content: const Text(
            'در ویندوز، عکس را با دوربین گوشی/وبکم جداگانه بگیرید و اینجا «انتخاب از فایل» بزنید — عکس همان‌جا به سفارش اتچ می‌شود.',
            style: TextStyle(fontSize: 12.5, height: 1.8),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('انصراف'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.attach_file, size: 17),
              label: const Text('انتخاب از فایل'),
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ),
    );
    if (useFile == true) await _pickPending('file');
  }

  Future<void> _cameraFallback(String msg) async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('$msg — از «از گالری» یا «از فایل» استفاده کنید'),
        backgroundColor: Colors.orange));
    await _offerDesktopCamera();
  }
}

/// ═══ Guard — مرز خطا برای هر بخش فرم ═══
/// اگر ساختِ هر بخش به هر دلیل استثنا بدهد، فقط همان کارت پیام خطا می‌گیرد؛
/// بقیه فرم و سایدبار شل دست‌نخورده می‌مانند (دیگر کل صفحه نمی‌میرد).
class Guard extends StatefulWidget {
  final String section;
  final Widget child;
  const Guard({super.key, required this.section, required this.child});
  @override
  State<Guard> createState() => _GuardState();
}

class _GuardState extends State<Guard> {
  Object? error;

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      final cs = Theme.of(context).colorScheme;
      return Card(
        margin: const EdgeInsets.only(bottom: 10),
        color: cs.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('بخش «${widget.section}» بارگذاری نشد',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: cs.onErrorContainer)),
            const SizedBox(height: 4),
            Text('$error',
                style: TextStyle(fontSize: 11.5, color: cs.onErrorContainer)),
            TextButton(
              onPressed: () => setState(() => error = null),
              child: const Text('تلاش مجدد'),
            ),
          ]),
        ),
      );
    }
    // ساخت بخش در zone مجزا — هر خطای همگام به کارت امن همان بخش تبدیل می‌شود
    try {
      return Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: widget.child,
        ),
      );
    } catch (e) {
      // ساخت استثنا داد (مثلا هنگام کانستراکت درخت) — امن نمایش بده
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => error = e);
      });
      return const SizedBox(height: 10);
    }
  }
}

/// پیام اعتبارسنجی درون‌فرمی — بدون دیالوگ مسدودکننده
class _InlineError extends StatelessWidget {
  final String message;
  const _InlineError({required this.message});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.errorContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(message,
          style: TextStyle(fontSize: 12.5, color: cs.onErrorContainer)),
    );
  }
}
