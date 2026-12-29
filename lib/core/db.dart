import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'credential_vault.dart';
import 'schema.dart';

/// Owns the single SQLCipher connection of the application.
class MakariDb {
  MakariDb._();

  static final MakariDb instance = MakariDb._();

  Database? _db;
  String? _path;
  Future<Database>? _opening;

  static const _migrationSuffix = '.makari-plaintext-migration-backup';
  static const _stagedSuffix = '.makari-sqlcipher-staged';
  static const _sqliteHeader = [
    0x53,
    0x51,
    0x4c,
    0x69,
    0x74,
    0x65,
    0x20,
    0x66,
    0x6f,
    0x72,
    0x6d,
    0x61,
    0x74,
    0x20,
    0x33,
    0x00,
  ];

  /// SQLCipher uses sqlite3.dart's native build hook on Android and desktop.
  static void initPlatform() {
    if (kIsWeb) {
      throw UnsupportedError('التطبيق لا يدعم الويب.');
    }
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  /// Used by tests and tools: opens a database at an explicit path.
  @visibleForTesting
  Future<Database> openForTesting(String path) async {
    await close();
    initPlatform();
    _path = path;
    _opening = _open(path);
    return _opening!;
  }

  @visibleForTesting
  String? get testingPath => _path;

  Future<String> getDatabasePath() async {
    final cached = _path;
    if (cached != null) return cached;
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    _path = p.join(directory.path, databaseFileName);
    return _path!;
  }

  Future<Database> get database => _opening ??= getDatabasePath().then(_open);

  Future<Database> _open(String path) async {
    initPlatform();
    final existingFile = File(path);
    if (await existingFile.exists() &&
        !await _hasSqliteHeader(existingFile) &&
        !await CredentialVault.instance.hasStoredKey()) {
      throw StateError(
        'مفتاح قاعدة البيانات غير موجود في التخزين الآمن. لم تُمس القاعدة؛ استعد نسخة احتياطية مشفرة.',
      );
    }
    final passphrase = await CredentialVault.instance.sqlCipherPassphrase();
    await _migratePlaintextDatabase(path, passphrase);
    final db = await _openEncrypted(
      path,
      passphrase,
      version: schemaVersion,
      onCreate: (db, version) async => _create(db),
      onUpgrade: (db, from, to) async => _upgrade(db, from, to),
    );
    _db = db;
    return db;
  }

  /// Opens an encrypted database read-only, used to authenticate backup data.
  static Future<Database> openEncryptedReadOnly(
    String path,
    String passphrase,
  ) async {
    initPlatform();
    return _openEncrypted(path, passphrase, readOnly: true);
  }

  static Future<Database> _openEncrypted(
    String path,
    String passphrase, {
    bool readOnly = false,
    int? version,
    OnDatabaseCreateFn? onCreate,
    OnDatabaseVersionChangeFn? onUpgrade,
  }) {
    return databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        readOnly: readOnly,
        version: version,
        onConfigure: (db) async {
          // This must be the first statement executed on each connection.
          await db.execute(_keyPragma(passphrase));
          await _assertSqlCipher(db);
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: onCreate,
        onUpgrade: onUpgrade,
      ),
    );
  }

  static String _keyPragma(String passphrase) =>
      "PRAGMA key = '${passphrase.replaceAll("'", "''")}'";

  static Future<void> _assertSqlCipher(Database db) async {
    final rows = await db.rawQuery('PRAGMA cipher_version');
    final version = rows.isEmpty
        ? ''
        : rows.first.values.first?.toString().trim() ?? '';
    if (version.isEmpty) {
      throw StateError(
        'محرك SQLite المحمّل لا يوفّر SQLCipher؛ أوقف التطبيق لحماية البيانات.',
      );
    }
  }

  /// Upgrades an older database to the current schema in place. Only
  /// additive changes are made (new columns with defaults, new tables,
  /// indexes and sync triggers), so
  /// existing rows, the stock ledger and encrypted columns stay untouched.
  static Future<void> _upgrade(Database db, int from, int to) async {
    if ((from != 1 &&
            from != 2 &&
            from != 3 &&
            from != 4 &&
            from != 5 &&
            from != 6) ||
        to != schemaVersion) {
      throw StateError(
        'إصدار قاعدة البيانات $from غير معروف لهذا الإصدار من التطبيق.',
      );
    }
    Future<void> addColumns(
      Map<String, List<(String, String)>> additions,
    ) async {
      for (final entry in additions.entries) {
        final existing = (await db.rawQuery(
          'PRAGMA table_info(${entry.key})',
        )).map((r) => r['name'].toString()).toSet();
        for (final (column, definition) in entry.value) {
          if (!existing.contains(column)) {
            await db.execute(
              'ALTER TABLE ${entry.key} ADD COLUMN $column $definition',
            );
          }
        }
      }
    }

    if (from == 1) {
      await db.execute(createSchemaV2TablesSql);
      await addColumns(schemaV2AddedColumns);
    }
    if (from <= 2) await addColumns(schemaV3AddedColumns);
    await addColumns(schemaV4AddedColumns);
    if (from <= 4) await addColumns(schemaV5AddedColumns);
    if (from <= 5) {
      await addColumns(schemaV6AddedColumns);
      await _rebuildReadyDevicesTable(db);
    }
    if (from <= 6) await addColumns(schemaV7AddedColumns);
    await db.execute(
      "CREATE UNIQUE INDEX IF NOT EXISTS idx_areas_code "
      "ON areas(networkId, code) WHERE code <> '' AND deletedAt IS NULL",
    );
    if (from != 1) {
      // v2 -> v3/v4 needs nothing else: only the added columns above.
      for (final table in syncedTables.keys) {
        for (final op in const ['insert', 'update', 'delete']) {
          await db.execute('DROP TRIGGER IF EXISTS trg_${table}_$op');
        }
      }
      await db.execute(syncTriggersSql());
      await db.insert('meta', {
        'key': 'schema_version',
        'value': '$schemaVersion',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      return;
    }
    await db.execute(
      "CREATE UNIQUE INDEX IF NOT EXISTS idx_networks_code "
      "ON networks(code) WHERE code <> '' AND deletedAt IS NULL",
    );
    await db.execute(
      "CREATE UNIQUE INDEX IF NOT EXISTS idx_points_number "
      "ON points(networkId, pointNumber) WHERE pointNumber <> '' AND deletedAt IS NULL",
    );
    // Backfill a short code for every existing network (same scheme as the
    // reference build) so point numbers can be generated immediately.
    final rows = await db.query('networks', columns: ['id', 'name', 'code']);
    const letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    final used = <String>{
      for (final r in rows)
        if ('${r['code'] ?? ''}'.isNotEmpty) '${r['code']}'.toUpperCase(),
    };
    for (final row in rows) {
      if ('${row['code'] ?? ''}'.isNotEmpty) continue;
      final id = (row['id'] as num).toInt();
      var code = id == 1 && '${row['name']}'.contains('مكاري')
          ? 'MKR'
          : 'N${letters[(id ~/ 26) % 26]}${letters[id % 26]}';
      if (used.contains(code)) {
        code = 'X${letters[(id ~/ 26) % 26]}${letters[id % 26]}';
      }
      var attempt = 2;
      while (used.contains(code)) {
        code = 'X$attempt${letters[id % 26]}';
        attempt++;
      }
      used.add(code);
      await db.update(
        'networks',
        {'code': code},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    // Recreate sync triggers so the new columns are replicated as well.
    for (final table in syncedTables.keys) {
      for (final op in const ['insert', 'update', 'delete']) {
        await db.execute('DROP TRIGGER IF EXISTS trg_${table}_$op');
      }
    }
    await db.execute(syncTriggersSql());
    await db.insert('meta', {
      'key': 'schema_version',
      'value': '$schemaVersion',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Rebuilds `ready_devices` with a nullable `purchaseId` (schema v6):
  /// standalone ready units have no purchase. SQLite cannot drop NOT NULL
  /// or a foreign key in place, so the table is recreated and its rows are
  /// copied over. Sync triggers for the table are dropped first and
  /// recreated by the caller (the rebuild runs before triggers are
  /// refreshed in both upgrade branches), so no sync rows are written for
  /// the copy. Foreign keys stay ON throughout: the new table references
  /// the same parents, and rows whose purchase was soft-deleted still
  /// point at an existing purchases row.
  static Future<void> _rebuildReadyDevicesTable(Database db) async {
    final info = await db.rawQuery('PRAGMA table_info(ready_devices)');
    final purchaseColumn = info.firstWhere(
      (r) => r['name'] == 'purchaseId',
      orElse: () => const {},
    );
    // Fresh v6 installs already have the nullable column.
    if (purchaseColumn['notnull'] == 0) return;
    for (final op in const ['insert', 'update', 'delete']) {
      await db.execute('DROP TRIGGER IF EXISTS trg_ready_devices_$op');
    }
    await db.execute('''
      CREATE TABLE ready_devices_new (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL UNIQUE,
        networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
        purchaseId INTEGER REFERENCES purchases(id) ON DELETE RESTRICT,
        deviceLabel TEXT NOT NULL DEFAULT '',
        manufacturer TEXT NOT NULL DEFAULT '',
        model TEXT NOT NULL DEFAULT '',
        stockDeducted INTEGER NOT NULL DEFAULT 0,
        unitKind TEXT NOT NULL DEFAULT 'broadcast',
        ipAddress TEXT NOT NULL DEFAULT '',
        macAddress TEXT NOT NULL DEFAULT '',
        vlanId TEXT NOT NULL DEFAULT '',
        broadcastType TEXT NOT NULL DEFAULT 'home',
        broadcastTypeLabel TEXT NOT NULL DEFAULT '',
        location TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'ready',
        pointId INTEGER REFERENCES points(id) ON DELETE SET NULL,
        assetId INTEGER REFERENCES point_assets(id) ON DELETE SET NULL,
        deviceId INTEGER REFERENCES devices(id) ON DELETE SET NULL,
        createdAt TEXT NOT NULL DEFAULT '',
        notes TEXT NOT NULL DEFAULT '',
        updatedAt TEXT NOT NULL,
        deletedAt TEXT
      )
    ''');
    final existing = info.map((r) => r['name'].toString()).toSet();
    final columns = <String>[
      'id',
      'uuid',
      'networkId',
      'purchaseId',
      'deviceLabel',
      'manufacturer',
      'model',
      'stockDeducted',
      'unitKind',
      'ipAddress',
      'macAddress',
      'vlanId',
      'broadcastType',
      'broadcastTypeLabel',
      'location',
      'status',
      'pointId',
      'assetId',
      'deviceId',
      'createdAt',
      'notes',
      'updatedAt',
      'deletedAt',
    ].where(existing.contains).toList();
    final list = columns.join(', ');
    await db.execute(
      'INSERT INTO ready_devices_new ($list) SELECT $list FROM ready_devices',
    );
    await db.execute('DROP TABLE ready_devices');
    await db.execute('ALTER TABLE ready_devices_new RENAME TO ready_devices');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_ready_network ON ready_devices(networkId, deletedAt)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_ready_purchase ON ready_devices(purchaseId, status, deletedAt)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_ready_point ON ready_devices(pointId)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_ready_asset ON ready_devices(assetId)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_ready_device ON ready_devices(deviceId)',
    );
  }

  /// Checks integrity, application tables and schema version on an open DB.
  /// When [checkForeignKeys] is true (backup validation and restore), orphaned
  /// references additionally reject the database; the daily open path passes
  /// false so a legacy row with a dangling reference can never lock the owner
  /// out of their own database.
  static Future<void> verifyCurrentSchema(
    Database db, {
    bool checkForeignKeys = false,
  }) async {
    final integrity = await db.rawQuery('PRAGMA integrity_check');
    if (integrity.isEmpty ||
        integrity.first.values.first.toString().toLowerCase() != 'ok') {
      throw const FormatException('قاعدة البيانات تالفة (فشل فحص السلامة).');
    }
    final tables = (await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table'",
    )).map((row) => row['name'].toString()).toSet();
    if (!isApplicationSchema(tables)) {
      throw const FormatException(
        'قاعدة البيانات لا تحتوي جداول التطبيق المطلوبة.',
      );
    }
    final version =
        (await db.rawQuery('PRAGMA user_version')).first.values.first as int;
    if (version != schemaVersion) {
      throw FormatException(
        'إصدار قاعدة البيانات ($version) لا يدعمه هذا التطبيق ($schemaVersion).',
      );
    }
    if (checkForeignKeys) {
      final fkViolations = await db.rawQuery('PRAGMA foreign_key_check');
      if (fkViolations.isNotEmpty) {
        final first = fkViolations.first;
        throw FormatException(
          'توجد مراجع خارجية غير سليمة في جدول ${first['table']} (صف ${first['rowid']}). '
          'رفضت الاستعادة لحماية البيانات.',
        );
      }
    }
  }

  /// Verifies a plaintext database that may still be at schema v1 or v2: such a
  /// database is upgraded in place (additive only) before encryption, so the
  /// exported file already has the current schema.
  static Future<void> _verifyOrUpgradePlaintext(Database db) async {
    final tables = (await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table'",
    )).map((row) => row['name'].toString()).toSet();
    final version =
        (await db.rawQuery('PRAGMA user_version')).first.values.first as int;
    if (version == schemaVersion) {
      await verifyCurrentSchema(db);
      return;
    }
    if ((version == 1 && isSchemaV1(tables)) ||
        (version == 2 && isApplicationSchema(tables)) ||
        (version == 3 && isApplicationSchema(tables)) ||
        (version == 4 && isApplicationSchema(tables)) ||
        (version == 5 && isApplicationSchema(tables)) ||
        (version == 6 && isApplicationSchema(tables))) {
      await _upgrade(db, version, schemaVersion);
      await db.execute('PRAGMA user_version = $schemaVersion');
      await verifyCurrentSchema(db);
      return;
    }
    await verifyCurrentSchema(db);
  }

  Future<void> _migratePlaintextDatabase(String path, String passphrase) async {
    final sourceFile = File(path);
    final rollbackFile = File('$path$_migrationSuffix');
    final stagedFile = File('$path$_stagedSuffix');

    // Recover a process interruption during the two-rename commit.
    if (await rollbackFile.exists()) {
      if (!await sourceFile.exists()) {
        await rollbackFile.rename(path);
      } else if (await _hasSqliteHeader(sourceFile)) {
        throw StateError(
          'عُثر على ملف ترحيل احتياطي غير مكتمل؛ لم تُحذف أي نسخة.',
        );
      } else {
        Database? recovered;
        try {
          recovered = await _openEncrypted(path, passphrase, readOnly: true);
          await _verifyRecovered(recovered);
          await recovered.close();
          recovered = null;
          await rollbackFile.delete();
        } catch (_) {
          if (recovered != null) await recovered.close();
          throw StateError(
            'تعذر التحقق من قاعدة SQLCipher بعد انقطاع سابق. بقيت نسخة الترحيل الاحتياطية محفوظة.',
          );
        }
      }
    }

    if (!await sourceFile.exists() || !await _hasSqliteHeader(sourceFile)) {
      if (await stagedFile.exists()) await stagedFile.delete();
      await removeSideFiles(stagedFile.path);
      return;
    }

    Database? plaintext;
    try {
      // SQLCipher can read legacy plaintext SQLite without a key. No data is
      // modified until a fully exported and validated encrypted file exists.
      plaintext = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(),
      );
      await _verifyOrUpgradePlaintext(plaintext);
      await plaintext.rawQuery('PRAGMA wal_checkpoint(FULL)');
      await plaintext.rawQuery('PRAGMA journal_mode = DELETE');

      if (await stagedFile.exists()) await stagedFile.delete();
      await removeSideFiles(stagedFile.path);
      final escapedPath = stagedFile.path.replaceAll("'", "''");
      final escapedKey = passphrase.replaceAll("'", "''");
      await plaintext.execute(
        "ATTACH DATABASE '$escapedPath' AS encrypted KEY '$escapedKey'",
      );
      try {
        await plaintext.rawQuery("SELECT sqlcipher_export('encrypted')");
        await plaintext.execute(
          'PRAGMA encrypted.user_version = $schemaVersion',
        );
      } finally {
        await plaintext.execute('DETACH DATABASE encrypted');
      }
      await plaintext.close();
      plaintext = null;

      Database? check = await _openEncrypted(
        stagedFile.path,
        passphrase,
        readOnly: true,
      );
      try {
        await verifyCurrentSchema(check, checkForeignKeys: true);
      } finally {
        await check.close();
        check = null;
      }

      // The active plaintext file remains intact until this point.
      await removeSideFiles(path);
      await sourceFile.rename(rollbackFile.path);
      try {
        await stagedFile.rename(path);
        Database? committed = await _openEncrypted(
          path,
          passphrase,
          readOnly: true,
        );
        try {
          await verifyCurrentSchema(committed, checkForeignKeys: true);
        } finally {
          await committed.close();
          committed = null;
        }
        await rollbackFile.delete();
      } catch (_) {
        final failedReplacement = File(path);
        if (await failedReplacement.exists()) {
          await failedReplacement.delete();
        }
        if (await rollbackFile.exists()) {
          await rollbackFile.rename(path);
        }
        rethrow;
      }
    } finally {
      if (plaintext != null) await plaintext.close();
      if (await stagedFile.exists()) await stagedFile.delete();
      await removeSideFiles(stagedFile.path);
    }
  }

  static Future<bool> _hasSqliteHeader(File file) async {
    if (!await file.exists() || await file.length() < _sqliteHeader.length) {
      return false;
    }
    final handle = await file.open();
    try {
      final header = await handle.read(_sqliteHeader.length);
      for (var i = 0; i < _sqliteHeader.length; i++) {
        if (header[i] != _sqliteHeader[i]) return false;
      }
      return true;
    } finally {
      await handle.close();
    }
  }

  Future<void> _create(Database db) async {
    await db.execute('PRAGMA journal_mode = WAL');
    await db.execute(createSchemaSql);
    await db.execute(syncTriggersSql());
    await db.insert('meta', {
      'key': 'schema_version',
      'value': '$schemaVersion',
    });
    await db.insert('meta', {
      'key': 'created_at',
      'value': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// A recovered SQLCipher file may still be at v1 or v2 if the process
  /// stopped after the rename but before the upgrade ran; accept them here
  /// and let the
  /// normal open path upgrade it.
  static Future<void> _verifyRecovered(Database db) async {
    try {
      await verifyCurrentSchema(db);
      return;
    } on FormatException {
      final tables = (await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table'",
      )).map((row) => row['name'].toString()).toSet();
      final version =
          (await db.rawQuery('PRAGMA user_version')).first.values.first as int;
      if ((version == 1 && isSchemaV1(tables)) ||
          (version == 2 && isApplicationSchema(tables)) ||
          (version == 3 && isApplicationSchema(tables)) ||
          (version == 4 && isApplicationSchema(tables)) ||
          (version == 5 && isApplicationSchema(tables))) {
        return;
      }
      rethrow;
    }
  }

  /// Deletes every row but keeps the schema (used by "حذف البيانات التجريبية").
  Future<void> clearAllData() async {
    final db = await database;
    await db.transaction((txn) async {
      for (final table in [
        'attachments',
        'ready_devices',
        'switch_broadcast_links',
        'switch_ports',
        'point_assets',
        'stock_movements',
        'purchases',
        'devices',
        'clients',
        'points',
        'areas',
        'alerts_state',
        'networks',
        'sync_changes',
        'audit_log',
      ]) {
        await txn.delete(table);
      }
      await txn.execute(
        "DELETE FROM sqlite_sequence WHERE name NOT IN ('meta')",
      );
    });
  }

  Future<void> close() async {
    final opening = _opening;
    _opening = null;
    final db = _db;
    _db = null;
    if (opening != null) {
      try {
        await (await opening).close();
      } catch (_) {
        // Ignore close errors from an already closed connection.
      }
    } else if (db != null) {
      await db.close();
    }
  }

  /// Re-opens the database after a restore replaced the file on disk.
  Future<void> reopen() async {
    await close();
    _opening = null;
  }

  /// Removes SQLite side files next to [path] (WAL and shared memory).
  static Future<void> removeSideFiles(String path) async {
    for (final suffix in const ['-wal', '-shm', '-journal']) {
      final file = File('$path$suffix');
      if (await file.exists()) await file.delete();
    }
  }
}
