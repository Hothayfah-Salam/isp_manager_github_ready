import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../core/audit.dart';
import '../core/backup_codec.dart';
import '../core/credential_vault.dart';
import '../core/db.dart';
import '../core/legacy_importer.dart';

class RestoreResult {
  final String safetyBackupPath;
  final bool legacy;
  final ImportReport? report;
  const RestoreResult(
    this.safetyBackupPath, {
    this.legacy = false,
    this.report,
  });
}

class BackupService {
  BackupService._();
  static final instance = BackupService._();

  CredentialVault get _vault => CredentialVault.instance;

  static void validatePassword(String password) {
    if (password.length < 8) {
      throw ArgumentError('كلمة مرور النسخة يجب أن تتكون من 8 أحرف على الأقل.');
    }
  }

  static String suggestedFileName([DateTime? now]) {
    final date = now ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'makari_${date.year}${two(date.month)}${two(date.day)}_'
        '${two(date.hour)}${two(date.minute)}.makari-backup';
  }

  /// Whole-file AES-256-GCM backup. Nothing in the file is readable without
  /// the password, including names, phones, credentials and photos.
  Future<Uint8List> createBackup(
    String password, {
    int iterations = defaultIterations,
  }) async {
    validatePassword(password);
    final path = await MakariDb.instance.getDatabasePath();
    final db = await MakariDb.instance.database;
    await db.rawQuery('PRAGMA wal_checkpoint(FULL)');
    final file = File(path);
    if (!await file.exists()) {
      throw StateError('لم يتم العثور على قاعدة بيانات التطبيق.');
    }
    final bytes = await file.readAsBytes();
    final envelope = await _vault.createBackupEnvelope(
      password,
      iterations: iterations,
    );
    final salt = _random(16);
    final passwordKey = await CredentialVault.derivePasswordKey(
      password,
      salt,
      iterations: iterations,
    );
    final backup = await BackupCodec.encryptWithKey(
      databaseBytes: bytes,
      passwordKey: passwordKey,
      salt: salt,
      envelope: envelope.value,
      createdAt: DateTime.now().toUtc().toIso8601String(),
      iterations: iterations,
    );
    await Audit.log(
      db,
      networkId: 0,
      action: 'backup',
      entity: 'backup',
      summary: 'إنشاء نسخة احتياطية مشفرة',
    );
    return backup;
  }

  /// Decrypts and authenticates a v3 backup without touching live data.
  Future<DecodedBackup> decrypt(
    List<int> bytes,
    String password, {
    int? iterations,
  }) async {
    final info = BackupCodec.inspect(bytes);
    if (info.legacy) {
      throw const FormatException(
        'هذه نسخة قديمة. استخدم «استيراد نسخة قديمة».',
      );
    }
    if (info.envelope == null || info.envelope!.isEmpty) {
      throw const FormatException(
        'النسخة الاحتياطية لا تحتوي على مفتاح التطبيق.',
      );
    }
    final header = BackupCodec.header(bytes);
    final rounds =
        iterations ??
        (header['iterations'] as num?)?.toInt() ??
        defaultIterations;
    final salt = header['salt'];
    if (salt is! String) throw const FormatException('ترويسة النسخة تالفة.');
    final dataKey = await CredentialVault.unwrapEnvelope(
      password,
      info.envelope!,
      iterations: rounds,
    );
    final passwordKey = await CredentialVault.derivePasswordKey(
      password,
      base64Decode(salt),
      iterations: rounds,
    );
    return BackupCodec.decryptWithKey(bytes, passwordKey, dataKey);
  }

  /// Checks SQLite integrity and that the file holds the current schema.
  Future<void> validateDatabaseBytes(
    Uint8List bytes, {
    required List<int> dataKey,
  }) async {
    final path = await MakariDb.instance.getDatabasePath();
    final file = File(
      p.join(
        File(path).parent.path,
        'validate_${DateTime.now().microsecondsSinceEpoch}.db',
      ),
    );
    Database? validation;
    try {
      await file.writeAsBytes(bytes, flush: true);
      final passphrase = await CredentialVault.databasePassphraseFor(dataKey);
      validation = await MakariDb.openEncryptedReadOnly(file.path, passphrase);
      // A backup with orphaned references must never reach the live database:
      // this is the strict check, unlike the lenient daily-open path.
      await MakariDb.verifyCurrentSchema(validation, checkForeignKeys: true);
    } on DatabaseException {
      throw const FormatException('تعذر فتح قاعدة البيانات داخل النسخة.');
    } finally {
      if (validation != null) await validation.close();
      if (await file.exists()) await file.delete();
    }
  }

  Future<RestoreResult> restore(List<int> bytes, String password) async {
    final decoded = await decrypt(bytes, password);
    await validateDatabaseBytes(
      decoded.databaseBytes,
      dataKey: decoded.dataKey,
    );
    final safety = await _writeSafetyBackup(password);
    final path = await MakariDb.instance.getDatabasePath();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final staged = File(p.join(File(path).parent.path, 'restore_$stamp.db'));
    final rollback = File(p.join(File(path).parent.path, 'rollback_$stamp.db'));
    final previousKey = await _vault.currentKeyBytes();
    await staged.writeAsBytes(decoded.databaseBytes, flush: true);
    await MakariDb.instance.close();
    try {
      final live = File(path);
      if (await live.exists()) await live.copy(rollback.path);
      await MakariDb.removeSideFiles(path);
      await staged.rename(path);
      await _vault.adoptKey(decoded.dataKey);
      final db = await MakariDb.instance.database;
      await Audit.log(
        db,
        networkId: 0,
        action: 'restore',
        entity: 'backup',
        summary: 'استعادة نسخة احتياطية بتاريخ ${decoded.createdAt}',
      );
      if (await rollback.exists()) await rollback.delete();
      AppEvents.notify();
      return RestoreResult(safety);
    } catch (_) {
      await _rollback(path, rollback, previousKey);
      rethrow;
    } finally {
      if (await staged.exists()) await staged.delete();
    }
  }

  /// Imports a 1.x backup: unwraps its key, adopts it (so encrypted fields
  /// stay readable), then converts the data inside a single transaction.
  Future<RestoreResult> importLegacy(List<int> bytes, String password) async {
    final legacy = BackupCodec.decodeLegacy(bytes);
    final keyBytes = await CredentialVault.unwrapLegacyEnvelope(
      password,
      legacy.keyEnvelope,
    );
    final safety = await _writeSafetyBackup(password);
    final previousKey = await _vault.currentKeyBytes();
    await _vault.adoptKey(keyBytes);
    try {
      final report = await LegacyImporter.instance.import(
        legacy.databaseBytes,
        SecretKey(keyBytes),
      );
      AppEvents.notify();
      return RestoreResult(safety, legacy: true, report: report);
    } catch (_) {
      await _vault.adoptKey(previousKey);
      rethrow;
    }
  }

  Future<void> _rollback(
    String path,
    File rollback,
    List<int> previousKey,
  ) async {
    await MakariDb.instance.close();
    try {
      final live = File(path);
      await MakariDb.removeSideFiles(path);
      if (await rollback.exists()) {
        if (await live.exists()) await live.delete();
        await rollback.rename(path);
      }
      await _vault.adoptKey(previousKey);
      await MakariDb.instance.database;
    } catch (_) {
      // The safety backup file remains available for manual recovery.
    }
  }

  Future<String> _writeSafetyBackup(String password) async {
    final dir = await getApplicationSupportDirectory();
    final backups = Directory(p.join(dir.path, 'backups'));
    await backups.create(recursive: true);
    final stamp = DateTime.now().toIso8601String().replaceAll(
      RegExp(r'[^0-9]'),
      '',
    );
    final path = p.join(backups.path, 'before_restore_$stamp.makari-backup');
    final bytes = await createBackup(password);
    await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }

  static List<int> _random(int n) {
    final r = Random.secure();
    return List<int>.generate(n, (_) => r.nextInt(256));
  }
}
