import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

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
  static final Pbkdf2 _keyWrapKdf = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 210000,
    bits: 256,
  );
  static Future<SecretKey>? _keyFuture;
  static Future<SecretKey>? _indexKeyFuture;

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


  /// Deterministic keyed hash used to look records up (duplicate checks)
  /// without storing the value itself. HMAC-SHA256 under a key derived from
  /// the data key, so it cannot be recomputed without the secure-storage key.
  static Future<String> blindIndex(String field, String value) async {
    if (value.isEmpty) return '';
    final key = await (_indexKeyFuture ??= _deriveIndexKey());
    final mac = await Hmac.sha256()
        .calculateMac(utf8.encode('$field\u0000$value'), secretKey: key);
    return mac.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static Future<SecretKey> _deriveIndexKey() async {
    final dataKey = await _loadOrCreateKey();
    final mac = await Hmac.sha256().calculateMac(
      utf8.encode('makari-blind-index-v1'),
      secretKey: dataKey,
    );
    return SecretKey(mac.bytes);
  }

  /// Encrypts binary data (photos). Layout: nonce(12) + ciphertext + mac(16).
  static Future<Uint8List> encryptBytes(List<int> plain) async {
    final box = await _cipher.encrypt(plain, secretKey: await _loadOrCreateKey());
    return Uint8List.fromList(box.concatenation());
  }

  static Future<Uint8List> decryptBytes(List<int> stored) async {
    final box = SecretBox.fromConcatenation(stored,
        nonceLength: 12, macLength: 16, copy: false);
    final clear =
        await _cipher.decrypt(box, secretKey: await _loadExistingKey());
    return Uint8List.fromList(clear);
  }

  /// Wraps the database's AES key with a password-derived key for portable backups.
  static Future<String> createBackupKeyEnvelope(String password) async {
    if (password.length < 8) {
      throw ArgumentError(
          'يجب أن تتكون كلمة مرور النسخة الاحتياطية من 8 أحرف على الأقل.');
    }
    final salt = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    final wrappingKey = await _keyWrapKdf.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
    final keyBytes = await (await _loadOrCreateKey()).extractBytes();
    final box = await _cipher.encrypt(keyBytes, secretKey: wrappingKey);
    return [
      'v1',
      base64UrlEncode(salt),
      base64UrlEncode(box.nonce),
      base64UrlEncode(box.cipherText),
      base64UrlEncode(box.mac.bytes),
    ].join(':');
  }

  /// Restores a wrapped database key after a backup file has been validated.
  static Future<void> restoreBackupKeyEnvelope(
      String password, String envelope) async {
    if (password.length < 8) {
      throw ArgumentError('كلمة مرور النسخة الاحتياطية غير صالحة.');
    }
    final parts = envelope.split(':');
    if (parts.length != 5 || parts.first != 'v1') {
      throw const FormatException('صيغة مفتاح النسخة الاحتياطية غير صالحة.');
    }
    try {
      final salt = base64Url.decode(base64Url.normalize(parts[1]));
      final wrappingKey = await _keyWrapKdf.deriveKey(
        secretKey: SecretKey(utf8.encode(password)),
        nonce: salt,
      );
      final box = SecretBox(
        base64Url.decode(base64Url.normalize(parts[3])),
        nonce: base64Url.decode(base64Url.normalize(parts[2])),
        mac: Mac(base64Url.decode(base64Url.normalize(parts[4]))),
      );
      final keyBytes = await _cipher.decrypt(box, secretKey: wrappingKey);
      if (keyBytes.length != 32) {
        throw const FormatException('مفتاح النسخة الاحتياطية غير صالح.');
      }
      final encoded = base64UrlEncode(keyBytes);
      await _storage.write(key: _keyName, value: encoded);
      _keyFuture = Future.value(SecretKey(keyBytes));
      _indexKeyFuture = null;
    } catch (_) {
      throw const FormatException(
          'كلمة المرور غير صحيحة أو النسخة الاحتياطية تالفة.');
    }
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
