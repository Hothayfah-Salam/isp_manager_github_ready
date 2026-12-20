import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/device_model.dart';
import '../models/import_models.dart';
import '../models/inventory_stock.dart';
import '../models/material_usage_model.dart';
import '../models/network_model.dart';
import '../models/purchase_model.dart';
import '../models/ready_device_model.dart';
import '../utils/validators.dart';
import 'audit_service.dart';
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
    'modelName',
    'installDate',
    'lastBytesTotal',
    'lastActiveDate',
    'status',
    'notes',
    'macAddress',
    'broadcastType',
    'statusChangedAt',
  ];
  static Database? _db;
  static List<Device>? _deviceCache;

  /// Drops decrypted devices held in memory (called on lock and restore).
  static void clearCache() => _deviceCache = null;

  /// Lets tests run the real queries against an in-memory database.
  static void useDatabaseForTesting(Database db) {
    _db = db;
    clearCache();
  }

  /// Must be called once before runApp(). Enables SQLite over FFI on desktop.
  static void initPlatform() {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
  }

  Future<Database> get database async => _db ??= await _open();

  Future<String> getDatabasePath() async {
    final dir = await getApplicationDocumentsDirectory();
    return p.join(dir.path, 'isp_devices.db');
  }

  Future<void> closeDatabase() async {
    final current = _db;
    _db = null;
    clearCache();
    if (current != null && current.isOpen) await current.close();
  }

  Future<Database> _open() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'isp_devices.db');
    return openDatabase(
      path,
      version: 13,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) => createSchema(db),
      // Idempotent safety net: ensure additive schema updates even if an app
      // build previously advanced the SQLite version without all columns.
      onOpen: (db) async {
        await migrateV11(db);
        await migrateV12(db);
        await migrateV13(db);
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
        if (oldVersion < 7) {
          await _addIsDemoColumnIfMissing(db);
          await _createInventoryTables(db);
        }
        if (oldVersion < 8) {
          await migrateNetworks(db);
        }
        if (oldVersion < 9) {
          await migrateInventoryEnhancements(db);
        }
        if (oldVersion < 10) {
          await migrateDistributionTables(db);
        }
        if (oldVersion < 11) {
          await migrateV11(db);
        }
        if (oldVersion < 12) {
          await migrateV12(db);
        }
        if (oldVersion < 13) {
          await migrateV13(db);
        }
      },
    );
  }

  /// Creates the full current schema on a fresh database.
  Future<void> createSchema(DatabaseExecutor db) async {
    await _createNetworksTable(db);
    await db.execute('''
      CREATE TABLE $_table (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        networkId INTEGER NOT NULL DEFAULT 1,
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
    await _createInventoryTables(db);
    await migrateNetworks(db);
    await migrateInventoryEnhancements(db);
    await migrateDistributionTables(db);
    await migrateV11(db);
    await migrateV12(db);
    await migrateV13(db);
  }

  /// V12 adds separate, independently auditable power and backhaul sources.
  /// IDs point to distribution_areas; notes remain ordinary operational text.
  Future<void> migrateV12(DatabaseExecutor db) async {
    if (!await _tableExists(db, 'distribution_points')) return;
    await _addColumnIfMissing(
        db, 'distribution_points', 'regionCode', "TEXT NOT NULL DEFAULT ''");
    await _addColumnIfMissing(db, 'distribution_points', 'powerSourceAreaId', 'INTEGER');
    await _addColumnIfMissing(db, 'distribution_points', 'powerSourceNotes', "TEXT NOT NULL DEFAULT ''");
    await _addColumnIfMissing(db, 'distribution_points', 'internetSourceAreaId', 'INTEGER');
    await _addColumnIfMissing(db, 'distribution_points', 'internetSourceNotes', "TEXT NOT NULL DEFAULT ''");
    await db.execute('CREATE INDEX IF NOT EXISTS idx_points_power_source ON distribution_points(powerSourceAreaId)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_points_internet_source ON distribution_points(internetSourceAreaId)');
  }

  /// V13 aligns existing tables to the V2 guide without renaming legacy data.
  Future<void> migrateV13(DatabaseExecutor db) async {
    if (!await _tableExists(db, 'networks')) return;
    for (final entry in <(String, String)>[
      ('code', "TEXT NOT NULL DEFAULT ''"),
      ('colorHex', "TEXT NOT NULL DEFAULT '#0D9488'"),
      ('isActive', 'INTEGER NOT NULL DEFAULT 1'),
      ('area', "TEXT NOT NULL DEFAULT ''"),
      ('phone', "TEXT NOT NULL DEFAULT ''"),
      ('notes', "TEXT NOT NULL DEFAULT ''"),
    ]) {
      await _addColumnIfMissing(db, 'networks', entry.$1, entry.$2);
    }
    final legacyNetworks = await db.query('networks', columns: ['id', 'code']);
    for (final row in legacyNetworks) {
      if ('${row['code'] ?? ''}'.trim().isEmpty) {
        final id = (row['id'] as num).toInt();
        var generated = 'N${id.toRadixString(36).toUpperCase().padLeft(3, '0')}';
        if (await _networkCodeExists(db, generated)) {
          generated = '';
          for (var candidate = 1; candidate <= 46655; candidate++) {
            final value = 'N${candidate.toRadixString(36).toUpperCase().padLeft(3, '0')}';
            if (!await _networkCodeExists(db, value)) {
              generated = value;
              break;
            }
          }
        }
        if (generated.isEmpty) throw StateError('تعذر تعيين رمز فريد لشبكة قديمة.');
        await db.update('networks', {'code': generated},
            where: 'id = ?', whereArgs: [id]);
      }
    }
    await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_network_code_unique ON networks(code)');
    if (await _tableExists(db, 'distribution_points')) {
      for (final entry in <(String, String)>[
        ('siteCode', "TEXT NOT NULL DEFAULT ''"),
        ('ownerName', "TEXT NOT NULL DEFAULT ''"),
        ('ownerPhone', "TEXT NOT NULL DEFAULT ''"),
        ('latitude', 'REAL'),
        ('longitude', 'REAL'),
        ('powerSourceType', "TEXT NOT NULL DEFAULT ''"),
        ('powerSourceNote', "TEXT NOT NULL DEFAULT ''"),
        ('netSourceType', "TEXT NOT NULL DEFAULT ''"),
        ('netSourceSiteId', 'INTEGER REFERENCES distribution_points(id)'),
        ('netSourceNote', "TEXT NOT NULL DEFAULT ''"),
        ('status', "TEXT NOT NULL DEFAULT 'active'"),
      ]) {
        await _addColumnIfMissing(db, 'distribution_points', entry.$1, entry.$2);
      }
      await db.execute('CREATE INDEX IF NOT EXISTS idx_points_net_source ON distribution_points(netSourceSiteId)');
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS clients (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE RESTRICT,
        siteId INTEGER NOT NULL REFERENCES distribution_points(id) ON DELETE RESTRICT,
        fullName TEXT NOT NULL,
        phone TEXT NOT NULL DEFAULT '',
        connectionType TEXT NOT NULL DEFAULT '',
        switchPort TEXT NOT NULL DEFAULT '',
        notes TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_clients_network ON clients(networkId)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_clients_site ON clients(siteId)');
    if (await _tableExists(db, _table)) {
      await _addColumnIfMissing(db, _table, 'siteId', 'INTEGER REFERENCES distribution_points(id)');
      await _addColumnIfMissing(db, _table, 'clientId', 'INTEGER REFERENCES clients(id)');
      await _addColumnIfMissing(db, _table, 'modelName', "TEXT NOT NULL DEFAULT ''");
      await db.execute('CREATE INDEX IF NOT EXISTS idx_devices_site ON $_table(siteId)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_devices_client ON $_table(clientId)');
    }
    await _addColumnIfMissing(db, 'point_assets', 'conditionStatus', "TEXT NOT NULL DEFAULT 'good'");
  }

  Future<void> _createNetworksTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS networks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        createdAt TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.insert(
      'networks',
      {
        'id': 1,
        'name': 'مكاري نت',
        'createdAt': DateTime.now().toIso8601String()
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> migrateNetworks(DatabaseExecutor db) async {
    await _createNetworksTable(db);
    for (final table in [
      _table,
      'purchases',
      'ready_devices',
      'material_usages',
    ]) {
      final columns = await db.rawQuery('PRAGMA table_info($table)');
      if (columns.isNotEmpty &&
          !columns.any((column) => column['name'] == 'networkId')) {
        await db.execute(
            'ALTER TABLE $table ADD COLUMN networkId INTEGER NOT NULL DEFAULT 1');
      }
    }
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_devices_network ON $_table(networkId)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_purchases_network ON purchases(networkId)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_ready_devices_network ON ready_devices(networkId)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_material_usages_network ON material_usages(networkId)');
  }

  Future<void> migrateInventoryEnhancements(DatabaseExecutor db) async {
    await _addColumnIfMissing(
        db, 'purchases', 'minimumQuantity', "TEXT NOT NULL DEFAULT '0'");
    await _addColumnIfMissing(
        db, 'material_usages', 'usedAt', "TEXT NOT NULL DEFAULT ''");
    await _addColumnIfMissing(
        db, 'material_usages', 'location', "TEXT NOT NULL DEFAULT ''");
    await _addColumnIfMissing(
        db, 'ready_devices', 'createdAt', "TEXT NOT NULL DEFAULT ''");
    await _addColumnIfMissing(
        db, 'ready_devices', 'location', "TEXT NOT NULL DEFAULT ''");
  }

  Future<void> migrateDistributionTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS distribution_areas (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        networkId INTEGER NOT NULL DEFAULT 1,
        name TEXT NOT NULL,
        parentId INTEGER,
        areaType TEXT NOT NULL DEFAULT 'main'
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS distribution_points (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        networkId INTEGER NOT NULL DEFAULT 1,
        areaId INTEGER,
        pointNumber TEXT NOT NULL DEFAULT '',
        name TEXT NOT NULL,
        placeType TEXT NOT NULL DEFAULT 'other',
        location TEXT NOT NULL DEFAULT '',
        notes TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS point_assets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        networkId INTEGER NOT NULL DEFAULT 1,
        pointId INTEGER NOT NULL,
        assetType TEXT NOT NULL DEFAULT 'other',
        name TEXT NOT NULL DEFAULT '',
        type TEXT NOT NULL DEFAULT '',
        model TEXT NOT NULL DEFAULT '',
        quantity REAL NOT NULL DEFAULT 1,
        notes TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS switch_ports (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        networkId INTEGER NOT NULL DEFAULT 1,
        pointId INTEGER NOT NULL,
        switchAssetId INTEGER NOT NULL,
        portNumber INTEGER NOT NULL,
        isUplink INTEGER NOT NULL DEFAULT 0,
        customerName TEXT NOT NULL DEFAULT '',
        modemReference TEXT NOT NULL DEFAULT '',
        deviceId INTEGER,
        notes TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS switch_broadcast_links (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        networkId INTEGER NOT NULL DEFAULT 1,
        pointId INTEGER NOT NULL,
        switchAssetId INTEGER NOT NULL,
        deviceId INTEGER NOT NULL,
        notes TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_areas_network ON distribution_areas(networkId)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_points_network_area ON distribution_points(networkId, areaId)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_point_assets_point ON point_assets(pointId)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_switch_ports_switch ON switch_ports(switchAssetId)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_switch_links_switch ON switch_broadcast_links(switchAssetId)');
  }


  Future<bool> _tableExists(DatabaseExecutor db, String table) async {
    final rows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
        [table]);
    return rows.isNotEmpty;
  }

  /// v11: blind-index columns for duplicate checks, status timestamps,
  /// purchase currency, stock links between points and purchases, the audit
  /// log and encrypted device photos.
  Future<void> migrateV11(DatabaseExecutor db) async {
    await _addColumnIfMissing(db, _table, 'macHash', "TEXT NOT NULL DEFAULT ''");
    await _addColumnIfMissing(db, _table, 'ipHash', "TEXT NOT NULL DEFAULT ''");
    await _addColumnIfMissing(
        db, _table, 'statusChangedAt', "TEXT NOT NULL DEFAULT ''");
    await _addColumnIfMissing(
        db, 'purchases', 'currency', "TEXT NOT NULL DEFAULT ''");
    for (final table in ['ready_devices', 'material_usages']) {
      await _addColumnIfMissing(db, table, 'pointId', 'INTEGER');
      await _addColumnIfMissing(db, table, 'assetId', 'INTEGER');
    }
    await _addColumnIfMissing(db, 'point_assets', 'purchaseId', 'INTEGER');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS audit_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        networkId INTEGER NOT NULL DEFAULT 1,
        at TEXT NOT NULL,
        action TEXT NOT NULL,
        entity TEXT NOT NULL,
        entityId INTEGER,
        summary TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS device_photos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        networkId INTEGER NOT NULL DEFAULT 1,
        deviceId INTEGER NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
        createdAt TEXT NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        data BLOB NOT NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_devices_machash ON $_table(networkId, macHash)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_devices_iphash ON $_table(networkId, ipHash)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_audit_network ON audit_log(networkId, id)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_photos_device ON device_photos(deviceId)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_ready_asset ON ready_devices(assetId)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_usage_asset ON material_usages(assetId)');
    await _backfillDeviceHashes(db);
    await _cleanOrphans(db);
  }

  Future<void> _backfillDeviceHashes(DatabaseExecutor db) async {
    final rows = await db.query(_table,
        columns: ['id', 'ipAddress', 'macAddress', 'ipHash', 'macHash']);
    for (final row in rows) {
      if ('${row['ipHash'] ?? ''}'.isNotEmpty ||
          '${row['macHash'] ?? ''}'.isNotEmpty) {
        continue;
      }
      final ip = await CredentialVault.decrypt('${row['ipAddress'] ?? ''}');
      final mac = await CredentialVault.decrypt('${row['macAddress'] ?? ''}');
      final ipN = normalizeIp(ip) ?? ip.trim();
      final macN = normalizeMac(mac) ?? mac.trim().toLowerCase();
      if (ipN.isEmpty && macN.isEmpty) continue;
      await db.update(
          _table,
          {
            'ipHash': await CredentialVault.blindIndex('ip', ipN),
            'macHash': await CredentialVault.blindIndex('mac', macN),
          },
          where: 'id = ?',
          whereArgs: [row['id']]);
    }
  }

  /// Removes references left behind by older versions that did not clean up
  /// when a device, point or switch was deleted.
  Future<void> _cleanOrphans(DatabaseExecutor db) async {
    if (await _tableExists(db, 'switch_ports')) {
      await db.execute(
          'UPDATE switch_ports SET deviceId = NULL WHERE deviceId IS NOT NULL AND deviceId NOT IN (SELECT id FROM $_table)');
    }
    if (await _tableExists(db, 'switch_broadcast_links')) {
      await db.execute(
          'DELETE FROM switch_broadcast_links WHERE deviceId NOT IN (SELECT id FROM $_table)');
    }
  }

  Future<void> _addColumnIfMissing(DatabaseExecutor db, String table,
      String column, String definition) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    if (columns.isNotEmpty &&
        !columns.any((entry) => entry['name'] == column)) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }

  Future<void> _createPurchasesTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS purchases (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        networkId INTEGER NOT NULL DEFAULT 1,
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
        boxSize TEXT NOT NULL DEFAULT '',
        minimumQuantity TEXT NOT NULL DEFAULT '0',
        isDemo INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  Future<void> _createInventoryTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ready_devices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        networkId INTEGER NOT NULL DEFAULT 1,
        purchaseId INTEGER NOT NULL,
        ipAddress TEXT NOT NULL DEFAULT '',
        macAddress TEXT NOT NULL DEFAULT '',
        vlanId TEXT NOT NULL DEFAULT '',
        broadcastType TEXT NOT NULL DEFAULT '',
        location TEXT NOT NULL DEFAULT '',
        createdAt TEXT NOT NULL DEFAULT '',
        notes TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS material_usages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        networkId INTEGER NOT NULL DEFAULT 1,
        purchaseId INTEGER NOT NULL,
        quantityUsed TEXT NOT NULL,
        usedAt TEXT NOT NULL DEFAULT '',
        location TEXT NOT NULL DEFAULT '',
        notes TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_ready_devices_purchase ON ready_devices(purchaseId)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_material_usages_purchase ON material_usages(purchaseId)');
  }

  Future<void> _addIsDemoColumnIfMissing(DatabaseExecutor db) async {
    final columns = await db.rawQuery('PRAGMA table_info(purchases)');
    if (!columns.any((column) => column['name'] == 'isDemo')) {
      await db.execute(
          'ALTER TABLE purchases ADD COLUMN isDemo INTEGER NOT NULL DEFAULT 0');
    }
  }

  Future<List<Network>> getNetworks() async {
    final db = await database;
    final rows = await db.query('networks', orderBy: 'id ASC');
    return rows.map((row) => Network.fromMap(row)).toList();
  }

  Future<int> insertNetwork(String name,
      {String? code, String colorHex = '#0D9488', bool isActive = true,
      String area = '', String phone = '', String notes = ''}) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError('اسم الشبكة مطلوب');
    final db = await database;
    final duplicate = await db.rawQuery(
        'SELECT id FROM networks WHERE lower(name) = lower(?) LIMIT 1',
        [cleanName]);
    if (duplicate.isNotEmpty) throw StateError('اسم الشبكة مستخدم مسبقًا.');
    final cleanCode = (code ?? '').trim().toUpperCase();
    if (cleanCode.isNotEmpty && !RegExp(r'^[A-Z0-9]{3,4}$').hasMatch(cleanCode)) throw ArgumentError('رمز الشبكة يجب أن يتكون من 3 أو 4 أحرف أو أرقام.');
    if (cleanCode.isNotEmpty && await _networkCodeExists(db, cleanCode)) {
      throw StateError('رمز الشبكة مستخدم مسبقًا.');
    }
    final id = await db.transaction((txn) async {
      final newId = await txn.insert('networks', {
      'name': cleanName,
      'code': cleanCode.isEmpty ? 'TMP-${DateTime.now().microsecondsSinceEpoch}' : cleanCode,
      'colorHex': colorHex,
      'isActive': isActive ? 1 : 0,
      'area': area.trim(),
      'phone': phone.trim(),
      'notes': notes.trim(),
      'createdAt': DateTime.now().toIso8601String(),
      });
      if (cleanCode.isEmpty) {
        String? generated;
        for (var candidate = 1; candidate <= 46655; candidate++) {
          final value = 'N${candidate.toRadixString(36).toUpperCase().padLeft(3, '0')}';
          if (!await _networkCodeExists(txn, value)) {
            generated = value;
            break;
          }
        }
        if (generated == null) throw StateError('تعذر إنشاء رمز تلقائي؛ أدخل رمزًا مختصرًا فريدًا.');
        await txn.update('networks', {'code': generated}, where: 'id = ?', whereArgs: [newId]);
      }
      await AuditService.log(txn, networkId: newId, action: 'create', entity: 'network', entityId: newId, summary: 'إضافة شبكة: $cleanName');
      return newId;
    });
    return id;
  }

  Future<bool> _networkCodeExists(DatabaseExecutor db, String code, {int? exceptId}) async {
    final rows = await db.query('networks', columns: ['id'],
        where: 'upper(code) = ?${exceptId == null ? '' : ' AND id != ?'}',
        whereArgs: exceptId == null ? [code] : [code, exceptId], limit: 1);
    return rows.isNotEmpty;
  }

  Future<int> updateNetwork(int id, String name,
      {String? code, String colorHex = '#0D9488', bool isActive = true,
      String area = '', String phone = '', String notes = ''}) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError('اسم الشبكة مطلوب');
    final db = await database;
    final duplicate = await db.rawQuery(
        'SELECT id FROM networks WHERE lower(name) = lower(?) AND id != ? LIMIT 1',
        [cleanName, id]);
    if (duplicate.isNotEmpty) throw StateError('اسم الشبكة مستخدم مسبقًا.');
    final cleanCode = (code ?? '').trim().toUpperCase();
    if (cleanCode.isNotEmpty && !RegExp(r'^[A-Z0-9]{3,4}$').hasMatch(cleanCode)) throw ArgumentError('رمز الشبكة يجب أن يتكون من 3 أو 4 أحرف أو أرقام.');
    if (cleanCode.isNotEmpty && await _networkCodeExists(db, cleanCode, exceptId: id)) {
      throw StateError('رمز الشبكة مستخدم مسبقًا.');
    }
    final updated = await db.update('networks', {
      'name': cleanName,
      if (code != null) 'code': cleanCode,
      'colorHex': colorHex,
      'isActive': isActive ? 1 : 0,
      'area': area.trim(),
      'phone': phone.trim(),
      'notes': notes.trim(),
    },
        where: 'id = ?', whereArgs: [id]);
    if (updated > 0) await AuditService.log(db, networkId: id, action: 'update', entity: 'network', entityId: id, summary: 'تعديل بيانات الشبكة: $cleanName');
    return updated;
  }

  Future<int> deleteNetwork(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      final networks = await txn.query('networks', columns: ['id']);
      if (networks.length <= 1) {
        throw StateError('يجب إبقاء شبكة واحدة على الأقل.');
      }
      for (final table in [
        _table,
        'purchases',
        'ready_devices',
        'material_usages',
        'distribution_areas',
        'distribution_points',
        'clients',
      ]) {
        final rows = await txn.rawQuery(
            'SELECT COUNT(*) AS count FROM $table WHERE networkId = ?', [id]);
        if (((rows.first['count'] as num?)?.toInt() ?? 0) > 0) {
          throw StateError(
              'لا يمكن حذف شبكة مرتبطة بأجهزة أو مشتريات أو مخزون أو نقاط توزيع.');
        }
      }
      await AuditService.log(txn,
          networkId: id,
          action: 'delete',
          entity: 'network',
          entityId: id,
          summary: 'حذف شبكة');
      return txn.delete('networks', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<bool> _networkExists(DatabaseExecutor db, int id) async {
    final rows = await db.query('networks',
        columns: ['id'], where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isNotEmpty;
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
    values['ipHash'] = await CredentialVault.blindIndex(
        'ip', normalizeIp(device.ipAddress) ?? device.ipAddress.trim());
    values['macHash'] = await CredentialVault.blindIndex(
        'mac', normalizeMac(device.macAddress) ?? device.macAddress.trim());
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
    if (!await _networkExists(db, device.networkId)) {
      throw StateError('الشبكة المحددة غير موجودة.');
    }
    final prepared = await _prepareDevice(db, device);
    final map = await _encryptedMap(prepared);
    map.remove('id');
    final id = await db.transaction((txn) async {
      final newId = await txn.insert(_table, map);
      await AuditService.log(txn,
          networkId: prepared.networkId,
          action: 'create',
          entity: 'device',
          entityId: newId,
          summary: 'إضافة جهاز: ${_deviceLabel(prepared)}');
      return newId;
    });
    clearCache();
    return id;
  }

  String _deviceLabel(Device d) {
    final id = d.ipAddress.isNotEmpty ? d.ipAddress : d.macAddress;
    return [d.customerName, id].where((e) => e.isNotEmpty).join(' — ');
  }

  /// Normalises IP/MAC, rejects duplicates inside the network and stamps the
  /// status-change time. [previous] is the stored version when editing.
  Future<Device> _prepareDevice(DatabaseExecutor db, Device device,
      {Device? previous}) async {
    if (device.siteId != null) {
      final sites = await db.query('distribution_points', columns: ['id'],
          where: 'id = ? AND networkId = ?', whereArgs: [device.siteId, device.networkId], limit: 1);
      if (sites.isEmpty) throw StateError('نقطة البث المختارة لا تتبع الشبكة المحددة.');
    }
    if (device.clientId != null) {
      final clients = await db.query('clients', columns: ['id', 'siteId'],
          where: 'id = ? AND networkId = ?', whereArgs: [device.clientId, device.networkId], limit: 1);
      if (clients.isEmpty) throw StateError('العميل المحدد لا يتبع الشبكة المحددة.');
      final clientSiteId = (clients.first['siteId'] as num?)?.toInt();
      if (device.siteId != null && clientSiteId != device.siteId) {
        throw StateError('موقع الجهاز يجب أن يطابق موقع العميل.');
      }
    }
    final ip = normalizeIp(device.ipAddress);
    if (ip == null) throw ArgumentError('عنوان IP غير صالح.');
    final mac = normalizeMac(device.macAddress);
    if (mac == null) throw ArgumentError('عنوان MAC غير صالح.');
    final duplicate = await duplicateReason(db,
        networkId: device.networkId, ip: ip, mac: mac, excludeId: device.id);
    if (duplicate != null) throw StateError(duplicate);
    final now = DateTime.now().toIso8601String();
    final changedAt = previous == null || previous.status != device.status
        ? now
        : previous.statusChangedAt;
    return device.copyWith(
        ipAddress: ip, macAddress: mac, statusChangedAt: changedAt);
  }

  Future<int?> _findDeviceId(DatabaseExecutor db, int networkId,
      {String macHash = '', String ipHash = '', int? excludeId}) async {
    Future<int?> byColumn(String column, String hash, {bool global = false}) async {
      if (hash.isEmpty) return null;
      final rows = await db.query(_table,
          columns: ['id'],
          where: '${global ? '' : 'networkId = ? AND '}$column = ?${excludeId == null ? '' : ' AND id != ?'}',
          whereArgs: [if (!global) networkId, hash, if (excludeId != null) excludeId],
          limit: 1);
      return rows.isEmpty ? null : (rows.first['id'] as num).toInt();
    }

    return await byColumn('macHash', macHash, global: true) ??
        await byColumn('ipHash', ipHash);
  }

  /// A readable reason when another device in the same network already uses
  /// this IP or MAC, otherwise null. Empty values never count as duplicates.
  Future<String?> duplicateReason(DatabaseExecutor db,
      {required int networkId,
      required String ip,
      required String mac,
      int? excludeId}) async {
    final macId = mac.isEmpty
        ? null
        : await _findDeviceId(db, networkId,
            macHash: await CredentialVault.blindIndex('mac', mac),
            excludeId: excludeId);
    if (macId != null) return 'عنوان MAC مسجل مسبقًا لجهاز آخر.';
    final ipId = ip.isEmpty
        ? null
        : await _findDeviceId(db, networkId,
            ipHash: await CredentialVault.blindIndex('ip', ip),
            excludeId: excludeId);
    if (ipId != null) return 'عنوان IP مسجل مسبقًا لجهاز آخر في هذه الشبكة.';
    return null;
  }

  Future<String?> checkDuplicate(
      {required int networkId,
      required String ip,
      required String mac,
      int? excludeId}) async {
    final db = await database;
    return duplicateReason(db,
        networkId: networkId,
        ip: normalizeIp(ip) ?? ip.trim(),
        mac: normalizeMac(mac) ?? mac.trim().toLowerCase(),
        excludeId: excludeId);
  }

  Future<void> insertMany(List<Device> devices, {int? networkId}) async {
    if (devices.isEmpty) return;
    await importDevices([for (final d in devices) ImportCandidate(d)],
        networkId: networkId ?? devices.first.networkId);
  }

  Device _mergeImported(Device existing, ImportCandidate item) {
    final incoming = item.device;
    String pick(String old, String value) => value.trim().isEmpty ? old : value;
    return existing.copyWith(
      ipAddress: pick(existing.ipAddress, incoming.ipAddress),
      macAddress: pick(existing.macAddress, incoming.macAddress),
      broadcastType:
          item.broadcastGiven ? incoming.broadcastType : existing.broadcastType,
      vlanId: pick(existing.vlanId, incoming.vlanId),
      customerName: pick(existing.customerName, incoming.customerName),
      phone: pick(existing.phone, incoming.phone),
      location: pick(existing.location, incoming.location),
      model: pick(existing.model, incoming.model),
      status: item.statusGiven ? incoming.status : existing.status,
      notes: pick(existing.notes, incoming.notes),
    );
  }

  /// Imports validated rows, skipping or updating devices that already exist
  /// (matched by MAC, then IP, inside the same network).
  Future<ImportSummary> importDevices(List<ImportCandidate> items,
      {required int networkId,
      ImportDuplicateMode mode = ImportDuplicateMode.skip}) async {
    if (items.isEmpty) return const ImportSummary();
    final db = await database;
    if (!await _networkExists(db, networkId)) {
      throw StateError('الشبكة المحددة غير موجودة.');
    }
    final now = DateTime.now().toIso8601String();
    final inserts = <Map<String, Object?>>[];
    final updates = <int, Map<String, Object?>>{};
    final seenIp = <String>{};
    final seenMac = <String>{};
    var skipped = 0;
    for (final item in items) {
      final d = item.device.copyWith(networkId: networkId);
      final ip = normalizeIp(d.ipAddress) ?? '';
      final mac = normalizeMac(d.macAddress) ?? '';
      final ipHash = await CredentialVault.blindIndex('ip', ip);
      final macHash = await CredentialVault.blindIndex('mac', mac);
      final existingId =
          await _findDeviceId(db, networkId, macHash: macHash, ipHash: ipHash);
      if (existingId != null) {
        if (mode == ImportDuplicateMode.skip || updates.containsKey(existingId)) {
          skipped++;
          continue;
        }
        final existing = await getById(existingId);
        if (existing == null) {
          skipped++;
          continue;
        }
        final merged = _mergeImported(existing, ImportCandidate(d,
            statusGiven: item.statusGiven, broadcastGiven: item.broadcastGiven));
        final changedAt =
            merged.status != existing.status ? now : existing.statusChangedAt;
        final conflict = await duplicateReason(db,
            networkId: networkId,
            ip: normalizeIp(merged.ipAddress) ?? '',
            mac: normalizeMac(merged.macAddress) ?? '',
            excludeId: existingId);
        if (conflict != null) {
          skipped++;
          continue;
        }
        updates[existingId] = await _encryptedMap(
            merged.copyWith(id: existingId, statusChangedAt: changedAt));
        continue;
      }
      if ((macHash.isNotEmpty && seenMac.contains(macHash)) ||
          (ipHash.isNotEmpty && seenIp.contains(ipHash))) {
        skipped++;
        continue;
      }
      if (macHash.isNotEmpty) seenMac.add(macHash);
      if (ipHash.isNotEmpty) seenIp.add(ipHash);
      inserts.add(await _encryptedMap(
          d.copyWith(ipAddress: ip, macAddress: mac, statusChangedAt: now)));
    }
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final map in inserts) {
        map.remove('id');
        batch.insert(_table, map);
      }
      for (final entry in updates.entries) {
        final map = Map<String, Object?>.from(entry.value)..remove('id');
        batch.update(_table, map, where: 'id = ?', whereArgs: [entry.key]);
      }
      await batch.commit(noResult: true);
      await AuditService.log(txn,
          networkId: networkId,
          action: 'import',
          entity: 'device',
          summary:
              'استيراد Excel: ${inserts.length} مضاف، ${updates.length} محدّث، $skipped متجاوز');
    });
    clearCache();
    return ImportSummary(
        inserted: inserts.length, updated: updates.length, skipped: skipped);
  }

  Future<int> update(Device device) async {
    final id = device.id;
    if (id == null) throw ArgumentError('معرف الجهاز مطلوب');
    final db = await database;
    if (!await _networkExists(db, device.networkId)) {
      throw StateError('الشبكة المحددة غير موجودة.');
    }
    final rows =
        await db.query(_table, where: 'id = ?', whereArgs: [id], limit: 1);
    final previous = rows.isEmpty ? null : await _decryptRow(rows.first);
    final prepared = await _prepareDevice(db, device, previous: previous);
    final values = await _encryptedMap(prepared);
    final changed = await db.transaction((txn) async {
      final count =
          await txn.update(_table, values, where: 'id = ?', whereArgs: [id]);
      final statusChanged = previous != null && previous.status != prepared.status;
      await AuditService.log(txn,
          networkId: prepared.networkId,
          action: statusChanged ? 'status' : 'update',
          entity: 'device',
          entityId: id,
          summary: statusChanged
              ? '${_deviceLabel(prepared)}: ${statusLabelForAudit(previous.status)} → ${statusLabelForAudit(prepared.status)}'
              : 'تعديل جهاز: ${_deviceLabel(prepared)}');
      return count;
    });
    clearCache();
    return changed;
  }

  static String statusLabelForAudit(DeviceStatus status) {
    switch (status) {
      case DeviceStatus.active:
        return 'نشط';
      case DeviceStatus.maintenance:
        return 'تحت الصيانة';
      case DeviceStatus.monitoring:
        return 'تحت المراقبة';
      case DeviceStatus.stopped:
        return 'متوقف';
      case DeviceStatus.followUp:
        return 'يحتاج متابعة';
      case DeviceStatus.damaged:
        return 'تالف';
    }
  }

  Future<int> delete(int id) async {
    final db = await database;
    final result = await db.transaction((txn) async {
      final rows =
          await txn.query(_table, where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) return 0;
      final device = await _decryptRow(rows.first);
      await txn.update('switch_ports', {'deviceId': null},
          where: 'deviceId = ?', whereArgs: [id]);
      await txn.delete('switch_broadcast_links',
          where: 'deviceId = ?', whereArgs: [id]);
      await txn.delete('device_photos', where: 'deviceId = ?', whereArgs: [id]);
      final count = await txn.delete(_table, where: 'id = ?', whereArgs: [id]);
      await AuditService.log(txn,
          networkId: device.networkId,
          action: 'delete',
          entity: 'device',
          entityId: id,
          summary: 'حذف جهاز: ${_deviceLabel(device)}');
      return count;
    });
    clearCache();
    return result;
  }

  Future<List<Device>> getAll({int? networkId}) async {
    var all = _deviceCache;
    if (all == null) {
      final db = await database;
      final rows = await db.query(_table);
      final loaded = <Device>[];
      for (var i = 0; i < rows.length; i += 40) {
        final chunk = rows.skip(i).take(40);
        loaded.addAll(await Future.wait(chunk.map(_decryptRow)));
        // Let the UI thread draw between batches on large databases.
        await Future<void>.delayed(Duration.zero);
      }
      loaded.sort((a, b) => compareIp(a.ipAddress, b.ipAddress));
      all = _deviceCache = loaded;
    }
    final selected = networkId == null
        ? all
        : all.where((d) => d.networkId == networkId);
    return List<Device>.of(selected);
  }

  Future<Device?> getById(int id) async {
    final db = await database;
    final rows =
        await db.query(_table, where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : _decryptRow(rows.first);
  }

  Future<int> insertPurchase(Purchase purchase) async {
    final db = await database;
    if (!await _networkExists(db, purchase.networkId)) {
      throw StateError('الشبكة المحددة غير موجودة.');
    }
    final map = await _encryptedPurchaseMap(purchase);
    map.remove('id');
    return db.transaction((txn) async {
      final id = await txn.insert('purchases', map);
      await AuditService.log(txn,
          networkId: purchase.networkId,
          action: 'create',
          entity: 'purchase',
          entityId: id,
          summary: 'إضافة شراء: ${describePurchase(purchase)}');
      return id;
    });
  }

  Future<int> updatePurchase(Purchase purchase) async {
    if (purchase.id == null) throw ArgumentError('معرف سجل الشراء مطلوب');
    final db = await database;
    final values = await _encryptedPurchaseMap(purchase);
    return db.transaction((txn) async {
      if (!await _networkExists(txn, purchase.networkId)) {
        throw StateError('الشبكة المحددة غير موجودة.');
      }
      final rows = await txn.query('purchases',
          where: 'id = ?', whereArgs: [purchase.id], limit: 1);
      if (rows.isEmpty) return 0;
      final previous = await _decryptPurchaseRow(rows.first);
      final readyCount = await _readyCount(txn, purchase.id!);
      final materialUsed = await _materialUsed(txn, purchase.id!);
      if (previous.category != purchase.category &&
          (readyCount > 0 || materialUsed > 0)) {
        throw StateError('لا يمكن تغيير صنف شراء مرتبط بمخزون مستخدم.');
      }
      if (_purchasedQuantity(purchase) + 0.000001 < readyCount + materialUsed) {
        throw StateError('الكمية الجديدة أقل من الكمية المصروفة أو المركبة.');
      }
      if (previous.networkId != purchase.networkId) {
        final linked = await txn.rawQuery(
            'SELECT COUNT(*) AS count FROM point_assets WHERE purchaseId = ?',
            [purchase.id]);
        if (((linked.first['count'] as num?)?.toInt() ?? 0) > 0) {
          throw StateError(
              'لا يمكن نقل شراء مرتبط بنقاط توزيع إلى شبكة أخرى.');
        }
      }
      await AuditService.log(txn,
          networkId: purchase.networkId,
          action: 'update',
          entity: 'purchase',
          entityId: purchase.id,
          summary: 'تعديل شراء: ${describePurchase(purchase)}');
      await txn.update('ready_devices', {'networkId': purchase.networkId},
          where: 'purchaseId = ?', whereArgs: [purchase.id]);
      await txn.update('material_usages', {'networkId': purchase.networkId},
          where: 'purchaseId = ?', whereArgs: [purchase.id]);
      return txn.update('purchases', values,
          where: 'id = ?', whereArgs: [purchase.id]);
    });
  }

  Future<int> deletePurchase(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      if (await _readyCount(txn, id) > 0 || await _materialUsed(txn, id) > 0) {
        throw StateError(
            'لا يمكن حذف شراء له أجهزة جاهزة أو مواد مسجلة كمركبة.');
      }
      final rows =
          await txn.query('purchases', where: 'id = ?', whereArgs: [id], limit: 1);
      final purchase = rows.isEmpty ? null : await _decryptPurchaseRow(rows.first);
      final count = await txn.delete('purchases', where: 'id = ?', whereArgs: [id]);
      if (purchase != null) {
        await AuditService.log(txn,
            networkId: purchase.networkId,
            action: 'delete',
            entity: 'purchase',
            entityId: id,
            summary: 'حذف شراء: ${describePurchase(purchase)}');
      }
      return count;
    });
  }

  Future<List<Purchase>> getAllPurchases({int? networkId}) async {
    final db = await database;
    final rows = await db.query('purchases',
        where: networkId == null ? null : 'networkId = ?',
        whereArgs: networkId == null ? null : [networkId]);
    final purchases = <Purchase>[];
    for (final row in rows) {
      purchases.add(await _decryptPurchaseRow(row));
    }
    purchases.sort((a, b) => b.purchaseDate.compareTo(a.purchaseDate));
    return purchases;
  }

  Future<int> getReadyDeviceCount(int purchaseId) async {
    final db = await database;
    return _readyCount(db, purchaseId);
  }

  Future<double> getAvailableQuantity(int purchaseId) async {
    final db = await database;
    final rows = await db.query('purchases',
        where: 'id = ?', whereArgs: [purchaseId], limit: 1);
    if (rows.isEmpty) return 0;
    final purchase = await _decryptPurchaseRow(rows.first);
    if (purchase.category == PurchaseCategory.cable ||
        purchase.category == PurchaseCategory.box) {
      final used = await _materialUsed(db, purchaseId);
      return InventoryStock.remaining(
          purchased: _purchasedQuantity(purchase), used: used);
    }
    final ready = await _readyCount(db, purchaseId);
    return InventoryStock.remaining(
        purchased: _purchasedQuantity(purchase), used: ready.toDouble());
  }

  Future<int> insertReadyDevice(ReadyDevice readyDevice,
      {int? networkId}) async {
    final db = await database;
    final map = await _encryptedReadyDeviceMap(readyDevice);
    map.remove('id');
    map['createdAt'] = readyDevice.createdAt.isEmpty
        ? DateTime.now().toIso8601String()
        : readyDevice.createdAt;
    return db.transaction((txn) async {
      final rows = await txn.query('purchases',
          where: 'id = ?', whereArgs: [readyDevice.purchaseId], limit: 1);
      if (rows.isEmpty) throw StateError('سجل الشراء المحدد غير موجود.');
      final purchase = await _decryptPurchaseRow(rows.first);
      if (readyDevice.networkId != purchase.networkId ||
          (networkId != null && networkId != purchase.networkId)) {
        throw StateError('لا يمكن استخدام مخزون تابع لشبكة أخرى.');
      }
      map['networkId'] = purchase.networkId;
      if (!_isReadyDeviceCategory(purchase.category)) {
        throw StateError('اختر جهازًا أو سويتشًا أو صنفًا قابلًا للبرمجة.');
      }
      final used = (await _readyCount(txn, readyDevice.purchaseId)).toDouble();
      if (!InventoryStock.canConsume(
        purchased: _purchasedQuantity(purchase),
        used: used,
        requested: 1,
      )) {
        throw StateError('لا توجد كمية متاحة من هذا الصنف.');
      }
      return txn.insert('ready_devices', map);
    });
  }

  Future<List<ReadyDevice>> getReadyDevices({int? networkId}) async {
    final db = await database;
    final rows = await db.query('ready_devices',
        where: networkId == null ? null : 'networkId = ?',
        whereArgs: networkId == null ? null : [networkId],
        orderBy: 'id DESC');
    final devices = <ReadyDevice>[];
    for (final source in rows) {
      final row = Map<String, Object?>.from(source);
      for (final field in const [
        'ipAddress',
        'macAddress',
        'vlanId',
        'broadcastType',
        'location',
        'notes',
      ]) {
        row[field] =
            await CredentialVault.decrypt((row[field] ?? '').toString());
      }
      devices.add(ReadyDevice(
        id: row['id'] as int?,
        networkId: (row['networkId'] as num?)?.toInt() ?? 1,
        purchaseId: row['purchaseId'] as int,
        ipAddress: (row['ipAddress'] ?? '').toString(),
        macAddress: (row['macAddress'] ?? '').toString(),
        vlanId: (row['vlanId'] ?? '').toString(),
        broadcastType: (row['broadcastType'] ?? '').toString(),
        location: (row['location'] ?? '').toString(),
        createdAt: (row['createdAt'] ?? '').toString(),
        notes: (row['notes'] ?? '').toString(),
      ));
    }
    return devices;
  }

  Future<int> deleteReadyDevice(int id) async {
    final db = await database;
    final rows = await db.query('ready_devices',
        where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return 0;
    if (rows.first['assetId'] != null) {
      throw StateError(
          'هذه الوحدة مركّبة في نقطة بث. احذف المحتوى من النقطة لتعود إلى المخزون.');
    }
    return db.transaction((txn) async {
      await AuditService.log(txn,
          networkId: (rows.first['networkId'] as num?)?.toInt() ?? 1,
          action: 'delete',
          entity: 'stock',
          entityId: id,
          summary: 'حذف جهاز جاهز وإرجاعه للمخزون');
      return txn.delete('ready_devices', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<int> insertMaterialUsage(MaterialUsage usage, {int? networkId}) async {
    final db = await database;
    final map = await _encryptedMaterialUsageMap(usage);
    map.remove('id');
    map['usedAt'] =
        usage.usedAt.isEmpty ? DateTime.now().toIso8601String() : usage.usedAt;
    return db.transaction((txn) async {
      final rows = await txn.query('purchases',
          where: 'id = ?', whereArgs: [usage.purchaseId], limit: 1);
      if (rows.isEmpty) throw StateError('سجل الشراء المحدد غير موجود.');
      final purchase = await _decryptPurchaseRow(rows.first);
      if (usage.networkId != purchase.networkId ||
          (networkId != null && networkId != purchase.networkId)) {
        throw StateError('لا يمكن استخدام مخزون تابع لشبكة أخرى.');
      }
      map['networkId'] = purchase.networkId;
      if (!_isConsumableCategory(purchase.category)) {
        throw StateError('اختر سلكًا أو صندوقًا لتسجيل استخدامه.');
      }
      final requested = _number(usage.quantityUsed);
      final used = await _materialUsed(txn, usage.purchaseId);
      if (requested <= 0) throw StateError('أدخل كمية أكبر من صفر.');
      if (purchase.category == PurchaseCategory.box &&
          requested != requested.roundToDouble()) {
        throw StateError('عدد الصناديق يجب أن يكون عددًا صحيحًا.');
      }
      if (!InventoryStock.canConsume(
        purchased: _purchasedQuantity(purchase),
        used: used,
        requested: requested,
      )) {
        throw StateError('الكمية المستخدمة أكبر من المخزون المتاح.');
      }
      return txn.insert('material_usages', map);
    });
  }

  Future<List<MaterialUsage>> getMaterialUsages({int? networkId}) async {
    final db = await database;
    final rows = await db.query('material_usages',
        where: networkId == null ? null : 'networkId = ?',
        whereArgs: networkId == null ? null : [networkId],
        orderBy: 'id DESC');
    final usages = <MaterialUsage>[];
    for (final source in rows) {
      final row = Map<String, Object?>.from(source);
      row['quantityUsed'] =
          await CredentialVault.decrypt((row['quantityUsed'] ?? '').toString());
      row['notes'] =
          await CredentialVault.decrypt((row['notes'] ?? '').toString());
      row['location'] =
          await CredentialVault.decrypt((row['location'] ?? '').toString());
      usages.add(MaterialUsage(
        id: row['id'] as int?,
        networkId: (row['networkId'] as num?)?.toInt() ?? 1,
        purchaseId: row['purchaseId'] as int,
        quantityUsed: (row['quantityUsed'] ?? '').toString(),
        usedAt: (row['usedAt'] ?? '').toString(),
        location: (row['location'] ?? '').toString(),
        notes: (row['notes'] ?? '').toString(),
      ));
    }
    return usages;
  }

  Future<int> deleteMaterialUsage(int id) async {
    final db = await database;
    final rows = await db.query('material_usages',
        where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return 0;
    if (rows.first['assetId'] != null) {
      throw StateError(
          'هذا الاستخدام مسجل من نقطة بث. احذف المحتوى من النقطة لتعود الكمية إلى المخزون.');
    }
    return db.transaction((txn) async {
      await AuditService.log(txn,
          networkId: (rows.first['networkId'] as num?)?.toInt() ?? 1,
          action: 'delete',
          entity: 'stock',
          entityId: id,
          summary: 'حذف استخدام مادة وإرجاع الكمية للمخزون');
      return txn.delete('material_usages', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<bool> hasDemoInventoryData() async {
    final db = await database;
    final rows = await db.query('purchases',
        columns: ['id'], where: 'isDemo = 1', limit: 1);
    return rows.isNotEmpty;
  }

  Future<int> addDemoInventoryData() async {
    final db = await database;
    return db.transaction((txn) async {
      final existing = await txn.query('purchases',
          columns: ['id'], where: 'isDemo = 1', limit: 1);
      if (existing.isNotEmpty) return 0;
      final today = DateTime.now().toIso8601String().substring(0, 10);
      final samples = <Purchase>[
        Purchase(
            category: PurchaseCategory.broadcastDevice,
            purchaseDate: today,
            type: 'جهاز بث تجريبي',
            model: 'Demo-AP-01',
            quantity: '4',
            unitPrice: '250',
            notes: 'بيانات تجريبية قابلة للحذف',
            isDemo: true),
        Purchase(
            category: PurchaseCategory.networkSwitch,
            purchaseDate: today,
            type: 'سويتش تجريبي',
            model: 'Demo-SW-08',
            quantity: '3',
            unitPrice: '180',
            switchSpeed: '1000',
            notes: 'بيانات تجريبية قابلة للحذف',
            isDemo: true),
        Purchase(
            category: PurchaseCategory.cable,
            purchaseDate: today,
            cableType: 'بيانات FTP',
            lengthMeters: '300',
            meterPrice: '2',
            notes: 'بيانات تجريبية قابلة للحذف',
            isDemo: true),
        Purchase(
            category: PurchaseCategory.box,
            purchaseDate: today,
            boxSize: '20×30 تجريبي',
            quantity: '12',
            unitPrice: '8',
            notes: 'بيانات تجريبية قابلة للحذف',
            isDemo: true),
        Purchase(
            category: PurchaseCategory.other,
            purchaseDate: today,
            type: 'ملحق شبكات تجريبي',
            model: 'Demo-ACC',
            quantity: '2',
            unitPrice: '25',
            notes: 'بيانات تجريبية قابلة للحذف',
            isDemo: true),
      ];
      final ids = <int>[];
      for (final purchase in samples) {
        ids.add(await txn.insert(
            'purchases', await _encryptedPurchaseMap(purchase)));
      }
      await txn.insert(
          'ready_devices',
          await _encryptedReadyDeviceMap(ReadyDevice(
              purchaseId: ids[0],
              ipAddress: '192.0.2.10',
              macAddress: '02:00:00:00:00:10',
              vlanId: '120',
              broadcastType: 'منزلي',
              notes: 'جهاز تجريبي جاهز')));
      await txn.insert(
          'ready_devices',
          await _encryptedReadyDeviceMap(
              ReadyDevice(purchaseId: ids[1], notes: 'سويتش تجريبي جاهز')));
      await txn.insert(
          'material_usages',
          await _encryptedMaterialUsageMap(MaterialUsage(
              purchaseId: ids[2],
              quantityUsed: '25.5',
              notes: 'كابل تجريبي مركّب')));
      await txn.insert(
          'material_usages',
          await _encryptedMaterialUsageMap(MaterialUsage(
              purchaseId: ids[3],
              quantityUsed: '2',
              notes: 'صندوقان تجريبيان مركّبان')));
      return ids.length;
    });
  }

  Future<int> deleteDemoInventoryData() async {
    final db = await database;
    return db.transaction((txn) async {
      final demoRows =
          await txn.query('purchases', columns: ['id'], where: 'isDemo = 1');
      final ids = demoRows.map((row) => row['id'] as int).toList();
      for (final id in ids) {
        await txn
            .delete('ready_devices', where: 'purchaseId = ?', whereArgs: [id]);
        await txn.delete('material_usages',
            where: 'purchaseId = ?', whereArgs: [id]);
        await txn.delete('purchases', where: 'id = ?', whereArgs: [id]);
      }
      return ids.length;
    });
  }


  // ---------------------------------------------------------------------------
  // Stock linked to distribution points
  // ---------------------------------------------------------------------------

  /// Purchases of the network that still have unused quantity.
  Future<List<PurchaseStock>> getStockOptions(int networkId) async {
    final db = await database;
    final purchases = await getAllPurchases(networkId: networkId);
    final options = <PurchaseStock>[];
    for (final purchase in purchases) {
      final id = purchase.id;
      if (id == null) continue;
      final used = isConsumableCategory(purchase.category)
          ? await _materialUsed(db, id)
          : (await _readyCount(db, id)).toDouble();
      final available =
          InventoryStock.remaining(purchased: _purchasedQuantity(purchase), used: used);
      if (available > InventoryStock.tolerance) {
        options.add(PurchaseStock(purchase, available));
      }
    }
    return options;
  }

  /// Quantity already taken from [purchaseId] by one point asset.
  Future<double> assetConsumption(int assetId) async {
    final db = await database;
    final ready = await db.rawQuery(
        'SELECT COUNT(*) AS count FROM ready_devices WHERE assetId = ?',
        [assetId]);
    final count = (ready.first['count'] as num?)?.toInt() ?? 0;
    if (count > 0) return count.toDouble();
    return _materialUsedWhere(db, 'assetId = ?', [assetId]);
  }

  Future<double> _materialUsedWhere(
      DatabaseExecutor db, String where, List<Object?> args) async {
    final rows = await db.query('material_usages',
        columns: ['quantityUsed'], where: where, whereArgs: args);
    var total = 0.0;
    for (final row in rows) {
      total += _number(
          await CredentialVault.decrypt('${row['quantityUsed'] ?? ''}'));
    }
    return total;
  }

  /// Gives back everything a point asset took from stock.
  Future<void> releaseAssetStock(DatabaseExecutor txn, int assetId) async {
    await txn.delete('ready_devices', where: 'assetId = ?', whereArgs: [assetId]);
    await txn.delete('material_usages', where: 'assetId = ?', whereArgs: [assetId]);
  }

  /// Makes stock match a point asset: releases what it held before, then takes
  /// [quantity] from [purchaseId] (devices/switches become `ready_devices`
  /// rows, cables/boxes become `material_usages`). Runs inside the caller's
  /// transaction so a failed check leaves stock untouched.
  Future<void> syncAssetStock(
    DatabaseExecutor txn, {
    required int networkId,
    required int pointId,
    required int assetId,
    required int? purchaseId,
    required double quantity,
    required String pointName,
  }) async {
    await releaseAssetStock(txn, assetId);
    if (purchaseId == null) return;
    final rows = await txn.query('purchases',
        where: 'id = ?', whereArgs: [purchaseId], limit: 1);
    if (rows.isEmpty) throw StateError('سجل الشراء المحدد غير موجود.');
    final purchase = await _decryptPurchaseRow(rows.first);
    if (purchase.networkId != networkId) {
      throw StateError('لا يمكن استخدام مخزون تابع لشبكة أخرى.');
    }
    if (quantity <= 0) throw StateError('أدخل كمية أكبر من صفر.');
    final now = DateTime.now().toIso8601String();
    if (isConsumableCategory(purchase.category)) {
      if (purchase.category == PurchaseCategory.box &&
          quantity != quantity.roundToDouble()) {
        throw StateError('عدد الصناديق يجب أن يكون عددًا صحيحًا.');
      }
      final used = await _materialUsed(txn, purchaseId);
      if (!InventoryStock.canConsume(
          purchased: _purchasedQuantity(purchase),
          used: used,
          requested: quantity)) {
        throw StateError('الكمية المطلوبة أكبر من المخزون المتاح.');
      }
      final map = await _encryptedMaterialUsageMap(MaterialUsage(
          networkId: networkId,
          purchaseId: purchaseId,
          quantityUsed: _formatQuantity(quantity),
          usedAt: now,
          location: pointName,
          notes: 'مركّب في نقطة: $pointName',
          pointId: pointId,
          assetId: assetId));
      map.remove('id');
      await txn.insert('material_usages', map);
    } else {
      if (!_isReadyDeviceCategory(purchase.category)) {
        throw StateError('هذا الصنف لا يمكن ربطه بالمخزون.');
      }
      if (quantity != quantity.roundToDouble()) {
        throw StateError('عدد الوحدات يجب أن يكون عددًا صحيحًا.');
      }
      final count = quantity.round();
      final used = (await _readyCount(txn, purchaseId)).toDouble();
      if (!InventoryStock.canConsume(
          purchased: _purchasedQuantity(purchase),
          used: used,
          requested: quantity)) {
        throw StateError('الكمية المطلوبة أكبر من المخزون المتاح.');
      }
      for (var i = 0; i < count; i++) {
        final map = await _encryptedReadyDeviceMap(ReadyDevice(
            networkId: networkId,
            purchaseId: purchaseId,
            location: pointName,
            createdAt: now,
            notes: 'مركّب في نقطة: $pointName',
            pointId: pointId,
            assetId: assetId));
        map.remove('id');
        await txn.insert('ready_devices', map);
      }
    }
  }

  String _formatQuantity(double value) => value == value.roundToDouble()
      ? value.round().toString()
      : value.toString();

  // ---------------------------------------------------------------------------
  // Device photos (stored encrypted inside the database so backups include them)
  // ---------------------------------------------------------------------------

  Future<int> addDevicePhoto(Device device, List<int> bytes,
      {String note = ''}) async {
    final id = device.id;
    if (id == null) throw ArgumentError('احفظ الجهاز أولًا.');
    if (bytes.length > 4 * 1024 * 1024) {
      throw StateError('حجم الصورة أكبر من 4 ميجابايت.');
    }
    final db = await database;
    final count = await db.rawQuery(
        'SELECT COUNT(*) AS count FROM device_photos WHERE deviceId = ?', [id]);
    if (((count.first['count'] as num?)?.toInt() ?? 0) >= 12) {
      throw StateError('الحد الأقصى 12 صورة لكل جهاز.');
    }
    final data = await CredentialVault.encryptBytes(bytes);
    final noteCipher = await CredentialVault.encrypt(note.trim());
    return db.transaction((txn) async {
      final photoId = await txn.insert('device_photos', {
        'networkId': device.networkId,
        'deviceId': id,
        'createdAt': DateTime.now().toIso8601String(),
        'note': noteCipher,
        'data': data,
      });
      await AuditService.log(txn,
          networkId: device.networkId,
          action: 'create',
          entity: 'device',
          entityId: id,
          summary: 'إرفاق صورة بالجهاز: ${_deviceLabel(device)}');
      return photoId;
    });
  }

  Future<List<Map<String, Object?>>> getDevicePhotos(int deviceId) async {
    final db = await database;
    final rows = await db.query('device_photos',
        columns: ['id', 'createdAt', 'note'],
        where: 'deviceId = ?',
        whereArgs: [deviceId],
        orderBy: 'id DESC');
    final result = <Map<String, Object?>>[];
    for (final row in rows) {
      result.add({
        'id': row['id'],
        'createdAt': row['createdAt'],
        'note': await CredentialVault.decrypt('${row['note'] ?? ''}'),
      });
    }
    return result;
  }

  Future<List<int>?> getDevicePhotoBytes(int photoId) async {
    final db = await database;
    final rows = await db.query('device_photos',
        columns: ['data'], where: 'id = ?', whereArgs: [photoId], limit: 1);
    if (rows.isEmpty) return null;
    return CredentialVault.decryptBytes(rows.first['data'] as List<int>);
  }

  Future<void> deleteDevicePhoto(int photoId) async {
    final db = await database;
    await db.delete('device_photos', where: 'id = ?', whereArgs: [photoId]);
  }

  Future<List<AuditEntry>> getAuditLog(
      {int? networkId, String? entity, int limit = 100, int offset = 0}) async {
    final db = await database;
    return AuditService.recent(db,
        networkId: networkId, entity: entity, limit: limit, offset: offset);
  }

  Future<int> _readyCount(DatabaseExecutor executor, int purchaseId) async {
    final result = await executor.rawQuery(
      'SELECT COUNT(*) AS count FROM ready_devices WHERE purchaseId = ?',
      [purchaseId],
    );
    return (result.first['count'] as num?)?.toInt() ?? 0;
  }

  Future<double> _materialUsed(
      DatabaseExecutor executor, int purchaseId) async {
    final rows = await executor.query('material_usages',
        columns: ['quantityUsed'],
        where: 'purchaseId = ?',
        whereArgs: [purchaseId]);
    var total = 0.0;
    for (final row in rows) {
      final decrypted =
          await CredentialVault.decrypt((row['quantityUsed'] ?? '').toString());
      total += _number(decrypted);
    }
    return total;
  }

  double _purchasedQuantity(Purchase purchase) {
    if (purchase.category == PurchaseCategory.cable)
      return _number(purchase.lengthMeters);
    final raw = purchase.quantity.trim();
    if (raw.isEmpty && purchase.category == PurchaseCategory.broadcastDevice)
      return 1;
    return _number(raw);
  }

  double _number(String value) =>
      double.tryParse(value.trim().replaceAll(',', '.')) ?? 0;

  bool _isReadyDeviceCategory(PurchaseCategory category) =>
      category == PurchaseCategory.broadcastDevice ||
      category == PurchaseCategory.networkSwitch ||
      category == PurchaseCategory.other;

  bool _isConsumableCategory(PurchaseCategory category) =>
      category == PurchaseCategory.cable || category == PurchaseCategory.box;

  Future<Map<String, Object?>> _encryptedReadyDeviceMap(
      ReadyDevice device) async {
    final values = Map<String, Object?>.from(device.toMap());
    for (final field in const [
      'ipAddress',
      'macAddress',
      'vlanId',
      'broadcastType',
      'location',
      'notes'
    ]) {
      values[field] =
          await CredentialVault.encrypt((values[field] ?? '').toString());
    }
    return values;
  }

  Future<Map<String, Object?>> _encryptedMaterialUsageMap(
      MaterialUsage usage) async {
    final values = Map<String, Object?>.from(usage.toMap());
    values['quantityUsed'] = await CredentialVault.encrypt(
        (values['quantityUsed'] ?? '').toString());
    values['location'] =
        await CredentialVault.encrypt((values['location'] ?? '').toString());
    values['notes'] =
        await CredentialVault.encrypt((values['notes'] ?? '').toString());
    return values;
  }

  Future<Map<String, Object?>> _encryptedPurchaseMap(Purchase purchase) async {
    final values = Map<String, Object?>.from(purchase.toMap());
    for (final entry in values.entries.toList()) {
      if (entry.key != 'id' &&
          entry.key != 'networkId' &&
          entry.key != 'isDemo' &&
          entry.value != null) {
        values[entry.key] =
            await CredentialVault.encrypt(entry.value.toString());
      }
    }
    return values;
  }

  Future<Purchase> _decryptPurchaseRow(Map<String, Object?> row) async {
    final values = Map<String, Object?>.from(row);
    for (final entry in values.entries.toList()) {
      if (entry.key != 'id' &&
          entry.key != 'networkId' &&
          entry.key != 'isDemo' &&
          entry.value != null) {
        values[entry.key] =
            await CredentialVault.decrypt(entry.value.toString());
      }
    }
    return Purchase.fromMap(values);
  }
}
