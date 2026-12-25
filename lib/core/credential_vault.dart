import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Storage for the AES key. The production implementation keeps it in the
/// platform key store (Android Keystore / Windows Credential Manager); tests
/// inject an in-memory store.
abstract class SecureKeyStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class PlatformKeyStore implements SecureKeyStore {
  const PlatformKeyStore();
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class MemoryKeyStore implements SecureKeyStore {
  final Map<String, String> values = {};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

class BackupEnvelope {
  final String value;
  final List<int> keyBytes;
  const BackupEnvelope(this.value, this.keyBytes);
}

/// AES-256-GCM encryption of sensitive fields, binary attachments and the
/// whole backup file. Only ciphertext is stored in SQLite.
class CredentialVault {
  CredentialVault({SecureKeyStore? store}) : _store = store ?? const PlatformKeyStore();

  static CredentialVault instance = CredentialVault();

  /// Restores the production vault after tests injected another one.
  void resetForTesting() {
    instance = CredentialVault();
  }

  static const keyName = 'makari_v2_data_key';
  static const _prefix = 'enc:v2:';
  static const kdfIterations = 210000;

  final SecureKeyStore _store;
  final AesGcm _cipher = AesGcm.with256bits();
  SecretKey? _key;

  static bool isEncrypted(String value) => value.startsWith(_prefix);

  Future<SecretKey> _loadOrCreateKey() async {
    final cached = _key;
    if (cached != null) return cached;
    var encoded = await _store.read(keyName);
    if (encoded == null) {
      final generated = await _cipher.newSecretKey();
      encoded = base64UrlEncode(await generated.extractBytes());
      await _store.write(keyName, encoded);
      // Read back so a failed write cannot silently leave another key in use.
      encoded = await _store.read(keyName);
    }
    return _adopt(encoded);
  }

  Future<SecretKey> _loadExistingKey() async {
    final cached = _key;
    if (cached != null) return cached;
    final encoded = await _store.read(keyName);
    if (encoded == null) {
      throw StateError('مفتاح التشفير غير موجود على هذا الجهاز. '
          'استعد نسخة احتياطية لإرجاع بيانات التطبيق.');
    }
    return _adopt(encoded);
  }

  Future<SecretKey> _adopt(String? encoded) async {
    if (encoded == null) {
      throw StateError('تعذر الوصول إلى مفتاح تشفير بيانات التطبيق.');
    }
    final bytes = base64Url.decode(base64Url.normalize(encoded));
    if (bytes.length != 32) {
      throw StateError('مفتاح التشفير المخزن غير صالح.');
    }
    _key = SecretKey(bytes);
    return _key!;
  }

  /// Installs the key carried by a restored backup.
  Future<void> adoptKey(List<int> bytes) async {
    if (bytes.length != 32) {
      throw const FormatException('مفتاح النسخة الاحتياطية غير صالح.');
    }
    await _store.write(keyName, base64UrlEncode(bytes));
    _key = SecretKey(bytes);
  }

  /// Whether the installation still has the master key required by SQLCipher.
  Future<bool> hasStoredKey() async =>
      _key != null || await _store.read(keyName) != null;

  /// Permanently deletes the master key. Call only after deleting the encrypted
  /// database and its side files; clearing rows does not make key deletion safe.
  Future<void> forgetCachedKey() async {
    _key = null;
    await _store.delete(keyName);
  }

  Future<List<int>> currentKeyBytes() async =>
      (await _loadOrCreateKey()).extractBytes();

  /// A domain-separated SQLCipher passphrase derived from the secure master
  /// key. The database key is never written to a file or stored as plaintext.
  Future<String> sqlCipherPassphrase() async =>
      databasePassphraseFor(await currentKeyBytes());

  static Future<String> databasePassphraseFor(List<int> dataKey) async {
    if (dataKey.length != 32) {
      throw const FormatException('مفتاح قاعدة البيانات غير صالح.');
    }
    final mac = await Hmac.sha256().calculateMac(
      utf8.encode('makari-sqlcipher-database-key-v1'),
      secretKey: SecretKey(dataKey),
    );
    return mac.bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  Future<String> encrypt(String plaintext) async {
    if (plaintext.isEmpty) return plaintext;
    return encryptWith(await _loadOrCreateKey(), plaintext);
  }

  Future<String> decrypt(String stored) async {
    if (stored.isEmpty || !isEncrypted(stored)) return stored;
    return decryptWith(await _loadExistingKey(), stored);
  }

  /// Deterministic keyed hash for duplicate lookups without storing the value.
  Future<String> blindIndex(String field, String value) async {
    if (value.isEmpty) return '';
    final key = await _loadOrCreateKey();
    return blindIndexWith(key, field, value);
  }

  static Future<String> blindIndexWith(
      SecretKey dataKey, String field, String value) async {
    if (value.isEmpty) return '';
    final derived = await Hmac.sha256()
        .calculateMac(utf8.encode('makari-blind-index-v2'), secretKey: dataKey);
    final mac = await Hmac.sha256().calculateMac(
        utf8.encode('$field\u0000$value'), secretKey: SecretKey(derived.bytes));
    return mac.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Layout: nonce(12) + ciphertext + mac(16).
  Future<Uint8List> encryptBytes(List<int> plain) async =>
      Uint8List.fromList((await _cipher.encrypt(plain,
              secretKey: await _loadOrCreateKey()))
          .concatenation());

  Future<Uint8List> decryptBytes(List<int> stored) async => Uint8List.fromList(
      await _cipher.decrypt(
          SecretBox.fromConcatenation(stored, nonceLength: 12, macLength: 16),
          secretKey: await _loadExistingKey()));

  // -- Password derived wrapping -------------------------------------------

  static Future<SecretKey> derivePasswordKey(String password, List<int> salt,
      {int iterations = kdfIterations}) {
    final kdf =
        Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256);
    return kdf.deriveKey(
        secretKey: SecretKey(utf8.encode(password)), nonce: salt);
  }

  static Future<String> encodeEnvelope(String password, SecretKey passwordKey,
          SecretKey dataKey, List<int> salt) =>
      _wrap(password, passwordKey, dataKey, salt);

  static Future<SecretKey> unwrapPasswordKey(String password, List<int> salt,
          {int iterations = kdfIterations}) =>
      derivePasswordKey(password, salt, iterations: iterations);

  /// v2:base64(salt):base64(nonce):base64(cipher):base64(mac)
  static Future<String> _wrap(String password, SecretKey wrappingKey,
      SecretKey dataKey, List<int> salt) async {
    final keyBytes = await dataKey.extractBytes();
    final box =
        await AesGcm.with256bits().encrypt(keyBytes, secretKey: wrappingKey);
    return [
      'v2',
      base64UrlEncode(salt),
      base64UrlEncode(box.nonce),
      base64UrlEncode(box.cipherText),
      base64UrlEncode(box.mac.bytes),
    ].join(':');
  }

  /// Creates the current data key (generating one if necessary) and wraps it
  /// with a password for a portable backup.
  Future<BackupEnvelope> createBackupEnvelope(String password,
      {int iterations = kdfIterations}) async {
    final salt = _randomBytes(16);
    final wrappingKey = await derivePasswordKey(password, salt,
        iterations: iterations);
    final dataKey = await _loadOrCreateKey();
    final value = await _wrap(password, wrappingKey, dataKey, salt);
    return BackupEnvelope(value, await dataKey.extractBytes());
  }

  /// Unwraps a key envelope without touching the stored key. Throws when the
  /// password is wrong or the envelope is malformed.
  static Future<List<int>> unwrapEnvelope(String password, String envelope,
      {int iterations = kdfIterations}) async {
    final parts = envelope.split(':');
    if (parts.length != 5 || parts[0] != 'v2') {
      throw const FormatException('صيغة مفتاح النسخة الاحتياطية غير صالحة.');
    }
    try {
      final salt = base64Url.decode(base64Url.normalize(parts[1]));
      final wrappingKey =
          await derivePasswordKey(password, salt, iterations: iterations);
      final box = SecretBox(
        base64Url.decode(base64Url.normalize(parts[3])),
        nonce: base64Url.decode(base64Url.normalize(parts[2])),
        mac: Mac(base64Url.decode(base64Url.normalize(parts[4]))),
      );
      final clear = await AesGcm.with256bits()
          .decrypt(box, secretKey: wrappingKey);
      if (clear.length != 32) {
        throw const FormatException('مفتاح النسخة الاحتياطية غير صالح.');
      }
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const FormatException('كلمة المرور غير صحيحة أو المفتاح تالف.');
    }
  }

  /// Same as [unwrapEnvelope] but for the 1.x envelope layout
  /// `v1:salt:nonce:cipher:mac`, used only to import old backups.
  static Future<List<int>> unwrapLegacyEnvelope(
      String password, String envelope) async {
    final parts = envelope.split(':');
    if (parts.length != 5 || parts[0] != 'v1') {
      throw const FormatException('صيغة مفتاح النسخة القديمة غير صالحة.');
    }
    try {
      final salt = base64Url.decode(base64Url.normalize(parts[1]));
      final wrappingKey = await derivePasswordKey(password, salt,
          iterations: 210000);
      final box = SecretBox(
        base64Url.decode(base64Url.normalize(parts[3])),
        nonce: base64Url.decode(base64Url.normalize(parts[2])),
        mac: Mac(base64Url.decode(base64Url.normalize(parts[4]))),
      );
      final clear = await AesGcm.with256bits()
          .decrypt(box, secretKey: wrappingKey);
      if (clear.length != 32) {
        throw const FormatException('مفتاح النسخة القديمة غير صالح.');
      }
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const FormatException('كلمة المرور غير صحيحة أو النسخة القديمة تالفة.');
    }
  }

  // -- Static helpers used by the legacy importer ---------------------------

  static Future<String> encryptWith(SecretKey key, String plaintext) async {
    if (plaintext.isEmpty) return plaintext;
    final box =
        await AesGcm.with256bits().encrypt(utf8.encode(plaintext), secretKey: key);
    return '$_prefix${base64UrlEncode(box.nonce)}:'
        '${base64UrlEncode(box.cipherText)}:${base64UrlEncode(box.mac.bytes)}';
  }

  static Future<String> decryptWith(SecretKey key, String stored) async {
    if (stored.isEmpty || !isEncrypted(stored)) return stored;
    final parts = stored.substring(_prefix.length).split(':');
    if (parts.length != 3) {
      throw const FormatException('صيغة البيانات المشفرة غير صالحة.');
    }
    final box = SecretBox(
      base64Url.decode(base64Url.normalize(parts[1])),
      nonce: base64Url.decode(base64Url.normalize(parts[0])),
      mac: Mac(base64Url.decode(base64Url.normalize(parts[2]))),
    );
    final clear = await AesGcm.with256bits().decrypt(box, secretKey: key);
    return utf8.decode(clear);
  }

  static Future<Uint8List> decryptBytesWith(SecretKey key, List<int> stored) async =>
      Uint8List.fromList(await AesGcm.with256bits().decrypt(
          SecretBox.fromConcatenation(stored, nonceLength: 12, macLength: 16),
          secretKey: key));

  static const _legacyPrefix = 'enc:v1:';

  /// Decrypts a value written by the 1.x line (`enc:v1:`). Plain values are
  /// returned unchanged. Used only by the legacy importer.
  static Future<String> decryptLegacyValue(SecretKey key, String stored) async {
    if (!stored.startsWith(_legacyPrefix)) return stored;
    final parts = stored.substring(_legacyPrefix.length).split(':');
    if (parts.length != 3) {
      throw const FormatException('صيغة البيانات القديمة المشفرة غير صالحة.');
    }
    final box = SecretBox(
      base64Url.decode(base64Url.normalize(parts[1])),
      nonce: base64Url.decode(base64Url.normalize(parts[0])),
      mac: Mac(base64Url.decode(base64Url.normalize(parts[2]))),
    );
    final clear = await AesGcm.with256bits().decrypt(box, secretKey: key);
    return utf8.decode(clear);
  }

  static List<int> _randomBytes(int length) {
    final random = Random.secure();
    return List<int>.generate(length, (_) => random.nextInt(256));
  }
}
