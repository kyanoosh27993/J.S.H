/// سرویس اتصال موبایل (v0.12.4) — سرور HTTP لوکال روی پورت 3000 در برنامه ویندوز
/// ---------------------------------------------------------------------------
/// روند جدید فعال‌سازی اندروید:
/// ۱) برنامه ویندوز فعال و اجرا می‌شود؛ این سرور روی پورت 3000 بالا می‌آید.
/// ۲) گوشی در همان شبکه Wi-Fi آدرس (مثلاً http://192.168.1.5:3000) و کد جفت‌سازی
///    ۶ رقمی نمایش‌داده‌شده در صفحه «اتصال موبایل» را وارد می‌کند و توکن می‌گیرد.
/// ۳) از این پس ورود گوشی فقط با اتصال به همان شبکه و تأیید توکن انجام می‌شود —
///    اعتبار لایسنس ویندوز مرجع است (بند ۴ حفظ می‌شود).
/// ۴) دوربین گوشی به‌صورت آنلاین برای اسکن بارکد/QR و عکس‌برداری و ارسال اسناد
///    به‌عنوان اتچ سفارش استفاده می‌شود.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'dart:convert' show utf8;

import '../db/db.dart';
import 'package:cryptography/cryptography.dart';
import 'file_guard.dart';
import 'secure_link.dart';
import '../models.dart';
import '../repos.dart';
import 'package:sqflite_common/sqlite_api.dart';
import '../repos_accounting.dart';
import '../repos_returns.dart';
import '../constants.dart';
import '../utils.dart';
import 'activation_service.dart';
import 'app_session.dart';
import 'auth_service.dart';
import 'license_service.dart';
import 'supervisor_service.dart' show AuditRepo; // v3.6.6 — لاگ ورود گوشی

/// وضعیت سرور اتصال موبایل — برای صفحه «اتصال موبایل»
class MobileLinkState {
  final bool running;
  final int port;
  final String? lanIp;
  final List<String> ips; // نسخه ۳ — بند ۶: همه IPهای شبکه برای انتخاب درست
  final String pairingCode;
  // K-11 (v3.6.3) — شفافیت وضعیت کد جفت‌سازی: قبلاً کد ۵ دقیقه‌ای که منقضی
  // یا مصرف شده بود هم روی صفحه می‌ماند و کاربر در حلقه «جفت‌سازی نامعتبر» می‌افتاد
  final bool codeValid; // کد فعلی قابل استفاده است؟
  final int codeRemainingSec; // ثانیه تا انقضا (۰ = نامعتبر)
  final String pubB64; // فاز ۳ — کلید عمومی اphemeral سرور برای جفت‌سازی امن
  final List<String> devices;
  final List<String> log;
  final int pendingScans; // نسخه ۳ — بند ۹: درخواست اسکن باز از سمت رایانه
  const MobileLinkState({
    required this.running,
    required this.port,
    this.lanIp,
    this.ips = const [],
    required this.pairingCode,
    this.codeValid = false,
    this.codeRemainingSec = 0,
    this.pubB64 = '',
    this.devices = const [],
    this.log = const [],
    this.pendingScans = 0,
  });
  String get url => lanIp == null ? 'http://<IP-سیستم>:$port' : 'http://$lanIp:$port';
}

/// SEC-003 (v3.6.1) — بدنه درخواست از سقف مجاز بزرگ‌تر است
/// [fullyDrained] یعنی استریم کامل مصرف شد و می‌توان پاسخ 413 تمیز داد؛
/// false یعنی کلاینت متجاور هنوز می‌فرستد — اتصال قطع می‌شود.
class BodyTooLargeException implements Exception {
  final bool fullyDrained;
  const BodyTooLargeException([this.fullyDrained = true]);
  @override
  String toString() => 'حجم درخواست بیش از حد مجاز است';
}

/// سرور اتصال موبایل — فقط روی دسکتاپ (ویندوز) اجرا می‌شود
class MobileLinkService {
  MobileLinkService._();
  static HttpServer? _server;
  static String _pairingCode = '';
  static final Set<String> _tokens = <String>{};
  static final Map<String, String> _devices = <String, String>{}; // token → name
  static final List<String> _log = <String>[];

  // ═══ فاز ۳ Commercial 3.0 — کانال امن ═══
  static SecureChannelKeys? _linkKeys; // کلید اphemeral X25519 سرور
  static final OneTimePairing _oneTime = OneTimePairing();
  static final SecureSessionRegistry _sessions = SecureSessionRegistry();
  static final RateLimiter _rate = RateLimiter(maxPerWindow: 120);
  // نشست‌های پایدار: sid → {token, name} — پس از ری‌استارت PC هم کار می‌کند
  static final Map<String, Map<String, String>> _linkSessions = {};
  static final Map<String, int> _sidCounters = {};

  /// v0.12.5 — رویدادهای اسکن گوشی برای فرم «باز کردن با شماره / QR»
  static final StreamController<String> scanEvents =
      StreamController<String>.broadcast();

  static final ValueNotifier<MobileLinkState> state =
      ValueNotifier<MobileLinkState>(const MobileLinkState(
          running: false, port: 3000, pairingCode: ''));

  static void _emit(bool running, int port) {
    state.value = MobileLinkState(
      running: running,
      port: port,
      lanIp: running ? _cachedIp : state.value.lanIp,
      ips: running ? List<String>.from(_ips) : const [],
      pairingCode: _pairingCode,
      codeValid: _oneTime.valid,
      codeRemainingSec: _oneTime.remainingSeconds,
      pubB64: _pubB64(),
      devices: _devices.values.toList(),
      log: List<String>.from(_log.take(40)),
      pendingScans: _pendingScan == null ? 0 : 1,
    );
  }

  static void _addLog(String line) {
    _log.insert(0,
        '${DateTime.now().toIso8601String().substring(11, 19)} — $line');
    if (_log.length > 60) _log.removeLast();
    _emit(true, _server?.port ?? 3000);
  }

  /// نخستین IPv4 غیر loopback — آدرسی که گوشی باید وارد کند
  static String? _cachedIp;

  /// نسخه ۳ — فاز ۴ (بند ۶): همه IPهای شبکه به‌ترتیب احتمال درست بودن —
  /// رنج خصوصی 192.168 / 10 / 172.16-31 اول؛ link-local و مجازی حذف می‌شوند
  static final List<String> _ips = <String>[];

  static Future<List<String>> allLanIps() async {
    final out = <String>[];
    try {
      final itfs = await NetworkInterface.list(
          type: InternetAddressType.IPv4, includeLoopback: false);
      for (final itf in itfs) {
        for (final a in itf.addresses) {
          if (a.isLoopback) continue;
          if (a.address.startsWith('169.254.')) continue; // APIPA بی‌شبکه
          out.add(a.address);
        }
      }
    } catch (_) {}
    int score(String ip) {
      if (ip.startsWith('192.168.')) return 0;
      if (ip.startsWith('10.')) return 1;
      final m172 = RegExp(r'^172\.(1[6-9]|2\d|3[01])\.');
      if (m172.hasMatch(ip)) return 2;
      return 3;
    }

    out.sort((a, b) => score(a).compareTo(score(b)));
    return out;
  }

  static Future<String?> lanIp() async {
    if (_cachedIp != null) return _cachedIp;
    final ips = await allLanIps();
    if (ips.isNotEmpty) {
      _cachedIp = ips.first;
      return _cachedIp;
    }
    return null;
  }

  /// نسخه ۳ — فاز ۴ (بند ۶): قانون فایروال ویندوز برای پورت سرور —
  /// علت واقعی «آدرس در گوشی باز نمی‌شود»؛ بی‌صدا و فقط یک‌بار در هر اجرا
  static bool _firewallTried = false;
  static Future<void> ensureFirewallRule(int port) async {
    if (!Platform.isWindows || _firewallTried) return;
    _firewallTried = true;
    try {
      final exe = Platform.resolvedExecutable;
      // قانون برنامه (هر پورت) + قانون پورت — هر دو idempotent با remove اول
      for (final args in [
        [
          'advfirewall', 'firewall', 'delete', 'rule',
          'name=JSH_Service_Dashboard_MobileLink',
        ],
        [
          'advfirewall', 'firewall', 'add', 'rule',
          'name=JSH_Service_Dashboard_MobileLink',
          'dir=in', 'action=allow',
          'program=$exe', 'protocol=TCP', 'localport=$port',
          'profile=private,domain,public',
        ],
      ]) {
        final pr = await Process.run('netsh', args,
            runInShell: true, stdoutEncoding: utf8, stderrEncoding: utf8);
        if (pr.exitCode != 0 && args.first == 'add') {
          _addLog('قانون فایروال ثبت نشد (exit ${pr.exitCode}) — '
              'اگر گوشی به آدرس وصل نشد، دسترسی برنامه در فایروال ویندوز را '
              'دستی مجاز کنید');
        }
      }
      _addLog('قانون فایروال برای پورت $port بررسی/ثبت شد');
    } catch (e) {
      _addLog('فایروال: $e — اگر گوشی وصل نشد، فایروال را دستی بررسی کنید');
    }
  }

  static String _newCode() =>
      (Random.secure().nextInt(900000) + 100000).toString();

  static String _newToken() {
    final r = Random.secure();
    return List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  /// بازیابی توکن‌های جفت‌شده از اجرای قبلی — جفت‌سازی یک‌بار برای همیشه (v0.12.5)
  static Future<void> _loadTokens() async {
    try {
      final raw = await SettingsRepo.get('mobile_link_tokens', '');
      if (raw.isEmpty) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      m.forEach((t, name) {
        _tokens.add(t);
        _devices[t] = name.toString();
      });
    } catch (_) {}
  }

  static Future<void> _persistTokens() async {
    try {
      await SettingsRepo.set(
          'mobile_link_tokens', jsonEncode(_devices));
    } catch (_) {}
  }

  /// شروع سرور — [port] پیش‌فرض 3000؛ در تست‌ها 0 (پورت تصادفی)
  static Future<void> start({int port = 3000}) async {
    if (_server != null) return;
    await _loadTokens();
    _linkKeys = await SecureChannel.newEphemeralKeys();
    _pairingCode = _oneTime.issue();
    await _loadLinkSessions();
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _server = server;
    // K-11 (v3.6.3) — چرخش خودکار کد جفت‌سازی: هر ۱۵ ثانیه بررسی می‌شود؛
    // اگر کد منقضی/مصرف‌شده بود، کد تازه صادر و روی صفحه هم‌زمان نو می‌شود
    _codeRenewTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_server == null) return;
      if (!_oneTime.valid) {
        regeneratePairingCode(
            'کد قبلی منقضی/مصرف‌شده بود — کد تازه خودکار صادر شد');
      }
    });
    // نسخه ۳ — بند ۶: همه IPها + فایروال (علت باز نشدن آدرس در گوشی)
    _ips
      ..clear()
      ..addAll(await allLanIps());
    _cachedIp = _ips.isNotEmpty ? _ips.first : null;
    await ensureFirewallRule(server.port);
    _addLog('سرور روی پورت ${server.port} راه‌اندازی شد — کد جفت‌سازی: $_pairingCode');
    if (_ips.length > 1) {
      _addLog('IPهای شبکه: ${_ips.join(' | ')} — اگر اولی کار نکرد دومی را امتحان کنید');
    }
    server.listen(_handle, onError: (_) {});
  }

  static Future<void> stop() async {
    _codeRenewTimer?.cancel();
    _codeRenewTimer = null;
    await _server?.close(force: true);
    _server = null;
    _emit(false, 3000);
  }

  /// K-11 (v3.6.3) — صدور کد جفت‌سازی تازه (دکمه «کد تازه» صفحه + چرخش خودکار +
  /// پس از هر جفت‌سازی موفق). کد قبلی بلافاصله باطل می‌شود.
  static String regeneratePairingCode([String reason = 'کد جفت‌سازی تازه صادر شد']) {
    _pairingCode = _oneTime.issue();
    _addLog(reason);
    return _pairingCode;
  }

  static Timer? _codeRenewTimer;

  /// K-17 (v3.6.4) — تیک ثانیه‌ای صفحه «اتصال موبایل»: state از مرجع واقعی
  /// (_oneTime) تازه می‌شود تا شمارش معکوس همیشه با اعتبار واقعی کد یکی باشد.
  /// باگ صاحب برنامه: چیپ شمارش محلی داشت که با propِ کهنهٔ بین دو emit
  /// مقایسه می‌شد (مقدار کهنه ۳۰۰ همیشه بزرگ‌تر از شمارنده محلی ۲۹۹، ۲۹۸…) و
  /// هر ثانیه به ۵:۰۰ برمی‌گشت — «یک ثانیه کم می‌شود و دوباره ۵ دقیقه».
  /// از این به بعد فقط یک منبع حقیقت: state هر ثانیه از _oneTime بازخوانی می‌شود.
  static void tickSecond() {
    if (_server != null) _emit(true, _server!.port);
  }

  // ── پاسخ‌های JSON کمکی ──
  static void _json(HttpRequest req, int status, Object? obj) {
    req.response.statusCode = status;
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode(obj));
    req.response.close();
  }

  /// SEC-003 — سقف دوم تخلیهٔ بدنه: تا این حد می‌خوانیم-می‌ریزیم تا کلاینت
  /// خوش‌رفتار پاسخ 413 را ببیند؛ بیش از آن = متجاور → قطع اتصال
  static const int _bodyDrainCapBytes = 32 * 1024 * 1024;

  /// SEC-003 (v3.6.1) — خواندن بدنه با سقف واقعی بایت‌ها.
  /// کد قبلی فقط Content-Length را در middleware می‌دید؛ با chunked (بدون
  /// طول مشخص) سقف ۱۰ مگابایتی دور زده می‌شد و سرور بی‌نهایت می‌خواند.
  /// پس از عبور از سقف: محتوا دور ریخته می‌شود (حافظه مقید) و استریم تا
  /// انتها مصرف می‌شود تا پاسخ 413 تمیز به کلاینت خوش‌رفتار برسد؛
  /// کلاینت متجاور (بیش از ۳۲MB) در catch گارد قطع می‌شود.
  static Future<Map<String, dynamic>> readBody(Stream<List<int>> body) async {
    final chunks = <List<int>>[];
    var total = 0;
    var over = false;
    await for (final chunk in body) {
      total += chunk.length;
      if (!over && total > SecureChannel.maxMessageBytes) {
        over = true;
        chunks.clear(); // SEC-003 — حافظه مقید می‌ماند؛ فقط شمارش بایت
        continue;
      }
      if (!over) chunks.add(chunk);
    }
    if (over) {
      throw BodyTooLargeException(total <= _bodyDrainCapBytes);
    }
    final s =
        utf8.decode([for (final c in chunks) ...c], allowMalformed: true);
    return s.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(s) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> _body(HttpRequest req) async {
    try {
      return await readBody(req);
    } on BodyTooLargeException {
      rethrow; // _handle → 413
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// SEC-002 (v3.6.1) — توکن فقط از هدر پذیرفته می‌شود؛ خواندن query URL
  /// خاموش شد (توکن در URL در لاگ سرور/history مرورگر/پروکسی‌ها می‌ماند)
  static String tokenFromHeaders(HttpRequest req) =>
      req.headers.value('x-jsh-token') ?? '';

  static void _handle(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (path == '/') return _statusPage(req);
      // ═══ فاز ۳ — middleware امنیتی برای همه مسیرهای api ═══
      if (path.startsWith('/api/')) {
        // ۱) سقف حجم درخواست — ۱۰ مگابایت
        final cl = req.headers.contentLength;
        if (cl > SecureChannel.maxMessageBytes) {
          _addLog('درخواست بیش‌حجم از ${req.connectionInfo?.remoteAddress.address ?? '?'} رد شد (${cl}بایت)');
          return _json(req, 413, {'ok': false, 'error': 'حجم درخواست بیش از حد مجاز است'});
        }
        // ۲) Rate limit هر IP
        final ip = req.connectionInfo?.remoteAddress.address ?? '?';
        if (!_rate.allow(ip)) {
          _addLog('نرخ بالا از $ip — درخواست رد شد (429)');
          return _json(req, 429, {'ok': false, 'error': 'درخواست‌های بیش از حد — کمی صبر کنید'});
        }
      }
      // ═══ فاز ۳ — جفت‌سازی امن نسخه ۲ (کد یک‌بارمصرف + ECDH) ═══
      if (path == '/api/session') {
        // فاز ۳ — گوشیِ جفت‌شدهِ قدیمی sid خودش را می‌گیرد (توکن اثبات مالکیت)
        // SEC-002 — توکن فقط از هدر x-jsh-token
        final t = tokenFromHeaders(req);
        var found = '';
        _linkSessions.forEach((k, v) {
          if (found.isEmpty && v['token'] == t) found = k;
        });
        if (found.isEmpty && _tokens.contains(t)) {
          found = _newToken();
          _linkSessions[found] = {'token': t, 'name': _devices[t] ?? 'گوشی'};
          _sidCounters[found] = 0;
          await _persistLinkSessions();
        }
        if (found.isEmpty) {
          return _json(req, 401, {'ok': false, 'error': 'توکن شناخته‌شده نیست'});
        }
        return _json(req, 200, {'ok': true, 'sid': found});
      }
      if (path == '/api/pubkey') {
        return _json(req, 200, {'ok': true, 'pub': _pubB64()});
      }
      if (path == '/api/handshake' && req.method == 'POST') {
        // SEC-003 — await (نه return) تا استثناهای مسیر واقعاً در catch پایین
        // گرفته شوند؛ return future داخل try در تابع async از catch عبور می‌کند
        await _handshake(req);
        return;
      }
      // ═══ فاز ۳ — مسیر رمزشده همه عملیات ═══
      if (path == '/api/secure' && req.method == 'POST') {
        await _secureEntry(req);
        return;
      }
      if (path == '/api/pair' && req.method == 'POST') {
        await _pair(req);
        return;
      }
      // همه مسیرهای دیگر نیاز به توکن معتبر دارند — SEC-002: فقط هدر
      final token = tokenFromHeaders(req);
      if (!_tokens.contains(token)) {
        return _json(req, 401, {'ok': false, 'error': 'گوشی جفت‌سازی نشده است'});
      }
      if (path == '/api/verify') {
        _verify(req); // sync — استثنا در catch می‌ماند
        return;
      }
      if (path == '/api/status') {
        _status(req); // sync
        return;
      }
      if (path == '/api/search') {
        await _search(req);
        return;
      }
      if (path == '/api/attach' && req.method == 'POST') {
        await _attach(req);
        return;
      }
      if (path == '/api/scan') {
        await _scan(req);
        return;
      }
      // نسخه ۳ — فاز ۴ (بند ۲۶): موتور سینک کامل ویندوز ↔ اندروید
      if (path == '/api/sync/pull') {
        await _syncPull(req);
        return;
      }
      if (path == '/api/sync/push' && req.method == 'POST') {
        await _syncPush(req);
        return;
      }
      // نسخه ۳ — فاز ۴ (بند ۲۵): شمارش نصب یکسان از مرجع ویندوز
      if (path == '/api/license') {
        _licenseInfo(req); // sync
        return;
      }
      // نسخه ۳ — فاز ۴ (بند ۹): اسکنر هوشمند — رایانه → گوشی → رایانه
      if (path == '/api/scan_request' && req.method == 'POST') {
        await _scanRequest(req);
        return;
      }
      if (path == '/api/scan_pending') {
        _scanPending(req); // sync
        return;
      }
      if (path == '/api/scan_result' && req.method == 'POST') {
        await _scanResult(req);
        return;
      }
      return _json(req, 404, {'ok': false, 'error': 'مسیر یافت نشد'});
    } on BodyTooLargeException catch (e) {
      // SEC-003 — بدنه chunked بیش‌حجم — سقف واقعی رعایت شد
      _addLog('بدنه بیش‌حجم (chunked) از '
          '${req.connectionInfo?.remoteAddress.address ?? '?'} رد شد');
      if (e.fullyDrained) {
        _json(req, 413,
            {'ok': false, 'error': 'حجم درخواست بیش از حد مجاز است'});
      } else {
        // کلاینت متجاور — هنوز می‌فرستد؛ اتصال بدون پاسخ قطع می‌شود
        try {
          await req.response.detachSocket();
        } catch (_) {}
      }
    } catch (e) {
      _json(req, 500, {'ok': false, 'error': '$e'});
    }
  }

  // ═══ نسخه ۳ — فاز ۴: سینک کامل (بند ۲۶) ═══
  /// GET /api/sync/pull — کل جداول مرجع برای گوشی
  static Future<void> _syncPull(HttpRequest req) async {
    try {
      final payload = await syncPullPayload();
      // PERF-003 (v3.6.1) — رمزگذاری JSON دامپ کامل روی isolate جدا؛
      // قبلاً jsonEncode دامپ کامل روی isolate اصلی (UI) اجرا می‌شد
      final encoded = await compute(_encodeJson, payload);
      req.response.statusCode = 200;
      req.response.headers.contentType = ContentType.json;
      req.response.write(encoded);
      req.response.close();
    } catch (e) {
      _json(req, 500, {'ok': false, 'error': '$e'});
    }
  }

  /// PERF-003 — تابع خالص isolate برای رمزگذاری
  static String _encodeJson(Object? o) => jsonEncode(o);

  /// SEC-001 (v3.6.1) — ساخت payload pull با فیلتر امن — تک‌منبع مسیر
  /// قدیمی و کانال امن:
  /// ۱) جدول users هرگز به گوشی نمی‌رود (هش رمز و نمک‌ها — خروج از
  ///    kSyncPullTablesServer)؛ ۲) settings فقط کلیدهای مجاز سینک را می‌فرستد
  ///    (توکن لایسنس/HMAC و… در settings از فیلتر رد می‌شوند).
  static Future<Map<String, Object?>> syncPullPayload() async {
    final db = await Db.instance();
    final tables = <String, Object?>{};
    for (final t in kSyncPullTablesServer) {
      try {
        tables[t] = await db.query(t);
      } catch (_) {
        tables[t] = <Map<String, Object?>>[];
      }
    }
    final settings = await db.query('settings');
    tables['settings'] = [
      for (final s in settings)
        if (kSyncSettingKeys.contains('${s['key'] ?? ''}')) s,
    ];
    return {'ok': true, 'tables': tables};
  }

  /// POST /api/sync/push — ثبت idempotent ردیف‌های ساخته‌شده روی گوشی
  /// هر ردیف: client_uuid یکتا + temp_id برای نگاشت FK
  static Future<void> _syncPush(HttpRequest req) async {
    try {
      final body = await _body(req);
      final rows = (body['rows'] ?? {}) as Map<String, dynamic>;
      final engine = await pushRows(rows.cast<String, Object?>());
      _json(req, engine['ok'] == true ? 200 : 500, engine);
      if (engine['ok'] == true) {
        _addLog('سینک (مسیر قدیمی): پوش از گوشی');
      }
    } catch (e) {
      _json(req, 500, {'ok': false, 'error': '$e'});
    }
  }

  /// موتور مشترک پوش idempotent — مسیر قدیمی و مسیر امن هر دو از این می‌روند
  /// v3.6.6 (آیتم ۸) — پوش کامل‌تر شد: کالاها، فروشنده‌ها، فاکتورها و
  /// برگشت‌ها هم از گوشی به PC می‌روند؛ «همه ثبت‌ها روی دیتابیس ویندوز».
  /// ضدتداخل: شماره سفارش/فاکتور/برگشتِ تکراری از گوشی، اینجا روی PC با
  /// شماره جدید تخصیص می‌شود تا هرگز دو سند با شماره یکسان ثبت نشود.
  static Future<Map<String, Object?>> pushRows(
      Map<String, Object?> rows) async {
    try {
      final db = await Db.instance();
      final ids = <String, Map<String, int>>{};
      final canonical = <String, List<Map<String, Object?>>>{};
      // نگاشت temp → server id به‌ترتیب وابستگی — v3.6.6: کالا/فروشنده/فاکتور/برگشت‌ها
      final order = [
        'parts',
        'vendors',
        'customers',
        'devices',
        'tickets',
        'ticket_items',
        'invoices',
        'sales_returns',
        'sales_return_items',
        'purchase_returns',
        'purchase_return_items',
        'payments',
        'reminders',
        'account_ops',
      ];
      String fkResolve(String table, Object? value) {
        if (value == null) return '';
        final map = ids[table];
        final asInt = value is int ? value : int.tryParse('$value');
        if (asInt == null) return '$value';
        final mapped = map?[asInt.toString()];
        return mapped == null ? '$value' : '$mapped';
      }

      // شماره سفارش‌های جاافتاده + شماره‌های تکراری — بیرون از تراکنش
      // (داخل تراکنش، کوئری روی همان اتصال با Db.instance قفل مرگبار می‌سازد).
      // آیتم ۸ — اگر کد سفارشِ گوشی با سفارش دیگری روی PC تصادم داشت
      // (client_uuid متفاوت)، شماره تازه تخصیص می‌شود — دو سند هم‌شماره ممنوع.
      final ticketCodes = <String, String>{};
      for (final table in order) {
        if (table != 'tickets') continue;
        for (final raw in (rows[table] ?? []) as List) {
          final row = Map<String, Object?>.from(raw as Map);
          final uuid = '${row['client_uuid'] ?? ''}';
          final code = (row['code'] ?? '').toString().trim();
          if (code.isEmpty) {
            ticketCodes[uuid] = await TicketRepo.nextCode();
            continue;
          }
          final db2 = await Db.instance();
          final clash = await db2.rawQuery(
              "SELECT id FROM tickets WHERE code = ? "
              "AND COALESCE(client_uuid,'') <> ? LIMIT 1",
              [code, uuid]);
          if (clash.isNotEmpty) {
            ticketCodes[uuid] = await TicketRepo.nextCode();
          }
        }
      }
      // آیتم ۸ — شماره فاکتور تکراری/خالی از گوشی → تخصیص تازه روی PC
      final invoiceNumbers = <String, String>{};
      {
        final db2 = await Db.instance();
        for (final raw in (rows['invoices'] ?? []) as List) {
          final row = Map<String, Object?>.from(raw as Map);
          final uuid = '${row['client_uuid'] ?? ''}';
          final kind = (row['kind'] ?? 'pre').toString();
          final number = (row['number'] ?? '').toString().trim();
          if (number.isEmpty) {
            invoiceNumbers[uuid] = await InvoiceRepo.nextNumber(kind);
            continue;
          }
          final clash = await db2.rawQuery(
              "SELECT id FROM invoices WHERE number = ? AND kind = ? "
              "AND COALESCE(client_uuid,'') <> ? LIMIT 1",
              [number, kind, uuid]);
          if (clash.isNotEmpty) {
            invoiceNumbers[uuid] = await InvoiceRepo.nextNumber(kind);
          }
        }
        // شماره برگشت تکراری/خالی → تخصیص تازه (RTR-/PTR-)
        final nowDt = DateTime.now();
        for (final (tbl, mk) in [
          ('sales_returns', () => SalesReturnRepo.nextNumber(nowDt)),
          ('purchase_returns', () => PurchaseReturnRepo.nextNumber(nowDt)),
        ]) {
          for (final raw in (rows[tbl] ?? []) as List) {
            final row = Map<String, Object?>.from(raw as Map);
            final uuid = '${row['client_uuid'] ?? ''}';
            final number = (row['number'] ?? '').toString().trim();
            if (number.isEmpty) {
              invoiceNumbers['$tbl/$uuid'] = await mk();
              continue;
            }
            final clash = await db2.rawQuery(
                "SELECT id FROM $tbl WHERE number = ? "
                "AND COALESCE(client_uuid,'') <> ? LIMIT 1",
                [number, uuid]);
            if (clash.isNotEmpty) {
              invoiceNumbers['$tbl/$uuid'] = await mk();
            }
          }
        }
      }
      // DB-003 (v3.6.1): بازگشت تضمینی foreign_keys=ON با finally —
      // شکست تراکنش پوش هرگز اتصال سرور را با FK خاموش رها نمی‌کند.
      await db.execute('PRAGMA foreign_keys = OFF');
      try {
        await db.transaction((txn) async {
        for (final table in order) {
          final list = (rows[table] ?? []) as List;
          ids[table] = {};
          for (final raw in list) {
            final row = Map<String, Object?>.from(raw as Map);
            final tempId = row['temp_id'];
            final uuid = '${row['client_uuid'] ?? ''}';
            // حذف فیلدهای مدیریتی پوش
            row.remove('temp_id');
            row.remove('table');
            row.remove('synced');
            // نگاشت FKها با temp_id — v3.6.6: نقشه عمومی (ستون → جدول مرجع)
            final fkMap = <String, Map<String, String>>{
              'devices': {'customer_id': 'customers'},
              'tickets': {'customer_id': 'customers', 'device_id': 'devices'},
              'ticket_items': {'ticket_id': 'tickets'},
              'payments': {'ticket_id': 'tickets'},
              'reminders': {'ticket_id': 'tickets'},
              'invoices': {'ticket_id': 'tickets'},
              'sales_returns': {
                'ticket_id': 'tickets',
                'invoice_id': 'invoices',
                'customer_id': 'customers',
              },
              'sales_return_items': {
                'return_id': 'sales_returns',
                'ticket_item_id': 'ticket_items',
                'part_id': 'parts',
              },
              'purchase_returns': {'vendor_id': 'vendors'},
              'purchase_return_items': {
                'return_id': 'purchase_returns',
                'part_id': 'parts',
              },
            };
            for (final e in (fkMap[table] ?? const <String, String>{}).entries) {
              if (row.containsKey(e.key)) {
                row[e.key] =
                    int.tryParse(fkResolve(e.value, row[e.key])) ?? row[e.key];
              }
            }
            // مقادیر پیش‌فرض برای ستون‌های NOT NULL — ردیف‌های گوشی ممکن است
            // همه فیلدها را نداشته باشند؛ سرور مقادیر منطقی می‌گذارد
            final now = DateTime.now().toIso8601String();
            // ستون created_at در همه جدول‌ها نیست (مثلاً devices) —
            // فقط جداول دارای ستون مقدار پیش‌فرض می‌گیرند
            // v3.6.6 (آیتم ۸) — فقط جداولی که واقعاً ستون created_at دارند
            // (invoices ستون created_at ندارد — issued_at مرجع است)
            if (const [
              'customers',
              'tickets',
              'ticket_items',
              'payments',
              'reminders',
              'account_ops',
              'vendors',
              'sales_returns',
              'purchase_returns',
            ].contains(table)) {
              row.putIfAbsent('created_at', () => now);
            }
            if (table == 'tickets') {
              row.putIfAbsent('updated_at', () => now);
              // شماره سفارش — پیش‌تر خارج از تراکنش ساخته شده (جلوگیری از قفل)
              row['code'] =
                  ticketCodes['${row['client_uuid'] ?? ''}'] ?? row['code'];
              row.putIfAbsent('status', () => 'intake');
              row.putIfAbsent('estimate_amount', () => 0);
              row.putIfAbsent('deposit_amount', () => 0);
              // v3.6.6 — due_date NOT NULL؛ ردیف ناقص گوشی با تاریخ پذیرش پر می‌شود
              row.putIfAbsent(
                  'due_date',
                  () =>
                      (row['intake_date'] ?? DateTime.now().toIso8601String()));
              row.putIfAbsent('terms_accepted', () => 0);
              row.putIfAbsent('accessories', () => '[]');
              row.putIfAbsent('signature_path', () => '');
              row.putIfAbsent('diagnosis', () => '');
              row.putIfAbsent('due_time', () => '--:--');
              row.putIfAbsent('defect', () => '');
              row.putIfAbsent('phone_state', () => '');
            }
            if (table == 'ticket_items' || table == 'payments') {
              row.putIfAbsent('created_at', () => now);
            }
            // v3.6.6 (آیتم ۸) — مقادیر پیش‌فرض جداول جدید پوش
            if (table == 'invoices') {
              row['number'] =
                  invoiceNumbers['${row['client_uuid'] ?? ''}'] ?? row['number'];
              row.putIfAbsent('kind', () => 'pre');
              row.putIfAbsent('status', () => 'active');
              row.putIfAbsent('total', () => 0);
              row.putIfAbsent('discount', () => 0);
              row.putIfAbsent('paid', () => 0);
              row.putIfAbsent('remaining', () => 0);
              row.putIfAbsent('cost', () => 0);
              row.putIfAbsent('damage', () => 0);
              row.putIfAbsent('profit_note', () => '');
              row.putIfAbsent('issued_at', () => now);
              row.putIfAbsent('pdf_path', () => '');
              row.putIfAbsent('cancelled_at', () => '');
              row.putIfAbsent('cancel_reason', () => '');
              row.putIfAbsent('updated_at', () => now);
            }
            if (table == 'sales_returns' || table == 'purchase_returns') {
              row['number'] = invoiceNumbers[
                  '$table/${row['client_uuid'] ?? ''}'] ?? row['number'];
              row.putIfAbsent('status', () => 'active');
              row.putIfAbsent('goods_amount', () => 0);
              row.putIfAbsent('refund_kind', () => 'credit');
              row.putIfAbsent('refund_amount', () => 0);
              row.putIfAbsent('refund_source', () => 'cashbox');
              row.putIfAbsent('fish_no', () => '');
              row.putIfAbsent('cancelled_at', () => '');
              row.putIfAbsent('cancel_reason', () => '');
              row.putIfAbsent('reason', () => ''); // NOT NULL
              row.putIfAbsent('date', () => now); // NOT NULL
              row.putIfAbsent('vendor_name', () => '');
            }
            if (table == 'sales_return_items' ||
                table == 'purchase_return_items') {
              row.putIfAbsent('qty', () => 1);
              row.putIfAbsent('price', () => 0);
              row.putIfAbsent('unit_name', () => 'عدد');
              row.putIfAbsent('cost_price', () => 0);
            }
            // idempotent بر اساس client_uuid
            final existing = await txn.query(table,
                where: "COALESCE(client_uuid,'') = ?",
                whereArgs: [uuid],
                limit: 1);
            int serverId;
            if (existing.isNotEmpty) {
              serverId = existing.first['id'] as int;
              final up = Map<String, Object?>.from(row);
              up.remove('id');
              up.remove('created_at'); // زمان ثبت اصلی حفظ می‌شود
              await txn.update(table, up,
                  where: 'id = ?', whereArgs: [serverId]);
            } else {
              // ردیف تازه سرور — شناسه جدید از autoincrement؛ گوشی بعد از
              // دریافت نسخه قطعی، ردیف موقت خودش را جایگزین می‌کند (بدون تصادم)
              row.remove('id');
              serverId = await txn.insert(table, row);
            }
            ids[table]![tempId?.toString() ?? ''] = serverId;
            // R1-FIN-003 (4.0.1) — پست مالی درون همان تراکنش؛ هر دو مسیر
            // درج/به‌روزرسانی (متدها ایده‌مپوتنت‌اند: مقدار ویرایش‌شدهٔ گوشی
            // به دفتر هم sync می‌شود، پست دوبله هرگز)
            if (table == 'invoices') {
              await _postInvoiceFinance(txn, row, serverId);
            } else if (table == 'payments') {
              await _postPaymentFinance(txn, row, serverId);
            }
          }
        }
        });
      } finally {
        await db.execute('PRAGMA foreign_keys = ON');
      }
      // ردیف‌های قطعی برای جایگزینی روی گوشی
      for (final table in order) {
        final serverIds = ids[table]!.values.toList();
        if (serverIds.isEmpty) {
          canonical[table] = [];
          continue;
        }
        final ph = List.filled(serverIds.length, '?').join(',');
        canonical[table] = await db.query(table,
            where: 'id IN ($ph)', whereArgs: serverIds);
      }
      _addLog('سینک: پوش از گوشی — '
          '${rows.values.fold<int>(0, (s, l) => s + (l as List).length)} ردیف');
      return {'ok': true, 'ids': ids, 'canonical': canonical};
    } catch (e) {
      return {'ok': false, 'error': '$e'};
    }
  }

  /// R1-FIN-003 (4.0.1) — پست بدهکاری فاکتور قطعی موبایل به دفتر
  /// (همان قرارداد PC: netAmount = کل − تخفیف — FIN-009). فقط kind='final'
  /// و فعال؛ kind='pre' روی PC هم پست نمی‌شود.
  static Future<void> _postInvoiceFinance(
      DatabaseExecutor txn, Map<String, Object?> row, int invoiceId) async {
    final kind = '${row['kind'] ?? 'pre'}';
    final status = '${row['status'] ?? 'active'}';
    if (kind != 'final' || status == 'cancelled' || status == 'superseded') {
      return;
    }
    final tid = (row['ticket_id'] as int?) ?? 0;
    if (tid <= 0) return;
    final t = await txn.query('tickets',
        columns: ['customer_id'], where: 'id=?', whereArgs: [tid], limit: 1);
    if (t.isEmpty) return;
    final cid = (t.first['customer_id'] as int?) ?? 0;
    String cname = '';
    if (cid > 0) {
      final c = await txn.query('customers',
          columns: ['name'], where: 'id=?', whereArgs: [cid], limit: 1);
      cname = c.isNotEmpty ? '${c.first['name'] ?? ''}' : '';
    }
    final net = (((row['total'] ?? 0) as num).toInt() -
        ((row['discount'] ?? 0) as num).toInt());
    final date = DateTime.tryParse('${row['issued_at'] ?? ''}') ??
        DateTime.now();
    await AccountingService.postSaleInvoiceInside(txn,
        customerId: cid,
        customerName: cname,
        netAmount: net,
        date: date,
        ticketId: tid,
        invoiceId: invoiceId);
  }

  /// R1-FIN-003 (4.0.1) — پست credit «دریافت از مشتری» برای پرداخت موبایل.
  /// namespace تمیز: ref_kind='payment' + ref_id = شناسه ردیف payment
  /// (بدون برخورد ref_id با ticket/فاکتور — یادداشت JSH-FIN-001).
  /// شکست پست = شکست کل پوش (تراکنش رول‌بک) — fail-closed.
  static Future<void> _postPaymentFinance(
      DatabaseExecutor txn, Map<String, Object?> row, int paymentId) async {
    final amount = ((row['amount'] ?? 0) as num).toInt();
    if (amount <= 0 || paymentId <= 0) return;
    final tid = (row['ticket_id'] as int?) ?? 0;
    if (tid <= 0) return;
    final t = await txn.query('tickets',
        columns: ['customer_id'], where: 'id=?', whereArgs: [tid], limit: 1);
    if (t.isEmpty) return;
    final cid = (t.first['customer_id'] as int?) ?? 0;
    String cname = '';
    if (cid > 0) {
      final c = await txn.query('customers',
          columns: ['name'], where: 'id=?', whereArgs: [cid], limit: 1);
      cname = c.isNotEmpty ? '${c.first['name'] ?? ''}' : '';
    }
    final date = DateTime.tryParse('${row['created_at'] ?? ''}') ??
        DateTime.now();
    // R9-FIN-003 (4.1.0) — دلتای صندوق/بانک پرداخت موبایل؛ تصمیم محصول:
    // مقصد از خود ردیف (dest_kind/dest_id) وگرنه حساب پیش‌فرض همان نوع
    final (srcKind, srcId, srcName) = await _resolveMobileSource(txn, row);
    await AccountingService.postMobileReceiveInside(txn,
        clientUuid: '${row['client_uuid'] ?? ''}',
        customerId: cid,
        customerName: cname,
        amount: amount,
        source: srcKind,
        sourceId: srcId,
        fishNo: '${row['fish_no'] ?? ''}',
        date: date,
        ticketId: tid,
        paymentId: paymentId);
    // مقصد تفکیک‌شده روی خود ردیف پرداخت ثبت می‌شود تا گزارش‌های PC
    // (صندوق/دفتر) دقیقاً همان مقصد را نشان دهند
    await txn.update('payments', {
      'dest_kind': srcKind,
      if (srcId != null) 'dest_id': srcId,
      'dest_name': srcName,
    }, where: 'id=?', whereArgs: [paymentId]);
    await AccountingService.postPaymentLedgerInside(txn,
        customerId: cid,
        customerName: cname,
        credit: amount,
        date: date,
        refKind: 'payment',
        refId: paymentId,
        fishNo: '${row['fish_no'] ?? ''}');
  }

  /// R9-FIN-003 (4.1.0) — تفکیک مقصد وجه پرداخت موبایل:
  /// ۱) dest_kind + dest_id معتبر از خود ردیف گوشی؛
  /// ۲) وگرنه بر اساس method: bank → نخستین حساب بانکی، بقیه → نخستین صندوق؛
  /// ۳) نبود هیچ حسابی → بدون دلتای موجودی (سازگار با رفتار PC بدون destId).
  /// خروجی: (نوع منبع، شناسه یا null، نام نمایشی)
  static Future<(String, int?, String)> _resolveMobileSource(
      DatabaseExecutor txn, Map<String, Object?> row) async {
    var kind = '${row['dest_kind'] ?? ''}'.trim();
    var id = (row['dest_id'] as num?)?.toInt();
    if (kind.isEmpty) {
      final m = '${row['method'] ?? ''}'.trim().toLowerCase();
      kind = m == 'bank' ? 'bank' : (m == 'pos' ? 'pos' : 'cashbox');
      id = null;
    }
    final table = kind == 'bank' ? 'bank_accounts' : 'cashboxes';
    String nameOf(List<Map<String, Object?>> rows) =>
        rows.isEmpty ? '' : '${rows.first['name'] ?? ''}';
    if (id != null) {
      final hit = await txn.query(table,
          columns: ['name'], where: 'id=?', whereArgs: [id], limit: 1);
      if (hit.isNotEmpty) return (kind, id, nameOf(hit));
    }
    final first =
        await txn.query(table, columns: ['id', 'name'], orderBy: 'id ASC', limit: 1);
    if (first.isEmpty) return (kind, null, '');
    return (kind, first.first['id'] as int, nameOf(first));
  }

  /// GET /api/license — شمارش نصب یکسان از مرجع ویندوز (بند ۲۵)
  static void _licenseInfo(HttpRequest req) {
    final s = AppSession.I;
    _json(req, 200, {
      'ok': true,
      'licensed': s.activationStatus == ActivationStatus.active && !s.locked,
      'installCount': s.license.installCount,
      'maxInstalls': AppInfo.maxInstalls,
      'version': AppInfo.version,
    });
  }

  // ═══ نسخه ۳ — فاز ۴: اسکنر هوشمند رایانه ↔ گوشی (بند ۹) ═══
  static Map<String, Object?>? _pendingScan; // {mode, requested_at}
  static int _scanReqSeq = 0;

  /// POST /api/scan_request — رایانه از گوشی درخواست اسکن می‌کند
  static Future<void> _scanRequest(HttpRequest req) async {
    final b = await _body(req);
    final mode = (b['mode'] ?? 'qr').toString();
    _pendingScan = {
      'id': ++_scanReqSeq,
      'mode': mode, // qr | barcode | photo
      'requested_at': DateTime.now().toIso8601String(),
    };
    _addLog('درخواست اسکن $mode برای گوشی‌های جفت‌شده ارسال شد');
    _emit(true, _server?.port ?? 3000);
    _json(req, 200, {'ok': true, 'request': _pendingScan});
  }

  /// GET /api/scan_pending — گوشی هر ۲ ثانیه بررسی می‌کند
  static void _scanPending(HttpRequest req) {
    _json(req, 200, {'ok': true, 'request': _pendingScan});
  }

  /// POST /api/scan_result — گوشی نتیجه اسکن را برمی‌گرداند
  static Future<void> _scanResult(HttpRequest req) async {
    final b = await _body(req);
    final value = (b['value'] ?? '').toString().trim();
    if (value.isNotEmpty) {
      _addLog('اسکن از گوشی رسید: $value');
      scanEvents.add(value); // مصرف‌کننده‌های ویندوز (فرم باز کردن سند و…)
    }
    _pendingScan = null;
    _emit(true, _server?.port ?? 3000);
    _json(req, 200, {'ok': true});
  }

  // ═══════════════════════════════════════════════════════════════════
  // فاز ۳ Commercial 3.0 — کانال امن: handshake یک‌بارمصرف + مسیر رمزشده
  // ═══════════════════════════════════════════════════════════════════

  static String _b64u(List<int> b) =>
      base64Url.encode(b).replaceAll('=', '');

  /// کلید عمومی فعلی سرور به b64url — برای QR/دستی
  static String _pubB64() {
    final k = _linkKeys;
    return k == null ? '' : _b64u(k.publicKey.bytes);
  }

  /// POST /api/handshake — کد یک‌بارمصرف + کلید عمومی گوشی (X25519)
  /// پاسخ: {sid, token, name} رمزشده با کلید نشست ECDH — توکن هرگز خام منتقل نمی‌شود
  static Future<void> _handshake(HttpRequest req) async {
    final b = await _body(req);
    // اعتبارسنجی schema
    final schemaErr = SchemaValidator.check(b, requiredFields: const {
      'pcCode': 'string',
      'deviceName': 'string',
      'pub': 'string',
    });
    if (schemaErr != null) {
      return _json(req, 400, {'ok': false, 'error': schemaErr});
    }
    final code = (b['pcCode'] ?? '').toString().trim();
    final rawName = (b['deviceName'] ?? 'گوشی').toString().trim();
    final name = rawName.length > 60 ? rawName.substring(0, 60) : rawName;
    // K-11 (v3.6.3) — اعتبارسنجی کلید عمومی «قبل از» مصرف کد؛ قبلاً کلید بد
    // کد را می‌سوزاند و کاربر باید دوباره کد می‌گرفت
    final clientPubB64 = (b['pub'] ?? '').toString();
    final clientPub = _decodeB64u(clientPubB64);
    if (clientPub == null || clientPub.length != 32 || _linkKeys == null) {
      return _json(req, 400, {'ok': false, 'error': 'کلید عمومی نامعتبر است'});
    }
    if (!_oneTime.consume(code)) {
      _addLog('جفت‌سازی امن ناموفق — کد نامعتبر/مصرف‌شده از ${req.connectionInfo?.remoteAddress.address ?? '?'}');
      return _json(req, 401, {'ok': false, 'error': 'کد جفت‌سازی نامعتبر یا مصرف‌شده است — روی PC دکمه «کد تازه» را بزنید'});
    }
    // ثبت نصب گوشی (بند ۲۵) — همان مسیر قدیمی
    final phoneFp = (b['fingerprint'] ?? '').toString().trim();
    if (phoneFp.isNotEmpty) {
      try {
        await LicenseService.registerInstall(phoneFp);
      } catch (_) {}
    }
    // کلید نشست اولیه از ECDH + نمک کد — توکن فقط رمزشده می‌رود
    final key1 = await SecureChannel.deriveSessionKey(_linkKeys!, clientPub, code);
    final server = SecureChannel(key1, startCounter: 0);
    final token = _newToken();
    final sid = _newToken();
    // K-16 (v3.6.4) — توکن جفت‌سازی امن باید «همان لحظه» در فهرست مجازها باشد؛
    // قبلاً فقط در _devices می‌رفت و /api/verify بلافاصله ۴۰۱ می‌داد →
    // حلقه بی‌پایان «جفت‌سازی نامعتبر است — دوباره جفت‌سازی کنید» با آدرس دستی
    // و اسکن QR (باگ صاحب برنامه روی دستگاه واقعی v3.6.3). مسیر قدیمی _pair
    // از اول _tokens.add را داشت؛ مسیر امن جا مانده بود و فقط پس از ری‌استارت
    // PC (با _loadTokens) گوشی کار می‌کرد.
    _tokens.add(token);
    _devices[token] = name;
    _linkSessions[sid] = {'token': token, 'name': name};
    _sidCounters[sid] = 0;
    await _persistTokens();
    await _persistLinkSessions();
    final sealed = await server.seal({
      'ok': true,
      'sid': sid,
      'token': token,
      'name': name,
      'version': AppInfo.version,
    });
    _addLog('جفت‌سازی امن موفق: $name (sid کوتاه‌شده)');
    // K-11 (v3.6.3) — بلافاصله کد تازه صادر می‌شود تا گوشی دوم هم بی‌درنگ
    // بتواند جفت شود (قبلاً کد مصرف‌شده روی صفحه می‌ماند و جفت‌سازی بعدی رد می‌شد)
    regeneratePairingCode('جفت‌سازی انجام شد — کد تازه برای دستگاه بعدی آماده است');
    _json(req, 200, sealed);
  }

  /// POST /api/secure — پاکت رمزشده همه عملیات
  /// هدر x-jsh-sid + بدنه {n,c,m,ctr} با کلید HKDF(token, sid)
  static Future<void> _secureEntry(HttpRequest req) async {
    final sid = req.headers.value('x-jsh-sid') ?? '';
    final sess = _linkSessions[sid];
    if (sess == null) {
      return _json(req, 401, {'ok': false, 'error': 'نشست امن یافت نشد — جفت‌سازی کنید'});
    }
    if (_sessions.isRevoked(sid)) {
      return _json(req, 403, {'ok': false, 'error': 'این دستگاه ابطال شده است'});
    }
    final token = sess['token'] ?? '';
    final key = await _sessionKeyFromToken(token, sid);
    final ch = SecureChannel(key, startCounter: _sidCounters[sid] ?? 0);
    final b = await _body(req);
    Object? payload;
    try {
      payload = await ch.unseal(b);
    } on ReplayException catch (e) {
      _addLog('Replay رد شد ($sid): $e');
      return _json(req, 409, {'ok': false, 'error': '$e'});
    } on SecureChannelException catch (e) {
      _addLog('پاکت نامعتبر ($sid): $e');
      return _json(req, 400, {'ok': false, 'error': '$e'});
    }
    final out = await _secureDispatch(sid, payload);
    // شمارنده سرور بعد از هر پاکت تازه ذخیره می‌شود (ضد replay پس از ری‌استارت)
    _sidCounters[sid] = ch.counter;
    await _persistLinkSessions();
    final sealed = await ch.seal(out);
    _json(req, 200, sealed);
  }

  /// مسیریابی داخل پاکت — خروجی: آبجکت پاسخ (رمزشده برمی‌گردد)
  static Future<Map<String, Object?>> _secureDispatch(
      String sid, Object? payload) async {
    final p = payload is Map ? payload.cast<String, Object?>() : <String, Object?>{};
    final op = (p['op'] ?? '').toString();
    switch (op) {
      case 'verify':
        final s = AppSession.I;
        final active =
            s.activationStatus == ActivationStatus.active && !s.locked;
        return {
          'ok': true,
          'version': AppInfo.version,
          'licensed': active,
          'daysLeft': active ? ActivationService.remainingDays(s.license) : 0,
        };
      case 'status':
        return {'ok': true, 'app': AppInfo.appName, 'version': AppInfo.version};
      case 'login':
        // v3.6.6 (آیتم ۸) — احراز هویت مرکزی: حکم رمز فقط روی جدول users
        // همین PC صادر می‌شود؛ گوشی هرگز هش/نمک را نمی‌بیند (SEC-001).
        // نتیجه مستقیم: تغییر رمز admin در ویندوز، بلافاصله روی گوشی هم
        // اعمال می‌شود و رمز قدیمی دیگر کار نمی‌کند.
        return _secureLogin(p);

      case 'license':
        final s = AppSession.I;
        return {
          'ok': true,
          'licensed':
              s.activationStatus == ActivationStatus.active && !s.locked,
          'installCount': s.license.installCount,
          'maxInstalls': AppInfo.maxInstalls,
          'version': AppInfo.version,
        };
      case 'search':
        return _secureSearch((p['q'] ?? '').toString());
      case 'scan':
        final q = (p['q'] ?? '').toString().trim();
        _addLog('اسکن امن از گوشی: $q');
        scanEvents.add(q);
        return _secureSearch(q);
      case 'scan_request':
        final mode = (p['mode'] ?? 'qr').toString();
        _pendingScan = {
          'id': ++_scanReqSeq,
          'mode': mode,
          'requested_at': DateTime.now().toIso8601String(),
        };
        _addLog('درخواست اسکن امن $mode برای گوشی ارسال شد');
        _emit(true, _server?.port ?? 3000);
        return {'ok': true, 'request': _pendingScan};
      case 'scan_pending':
        return {'ok': true, 'request': _pendingScan};
      case 'scan_result':
        final value = (p['value'] ?? '').toString().trim();
        if (value.isNotEmpty) {
          _addLog('اسکن امن از گوشی رسید: $value');
          scanEvents.add(value);
        }
        _pendingScan = null;
        _emit(true, _server?.port ?? 3000);
        return {'ok': true};
      case 'attach':
        return _secureAttach(p);
      case 'sync/pull':
        return _secureSyncPull();
      case 'sync/push':
        return _secureSyncPush(
            (p['rows'] ?? {}) as Map<String, Object?>);
      default:
        return {'ok': false, 'error': 'عملیات ناشناخته: $op'};
    }
  }

  /// v3.6.6 (آیتم ۸) — لاگین مرکزی گوشی روی PC
  /// خروجی: پروفایل کاربر + مجوزهای مؤثر (خود کاربر ∪ گروه‌هایش)؛
  /// هش رمز/نمک هرگز پاسخ نمی‌شود. قفل تلاش ناموفق هم همین‌جا برقرار می‌شود
  /// (۲ دقیقه با رفع باگ آیتم ۶) و زمان باقی‌مانده به گوشی برمی‌گردد.
  static Future<Map<String, Object?>> _secureLogin(Map<String, Object?> p) async {
    final username = (p['username'] ?? '').toString();
    final password = (p['password'] ?? '').toString();
    // v3.7 (بند ۱ پرامپت 3.7) — ورود گوشی با اکانت پیش‌فرض admin/admin ممنوع.
    // گوشی فقط با اکانت‌های واقعی ثبت‌شده در برنامه ویندوزی وارد می‌شود؛
    // تغییر اجباری نام‌کاربری/رمز هم فقط در ویندوز انجام می‌شود و گوشی
    // مجبور به تعویض نیست (must_change_password همیشه false برمی‌گردد).
    if (username.trim().toLowerCase() ==
        AuthService.defaultAdminUsername.toLowerCase()) {
      final stillDefault = await AuthService.adminStillDefault();
      if (stillDefault) {
        return {
          'ok': false,
          'error': 'ورود با admin پیش‌فرض ممنوع است؛ ابتدا در برنامه ویندوزی '
              'نام کاربری و رمز را تغییر دهید.',
          'lock_remaining': 0,
        };
      }
    }
    final (user, err) = await AuthService.login(username, password);
    if (user == null) {
      return {
        'ok': false,
        'error': err.isEmpty ? 'نام کاربری یا رمز عبور اشتباه است' : err,
        // آیتم ۶/۸ — ثانیه باقی‌مانده قفل برای شمارش معکوس روی گوشی
        'lock_remaining': AuthService.lockRemainingSeconds,
      };
    }
    await AuditRepo.log(
        'mobile_login', 'ورود موفق از گوشی (حکم مرکزی): ${user.username}');
    return {
      'ok': true,
      'user': {
        'id': user.id,
        'username': user.username,
        'display_name': user.displayName,
        'role': user.role,
      },
      'perms': user.perms.toList(),
      // v3.7 بند ۱ — تغییر اجباری فقط در ویندوز؛ گوشی اجباری به تعویض ندارد
      'must_change_password': false,
      'lock_remaining': AuthService.lockRemainingSeconds,
    };
  }

  static Future<Map<String, Object?>> _secureSearch(String q) async {
    if (q.trim().isEmpty) {
      return {'ok': false, 'error': 'عبارت جستجو خالی است'};
    }
    final all = await TicketRepo.all();
    final nameMap = await CustomerRepo.nameMap();
    final dbq = await Db.instance();
    final devices = {
      for (final row in await dbq.query('devices'))
        (row['id'] as int): Device.fromMap(row)
    };
    final hits = all.where((t) {
      final cust = nameMap[t.customerId] ?? '';
      final dev = devices[t.deviceId];
      return t.code.contains(q) ||
          (dev?.serial ?? '').contains(q) ||
          cust.contains(q);
    }).take(10).map((t) => <String, Object?>{
          'id': t.id,
          'code': t.code,
          'customer': nameMap[t.customerId] ?? '',
          'model': devices[t.deviceId]?.model ?? '',
          'serial': devices[t.deviceId]?.serial ?? '',
          'status': t.status,
        }).toList();
    return {'ok': true, 'results': hits};
  }

  /// اتچ امن — عکس base64 در پاکت؛ سقف حجم + مسیر امن + پسوند مجاز
  static Future<Map<String, Object?>> _secureAttach(
      Map<String, Object?> p) async {
    final ticketId = int.tryParse('${p['ticket'] ?? ''}');
    final note = (p['note'] ?? '').toString().trim();
    final filename = ((p['filename'] ?? '') as String)
        .replaceAll(RegExp(r'[^\w\.\-ا-ی ]'), '_');
    final b64 = (p['b64'] ?? '').toString();
    if (ticketId == null) {
      return {'ok': false, 'error': 'شناسه سفارش نامعتبر است'};
    }
    if (b64.isEmpty) return {'ok': false, 'error': 'فایل خالی است'};
    if (!FileGuard.extensionAllowed(filename)) {
      return {'ok': false, 'error': 'پسوند فایل مجاز نیست'};
    }
    final bytes = _decodeB64u(b64);
    if (bytes == null || bytes.isEmpty) {
      return {'ok': false, 'error': 'محتوای فایل نامعتبر است'};
    }
    if (!FileGuard.sizeAllowed(bytes.length)) {
      return {'ok': false, 'error': 'فایل بیش از ۲۰ مگابایت است'};
    }
    final dir = await _uploadDir();
    final safe = SafePath.resolve(dir.path, filename) ?? '';
    if (safe.isEmpty) return {'ok': false, 'error': 'نام فایل نامعتبر است'};
    var path = safe;
    var i = 1;
    while (File(path).existsSync()) {
      path = '${safe.replaceAll(RegExp(r'\.\w+$'), '')}_$i'
          '${RegExp(r'\.\w+$').firstMatch(filename)?.group(0) ?? '.jpg'}';
      i++;
    }
    await File(path).writeAsBytes(bytes);
    final db = await Db.instance();
    await db.insert('attachments', {
      'ticket_id': ticketId,
      'path': path,
      'kind': 'photo',
      'note': note.isEmpty ? 'ارسال از موبایل (امن)' : note,
      'created_at': DateTime.now().toIso8601String(),
    });
    _addLog('اتچ امن از گوشی برای سفارش #$ticketId — $filename');
    return {'ok': true, 'path': path};
  }

  static Future<Map<String, Object?>> _secureSyncPull() async {
    // SEC-001 — همان فیلتر امن مسیر قدیمی (users حذف + settings whitelist)
    return syncPullPayload();
  }

  static Future<Map<String, Object?>> _secureSyncPush(
      Map<String, Object?> rows) async {
    // همان موتور idempotent مسیر قدیمی — بازاستفاده از منطق push با فراخوانی
    // مستقیم موتور مشترک (pushRows موتور واقعی سینک است)
    return pushRows(rows);
  }

  /// کلید نشست پایدار: HKDF-SHA256(token، نمک sid) — توکن هرگز منتقل نمی‌شود
  static Future<Uint8List> _sessionKeyFromToken(
      String token, String sid) async {
    final kdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    final key = await kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(token)),
      nonce: utf8.encode('JSH-V3-SEC|$sid'),
      info: utf8.encode('jsh-session-key'),
    );
    return Uint8List.fromList(await key.extractBytes());
  }

  static Future<void> _persistLinkSessions() async {
    try {
      final map = <String, Object?>{};
      _linkSessions.forEach((k, v) => map[k] = v);
      // شمارنده‌ها هم ذخیره می‌شوند تا بعد از ری‌استارت replay ممکن نباشد
      final counters = <String, Object?>{};
      _sidCounters.forEach((k, v) => counters[k] = v);
      await SettingsRepo.set('mobile_link_sessions',
          jsonEncode({'s': map, 'c': counters}));
    } catch (_) {}
  }

  static Future<void> _loadLinkSessions() async {
    try {
      final raw = await SettingsRepo.get('mobile_link_sessions', '');
      if (raw.isEmpty) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final s = (m['s'] ?? {}) as Map<String, dynamic>;
      final c = (m['c'] ?? {}) as Map<String, dynamic>;
      s.forEach((k, v) {
        if (v is Map) {
          _linkSessions[k] = v.cast<String, String>();
        }
      });
      c.forEach((k, v) => _sidCounters[k] = v is int ? v : 0);
    } catch (_) {}
  }

  /// ابطال دستگاه — از صفحه اتصال موبایل
  static Future<void> revokeDevice(String sidOrName) async {
    _sessions.revokeDevice(sidOrName);
    _linkSessions.removeWhere((sid, v) =>
        sid == sidOrName || v['name'] == sidOrName);
    await _persistLinkSessions();
    _addLog('دستگاه «$sidOrName» ابطال شد — دسترسی آن قطع است');
    _emit(true, _server?.port ?? 3000);
  }

  static Uint8List? _decodeB64u(String s) {
    if (s.isEmpty) return null;
    final padded = s.padRight(s.length + ((4 - s.length % 4) % 4), '=');
    try {
      return base64Url.decode(padded);
    } catch (_) {
      return null;
    }
  }

  /// صفحه وضعیت — با مرورگر گوشی هم باز می‌شود تا صحت شبکه سریع‌تر چک شود
  /// K-14 (v3.6.3) — راهنمای مرحله‌به‌مرحله کامل؛ قبلاً فقط یک جمله بود و
  /// کاربر نمی‌دانست قدم بعدی چیست (باگ «فقط می‌گوید آدرس را وارد کنید»)
  static void _statusPage(HttpRequest req) {
    req.response.headers.contentType = ContentType.html;
    req.response.write('''
<!DOCTYPE html><html dir="rtl" lang="fa"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>J.S.H — اتصال موبایل</title></head>
<body style="font-family:Tahoma;text-align:center;padding:24px;line-height:2">
<h2>J.S.H — سرور اتصال موبایل فعال است ✓</h2>
<p style="color:#0a7">آدرس شبکه درست است — گوشی و کامپیوتر به هم می‌رسند.</p>
<p>این صفحه فقط برای آزمایش شبکه است؛ برنامه اصلی روی برنامه موبایل JSH است.</p>
<div style="text-align:right;display:inline-block">
<p><b>قدم بعدی — در برنامه گوشی:</b></p>
<p>۱) برنامه JSH را روی گوشی باز کنید تا صفحه «جفت‌سازی» بیاید.</p>
<p>۲) روی دکمه <b>«اسکن QR جفت‌سازی»</b> بزنید و QR نمایش‌داده‌شده در صفحه
«اتصال موبایل» برنامه ویندوز را اسکن کنید — آدرس و کد خودکار پر می‌شود.</p>
<p>۳) یا به‌جای اسکن، آدرس <b>همین صفحه</b> را در فیلد آدرس بنویسید و
<b>کد جفت‌سازی ۶ رقمی</b> را از صفحه «اتصال موبایل» PC وارد کنید.</p>
<p style="color:#a60">کد جفت‌سازی فقط ۵ دقیقه اعتبار دارد و یک‌بارمصرف است؛
اگر رد شد، روی PC دکمه «کد تازه» را بزنید و دوباره تلاش کنید.</p>
</div>
</body></html>''');
    req.response.close();
  }

  /// جفت‌سازی — کد ۶ رقمی نمایش‌داده‌شده روی PC
  static Future<void> _pair(HttpRequest req) async {
    final b = await _body(req);
    final code = (b['pcCode'] ?? '').toString().trim();
    final name = (b['deviceName'] ?? 'گوشی').toString();
    // K-16 (v3.6.4) — مسیر سازگاری هم از OneTimePairing می‌گذرد: یک‌بارمصرف +
    // انقضای ۵ دقیقه دقیقاً مثل مسیر امن handshake (قبلاً فقط مقایسه رشته
    // بود؛ کد منقضی پذیرفته می‌شد و مصرف، کد را باطل نمی‌کرد)
    if (!_oneTime.consume(code)) {
      _addLog('جفت‌سازی ناموفق — کد نامعتبر/منقضی/مصرف‌شده از $name');
      return _json(req, 401,
          {'ok': false, 'error': 'کد جفت‌سازی اشتباه یا منقضی است'});
    }
    final token = _newToken();
    _tokens.add(token);
    _devices[token] = name;
    // فاز ۳ — جفت‌سازی قدیمی هم نشست امن می‌سازد (سازگاری رو به عقب)
    final sid = _newToken();
    _linkSessions[sid] = {'token': token, 'name': name};
    _sidCounters[sid] = 0;
    await _persistTokens();
    await _persistLinkSessions();
    _addLog('جفت‌سازی موفق: $name — از این پس خودکار وصل می‌شود');
    // نسخه ۳ — فاز ۴ (بند ۲۵): گوشی هم یک «نصب» است — شمارش یکتای دستگاه‌ها
    // روی مرجع ویندوز ثبت می‌شود تا ویندوز و گوشی عدد یکسان ببینند
    final phoneFp = (b['fingerprint'] ?? '').toString().trim();
    if (phoneFp.isNotEmpty) {
      try {
        final count = await LicenseService.registerInstall(phoneFp);
        _addLog('شمارش نصب به‌روز شد: ${toPersianDigits('$count')} از '
            '${toPersianDigits('${AppInfo.maxInstalls}')}');
      } catch (e) {
        _addLog('ثبت نصب گوشی ناموفق: $e');
      }
    }
    _json(req, 200,
        {'ok': true, 'token': token, 'sid': sid, 'version': AppInfo.version});
    // K-16 (v3.6.4) — هم‌خوان با K-11: پس از جفت‌سازی موفق کد تازه صادر
    // می‌شود تا دستگاه بعدی بی‌درنگ بتواند جفت شود
    regeneratePairingCode('جفت‌سازی (مسیر سازگاری) انجام شد — کد تازه صادر شد');
  }

  /// بررسی اعتبار توکن + وضعیت لایسنس PC (مرجع فعال‌سازی گوشی — بند ۴)
  static void _verify(HttpRequest req) {
    final s = AppSession.I;
    final active = s.activationStatus == ActivationStatus.active && !s.locked;
    _json(req, 200, {
      'ok': true,
      'version': AppInfo.version,
      'licensed': active,
      'daysLeft': active ? ActivationService.remainingDays(s.license) : 0,
    });
  }

  /// وضعیت کوتاه برای صفحه اصلی گوشی
  static void _status(HttpRequest req) {
    _json(req, 200, {'ok': true, 'app': AppInfo.appName, 'version': AppInfo.version});
  }

  /// جستجوی سفارش برای اسکن بارکد/QR — q = کد رسید/سریال/تلفن/نام
  static Future<void> _search(HttpRequest req) async {
    final q = (req.uri.queryParameters['q'] ?? '').trim();
    if (q.isEmpty) return _json(req, 400, {'ok': false, 'error': 'عبارت جستجو خالی است'});
    // PERF-008 (v3.6.1) — جستجو با یک کوئری SQL و LIMIT؛ قبلاً کل جدول
    // tickets + devices + customers به حافظه می‌آمد و در حافظه فیلتر می‌شد.
    final db = await Db.instance();
    final like = '%$q%';
    final rows = await db.rawQuery('''
      SELECT t.id AS id, t.code AS code, t.status AS status,
             COALESCE(c.name, '') AS customer,
             COALESCE(d.model, '') AS model,
             COALESCE(d.serial, '') AS serial
      FROM tickets t
      LEFT JOIN customers c ON c.id = t.customer_id
      LEFT JOIN devices d ON d.id = t.device_id
      WHERE t.code LIKE ? OR COALESCE(d.serial, '') LIKE ? OR COALESCE(c.name, '') LIKE ?
      ORDER BY t.id DESC
      LIMIT 10''', [like, like, like]);
    final hits = [
      for (final r in rows)
        {
          'id': r['id'],
          'code': r['code'] ?? '',
          'customer': r['customer'] ?? '',
          'model': r['model'] ?? '',
          'serial': r['serial'] ?? '',
          'status': r['status'] ?? '',
        }
    ];
    _json(req, 200, {'ok': true, 'results': hits});
  }

  /// اسکن بارکد — میان‌بر همان جستجو با ثبت لاگ
  static Future<void> _scan(HttpRequest req) async {
    final q = (req.uri.queryParameters['q'] ?? '').trim();
    _addLog('اسکن از گوشی: $q');
    scanEvents.add(q); // v0.12.5 — برای فرم QR ویندوز
    _search(req);
  }

  /// آپلود عکس/سند برای اتچ سفارش — بدنه خام فایل با هدرهای نام و شناسه
  /// PERF-005 (v3.6.1) — آپلود مستقیماً به دیسک استریم می‌شود با سقف ۳۰MB؛
  /// قبلاً کل بدنه در حافظه جمع می‌شد (بدنه بی‌سقف = توقف برنامه با فایل بزرگ).
  static const int kMaxAttachBytes = 30 * 1024 * 1024;

  static Future<void> _attach(HttpRequest req) async {
    final ticketId = int.tryParse(req.uri.queryParameters['ticket'] ?? '');
    final note = (req.uri.queryParameters['note'] ?? '').trim();
    final filename = (req.headers.value('x-filename') ??
            'mobile_${DateTime.now().millisecondsSinceEpoch}.jpg')
        .replaceAll(RegExp(r'[^\w\.\-ا-ی ]'), '_');
    if (ticketId == null) {
      return _json(req, 400, {'ok': false, 'error': 'شناسه سفارش نامعتبر است'});
    }
    final dir = await _uploadDir();
    final f = File('${dir.path}$platformSep$filename');
    var path = f.path;
    var i = 1;
    while (f.existsSync()) {
      path = '${f.path.replaceAll(RegExp(r'\.\w+$'), '')}_$i'
          '${RegExp(r'\.\w+$').firstMatch(filename)?.group(0) ?? '.jpg'}';
      i++;
    }
    var total = 0;
    IOSink? cleanup;
    try {
      final s = File(path).openWrite();
      cleanup = s;
      await for (final chunk in req) {
        total += chunk.length;
        if (total > kMaxAttachBytes) {
          // سقف فایل — فایل ناقص حذف و خطای 413 برمی‌گردد
          await s.flush();
          await s.close();
          cleanup = null;
          try {
            await File(path).delete();
          } catch (_) {}
          _addLog('اتچ بیش‌حجم از گوشی رد شد (${total ~/ 1024}KB) — سفارش #$ticketId');
          return _json(req, 413, {
            'ok': false,
            'error': 'حجم فایل بیش از ۳۰ مگابایت است'
          });
        }
        s.add(chunk);
      }
      await s.flush();
      await s.close();
      cleanup = null;
    } catch (e) {
      try {
        await cleanup?.flush();
        await cleanup?.close();
      } catch (_) {}
      try {
        await File(path).delete();
      } catch (_) {}
      return _json(req, 500, {'ok': false, 'error': 'ذخیره فایل ناموفق بود: $e'});
    }
    if (total == 0) {
      try {
        await File(path).delete();
      } catch (_) {}
      return _json(req, 400, {'ok': false, 'error': 'فایل خالی است'});
    }
    final db = await Db.instance();
    await db.insert('attachments', {
      'ticket_id': ticketId,
      'path': path,
      'kind': 'photo',
      'note': note.isEmpty ? 'ارسال از موبایل' : note,
      'created_at': DateTime.now().toIso8601String(),
    });
    _addLog('اتچ از گوشی برای سفارش #$ticketId — $filename');
    _json(req, 200, {'ok': true, 'path': path});
  }

  /// SEC-001 (v3.6.1) — کلیدهای مجاز settings در سینک — تک‌منبع سرور و گوشی
  /// (سرویس گوشی هم از همین ثابت استفاده می‌کند تا هر دو طرف هم‌خوان بمانند)
  static const List<String> kSyncSettingKeys = [
    'name',
    'address',
    'phone',
    'email',
    'shop_ein',
    'accessories_list',
    'print_letterhead',
    'pre_invoice_start',
    'invoice_start',
    'reminder_days',
    'logo_note',
  ];

  /// جداولی که سرور برای گوشی می‌فرستد — نسخه ۳ فاز ۴ (بند ۲۶)
  /// SEC-001: جدول users حذف شد — هش رمز و نمک کاربران هرگز به گوشی نمی‌رود
  /// v3.6.6 (آیتم ۸): برگشت‌ها هم به pull اضافه شدند (PC مرجع؛ گوشی هم
  /// برگشت‌های PC را می‌بیند) — گوشی برگشت خودش را push می‌کند.
  static const List<String> kSyncPullTablesServer = [
    'sales_return_items',
    'purchase_return_items',
    'ticket_items',
    'payments',
    'ticket_status_log',
    'invoices',
    'sales_returns',
    'purchase_returns',
    'reminders',
    'warranties',
    'warranty_records',
    'ledger',
    'account_ops',
    'overhead_costs',
    'purchase_items',
    'inventory_moves',
    'attachments',
    'tickets',
    'purchase_invoices',
    'devices',
    'customers',
    'parts',
    'units',
    'vendors',
    'warehouses',
    'cashboxes',
    'bank_accounts',
  ];

  /// کمکی HTTP برای SyncService — GET JSON با توکن
  static Future<Map<String, dynamic>> getJson(String host, String path) async {
    try {
      final r = await _getRaw('http://$host$path');
      return r;
    } catch (e) {
      return {'ok': false, 'error': '$e'};
    }
  }

  /// کمکی HTTP برای SyncService — POST JSON
  static Future<Map<String, dynamic>> postJson(
      String host, String path, Map<String, Object?> data) async {
    try {
      final hc = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      final req = await hc.postUrl(Uri.parse('http://$host$path'));
      final payload = jsonEncode(data);
      final bytes = utf8.encode(payload);
      req.headers.contentType = ContentType.json;
      req.headers.contentLength = bytes.length;
      req.add(bytes);
      final res = await req.close();
      final body = jsonDecode(await res.transform(utf8.decoder).join());
      return {'ok': res.statusCode == 200, 'status': res.statusCode, ...body};
    } catch (e) {
      return {'ok': false, 'error': '$e'};
    }
  }

  static Future<Map<String, dynamic>> _getRaw(String url) async {
    final hc = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    final req = await hc.getUrl(Uri.parse(url));
    final res = await req.close();
    final body = jsonDecode(await res.transform(utf8.decoder).join());
    return {'ok': res.statusCode == 200, 'status': res.statusCode, ...body};
  }

  static String get platformSep => Platform.pathSeparator;

  static Future<Directory> _uploadDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}mobile_uploads');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }
}
