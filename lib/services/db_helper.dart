import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/device_model.dart';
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
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_table (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            ssid TEXT NOT NULL,
            vlanId TEXT NOT NULL,
            ipAddress TEXT NOT NULL,
            username TEXT NOT NULL,
            password TEXT NOT NULL,
            location TEXT NOT NULL,
            clientPhone TEXT NOT NULL,
            deviceType TEXT NOT NULL,
            installDate TEXT NOT NULL,
            lastBytesTotal INTEGER NOT NULL DEFAULT 0,
            lastActiveDate TEXT NOT NULL
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _encryptLegacyRows(db);
        }
      },
    );
  }

  Future<void> _encryptLegacyRows(Database db) async {
    final rows = await db.query(_table);
    for (final row in rows) {
      final values = <String, Object?>{};
      for (final field in _encryptedFields) {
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

  Future<Map<String, Object?>> _encryptedMap(Device device) async {
    final values = Map<String, Object?>.from(device.toMap());
    for (final field in _encryptedFields) {
      final raw = values[field];
      if (raw != null)
        values[field] = await CredentialVault.encrypt(raw.toString());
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
    values['lastBytesTotal'] =
        int.tryParse((values['lastBytesTotal'] ?? '0').toString()) ?? 0;
    return Device.fromMap(values);
  }

  Future<int> insert(Device d) async {
    final db = await database;
    final map = await _encryptedMap(d);
    map.remove('id');
    return db.insert(_table, map);
  }

  Future<int> update(Device d) async {
    final db = await database;
    return db.update(_table, await _encryptedMap(d),
        where: 'id = ?', whereArgs: [d.id]);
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
    devices
        .sort((a, b) => a.ssid.toLowerCase().compareTo(b.ssid.toLowerCase()));
    return devices;
  }

  Future<Device?> getById(int id) async {
    final db = await database;
    final rows =
        await db.query(_table, where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : _decryptRow(rows.first);
  }

  /// Updates encrypted traffic counters. [lastActiveDate] is only touched when non-null.
  Future<void> updateTraffic(int id, int bytes,
      {String? lastActiveDate}) async {
    final db = await database;
    final values = <String, Object?>{
      'lastBytesTotal': await CredentialVault.encrypt(bytes.toString()),
    };
    if (lastActiveDate != null) {
      values['lastActiveDate'] = await CredentialVault.encrypt(lastActiveDate);
    }
    await db.update(_table, values, where: 'id = ?', whereArgs: [id]);
  }
}
