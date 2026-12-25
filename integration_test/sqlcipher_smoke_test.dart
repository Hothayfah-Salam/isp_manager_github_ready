import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:makari_networks/core/credential_vault.dart';
import 'package:makari_networks/core/db.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android opens a SQLCipher database with its secure key',
      (tester) async {
    final directory = await Directory.systemTemp.createTemp('makari_android_cipher_');
    final path = '${directory.path}/android-sqlcipher.db';
    try {
      MakariDb.initPlatform();
      final db = await MakariDb.instance.openForTesting(path);
      final cipherVersion = await db.rawQuery('PRAGMA cipher_version');
      expect(cipherVersion, isNotEmpty);
      await db.insert('networks', {
        'uuid': 'android-sqlcipher-smoke',
        'name': 'اختبار Android',
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      });
      await db.rawQuery('PRAGMA wal_checkpoint(FULL)');
      await MakariDb.instance.close();

      final key = await CredentialVault.instance.currentKeyBytes();
      final passphrase = await CredentialVault.databasePassphraseFor(key);
      final reopened = await MakariDb.openEncryptedReadOnly(path, passphrase);
      expect((await reopened.query('networks')).single['name'], 'اختبار Android');
      await reopened.close();

      final bytes = await File(path).readAsBytes();
      expect(_hasPlainSqliteHeader(bytes), isFalse);
    } finally {
      await MakariDb.instance.close();
      await MakariDb.removeSideFiles(path);
      if (await directory.exists()) await directory.delete(recursive: true);
    }
  });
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
