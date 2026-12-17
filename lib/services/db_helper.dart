import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/device_model.dart';
import '../models/purchase_model.dart';
import 'credential_vault.dart';

class DbHelper {
  DbHelper._();
  static final DbHelper instance = DbHelper._();

  static const _table = 'devices';
  static const _encryptedFields = <String>[
    'ssid',
    'vlanId',
    'ipAddress',
    'username',
    'password',
    'location',
    'clientPhone',
    'deviceType',
    'installDate',
    'lastBytesTotal',
    'lastActiveDate',
    'status',
    'notes',
    'macAddress',
    'broadcastType',
  ];
  static Database? _db;

  /// Must be called once before runApp(). Enables SQLite over FFI on desktop.
  static void initPlatform() {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
  }

  Future<Database> get database async => _db ??= await _open();

  Future<Database> _open() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'isp_devices.db');
    return openDatabase(
      path,
      version: 6,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_table (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            ssid TEXT NOT NULL,
            vlanId TEXT NOT NULL,
            ipAddress TEXT NOT NULL,
            macAddress TEXT NOT NULL DEFAULT '',
            broadcastType TEXT NOT NULL DEFAULT 'home',
            username TEXT NOT NULL,
            password TEXT NOT NULL,
            location TEXT NOT NULL,
            clientPhone TEXT NOT NULL,
            deviceType TEXT NOT NULL,
            installDate TEXT NOT NULL,
            lastBytesTotal INTEGER NOT NULL DEFAULT 0,
            lastActiveDate TEXT NOT NULL,
            status TEXT NOT NULL,
            notes TEXT NOT NULL DEFAULT ''
          )
        ''');
        await _createPurchasesTable(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _encryptLegacyRows(db);
        }
        if (oldVersion < 3) {
          await _migrateToManualStatus(db);
        }
        if (oldVersion < 4) {
          await _migrateToIpAndPassword(db);
        }
        if (oldVersion < 5) {
          await db.execute(
              "ALTER TABLE $_table ADD COLUMN macAddress TEXT NOT NULL DEFAULT ''");
          await db.execute(
              "ALTER TABLE $_table ADD COLUMN broadcastType TEXT NOT NULL DEFAULT 'home'");
        }
        if (oldVersion < 6) {
          await _createPurchasesTable(db);
        }
      },
    );
  }

  Future<void> _createPurchasesTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS purchases (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        category TEXT NOT NULL,
        invoiceNumber TEXT NOT NULL DEFAULT '',
        purchaseDate TEXT NOT NULL,
        notes TEXT NOT NULL DEFAULT '',
        type TEXT NOT NULL DEFAULT '',
        model TEXT NOT NULL DEFAULT '',
        unitPrice TEXT NOT NULL DEFAULT '',
        cableType TEXT NOT NULL DEFAULT '',
        lengthMeters TEXT NOT NULL DEFAULT '',
        meterPrice TEXT NOT NULL DEFAULT '',
        switchSpeed TEXT NOT NULL DEFAULT '',
        quantity TEXT NOT NULL DEFAULT '',
        boxSize TEXT NOT NULL DEFAULT ''
      )
    ''');
  }

  Future<void> _encryptLegacyRows(Database db) async {
    final rows = await db.query(_table);
    for (final row in rows) {
      final values = <String, Object?>{};
      for (final field in _encryptedFields.take(11)) {
        final raw = row[field];
        if (raw == null) continue;
        final text = raw.toString();
        values[field] = CredentialVault.isEncrypted(text)
            ? text
            : await CredentialVault.encrypt(text);
      }
      if (values.isNotEmpty) {
        await db.update(
          _table,
          values,
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
    }
    await db.execute('DROP INDEX IF EXISTS idx_devices_ip');
  }

  Future<void> _migrateToManualStatus(Database db) async {
    await db.execute(
        'ALTER TABLE $_table ADD COLUMN status TEXT NOT NULL DEFAULT \'monitoring\'');
    await db.execute(
        'ALTER TABLE $_table ADD COLUMN notes TEXT NOT NULL DEFAULT \'\'');
    final rows = await db.query(_table, columns: ['id']);
    for (final row in rows) {
      await db.update(
        _table,
        {
          'status': await CredentialVault.encrypt(DeviceStatus.monitoring.name),
          'notes': await CredentialVault.encrypt(''),
          // This release no longer connects to network devices or shows traffic.
          'password': await CredentialVault.encrypt(''),
          'ipAddress': await CredentialVault.encrypt(''),
          'lastBytesTotal': await CredentialVault.encrypt('0'),
          'lastActiveDate': await CredentialVault.encrypt(''),
        },
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
  }

  Future<void> _migrateToIpAndPassword(Database db) async {
    final rows = await db.query(
      _table,
      columns: ['id', 'ssid', 'ipAddress', 'password', 'notes'],
    );
    for (final row in rows) {
      final oldIdentifier = await CredentialVault.decrypt(
        (row['ssid'] ?? '').toString(),
      );
      var ipAddress = await CredentialVault.decrypt(
        (row['ipAddress'] ?? '').toString(),
      );
      var notes = await CredentialVault.decrypt(
        (row['notes'] ?? '').toString(),
      );

      if (ipAddress.isEmpty && oldIdentifier.isNotEmpty) {
        if (InternetAddress.tryParse(oldIdentifier) != null) {
          ipAddress = oldIdentifier;
        } else {
          final legacyNote = 'المعرّف السابق: $oldIdentifier';
          notes = notes.isEmpty ? legacyNote : '$notes\n$legacyNote';
        }
      }

      final password = await CredentialVault.decrypt(
        (row['password'] ?? '').toString(),
      );
      await db.update(
        _table,
        {
          'ssid': await CredentialVault.encrypt(''),
          'ipAddress': await CredentialVault.encrypt(ipAddress),
          'password': await CredentialVault.encrypt(password),
          'notes': await CredentialVault.encrypt(notes),
        },
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
  }

  Future<Map<String, Object?>> _encryptedMap(Device device) async {
    final values = Map<String, Object?>.from(device.toMap());
    for (final field in _encryptedFields) {
      final raw = values[field];
      if (raw != null) {
        values[field] = await CredentialVault.encrypt(raw.toString());
      }
    }
    return values;
  }

  Future<Device> _decryptRow(Map<String, Object?> row) async {
    final values = Map<String, Object?>.from(row);
    for (final field in _encryptedFields) {
      final raw = values[field];
      if (raw == null) continue;
      values[field] = await CredentialVault.decrypt(raw.toString());
    }
    return Device.fromMap(values);
  }

  Future<int> insert(Device device) async {
    final db = await database;
    final map = await _encryptedMap(device);
    map.remove('id');
    return db.insert(_table, map);
  }

  Future<void> insertMany(List<Device> devices) async {
    if (devices.isEmpty) return;
    final maps = <Map<String, Object?>>[];
    for (final device in devices) {
      maps.add(await _encryptedMap(device));
    }
    final db = await database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final map in maps) {
        map.remove('id');
        batch.insert(_table, map);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<int> update(Device device) async {
    final db = await database;
    return db.update(_table, await _encryptedMap(device),
        where: 'id = ?', whereArgs: [device.id]);
  }

  Future<int> delete(int id) async {
    final db = await database;
    return db.delete(_table, where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Device>> getAll() async {
    final db = await database;
    final rows = await db.query(_table);
    final devices = <Device>[];
    for (final row in rows) {
      devices.add(await _decryptRow(row));
    }
    devices.sort((a, b) =>
        a.ipAddress.toLowerCase().compareTo(b.ipAddress.toLowerCase()));
    return devices;
  }

  Future<Device?> getById(int id) async {
    final db = await database;
    final rows =
        await db.query(_table, where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : _decryptRow(rows.first);
  }

  Future<int> insertPurchase(Purchase purchase) async {
    final db = await database;
    final map = await _encryptedPurchaseMap(purchase);
    map.remove('id');
    return db.insert('purchases', map);
  }

  Future<int> updatePurchase(Purchase purchase) async {
    if (purchase.id == null) throw ArgumentError('معرف سجل الشراء مطلوب');
    final db = await database;
    return db.update('purchases', await _encryptedPurchaseMap(purchase),
        where: 'id = ?', whereArgs: [purchase.id]);
  }

  Future<int> deletePurchase(int id) async {
    final db = await database;
    return db.delete('purchases', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Purchase>> getAllPurchases() async {
    final db = await database;
    final rows = await db.query('purchases');
    final purchases = <Purchase>[];
    for (final row in rows) {
      purchases.add(await _decryptPurchaseRow(row));
    }
    purchases.sort((a, b) => b.purchaseDate.compareTo(a.purchaseDate));
    return purchases;
  }

  Future<Map<String, Object?>> _encryptedPurchaseMap(Purchase purchase) async {
    final values = Map<String, Object?>.from(purchase.toMap());
    for (final entry in values.entries.toList()) {
      if (entry.key != 'id' && entry.value != null) {
        values[entry.key] =
            await CredentialVault.encrypt(entry.value.toString());
      }
    }
    return values;
  }

  Future<Purchase> _decryptPurchaseRow(Map<String, Object?> row) async {
    final values = Map<String, Object?>.from(row);
    for (final entry in values.entries.toList()) {
      if (entry.key != 'id' && entry.value != null) {
        values[entry.key] =
            await CredentialVault.decrypt(entry.value.toString());
      }
    }
    return Purchase.fromMap(values);
  }
}
