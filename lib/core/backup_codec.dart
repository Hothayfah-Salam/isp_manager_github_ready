import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'schema.dart';

/// Whole-file encrypted backup.
///
/// Layout: magic `MKBK3\n`, 4-byte big-endian header length, UTF-8 JSON
/// header, AES-256-GCM ciphertext of the SQLite file, 16-byte GCM tag.
/// Nothing inside the file (names, phones, passwords, device credentials or
/// photos) is readable without the backup password.
const List<int> backupMagic = [0x4D, 0x4B, 0x42, 0x4B, 0x33, 0x0A];
const String backupFormat = 'makari-network-backup-v3';
const int defaultIterations = 210000;

class BackupInfo {
  final bool legacy;
  final String createdAt;
  final String appVersion;
  final int? schemaVersion;
  final String? envelope;
  const BackupInfo({
    required this.legacy,
    required this.createdAt,
    this.appVersion = '',
    this.schemaVersion,
    this.envelope,
  });
}

class DecodedBackup {
  final Uint8List databaseBytes;
  final String createdAt;
  final List<int> dataKey;
  const DecodedBackup(
      {required this.databaseBytes, required this.createdAt, required this.dataKey});
}

class LegacyBackup {
  final Uint8List databaseBytes;
  final String createdAt;
  final String keyEnvelope;
  const LegacyBackup(
      {required this.databaseBytes, required this.createdAt, required this.keyEnvelope});
}

bool _startsWith(List<int> bytes, List<int> prefix) {
  if (bytes.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (bytes[i] != prefix[i]) return false;
  }
  return true;
}

class BackupCodec {
  static final _legacyMagic = utf8.encode('MKBK2\n');

  static Uint8List encode({
    required List<int> databaseBytes,
    required List<int> salt,
    required List<int> nonce,
    required List<int> cipherText,
    required List<int> mac,
    required String envelope,
    required String createdAt,
    String appVersion = '2.0.0',
    int iterations = defaultIterations,
  }) {
    final header = utf8.encode(jsonEncode({
      'format': backupFormat,
      'app': 'makari_networks',
      'appVersion': appVersion,
      'schemaVersion': schemaVersion,
      'createdAt': createdAt,
      'cipher': 'aes-256-gcm',
      'kdf': 'pbkdf2-hmac-sha256',
      'iterations': iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'dbLength': cipherText.length,
      'envelope': envelope,
    }));
    final out = BytesBuilder(copy: false)
      ..add(backupMagic)
      ..add((ByteData(4)..setUint32(0, header.length)).buffer.asUint8List())
      ..add(header)
      ..add(cipherText)
      ..add(mac);
    return out.toBytes();
  }

  /// Encrypts [databaseBytes] with a password key. [passwordKey] is derived
  /// with PBKDF2 outside this method so tests can use fewer iterations.
  static Future<Uint8List> encryptWithKey({
    required List<int> databaseBytes,
    required SecretKey passwordKey,
    required List<int> salt,
    required String envelope,
    required String createdAt,
    int iterations = defaultIterations,
  }) async {
    final box = await AesGcm.with256bits()
        .encrypt(databaseBytes, secretKey: passwordKey);
    return encode(
      databaseBytes: databaseBytes,
      salt: salt,
      nonce: box.nonce,
      cipherText: box.cipherText,
      mac: box.mac.bytes,
      envelope: envelope,
      createdAt: createdAt,
      iterations: iterations,
    );
  }

  static bool isEncryptedBackup(List<int> bytes) => _startsWith(bytes, backupMagic);

  static bool isLegacyBackup(List<int> bytes) =>
      _startsWith(bytes, _legacyMagic) ||
      (bytes.isNotEmpty && bytes.first == 0x7B); // '{'

  /// The authenticated-when-decrypted clear header of a v3 backup.
  static Map<String, dynamic> header(List<int> bytes) => _readHeader(bytes);

  static Map<String, dynamic> _readHeader(List<int> bytes) {
    if (bytes.length < backupMagic.length + 4) {
      throw const FormatException('ملف النسخة الاحتياطية مقطوع أو تالف.');
    }
    final view = ByteData.sublistView(
        bytes is Uint8List ? bytes : Uint8List.fromList(bytes));
    final length = view.getUint32(backupMagic.length);
    final start = backupMagic.length + 4;
    if (length == 0 || length > 64 * 1024 || start + length + 16 > bytes.length) {
      throw const FormatException('ترويسة النسخة الاحتياطية تالفة.');
    }
    late Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes.sublist(start, start + length)));
    } catch (_) {
      throw const FormatException('ترويسة النسخة الاحتياطية تالفة.');
    }
    if (decoded is! Map<String, dynamic> || decoded['format'] != backupFormat) {
      throw const FormatException('صيغة النسخة الاحتياطية غير معروفة.');
    }
    return decoded;
  }

  /// Reads the clear-text header (no password needed).
  static BackupInfo inspect(List<int> input) {
    final bytes = input is Uint8List ? input : Uint8List.fromList(input);
    if (isEncryptedBackup(bytes)) {
      final header = _readHeader(bytes);
      return BackupInfo(
        legacy: false,
        createdAt: (header['createdAt'] ?? '').toString(),
        appVersion: (header['appVersion'] ?? '').toString(),
        schemaVersion: (header['schemaVersion'] as num?)?.toInt(),
        envelope: header['envelope']?.toString(),
      );
    }
    if (_startsWith(bytes, _legacyMagic)) {
      final view = ByteData.sublistView(bytes);
      final length = view.getUint32(_legacyMagic.length);
      final start = _legacyMagic.length + 4;
      if (length == 0 || start + length > bytes.length) {
        throw const FormatException('ترويسة النسخة القديمة تالفة.');
      }
      final header = jsonDecode(
              utf8.decode(bytes.sublist(start, start + length)))
          as Map<String, dynamic>;
      return BackupInfo(
        legacy: true,
        createdAt: (header['createdAt'] ?? '').toString(),
        envelope: header['keyEnvelope']?.toString(),
      );
    }
    if (isLegacyBackup(bytes)) {
      try {
        final doc = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
        if (doc['format'] != 'makari-network-backup-v1') {
          throw const FormatException('صيغة النسخة غير معروفة.');
        }
        return BackupInfo(
          legacy: true,
          createdAt: (doc['createdAt'] ?? '').toString(),
          envelope: doc['keyEnvelope']?.toString(),
        );
      } on FormatException {
        rethrow;
      } catch (_) {
        throw const FormatException('ملف النسخة القديمة تالف.');
      }
    }
    throw const FormatException('هذا الملف ليس نسخة احتياطية لمكاري سوفت.');
  }

  /// Decrypts and authenticates a v3 backup. Any modification of the file is
  /// detected by AES-GCM and rejected.
  static Future<DecodedBackup> decryptWithKey(
      List<int> input, SecretKey passwordKey, List<int> dataKey) async {
    final bytes = input is Uint8List ? input : Uint8List.fromList(input);
    final header = _readHeader(bytes);
    final length = header['dbLength'] as int?;
    final view = ByteData.sublistView(bytes);
    final headerLength = view.getUint32(backupMagic.length);
    final bodyStart = backupMagic.length + 4 + headerLength;
    if (length == null || bodyStart + length + 16 != bytes.length) {
      throw const FormatException('حجم النسخة لا يطابق الملف (ملف مقطوع أو تالف).');
    }
    final cipherText = Uint8List.sublistView(bytes, bodyStart, bodyStart + length);
    final mac = Uint8List.sublistView(bytes, bodyStart + length);
    final nonce = base64Decode(header['nonce'].toString());
    try {
      final clear = await AesGcm.with256bits().decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
        secretKey: passwordKey,
      );
      return DecodedBackup(
        databaseBytes: Uint8List.fromList(clear),
        createdAt: (header['createdAt'] ?? '').toString(),
        dataKey: dataKey,
      );
    } on SecretBoxAuthenticationError {
      throw const FormatException('كلمة المرور غير صحيحة أو الملف مُعدَّل.');
    }
  }

  /// Extracts the raw database and key envelope of a 1.x backup. The caller
  /// unwraps the envelope with the password.
  static LegacyBackup decodeLegacy(List<int> input) {
    final bytes = input is Uint8List ? input : Uint8List.fromList(input);
    if (_startsWith(bytes, _legacyMagic)) {
      final view = ByteData.sublistView(bytes);
      final length = view.getUint32(_legacyMagic.length);
      final start = _legacyMagic.length + 4;
      if (length == 0 || start + length > bytes.length) {
        throw const FormatException('ترويسة النسخة القديمة تالفة.');
      }
      final header = jsonDecode(
              utf8.decode(bytes.sublist(start, start + length)))
          as Map<String, dynamic>;
      final dbLength = header['dbLength'] as int?;
      final envelope = header['keyEnvelope']?.toString();
      if (dbLength == null || envelope == null || envelope.isEmpty) {
        throw const FormatException('النسخة القديمة غير مكتملة.');
      }
      if (start + length + dbLength != bytes.length) {
        throw const FormatException('حجم النسخة القديمة لا يطابق الملف.');
      }
      return LegacyBackup(
        databaseBytes: Uint8List.sublistView(bytes, start + length),
        createdAt: (header['createdAt'] ?? '').toString(),
        keyEnvelope: envelope,
      );
    }
    try {
      final doc = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      final db = doc['database'] as String?;
      final envelope = doc['keyEnvelope'] as String?;
      if (db == null || envelope == null || envelope.isEmpty) {
        throw const FormatException('النسخة القديمة غير مكتملة.');
      }
      return LegacyBackup(
        databaseBytes: Uint8List.fromList(base64Decode(db)),
        createdAt: (doc['createdAt'] ?? '').toString(),
        keyEnvelope: envelope,
      );
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('تعذر قراءة النسخة القديمة.');
    }
  }
}
