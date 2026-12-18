import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'credential_vault.dart';
import 'db_helper.dart';

class BackupPackage {
  final Uint8List databaseBytes;
  final String keyEnvelope;
  final String createdAt;
  const BackupPackage(
      {required this.databaseBytes,
      required this.keyEnvelope,
      required this.createdAt});
}

class BackupService {
  BackupService._();
  static final instance = BackupService._();
  static const _format = 'makari-network-backup-v1';

  Future<Uint8List> createBackup(String password) async {
    final envelope = await CredentialVault.createBackupKeyEnvelope(password);
    final db = await DbHelper.instance.database;
    await db.rawQuery('PRAGMA wal_checkpoint(FULL)');
    final path = await DbHelper.instance.getDatabasePath();
    await DbHelper.instance.closeDatabase();
    try {
      final source = File(path);
      if (!await source.exists())
        throw StateError('لم يتم العثور على قاعدة بيانات التطبيق.');
      final databaseBytes = await source.readAsBytes();
      final package = jsonEncode({
        'format': _format,
        'createdAt': DateTime.now().toIso8601String(),
        'database': base64Encode(databaseBytes),
        'keyEnvelope': envelope,
      });
      return Uint8List.fromList(utf8.encode(package));
    } finally {
      await DbHelper.instance.database;
    }
  }

  Future<BackupPackage> validateBackup(List<int> bytes) async {
    late Map<String, dynamic> document;
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map<String, dynamic> || decoded['format'] != _format) {
        throw const FormatException(
            'هذا الملف ليس نسخة احتياطية معروفة لمكاري سوفت.');
      }
      document = decoded;
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('تعذر قراءة ملف النسخة الاحتياطية.');
    }
    final encodedDatabase = document['database'];
    final envelope = document['keyEnvelope'];
    if (encodedDatabase is! String || envelope is! String || envelope.isEmpty) {
      throw const FormatException('النسخة الاحتياطية غير مكتملة.');
    }
    late Uint8List databaseBytes;
    try {
      databaseBytes = Uint8List.fromList(base64Decode(encodedDatabase));
    } catch (_) {
      throw const FormatException('بيانات قاعدة البيانات في النسخة تالفة.');
    }
    await _validateSqlite(databaseBytes);
    return BackupPackage(
        databaseBytes: databaseBytes,
        keyEnvelope: envelope,
        createdAt: (document['createdAt'] ?? '').toString());
  }

  Future<void> _validateSqlite(Uint8List bytes) async {
    final currentPath = await DbHelper.instance.getDatabasePath();
    final tempPath =
        '$currentPath.validate_${DateTime.now().microsecondsSinceEpoch}';
    final file = File(tempPath);
    await file.writeAsBytes(bytes, flush: true);
    Database? validationDb;
    try {
      validationDb = await databaseFactory.openDatabase(tempPath,
          options: OpenDatabaseOptions(readOnly: true));
      final integrity = await validationDb.rawQuery('PRAGMA integrity_check');
      if (integrity.isEmpty ||
          integrity.first.values.first.toString().toLowerCase() != 'ok') {
        throw const FormatException(
            'فشل فحص سلامة قاعدة البيانات داخل النسخة.');
      }
      final rows = await validationDb
          .rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'");
      final tables = rows.map((row) => row['name'].toString()).toSet();
      const required = {
        'networks',
        'devices',
        'purchases',
        'ready_devices',
        'material_usages',
        'distribution_areas',
        'distribution_points',
        'point_assets',
        'switch_ports',
        'switch_broadcast_links'
      };
      if (!tables.containsAll(required))
        throw const FormatException(
            'قاعدة البيانات لا تحتوي جميع جداول التطبيق المطلوبة.');
      final version = await validationDb.rawQuery('PRAGMA user_version');
      final userVersion =
          version.isEmpty ? 0 : (version.first.values.first as num).toInt();
      if (userVersion < 10 || userVersion > 10)
        throw FormatException('إصدار قاعدة البيانات غير مدعوم: $userVersion.');
    } finally {
      if (validationDb != null) await validationDb.close();
      if (await file.exists()) await file.delete();
    }
  }

  Future<String> restoreBackup(BackupPackage backup, String password) async {
    // Password authentication happens before the live database is touched.
    final verification = await _unwrapKeyOnly(password, backup.keyEnvelope);
    if (verification.length != 32)
      throw const FormatException('كلمة المرور غير صحيحة أو المفتاح تالف.');

    final path = await DbHelper.instance.getDatabasePath();
    final live = File(path);
    final directory = live.parent;
    final stamp =
        DateTime.now().toIso8601String().replaceAll(RegExp(r'[^0-9]'), '');
    final safetyCopyPath = p.join(
        directory.path, 'isp_devices_before_restore_$stamp.makari-backup');
    final rollbackPath = '$path.rollback_$stamp';
    final safetyBytes = await createBackup(password);
    await File(safetyCopyPath).writeAsBytes(safetyBytes, flush: true);
    final stagedPath = '$path.restore_$stamp';
    final staged = File(stagedPath);
    await staged.writeAsBytes(backup.databaseBytes, flush: true);

    final db = await DbHelper.instance.database;
    await db.rawQuery('PRAGMA wal_checkpoint(FULL)');
    await DbHelper.instance.closeDatabase();
    try {
      if (await live.exists()) await live.copy(rollbackPath);
      if (await live.exists()) await live.delete();
      await staged.rename(path);
      try {
        await CredentialVault.restoreBackupKeyEnvelope(
            password, backup.keyEnvelope);
      } catch (_) {
        if (await live.exists()) await live.delete();
        final rollback = File(rollbackPath);
        if (await rollback.exists()) await rollback.copy(path);
        rethrow;
      }
      await DbHelper.instance.database;
      final rollback = File(rollbackPath);
      if (await rollback.exists()) await rollback.delete();
      return safetyCopyPath;
    } catch (_) {
      if (await staged.exists()) await staged.delete();
      final rollback = File(rollbackPath);
      if (await rollback.exists()) {
        if (await live.exists()) await live.delete();
        await rollback.copy(path);
        try {
          final previous =
              await validateBackup(await File(safetyCopyPath).readAsBytes());
          await CredentialVault.restoreBackupKeyEnvelope(
              password, previous.keyEnvelope);
        } catch (_) {
          // Preserve the original operation error; the portable safety backup remains available.
        }
      }
      await DbHelper.instance.database;
      rethrow;
    }
  }

  Future<Uint8List> _unwrapKeyOnly(String password, String envelope) async {
    // Validate key/password without changing the active key or database.
    final parts = envelope.split(':');
    if (parts.length != 5 || parts.first != 'v1')
      throw const FormatException('صيغة مفتاح النسخة الاحتياطية غير صالحة.');
    try {
      final salt = base64Url.decode(base64Url.normalize(parts[1]));
      final cipher = AesGcm.with256bits();
      final kdf =
          Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 210000, bits: 256);
      final wrappingKey = await kdf.deriveKey(
          secretKey: SecretKey(utf8.encode(password)), nonce: salt);
      final box = SecretBox(base64Url.decode(base64Url.normalize(parts[3])),
          nonce: base64Url.decode(base64Url.normalize(parts[2])),
          mac: Mac(base64Url.decode(base64Url.normalize(parts[4]))));
      return Uint8List.fromList(
          await cipher.decrypt(box, secretKey: wrappingKey));
    } catch (_) {
      throw const FormatException(
          'كلمة المرور غير صحيحة أو مفتاح النسخة تالف.');
    }
  }
}
