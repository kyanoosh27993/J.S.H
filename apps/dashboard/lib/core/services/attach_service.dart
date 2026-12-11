/// اتچ عکس سلامت کالا + دوربین گوشی روی وای‌فای — فاز ۸ (بند ۷ جدید)
/// - انتخاب تصویر از فایل/گالری با file_selector (ویندوز + اندروید)
/// - سرور HTTP محلی (بدون وابستگی بیرونی) روی وای‌فای: کاربر با گوشی به
///   آدرس نمایش‌داده‌شده می‌رود، عکس می‌گیرد/انتخاب می‌کند و ارسال می‌شود؛
///   عکس به سفارش جاری اتچ می‌شود. همه‌چیز آفلاین روی شبکه داخلی.
/// فاز ۶ب:
/// - بند ۱۰: اتچ عکس با دوربین/گالری گوشی (image_picker) + بازکردن فایل
///   با نمایشگر سیستم (برای چاپ/نمایش روی رایانه)
/// - بند ۴: ارسال عکس روی وای‌فای فقط با کد فعال‌سازی معتبر رایانه
///   (هدر X-JSH-License) پذیرفته می‌شود — LicenseGateService
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../db/db.dart';
import 'activation_service.dart';
import 'device_service.dart';
import 'license_gate_service.dart';
import 'supervisor_service.dart' show AuditRepo;

class AttachService {
  /// فهرست عکس‌های سفارش
  static Future<List<Map<String, Object?>>> list(int ticketId) async {
    final db = await Db.instance();
    return db.query('attachments',
        where: 'ticket_id = ?', whereArgs: [ticketId], orderBy: 'id DESC');
  }

  /// افزودن از فایل — کپی در پوشه برنامه + ثبت در بانک
  static Future<String?> attachFromFile(int ticketId,
      {String note = ''}) async {
    const typeGroup = XTypeGroup(
      label: 'تصویر',
      extensions: ['png', 'jpg', 'jpeg'],
    );
    final file = await openFile(acceptedTypeGroups: [typeGroup]);
    if (file == null) return null;
    final (err, _) = await _storeAndRecord(ticketId, await file.readAsBytes(),
        p.extension(file.path).toLowerCase(), note);
    return err;
  }

  /// بند ۱۰/۱۹ — گرفتن عکس با دوربین گوشی یا انتخاب از گالری (image_picker).
  /// روی رایانه UnsupportedError می‌دهد (فراخوان پیام «فقط موبایل» می‌دهد).
  /// خروجی: مسیر فایل ذخیره‌شده؛ null یعنی کاربر انصراف داد؛
  /// خطای اعتبارسنجی تصویر با Exception بالا می‌آید.
  static Future<String?> attachFromCamera(int ticketId,
      {bool fromGallery = false}) async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      throw UnsupportedError('دوربین/گالری فقط روی موبایل');
    }
    final picked = await ImagePicker().pickImage(
      source: fromGallery ? ImageSource.gallery : ImageSource.camera,
      imageQuality: 80,
    );
    if (picked == null) return null; // کاربر انصراف داد
    final (err, path) = await _storeAndRecord(
        ticketId,
        await picked.readAsBytes(),
        p.extension(picked.path).toLowerCase(),
        fromGallery ? 'از گالری' : 'از دوربین');
    if (err != null) throw Exception(err);
    return path;
  }

  /// v0.15.1 — اسکن سند با اسکنر ویندوز (WIA): دیالوگ دستگاه ویندوز باز
  /// می‌شود، تصویر JPEG گرفته و به سفارش اتچ می‌شود.
  /// خروجی: متن خطا یا null؛ null یعنی موفقیت یا انصراف کاربر.
  static Future<String?> attachFromScanner(int ticketId,
      {String note = 'اسکن سند با اسکنر'}) async {
    final (err, path) = await DeviceService.scanDocument();
    if (err != null) throw Exception(err);
    if (path.isEmpty) return null; // کاربر انصراف داد
    final bytes = await File(path).readAsBytes();
    final (storeErr, _) = await _storeAndRecord(ticketId, bytes, '.jpg', note);
    try {
      await File(path).delete();
    } catch (_) {}
    return storeErr;
  }

  /// v0.15.1 — اتچ فایل گرفته‌شده از دوربین رایانه (camera_windows)
  /// مسیر فایل موقت از DesktopCameraCapturePage می‌آید.
  static Future<String?> attachFromCapturedFile(int ticketId, String tempPath,
      {String note = 'عکس با دوربین رایانه'}) async {
    final bytes = await File(tempPath).readAsBytes();
    final (err, _) = await _storeAndRecord(
        ticketId, bytes, p.extension(tempPath).toLowerCase(), note);
    try {
      await File(tempPath).delete();
    } catch (_) {}
    return err;
  }

  /// بازکردن فایل با نمایشگر سیستم — برای دیدن/چاپ رسید و عکس‌ها روی رایانه.
  /// روی گوشی در دسترس نیست (فراخوان پیام مناسب می‌دهد).
  /// بند ۱۰.۶۳ — ویرایش توضیح یک عکس اتچ‌شده
  static Future<void> updateNote(int attachId, String note) async {
    final db = await Db.instance();
    await db.update('attachments', {'note': note},
        where: 'id = ?', whereArgs: [attachId]);
    await AuditRepo.log('attach_note', 'توضیح اتچ #$attachId ویرایش شد');
  }

  static Future<void> openSystem(String filePath) async {
    if (Platform.isWindows) {
      // explorer.exe ساده‌تر و امن‌تر از cmd /c start است (نیازی به shell نیست)
      await Process.run('explorer.exe', [filePath], runInShell: false);
    } else if (Platform.isMacOS) {
      await Process.run('open', [filePath]);
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', [filePath]);
    } else {
      throw UnsupportedError('چاپ/بازکردن سیستم روی گوشی در دسترس نیست');
    }
  }

  static Future<String> _dir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = p.join(docs.path, 'attachments', '$ticketFolderBase');
    return dir;
  }

  static String ticketFolderBase = '';

  /// ذخیره بایت‌ها + رکورد بانک —
  /// خروجی: (متن خطا یا null، مسیر فایل ذخیره‌شده یا null در خطا)
  static Future<(String?, String?)> _storeAndRecord(
      int ticketId, List<int> bytes, String ext, String note) async {
    final fixedExt = (ext == '.jpg' || ext == '.jpeg') ? '.jpg' : '.png';
    // اعتبارسنجی PNG/JPEG — تصویر خراب هرگز ذخیره نمی‌شود
    if (bytes.length < 8) return ('فایل تصویر معتبر نیست', null);
    final isPng = bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    final isJpeg = bytes[0] == 0xFF && bytes[1] == 0xD8;
    if (!isPng && !isJpeg) {
      return ('فقط تصویر PNG یا JPEG پذیرفته می‌شود', null);
    }
    ticketFolderBase = '$ticketId';
    final dir = await _dir();
    await Directory(dir).create(recursive: true);
    final name = '${DateTime.now().millisecondsSinceEpoch}$fixedExt';
    final target = p.join(dir, name);
    await File(target).writeAsBytes(bytes);
    final db = await Db.instance();
    await db.insert('attachments', {
      'ticket_id': ticketId,
      'path': target,
      'kind': 'photo',
      'note': note,
      'created_at': DateTime.now().toIso8601String(),
    });
    await AuditRepo.log(
        'attach_add', 'عکس سلامت کالا به سفارش #$ticketId اتچ شد');
    return (null, target);
  }

  /// v0.12.8 — اتچ از بایت‌های آماده (ضمیمه پیش از ثبت پذیرش).
  /// تصویر (png/jpg) با اعتبارسنجی ذخیره می‌شود؛ سایر پسوندها به‌عنوان
  /// «فایل» ذخیره می‌شوند. خروجی: متن خطا یا null.
  static Future<String?> attachBytes(int ticketId, List<int> bytes, String ext,
      {String note = 'مستندات پذیرش'}) async {
    final fixed = ext.isEmpty ? '.jpg' : ext.toLowerCase();
    final isImage = fixed == '.jpg' || fixed == '.jpeg' || fixed == '.png';
    if (isImage) {
      final (err, _) = await _storeAndRecord(ticketId, bytes, fixed, note);
      return err;
    }
    ticketFolderBase = '$ticketId';
    final dir = await _dir();
    await Directory(dir).create(recursive: true);
    final name = '${DateTime.now().millisecondsSinceEpoch}$fixed';
    final target = p.join(dir, name);
    await File(target).writeAsBytes(bytes);
    final db = await Db.instance();
    await db.insert('attachments', {
      'ticket_id': ticketId,
      'path': target,
      'kind': 'file',
      'note': note,
      'created_at': DateTime.now().toIso8601String(),
    });
    await AuditRepo.log(
        'attach_add', 'فایل $fixed به سفارش #$ticketId اتچ شد (ضمیمه پذیرش)');
    return null;
  }

  /// حذف اتچ — بند ۱۷ (مدیریت کامل از داخل برنامه)
  static Future<void> delete(int attachId) async {
    final db = await Db.instance();
    final rows = await db.query('attachments',
        where: 'id = ?', whereArgs: [attachId], limit: 1);
    if (rows.isNotEmpty) {
      try {
        final f = File((rows.first['path'] ?? '') as String);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    await db.delete('attachments', where: 'id = ?', whereArgs: [attachId]);
    await AuditRepo.log('attach_delete', 'حذف عکس #$attachId');
  }
}

/// سرور دریافت عکس از گوشی روی وای‌فای — بند ۷ جدید
/// کاربر گوشی را به همان وای‌فای وصل می‌کند؛ آدرس مثل http://192.168.1.5:8899
/// در مرورگر گوشی باز می‌شود؛ فرم ارسال عکس → ذخیره در سفارش جاری.
class WifiPhotoServer {
  HttpServer? _server;
  int ticketId = 0;
  int received = 0;
  String? lastError;

  // ═══ PKG-P4 (3.8.1) — فاز ۴ پرامپت ممیزی: محدودیت‌های دریافت فایل ═══
  /// سقف اندازه کل بدنه multipart (نه فقط تصویر استخراج‌شده)
  static const int maxUploadBytes = 10 * 1024 * 1024; // ۱۰ MiB
  /// کمینه حجم تصویر معتبر — فایل خالی/خراب هرگز ذخیره نمی‌شود
  static const int minImageBytes = 100;

  /// مهلت دریافت کل بدنه
  static const Duration uploadTimeout = Duration(seconds: 30);

  /// سقف درخواست‌های هم‌زمان
  static const int maxConcurrentUploads = 3;

  /// عمر توکن نشست (کوتاه‌عمر) — پس از آن صفحه باید دوباره باز شود
  static const Duration sessionTtl = Duration(minutes: 30);

  String _token = '';
  DateTime _startedAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _active = 0;
  final math.Random _rand = math.Random.secure();

  String _newToken() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';
    return List.generate(32, (_) => chars[_rand.nextInt(chars.length)]).join();
  }

  bool get _sessionValid =>
      _token.isNotEmpty &&
      DateTime.now().difference(_startedAt).inMinutes < sessionTtl.inMinutes;

  /// توکن جاری برای نمایش/تست — صفحه HTML با هر بار GET تازه می‌شود
  String get currentToken => _token;

  bool get running => _server != null;

  Future<String> start(int forTicketId) async {
    ticketId = forTicketId;
    final ip = await _localIp();
    _token = _newToken();
    _startedAt = DateTime.now();
    _server = await bindResilient();
    _server!.listen(_handle);
    await AuditRepo.log(
        'wifi_server', 'سرور دریافت عکس گوشی برای سفارش #$forTicketId روشن شد');
    return 'http://$ip:8899';
  }

  /// R10/DB-010 — bind مقاوم پورت ۸۸۹۹:
  ///  - shared:true → SO_REUSEADDR/REUSEPORT: پس از کرش/بستن اجباری
  ///    (TIME_WAIT ویندوز) پورت فورا قابل استفاده مجدد است
  ///  - سه تلاش با فاصله — نوسان لحظه‌ای شبکه/فایروال سرور را نمی‌کُشد
  ///  - پیام خطای روشن فارسی — کاربر می‌فهمد چه شده، نه استثنای خام
  /// پارامتر port فقط برای گارد تست (تزریق پورت آزاد موقت) است.
  static Future<HttpServer> bindResilient({int port = 8899}) async {
    Object? lastErr;
    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        return await HttpServer.bind(InternetAddress.anyIPv4, port,
            shared: true);
      } catch (e) {
        lastErr = e;
        if (attempt < 3) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }
      }
    }
    throw StateError(
        'پورت $port (سرور دریافت عکس گوشی) آزاد نشد — برنامه دیگری روی این پورت است یا فایروال اجازه نمی‌دهد: $lastErr');
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _token = ''; // توکن نشست با خاموشی سرور می‌میرد — غیرقابل استفاده مجدد
    _active = 0;
  }

  Future<String> _localIp() async {
    final interfaces = await NetworkInterface.list();
    for (final i in interfaces) {
      for (final a in i.addresses) {
        if (!a.isLoopback && a.type == InternetAddressType.IPv4) {
          return a.address;
        }
      }
    }
    return '127.0.0.1';
  }

  Future<void> _handle(HttpRequest req) async {
    // PKG-P4 — سقف درخواست‌های هم‌زمان؛ ماژول‌های اضافه با ۴29 رد می‌شوند
    if (req.method == 'POST' && req.uri.path == '/upload') {
      if (_active >= maxConcurrentUploads) {
        try {
          await req.drain<void>();
          req.response.statusCode = 429;
          req.response.headers.contentType = ContentType.html;
          req.response.write('<meta charset="utf-8"><body dir="rtl">'
              '<h2>سرور مشغول است — چند لحظه بعد دوباره تلاش کنید</h2>'
              '<a href="/">بازگشت</a></body>');
          await req.response.close();
        } catch (_) {}
        return;
      }
    }
    _active++;
    try {
      if (req.method == 'GET') {
        req.response.headers.contentType = ContentType.html;
        // R6-SEC-003 — فرم کامل فقط وقتی نشت جفت‌سازی فعال است؛ بیرون از
        // نشت، سطح حمله (فرم + توکن تازه) باز نمی‌شود
        if (!_sessionValid) {
          req.response.write('<meta charset="utf-8">'
              '<body style="font-family:sans-serif" dir="rtl">'
              '<h2>اتصال فعال نیست</h2><p>از داخل برنامه رایانه «اتصال گوشی» را روشن کنید '
              'و با QR صفحه را باز کنید.</p></body>');
          await req.response.close();
          return;
        }
        req.response.write(_page());
        await req.response.close();
        return;
      }
      if (req.method == 'POST' && req.uri.path == '/upload') {
        await _handleUpload(req);
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    } catch (e) {
      // PKG-P4 — خطای سراسری هرگز بی‌صدا نیست: در پاسخ و lastError منعکس
      lastError = '$e';
      try {
        req.response.statusCode = 500;
        req.response.headers.contentType = ContentType.html;
        req.response.write('<meta charset="utf-8"><body dir="rtl">'
            '<h2>خطای داخلی سرور</h2><p>$e</p><a href="/">بازگشت</a></body>');
        await req.response.close();
      } catch (_) {}
    } finally {
      _active--;
    }
  }

  /// PKG-P4 — دریافت محدودشده بدنه: سقف حجم (اعتماد به Content-Length
  /// ممنوع — شمارش واقعی حین Stream)، سقف زمان، فایل خالی ممنوع
  Future<List<int>> _readLimitedBody(HttpRequest req) async {
    final declaredLength = req.contentLength;
    if (declaredLength > maxUploadBytes) {
      throw const _UploadReject(
          413, 'حجم درخواست بیش از حد مجاز است (سقف ۱۰ مگابایت)');
    }
    final bytes = <int>[];
    try {
      await for (final chunk in req.timeout(uploadTimeout, onTimeout: (sink) {
        sink.addError(
            const _UploadReject(408, 'مهلت دریافت فایل به پایان رسید'));
        sink.close();
      })) {
        if (bytes.length + chunk.length > maxUploadBytes) {
          throw const _UploadReject(413,
              'حجم فایل بیش از حد مجاز است (سقف ۱۰ مگابایت) — دریافت نیمه‌کاره قطع شد');
        }
        bytes.addAll(chunk);
      }
    } on TimeoutException {
      throw const _UploadReject(408, 'مهلت دریافت فایل به پایان رسید');
    }
    if (bytes.isEmpty) {
      throw const _UploadReject(400, 'فایل ارسالی خالی است');
    }
    return bytes;
  }

  Future<void> _reject(HttpRequest req, int status, String title, String body,
      {bool drainFirst = false}) async {
    try {
      if (drainFirst) {
        try {
          await req.drain<void>().timeout(const Duration(seconds: 5));
        } catch (_) {}
      }
      req.response.statusCode = status;
      req.response.headers.contentType = ContentType.html;
      req.response.write('<meta charset="utf-8">'
          '<body style="font-family:sans-serif" dir="rtl">'
          '<h2>$title</h2><p>$body</p><a href="/">بازگشت</a></body>');
      await req.response.close();
    } catch (_) {}
  }

  Future<void> _handleUpload(HttpRequest req) async {
    // بند ۴ — دروازه اعتبارسنجی: هر ارسال عکس فقط با کد فعال‌سازی
    // معتبر رایانه پذیرفته می‌شود (کد در هدر X-JSH-License می‌آید)
    final lic = req.headers.value('x-jsh-license');
    // R6-SEC-003 (4.0.2) — کد فعال‌سازی باید مال «همین رایانه» باشد؛
    // قبلاً بدون deviceId، کد معتبرِ دستگاه دیگر هم پذیرفته می‌شد.
    // fail-soft: اگر انگشت‌نگاری رایانه در دسترس نبود (محیط تست/سرویس
    // ناقص) با رفتار قبلی (probe) ادامه می‌دهیم تا امکان‌پذیری نشکند
    String? realDeviceId;
    try {
      realDeviceId = await ActivationService.deviceId();
    } catch (_) {}
    final licenseOk = await LicenseGateService.validate(lic, deviceId: realDeviceId);
    if (!licenseOk) {
      final missing = lic == null || lic.trim().isEmpty;
      await AuditRepo.log(
          'wifi_license_reject',
          missing
              ? 'ارسال عکس بدون کد فعال‌سازی رایانه — سفارش #$ticketId'
              : 'ارسال عکس با کد فعال‌سازی نامعتبر/منقضی — سفارش #$ticketId');
      await _reject(
          req,
          403,
          'ارسال عکس رد شد ✋',
          missing
              ? 'کد فعال‌سازی رایانه وارد نشده است'
              : 'کد فعال‌سازی رایانه نامعتبر، منقضی یا غیرفعال است. '
                  'کد را در فیلد بالای صفحه وارد کنید؛ اگر اعتبار برنامه تمام شده، در برنامه رایانه تمدید کنید.',
          drainFirst: true);
      return;
    }
    // PKG-P4 — توکن نشست یک‌بارمصرف: هر POST باید توکن جاری را با هدر
    // X-JSH-Token بفرستد؛ توکن تصادفی و کوتاه‌عمر است و پس از هر ارسال
    // موفق چرخانده می‌شود (غیرقابل استفاده مجدد)
    final tok = req.headers.value('x-jsh-token');
    if (!_sessionValid || tok != _token) {
      await AuditRepo.log('wifi_token_reject',
          'ارسال عکس با توکن نشست غایب/منقضی/مصرف‌شده — سفارش #$ticketId');
      await _reject(req, 403, 'نشست ارسال معتبر نیست',
          'صفحه را دوباره باز کنید (بازگشت) و مجدد تلاش کنید؛ توکن هر ارسال فقط یک‌بار معتبر است.',
          drainFirst: true);
      return;
    }
    List<int> bytes;
    try {
      bytes = await _readLimitedBody(req);
    } on _UploadReject catch (r) {
      lastError = r.message;
      if (r.status == 413) {
        await AuditRepo.log(
            'wifi_upload_reject', 'رد ارسال بزرگ‌تر از سقف — سفارش #$ticketId');
      }
      await _reject(req, r.status, 'ارسال عکس انجام نشد', r.message,
          drainFirst: r.status != 408);
      return;
    }
    // بدنه multipart — استخراج فقط بایت‌های واقعی فایل بین دو مرز.
    // بدنه با مرز باز معتبر ولی «بدون مرز پایانی» = ارسال ناتمام → رد صریح
    // (فایل ناقص هرگز در بانک ثبت نمی‌شود). فقط وقتی مرز اصلاً یافت نشد،
    // جست‌وجوی امضای باینری جایگزین می‌شود (کلاینت‌های غیراستاندارد).
    final boundary = _boundaryOf(req.headers.value('content-type'));
    final (part, truncated) = _extractPart(bytes, boundary);
    if (truncated) {
      lastError = 'بدنه multipart ناقص است';
      await _reject(req, 400, 'ارسال عکس انجام نشد',
          'دریافت ارسال ناتمام بود — لطفا دوباره تلاش کنید.');
      return;
    }
    final img = part ?? _extractImageSignature(bytes);
    if (img == null) {
      lastError = 'تصویری در ارسال پیدا نشد';
      await _reject(req, 400, 'ارسال عکس انجام نشد',
          'تصویری در درخواست پیدا نشد یا بدنه multipart ناقص بود.');
      return;
    }
    // PKG-P4 — اعتبارسنجی واقعی نوع فایل بر اساس امضای باینری؛
    // پسوند از امضای واقعی تعیین می‌شود نه ادعای ارسال‌کننده
    final imgType = _imageTypeOf(img);
    if (imgType == null || img.length < minImageBytes) {
      lastError = 'فقط تصویر معتبر PNG یا JPEG پذیرفته می‌شود';
      await AuditRepo.log('wifi_upload_reject',
          'رد فایل غیرتصویری با پسوند جعلی — سفارش #$ticketId');
      await _reject(req, 400, 'ارسال عکس انجام نشد',
          'فقط تصویر معتبر PNG یا JPEG پذیرفته می‌شود.');
      return;
    }
    final (err, _) = await AttachService._storeAndRecord(
        ticketId, img, imgType == 'png' ? '.png' : '.jpg', 'از گوشی (وای‌فای)');
    if (err != null) {
      lastError = err;
      await _reject(req, 400, 'ارسال عکس انجام نشد', err);
      return;
    }
    received++;
    // مصرف توکن — برای ارسال بعدی باید صفحه دوباره باز شود (توکن تازه)
    _token = _newToken();
    req.response.statusCode = 200;
    req.response.headers.contentType = ContentType.html;
    req.response
        .write('<meta charset="utf-8"><body style="font-family:sans-serif">'
            '<h2>عکس دریافت و اتچ شد ✔</h2>'
            '<a href="/">بازگشت و ارسال عکس بعدی</a></body>');
    await req.response.close();
  }

  /// استخراج مرز multipart از هدر Content-Type
  static String? _boundaryOf(String? contentType) {
    if (contentType == null) return null;
    final m = RegExp(r'boundary="?([^";,]+)"?', caseSensitive: false)
        .firstMatch(contentType);
    return m?.group(1);
  }

  /// PKG-P4 — استخراج دقیق بایت‌های فایل از بدنه multipart:
  /// فقط بایت‌های بین پایان هدرِ بخش و مرز پایانی برمی‌گردد — نه تا انتهای
  /// درخواست (باگ قبلی مسیر PNG: بایت‌های مرز به انتهای فایل اضافه می‌شد).
  /// خروجی: (بایت‌های بخش یا null، truncated=true یعنی ارسال ناتمام)
  /// truncated فقط وقتی است که مرز باز و هدر بخش پیدا شده ولی مرز پایانی نیست.
  static (List<int>?, bool) _extractPart(List<int> body, String? boundary) {
    if (boundary != null && boundary.isNotEmpty) {
      final delim = utf8.encode('--$boundary');
      final start = _indexOf(body, delim, 0);
      if (start >= 0) {
        // پایان هدرهای بخش = اولین CRLFCRLF بعد از delim
        final hdrEnd = _indexOf(body, const [0x0D, 0x0A, 0x0D, 0x0A], start);
        if (hdrEnd > start) {
          final dataStart = hdrEnd + 4;
          // مرز پایانی = CRLF + delim
          final endMark = utf8.encode('\r\n--$boundary');
          final dataEnd = _indexOf(body, endMark, dataStart);
          if (dataEnd > dataStart) {
            return (body.sublist(dataStart, dataEnd), false);
          }
          // بدنه ناقص — بدون مرز پایانی رد می‌شود (فایل ناقص ذخیره نمی‌شود)
          return (null, true);
        }
      }
    }
    return (null, false);
  }

  /// جایگزین امن با امضای باینری — فقط بایت‌های سند واقعی
  static List<int>? _extractImageSignature(List<int> b) {
    // JPEG: FF D8 ... FF D9
    for (var i = 0; i < b.length - 1; i++) {
      if (b[i] == 0xFF && b[i + 1] == 0xD8) {
        for (var j = b.length - 2; j > i + 100; j--) {
          if (b[j] == 0xFF && b[j + 1] == 0xD9) return b.sublist(i, j + 2);
        }
        return null;
      }
    }
    // PNG: 89 50 4E 47 ... IEND
    for (var i = 0; i < b.length - 4; i++) {
      if (b[i] == 0x89 &&
          b[i + 1] == 0x50 &&
          b[i + 2] == 0x4E &&
          b[i + 3] == 0x47) {
        const iend = [0x49, 0x45, 0x4E, 0x44];
        final end = _indexOf(b, iend, i + 8);
        if (end > i) return b.sublist(i, end + 8); // IEND + CRC چهار بایتی
        return null; // PNG ناقص — ذخیره نمی‌شود
      }
    }
    return null;
  }

  static int _indexOf(List<int> hay, List<int> needle, int from) {
    if (needle.isEmpty || hay.length < needle.length) return -1;
    for (var i = from; i <= hay.length - needle.length; i++) {
      var ok = true;
      for (var j = 0; j < needle.length; j++) {
        if (hay[i + j] != needle[j]) {
          ok = false;
          break;
        }
      }
      if (ok) return i;
    }
    return -1;
  }

  /// نوع واقعی تصویر بر اساس امضای باینری — png | jpg | null
  static String? _imageTypeOf(List<int> b) {
    if (b.length >= 8 &&
        b[0] == 0x89 &&
        b[1] == 0x50 &&
        b[2] == 0x4E &&
        b[3] == 0x47) {
      return 'png';
    }
    if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
      return 'jpg';
    }
    return null;
  }

  /// صفحه HTML گوشی — بند ۴: کد فعال‌سازی رایانه در فیلد متن (ذخیره در
  /// localStorage با کلید jsh_license) و ارسال با fetch و هدر X-JSH-License؛
  /// PKG-P4: توکن نشست یک‌بارمصرف در صفحه رندر می‌شود و با هدر X-JSH-Token
  /// می‌آید — هیچ اطلاعات حساسی در HTML/JS ذخیره نمی‌شود.
  String _page() {
    final tok = _token;
    return '''<!doctype html><html dir="rtl" lang="fa"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>ارسال عکس سلامت کالا — J.S.H</title>
<style>body{font-family:Vazirmatn,Tahoma,sans-serif;background:#f4f6fb;padding:24px;text-align:center}
.c{max-width:420px;margin:0 auto;background:#fff;border-radius:16px;padding:24px;box-shadow:0 4px 18px #0001}
input[type=file]{width:100%;margin:12px 0}
#lic{width:100%;box-sizing:border-box;margin:8px 0;padding:10px;border:1px solid #cbd5e1;border-radius:10px;font-size:15px;text-align:center}
button{width:100%;padding:12px;border:0;border-radius:10px;background:#2563eb;color:#fff;font-size:16px}
h2{color:#1e293b}.lbl{color:#334155;font-size:14px;font-weight:bold}
#result a{display:inline-block;margin-top:8px;padding:10px 16px;background:#e2e8f0;border-radius:10px;color:#1e293b;text-decoration:none}</style>
</head><body><div class="c">
<h2>ارسال عکس سلامت کالا</h2>
<p>سفارش: ${'$ticketId'} — عکس را بگیرید یا از گالری انتخاب کنید.</p>
<div class="lbl">کد فعال‌سازی برنامه رایانه را وارد کنید</div>
<input type="text" id="lic" placeholder="JSH-XXXXXX-XXXXXX-..." autocomplete="off">
<input type="file" id="photo" name="photo" accept="image/*">
<p style="color:#555;font-size:13px">از گالری انتخاب کنید یا با دوربین عکس بگیرید — هر دو ممکن است.</p>
<button type="button" onclick="send()">ارسال عکس</button>
<div id="result"></div>
<script>
(function(){
  var lic = document.getElementById('lic');
  lic.value = localStorage.getItem('jsh_license') || '';
  lic.addEventListener('input', function(){
    localStorage.setItem('jsh_license', lic.value.trim());
  });
})();
async function send(){
  var f = document.getElementById('photo');
  var out = document.getElementById('result');
  if(!f.files.length){
    out.innerHTML = '<p style="color:#b91c1c">ابتدا عکس را انتخاب کنید</p>';
    return;
  }
  var fd = new FormData();
  fd.append('photo', f.files[0]);
  var lic = localStorage.getItem('jsh_license') || '';
  try{
    var r = await fetch('/upload', {method:'POST', headers:{'X-JSH-License': lic, 'X-JSH-Token': '$tok'}, body: fd});
    out.innerHTML = await r.text();
  }catch(e){
    out.innerHTML = '<p style="color:#b91c1c">خطا در ارسال عکس — دوباره تلاش کنید</p>';
  }
}
</script>
<p style="color:#64748b;font-size:13px">عکس مستقیم روی رایانه فروشگاه ذخیره می‌شود — بدون اینترنت، فقط وای‌فای داخلی.</p>
</div></body></html>''';
  }
}

/// ابزار داخلی
class Uint8ListSafe {
  final List<int> bytes;
  const Uint8ListSafe._(this.bytes);
  static Uint8ListSafe from(List<int> b) => Uint8ListSafe._(b);
}

/// PKG-P4 — ردِ دریافت با کد HTTP مشخص
class _UploadReject implements Exception {
  final int status;
  final String message;
  const _UploadReject(this.status, this.message);
  @override
  String toString() => message;
}
