/// v3.6.6 (آیتم ۳ گزارش صاحب برنامه) — «گزینه ذخیره رمز عبور» در فرم ورود
///
/// اگر کاربر تیک «ذخیره رمز عبور» را بزند، نام کاربری/رمز در اجرای بعدی
/// خودکار در فرم پر می‌شود تا هر بار مجبور به تایپ نباشد.
///
/// امنیت: بایت‌های رمز هرگز خام ذخیره نمی‌شوند — با AES-256-GCM رمز می‌شود
/// (همان کتابخانه کانال امن جفت‌سازی) و کلید با HKDF از رشته ثابت برنامه
/// مشتق می‌شود؛ خروجی (nonce + ciphertext + mac) در settings ذخیره می‌شود.
/// این حفاظت در سطح دستگاه است: خروج از نشست یا تغییر رمز باید کش را پاک کند.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../repos.dart';

class SavedLoginService {
  SavedLoginService._();

  static const String _kBlob = 'saved_login_blob';
  static final AesGcm _aes = AesGcm.with256bits();

  static Future<Uint8List> _key() async {
    final kdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    final key = await kdf.deriveKey(
      secretKey: SecretKey(utf8.encode('JSH-saved-login|avrin-segal-bihamta')),
      nonce: utf8.encode('jsh-saved-login-salt'),
      info: utf8.encode('jsh-saved-login-key'),
    );
    return Uint8List.fromList(await key.extractBytes());
  }

  /// ذخیره — هر ذخیره قبلی جایگزین می‌شود
  static Future<void> save(String username, String password) async {
    final key = await _key();
    final nonce = _aes.newNonce();
    final box = await _aes.encrypt(
      utf8.encode(jsonEncode({'u': username, 'p': password})),
      secretKey: SecretKey(key),
      nonce: nonce,
      aad: utf8.encode('jsh-saved-login'),
    );
    await SettingsRepo.set(_kBlob, jsonEncode({
      'n': base64.encode(nonce),
      'c': base64.encode(box.cipherText),
      'm': base64.encode(box.mac.bytes),
    }));
  }

  /// بازیابی — (username, password) یا null
  static Future<(String, String)?> load() async {
    try {
      final raw = await SettingsRepo.get(_kBlob, '');
      if (raw.isEmpty) return null;
      final j = jsonDecode(raw) as Map<String, Object?>;
      Uint8List nb(Object? s) =>
          Uint8List.fromList(base64.decode('$s'));
      final key = await _key();
      final box = await _aes.decrypt(
        SecretBox(nb(j['c']), nonce: nb(j['n']), mac: Mac(nb(j['m']))),
        secretKey: SecretKey(key),
        aad: utf8.encode('jsh-saved-login'),
      );
      final d = jsonDecode(utf8.decode(box)) as Map<String, Object?>;
      final u = '${d['u'] ?? ''}';
      final p = '${d['p'] ?? ''}';
      if (u.isEmpty) return null;
      return (u, p);
    } catch (_) {
      return null;
    }
  }

  /// پاک کردن — هنگام ورود با رمز ذخیره‌نشده یا خروج کاربر
  static Future<void> clear() async {
    try {
      await SettingsRepo.set(_kBlob, '');
    } catch (_) {}
  }
}
