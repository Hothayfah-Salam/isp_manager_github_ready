import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:makari_networks/core/backup_codec.dart';

void main() {
  final random = Random.secure();
  List<int> randomBytes(int length) => List.generate(length, (_) => random.nextInt(256));

  Future<Uint8List> makeBackup(SecretKey key, List<int> db) async {
    final salt = randomBytes(16);
    return BackupCodec.encryptWithKey(
      databaseBytes: db,
      passwordKey: key,
      salt: salt,
      envelope: 'test-envelope',
      createdAt: '2026-12-25T00:00:00.000Z',
      iterations: 1000,
    );
  }

  test('encrypted backup round-trips and reports its header', () async {
    final key = await AesGcm.with256bits().newSecretKey();
    final db = Uint8List.fromList('SQLite format 3\u0000 makari'.codeUnits);
    final bytes = await makeBackup(key, db);

    expect(BackupCodec.isEncryptedBackup(bytes), isTrue);
    expect(BackupCodec.isLegacyBackup(bytes), isFalse);
    final info = BackupCodec.inspect(bytes);
    expect(info.legacy, isFalse);
    expect(info.createdAt, '2026-12-25T00:00:00.000Z');
    expect(info.envelope, 'test-envelope');

    final decoded = await BackupCodec.decryptWithKey(bytes, key, [1, 2, 3]);
    expect(decoded.databaseBytes, db);
    expect(decoded.dataKey, [1, 2, 3]);
  });

  test('wrong password is rejected', () async {
    final key = await AesGcm.with256bits().newSecretKey();
    final other = await AesGcm.with256bits().newSecretKey();
    final bytes = await makeBackup(key, List.filled(64, 7));
    expect(
      () => BackupCodec.decryptWithKey(bytes, other, const []),
      throwsA(isA<FormatException>()),
    );
  });

  test('a single flipped byte is detected', () async {
    final key = await AesGcm.with256bits().newSecretKey();
    final bytes = await makeBackup(key, List.filled(64, 7));
    final tampered = Uint8List.fromList(bytes);
    tampered[tampered.length - 1] ^= 0x01;
    expect(
      () => BackupCodec.decryptWithKey(tampered, key, const []),
      throwsA(isA<FormatException>()),
    );
  });

  test('truncated file is rejected with a clear message', () async {
    final key = await AesGcm.with256bits().newSecretKey();
    final bytes = await makeBackup(key, List.filled(64, 7));
    final cut = bytes.sublist(0, bytes.length - 4);
    expect(
      () => BackupCodec.decryptWithKey(cut, key, const []),
      throwsA(isA<FormatException>()),
    );
  });

  test('a random file is not recognised as a backup', () {
    expect(() => BackupCodec.inspect(randomBytes(128)), throwsA(isA<FormatException>()));
  });
}
