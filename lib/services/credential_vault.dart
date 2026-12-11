import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Encrypts sensitive local values with AES-256-GCM.
/// The encryption key is held in the platform secure storage, not in SQLite.
class CredentialVault {
  CredentialVault._();

  static const _keyName = 'makari_device_data_key_v1';
  static const _prefix = 'enc:v1:';
  static final FlutterSecureStorage _storage = FlutterSecureStorage();
  static final AesGcm _cipher = AesGcm.with256bits();
  static Future<SecretKey>? _keyFuture;

  static bool isEncrypted(String value) => value.startsWith(_prefix);

  static Future<SecretKey> _loadOrCreateKey() =>
      _keyFuture ??= _loadOrCreateKeyImpl();

  static Future<SecretKey> _loadOrCreateKeyImpl() async {
    var encoded = await _storage.read(key: _keyName);
    if (encoded == null) {
      final generated = await _cipher.newSecretKey();
      final bytes = await generated.extractBytes();
      encoded = base64UrlEncode(bytes);
      await _storage.write(key: _keyName, value: encoded);
      // Read back the persisted value so another app process cannot silently
      // leave this process holding a different key.
      encoded = await _storage.read(key: _keyName);
    }
    if (encoded == null) {
      throw StateError('تعذر الوصول إلى مفتاح تشفير بيانات التطبيق.');
    }
    final bytes = base64Url.decode(base64Url.normalize(encoded));
    if (bytes.length != 32) {
      throw StateError('مفتاح التشفير المخزن غير صالح.');
    }
    return SecretKey(bytes);
  }

  static Future<String> encrypt(String plaintext) async {
    if (plaintext.isEmpty) return plaintext;
    final secretBox = await _cipher.encrypt(
      utf8.encode(plaintext),
      secretKey: await _loadOrCreateKey(),
    );
    final payload = <String>[
      base64UrlEncode(secretBox.nonce),
      base64UrlEncode(secretBox.cipherText),
      base64UrlEncode(secretBox.mac.bytes),
    ].join(':');
    return '$_prefix$payload';
  }

  static Future<String> decrypt(String stored) async {
    if (stored.isEmpty || !isEncrypted(stored)) return stored;
    final parts = stored.substring(_prefix.length).split(':');
    if (parts.length != 3) {
      throw const FormatException('صيغة البيانات المشفرة غير صالحة.');
    }
    final secretBox = SecretBox(
      base64Url.decode(base64Url.normalize(parts[1])),
      nonce: base64Url.decode(base64Url.normalize(parts[0])),
      mac: Mac(base64Url.decode(base64Url.normalize(parts[2]))),
    );
    final clear = await _cipher.decrypt(
      secretBox,
      secretKey: await _loadExistingKey(),
    );
    return utf8.decode(clear);
  }

  static Future<SecretKey> _loadExistingKey() =>
      _keyFuture ??= _loadExistingKeyImpl();

  static Future<SecretKey> _loadExistingKeyImpl() async {
    final encoded = await _storage.read(key: _keyName);
    if (encoded == null) {
      throw StateError(
        'مفتاح التشفير غير موجود. لم تُحذف قاعدة البيانات؛ أعد تثبيت بيانات التطبيق من نسخة احتياطية آمنة أو استرجع المفتاح.',
      );
    }
    final bytes = base64Url.decode(base64Url.normalize(encoded));
    if (bytes.length != 32) {
      throw StateError('مفتاح التشفير المخزن غير صالح.');
    }
    return SecretKey(bytes);
  }
}
