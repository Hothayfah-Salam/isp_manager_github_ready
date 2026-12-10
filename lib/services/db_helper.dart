import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/device_model.dart';

class DbHelper {
  DbHelper._();
  static final DbHelper instance = DbHelper._();

  static const _table = 'devices';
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
      version: 1,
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
        await db.execute('CREATE INDEX idx_devices_ip ON $_table (ipAddress)');
      },
    );
  }

  Future<int> insert(Device d) async {
    final db = await database;
    final map = d.toMap()..remove('id');
    return db.insert(_table, map);
  }

  Future<int> update(Device d) async {
    final db = await database;
    return db.update(_table, d.toMap(), where: 'id = ?', whereArgs: [d.id]);
  }

  Future<int> delete(int id) async {
    final db = await database;
    return db.delete(_table, where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Device>> getAll() async {
    final db = await database;
    final rows = await db.query(_table, orderBy: 'ssid COLLATE NOCASE ASC');
    return rows.map(Device.fromMap).toList();
  }

  Future<Device?> getById(int id) async {
    final db = await database;
    final rows = await db.query(_table, where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Device.fromMap(rows.first);
  }

  /// Updates traffic counters. [lastActiveDate] is only touched when non-null.
  Future<void> updateTraffic(int id, int bytes, {String? lastActiveDate}) async {
    final db = await database;
    final values = <String, Object?>{'lastBytesTotal': bytes};
    if (lastActiveDate != null) values['lastActiveDate'] = lastActiveDate;
    await db.update(_table, values, where: 'id = ?', whereArgs: [id]);
  }
}
