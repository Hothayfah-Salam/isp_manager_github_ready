import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:makari_networks/core/credential_vault.dart';
import 'package:makari_networks/core/db.dart';
import 'package:makari_networks/core/schema.dart';
import 'package:makari_networks/services/backup_service.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory directory;
  late Directory supportDirectory;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    CredentialVault.instance = CredentialVault(store: MemoryKeyStore());
    directory = await Directory.systemTemp.createTemp('makari_sqlcipher_');
    supportDirectory = Directory('${directory.path}/support');
    await supportDirectory.create(recursive: true);
    PathProviderPlatform.instance = _TestPathProvider(supportDirectory.path);
    MakariDb.initPlatform();
  });

  tearDown(() async {
    await MakariDb.instance.close();
    if (await directory.exists()) await directory.delete(recursive: true);
    CredentialVault.instance = CredentialVault(store: MemoryKeyStore());
  });

  test('new databases are SQLCipher encrypted and reject a wrong key', () async {
    final path = '${directory.path}/fresh.db';
    final db = await MakariDb.instance.openForTesting(path);
    await db.insert('networks', {
      'uuid': 'encrypted-network',
      'name': 'شبكة مشفرة',
      'createdAt': DateTime.utc(2026).toIso8601String(),
      'updatedAt': DateTime.utc(2026).toIso8601String(),
    });
    await db.rawQuery('PRAGMA wal_checkpoint(FULL)');

    final bytes = await File(path).readAsBytes();
    expect(_hasPlainSqliteHeader(bytes), isFalse);
    expect(await db.rawQuery('PRAGMA cipher_version'), isNotEmpty);

    final dataKey = await CredentialVault.instance.currentKeyBytes();
    final passphrase = await CredentialVault.databasePassphraseFor(dataKey);
    final reopened = await MakariDb.openEncryptedReadOnly(path, passphrase);
    expect((await reopened.query('networks')).single['name'], 'شبكة مشفرة');
    await reopened.close();

    Database? wrongKeyDb;
    try {
      wrongKeyDb = await MakariDb.openEncryptedReadOnly(path, 'incorrect-key');
      await expectLater(
        wrongKeyDb.rawQuery("SELECT name FROM sqlite_master"),
        throwsA(anything),
      );
    } finally {
      await wrongKeyDb?.close();
    }
  });

  test('a missing secure key never replaces the key or modifies an encrypted DB',
      () async {
    final path = '${directory.path}/key-loss.db';
    await MakariDb.instance.openForTesting(path);
    await MakariDb.instance.close();
    final before = await File(path).readAsBytes();
    await CredentialVault.instance.forgetCachedKey();

    await expectLater(
      MakariDb.instance.openForTesting(path),
      throwsA(isA<StateError>()),
    );
    expect(await File(path).readAsBytes(), before);
  });

  test('plaintext v2 database is exported, verified, and atomically replaced',
      () async {
    final path = '${directory.path}/legacy-v2.db';
    final plaintext = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: schemaVersion,
          onCreate: (db, version) async {
            await db.execute(createSchemaSql);
            await db.execute(syncTriggersSql());
            await db.insert('meta', {'key': 'schema_version', 'value': '$schemaVersion'});
          },
        ));
    await plaintext.insert('networks', {
      'uuid': 'preserved-network',
      'name': 'شبكة قبل التشفير',
      'createdAt': DateTime.utc(2026).toIso8601String(),
      'updatedAt': DateTime.utc(2026).toIso8601String(),
    });
    await plaintext.close();
    expect(_hasPlainSqliteHeader(await File(path).readAsBytes()), isTrue);

    final encrypted = await MakariDb.instance.openForTesting(path);
    expect((await encrypted.query('networks')).single['name'], 'شبكة قبل التشفير');
    await encrypted.rawQuery('PRAGMA wal_checkpoint(FULL)');
    expect(_hasPlainSqliteHeader(await File(path).readAsBytes()), isFalse);
    expect(await File('$path.makari-plaintext-migration-backup').exists(), isFalse);
    expect(await File('$path.makari-sqlcipher-staged').exists(), isFalse);
    await MakariDb.verifyCurrentSchema(encrypted);
  });

  test('backup validation and restore preserve whole-file SQLCipher encryption',
      () async {
    const password = 'backup-password-2026';
    final path = '${directory.path}/restore.db';
    final original = await MakariDb.instance.openForTesting(path);
    await original.insert('networks', {
      'uuid': 'backup-network',
      'name': 'شبكة محفوظة',
      'createdAt': DateTime.utc(2026).toIso8601String(),
      'updatedAt': DateTime.utc(2026).toIso8601String(),
    });
    await original.rawQuery('PRAGMA wal_checkpoint(FULL)');
    final originalKey = await CredentialVault.instance.currentKeyBytes();
    final backup = await BackupService.instance.createBackup(password);
    final decoded = await BackupService.instance.decrypt(backup, password);
    await BackupService.instance.validateDatabaseBytes(
        decoded.databaseBytes,
        dataKey: decoded.dataKey);
    await expectLater(
      BackupService.instance.validateDatabaseBytes(decoded.databaseBytes,
          dataKey: List<int>.filled(32, 0x51)),
      throwsA(isA<FormatException>()),
    );

    // Simulate restoring onto an installation with a different database key.
    await MakariDb.instance.close();
    await MakariDb.removeSideFiles(path);
    await File(path).delete();
    CredentialVault.instance = CredentialVault(store: MemoryKeyStore());
    await CredentialVault.instance.adoptKey(List<int>.filled(32, 0x51));
    final replacement = await MakariDb.instance.openForTesting(path);
    await replacement.insert('networks', {
      'uuid': 'replacement-network',
      'name': 'شبكة بديلة',
      'createdAt': DateTime.utc(2026).toIso8601String(),
      'updatedAt': DateTime.utc(2026).toIso8601String(),
    });

    await BackupService.instance.restore(backup, password);
    final restored = await MakariDb.instance.database;
    expect((await restored.query('networks')).single['name'], 'شبكة محفوظة');
    expect(await CredentialVault.instance.currentKeyBytes(), originalKey);
    expect(_hasPlainSqliteHeader(await File(path).readAsBytes()), isFalse);
    await MakariDb.verifyCurrentSchema(restored);
  });
}

class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.supportPath);

  final String supportPath;

  @override
  Future<String?> getApplicationSupportPath() async => supportPath;
}

bool _hasPlainSqliteHeader(List<int> bytes) {
  const header = [
    0x53, 0x51, 0x4c, 0x69, 0x74, 0x65, 0x20, 0x66,
    0x6f, 0x72, 0x6d, 0x61, 0x74, 0x20, 0x33, 0x00,
  ];
  if (bytes.length < header.length) return false;
  for (var i = 0; i < header.length; i++) {
    if (bytes[i] != header[i]) return false;
  }
  return true;
}
