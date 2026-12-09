/// مدل‌های داده برنامه — نگاشت مستقیم به جداول SQLite
library;

class Customer {
  int? id;
  String name;
  String fatherName;
  String nationalId;
  String phone;
  String address;
  String tag;
  // v3.6.5 — برچسب‌های چندگانه (متن جدا با «،» — ستون tags)
  String tags;
  String note;
  String createdAt;

  Customer({
    this.id,
    required this.name,
    this.fatherName = '',
    this.nationalId = '',
    this.phone = '',
    this.address = '',
    this.tag = '',
    this.tags = '',
    this.note = '',
    String? createdAt,
  }) : createdAt = createdAt ?? DateTime.now().toIso8601String();

  factory Customer.fromMap(Map<String, Object?> m) => Customer(
        id: m['id'] as int?,
        name: (m['name'] ?? '') as String,
        fatherName: (m['father_name'] ?? '') as String,
        nationalId: (m['national_id'] ?? '') as String,
        phone: (m['phone'] ?? '') as String,
        address: (m['address'] ?? '') as String,
        tag: (m['tag'] ?? '') as String,
        tags: (m['tags'] ?? '') as String,
        note: (m['note'] ?? '') as String,
        createdAt: (m['created_at'] ?? '') as String,
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'father_name': fatherName,
        'national_id': nationalId,
        'phone': phone,
        'address': address,
        'tag': tag,
        'tags': tags,
        'note': note,
        'created_at': createdAt,
      };
}

class Device {
  int? id;
  int customerId;
  String model;
  String category;
  String serial;
  String note;

  Device({
    this.id,
    required this.customerId,
    required this.model,
    this.category = 'موبایل',
    this.serial = '',
    this.note = '',
  });

  factory Device.fromMap(Map<String, Object?> m) => Device(
        id: m['id'] as int?,
        customerId: m['customer_id'] as int,
        model: (m['model'] ?? '') as String,
        category: (m['category'] ?? 'موبایل') as String,
        serial: (m['serial'] ?? '') as String,
        note: (m['note'] ?? '') as String,
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'customer_id': customerId,
        'model': model,
        'category': category,
        'serial': serial,
        'note': note,
      };
}

class Ticket {
  int? id;
  String code;
  int customerId;
  int deviceId;
  DateTime intakeDate;
  DateTime dueDate;
  String dueTime;
  String defect;
  String diagnosis;
  String phoneState;
  int estimateAmount;
  int depositAmount;
  String status;
  List<String> accessories;
  bool termsAccepted;
  String signaturePath;
  // v3.6.5 — نحوه اخذ امضای مشتری: '' خالی | image عکس | stylus قلم لمسی | fingerprint اثر انگشت
  String signatureKind;
  String createdAt;
  String updatedAt;

  // فاز ۲ — ثبت‌کننده و واگذاری سفارش (بند ۸)
  int? createdBy; // کاربر ثبت‌کننده
  int? assignedTo; // کاربر مسئول فعلی کار
  int? assignedBy; // کاربری که واگذار کرده
  String assignedAt; // زمان آخرین واگذاری

  // فاز ۴ — پترن قفل دستگاه (بند ۷) و تحویل بی‌تاریخ (بند ۱۰)
  String lockPattern; // مثل «1-5-9»
  bool dueUnknown; // تاریخ تحویل بعد از بررسی اعلام می‌شود
  // v3.7 بند ۱۳ — کد/رمز دستگاه‌هایی که پترن ندارند
  String devicePassword;
  // v3.7 بند ۱۱ — پترن گرافیکی (PNG به base64) ذخیره‌شده هنگام پذیرش
  String lockPatternPng;

  /// کش نام مشتری برای کارتابل لیستی — ذخیره در بانک نمی‌شود
  String? customerNameCache;

  Ticket({
    this.id,
    this.code = '',
    required this.customerId,
    required this.deviceId,
    required this.intakeDate,
    required this.dueDate,
    this.dueTime = '18:00',
    this.defect = '',
    this.diagnosis = '',
    this.phoneState = '',
    this.estimateAmount = 0,
    this.depositAmount = 0,
    this.status = 'intake',
    List<String>? accessories,
    this.termsAccepted = false,
    this.signaturePath = '',
    this.signatureKind = '',
    this.createdBy,
    this.assignedTo,
    this.assignedBy,
    this.assignedAt = '',
    this.lockPattern = '',
    this.devicePassword = '',
    this.lockPatternPng = '',
    this.dueUnknown = false,
    String? createdAt,
  })  : accessories = accessories ?? [],
        createdAt = createdAt ?? DateTime.now().toIso8601String(),
        updatedAt = DateTime.now().toIso8601String();

  factory Ticket.fromMap(Map<String, Object?> m) => Ticket(
        id: m['id'] as int?,
        code: (m['code'] ?? '') as String,
        customerId: m['customer_id'] as int,
        deviceId: m['device_id'] as int,
        intakeDate: DateTime.parse((m['intake_date'] ?? '') as String),
        dueDate: DateTime.parse((m['due_date'] ?? '') as String),
        dueTime: (m['due_time'] ?? '18:00') as String,
        defect: (m['defect'] ?? '') as String,
        diagnosis: (m['diagnosis'] ?? '') as String,
        phoneState: (m['phone_state'] ?? '') as String,
        estimateAmount: (m['estimate_amount'] ?? 0) as int,
        depositAmount: (m['deposit_amount'] ?? 0) as int,
        status: (m['status'] ?? 'intake') as String,
        accessories: _parseAccessories((m['accessories'] ?? '[]') as String),
        termsAccepted: ((m['terms_accepted'] ?? 0) as int) == 1,
        signaturePath: (m['signature_path'] ?? '') as String,
        signatureKind: (m['signature_kind'] ?? '') as String,
        createdBy: m['created_by'] as int?,
        assignedTo: m['assigned_to'] as int?,
        assignedBy: m['assigned_by'] as int?,
        assignedAt: (m['assigned_at'] ?? '') as String,
        lockPattern: (m['lock_pattern'] ?? '') as String,
        devicePassword: (m['device_password'] ?? '') as String,
        lockPatternPng: (m['lock_pattern_png'] ?? '') as String,
        dueUnknown: ((m['due_unknown'] ?? 0) as int) == 1,
        createdAt: (m['created_at'] ?? '') as String,
      );

  static List<String> _parseAccessories(String s) {
    try {
      final cleaned = s
          .replaceAll('[', '')
          .replaceAll(']', '')
          .replaceAll('"', '')
          .replaceAll('"', '');
      if (cleaned.trim().isEmpty) return [];
      return cleaned.split(',').where((e) => e.trim().isNotEmpty).toList();
    } catch (_) {
      return [];
    }
  }

  String get accessoriesJson =>
      '[${accessories.map((a) => '"$a"').join(',')}]';

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'code': code,
        'customer_id': customerId,
        'device_id': deviceId,
        'intake_date': intakeDate.toIso8601String(),
        'due_date': dueDate.toIso8601String(),
        'due_time': dueTime,
        'defect': defect,
        'diagnosis': diagnosis,
        'phone_state': phoneState,
        'estimate_amount': estimateAmount,
        'deposit_amount': depositAmount,
        'status': status,
        'accessories': accessoriesJson,
        'terms_accepted': termsAccepted ? 1 : 0,
        'signature_path': signaturePath,
        'signature_kind': signatureKind,
        if (createdBy != null) 'created_by': createdBy,
        if (assignedTo != null) 'assigned_to': assignedTo,
        if (assignedBy != null) 'assigned_by': assignedBy,
        'assigned_at': assignedAt,
        'lock_pattern': lockPattern,
        'device_password': devicePassword,
        'lock_pattern_png': lockPatternPng,
        'due_unknown': dueUnknown ? 1 : 0,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };
}

class TicketItem {
  int? id;
  int ticketId;
  String kind; // 'part' | 'service'
  String description;
  int qty;
  int price;
  int? partId;
  int warrantyMonths;
  // فاز ۵b (بند ۱۰.۶۹) — نوع قلم: '' (قدیمی: طبق kind) | 'piece' | 'service'
  // | 'discount' (قیمت منفی ذخیره می‌شود) | 'damage' (در جمع فاکتور حساب نمی‌شود)
  String type;
  int? userId; // v2.3 — کاربر ثبت‌کننده (جزئیات دفتر حساب / LOGFILE)
  String createdAt;

  TicketItem({
    this.id,
    required this.ticketId,
    this.kind = 'service',
    required this.description,
    this.qty = 1,
    this.price = 0,
    this.partId,
    this.warrantyMonths = 0,
    this.type = '',
    this.userId,
    String? createdAt,
  }) : createdAt = createdAt ?? DateTime.now().toIso8601String();

  factory TicketItem.fromMap(Map<String, Object?> m) => TicketItem(
        id: m['id'] as int?,
        ticketId: m['ticket_id'] as int,
        kind: (m['kind'] ?? 'service') as String,
        description: (m['description'] ?? '') as String,
        qty: (m['qty'] ?? 1) as int,
        price: (m['price'] ?? 0) as int,
        partId: m['part_id'] as int?,
        warrantyMonths: (m['warranty_months'] ?? 0) as int,
        type: (m['item_type'] ?? '') as String,
        userId: m['user_id'] as int?,
        createdAt: (m['created_at'] ?? '') as String,
      );

  /// آیا این قلم در جمع کل سفارش حساب می‌شود؟
  /// قلم «خسارت» فقط ثبت اطلاعاتی است و مبلغ آن روی فاکتور (ستون damage) می‌آید.
  bool get countsInTotal => type != 'damage';

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'ticket_id': ticketId,
        'kind': kind,
        'description': description,
        'qty': qty,
        'price': price,
        'part_id': partId,
        'warranty_months': warrantyMonths,
        'item_type': type,
        if (userId != null) 'user_id': userId,
        'created_at': createdAt,
      };
}

class Payment {
  int? id;
  int ticketId;
  int amount;
  String method; // cashbox | pos | bank (منبع واریز — v2.2)
  String kind; // deposit | final | settle
  int? userId; // فاز ۲ — کاربر وصول‌کننده (بند ۸: گزارش عملکرد)
  // v2.2 — مقصد دقیق واریز: کدام صندوق/کدام پوز/کدام بانک
  String destKind; // cashbox | pos | bank
  int? destId;
  String destName;
  String fishNo;
  String createdAt;

  Payment({
    this.id,
    required this.ticketId,
    required this.amount,
    this.method = 'cashbox',
    this.kind = 'deposit',
    this.userId,
    this.destKind = '',
    this.destId,
    this.destName = '',
    this.fishNo = '',
    String? createdAt,
  }) : createdAt = createdAt ?? DateTime.now().toIso8601String();

  factory Payment.fromMap(Map<String, Object?> m) => Payment(
        id: m['id'] as int?,
        ticketId: m['ticket_id'] as int,
        amount: m['amount'] as int,
        method: (m['method'] ?? 'cashbox') as String,
        kind: (m['kind'] ?? 'deposit') as String,
        userId: m['user_id'] as int?,
        destKind: (m['dest_kind'] ?? '') as String,
        destId: m['dest_id'] as int?,
        destName: (m['dest_name'] ?? '') as String,
        fishNo: (m['fish_no'] ?? '') as String,
        createdAt: (m['created_at'] ?? '') as String,
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'ticket_id': ticketId,
        'amount': amount,
        'method': method,
        'kind': kind,
        if (userId != null) 'user_id': userId,
        if (destKind.isNotEmpty) 'dest_kind': destKind,
        if (destId != null) 'dest_id': destId,
        if (destName.isNotEmpty) 'dest_name': destName,
        if (fishNo.isNotEmpty) 'fish_no': fishNo,
        'created_at': createdAt,
      };
}

class Reminder {
  int? id;
  int? ticketId;
  String type;
  DateTime remindAt;
  String message;
  String status; // pending | shown | cancelled
  String createdAt;

  Reminder({
    this.id,
    this.ticketId,
    this.type = 'delivery',
    required this.remindAt,
    this.message = '',
    this.status = 'pending',
    String? createdAt,
  }) : createdAt = createdAt ?? DateTime.now().toIso8601String();

  factory Reminder.fromMap(Map<String, Object?> m) => Reminder(
        id: m['id'] as int?,
        ticketId: m['ticket_id'] as int?,
        type: (m['type'] ?? 'delivery') as String,
        remindAt: DateTime.parse((m['remind_at'] ?? '') as String),
        message: (m['message'] ?? '') as String,
        status: (m['status'] ?? 'pending') as String,
        createdAt: (m['created_at'] ?? '') as String,
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'ticket_id': ticketId,
        'type': type,
        'remind_at': remindAt.toIso8601String(),
        'message': message,
        'status': status,
        'created_at': createdAt,
      };
}

/// فاز ۹ — بند ۲۵: تنظیم قلم‌به‌قلم گارانتی (کاهش/ابطال/افزایش مدت)
/// چون warranty_records برای هر سفارش یکتاست، هر تنظیم به‌صورت ردیف جداگانه
/// در warranty_adjusts ذخیره می‌شود؛ آخرین ردیف هر (ticket_id, item_id) حاکم است.
class WarrantyAdjust {
  int? id;
  int ticketId;
  int? itemId; // null = سطح سفارش (گارانتی warranty_records)
  DateTime oldEnd;
  DateTime newEnd;
  String action; // reduce | extend | void
  String reason;
  int? userId;
  String createdAt;

  WarrantyAdjust({
    this.id,
    required this.ticketId,
    this.itemId,
    required this.oldEnd,
    required this.newEnd,
    required this.action,
    this.reason = '',
    this.userId,
    String? createdAt,
  }) : createdAt = createdAt ?? DateTime.now().toIso8601String();

  factory WarrantyAdjust.fromMap(Map<String, Object?> m) => WarrantyAdjust(
        id: m['id'] as int?,
        ticketId: m['ticket_id'] as int,
        itemId: m['item_id'] as int?,
        oldEnd: DateTime.parse((m['old_end'] ?? '') as String),
        newEnd: DateTime.parse((m['new_end'] ?? '') as String),
        action: (m['action'] ?? 'reduce') as String,
        reason: (m['reason'] ?? '') as String,
        userId: m['user_id'] as int?,
        createdAt: (m['created_at'] ?? '') as String,
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'ticket_id': ticketId,
        'item_id': itemId,
        'old_end': oldEnd.toIso8601String(),
        'new_end': newEnd.toIso8601String(),
        'action': action,
        'reason': reason,
        'user_id': userId,
        'created_at': createdAt,
      };

  String get actionFa => switch (action) {
        'void' => 'ابطال گارانتی',
        'extend' => 'افزایش مدت',
        _ => 'کاهش مدت',
      };
}

/// وضعیت لایسنس و گزارش نصب (F-09 + N-03 + فعال‌سازی کد — فاز ۱ نقشه راه نسخه ۲)
class LicenseState {
  int installCount;
  String fingerprint;
  String firstRunAt;
  String consentedAt;
  String userEmail;
  String buyerName;
  String reportStatus; // pending | sent
  String? reportSentAt;
  String lastReportError;
  String hardwareReport;

  /// فعال‌سازی با کد (فاز ۱):
  String activationCode;
  String activationExpiry; // ISO تاریخ پایان اعتبار
  String activatedAt; // ISO لحظه فعال‌سازی
  String lastSeenDate; // ISO بیشینه تاریخ دیده‌شده — ضد عقب‌بردن تاریخ

  LicenseState({
    this.installCount = 1,
    this.fingerprint = '',
    this.firstRunAt = '',
    this.consentedAt = '',
    this.userEmail = '',
    this.buyerName = '',
    this.reportStatus = 'pending',
    this.reportSentAt,
    this.lastReportError = '',
    this.hardwareReport = '',
    this.activationCode = '',
    this.activationExpiry = '',
    this.activatedAt = '',
    this.lastSeenDate = '',
  });

  bool get reportSent => reportStatus == 'sent';
  bool get activated => activationCode.isNotEmpty && activationExpiry.isNotEmpty;

  factory LicenseState.fromMap(Map<String, Object?> m) => LicenseState(
        installCount: (m['install_count'] ?? 1) as int,
        fingerprint: (m['fingerprint'] ?? '') as String,
        firstRunAt: (m['first_run_at'] ?? '') as String,
        consentedAt: (m['consented_at'] ?? '') as String,
        userEmail: (m['user_email'] ?? '') as String,
        buyerName: (m['buyer_name'] ?? '') as String,
        reportStatus: (m['report_status'] ?? 'pending') as String,
        reportSentAt: m['report_sent_at'] as String?,
        lastReportError: (m['last_report_error'] ?? '') as String,
        hardwareReport: (m['hardware_report'] ?? '') as String,
        activationCode: (m['activation_code'] ?? '') as String,
        activationExpiry: (m['activation_expiry'] ?? '') as String,
        activatedAt: (m['activated_at'] ?? '') as String,
        lastSeenDate: (m['last_seen_date'] ?? '') as String,
      );
}
