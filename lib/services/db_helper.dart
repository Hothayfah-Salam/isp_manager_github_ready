import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/device_model.dart';
import '../models/inventory_stock.dart';
import '../models/material_usage_model.dart';
import '../models/purchase_model.dart';
import '../models/ready_device_model.dart';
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
      version: 7,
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
        await _createInventoryTables(db);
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
        boxSize TEXT NOT NULL DEFAULT '',
        isDemo INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  Future<void> _createInventoryTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ready_devices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        purchaseId INTEGER NOT NULL,
        ipAddress TEXT NOT NULL DEFAULT '',
        macAddress TEXT NOT NULL DEFAULT '',
        vlanId TEXT NOT NULL DEFAULT '',
        broadcastType TEXT NOT NULL DEFAULT '',
        notes TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS material_usages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        purchaseId INTEGER NOT NULL,
        quantityUsed TEXT NOT NULL,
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
    final values = await _encryptedPurchaseMap(purchase);
    return db.transaction((txn) async {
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
      return txn.delete('purchases', where: 'id = ?', whereArgs: [id]);
    });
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

  Future<int> insertReadyDevice(ReadyDevice readyDevice) async {
    final db = await database;
    final map = await _encryptedReadyDeviceMap(readyDevice);
    map.remove('id');
    return db.transaction((txn) async {
      final rows = await txn.query('purchases',
          where: 'id = ?', whereArgs: [readyDevice.purchaseId], limit: 1);
      if (rows.isEmpty) throw StateError('سجل الشراء المحدد غير موجود.');
      final purchase = await _decryptPurchaseRow(rows.first);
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

  Future<List<ReadyDevice>> getReadyDevices() async {
    final db = await database;
    final rows = await db.query('ready_devices', orderBy: 'id DESC');
    final devices = <ReadyDevice>[];
    for (final source in rows) {
      final row = Map<String, Object?>.from(source);
      for (final field in const [
        'ipAddress',
        'macAddress',
        'vlanId',
        'broadcastType',
        'notes',
      ]) {
        row[field] =
            await CredentialVault.decrypt((row[field] ?? '').toString());
      }
      devices.add(ReadyDevice(
        id: row['id'] as int?,
        purchaseId: row['purchaseId'] as int,
        ipAddress: (row['ipAddress'] ?? '').toString(),
        macAddress: (row['macAddress'] ?? '').toString(),
        vlanId: (row['vlanId'] ?? '').toString(),
        broadcastType: (row['broadcastType'] ?? '').toString(),
        notes: (row['notes'] ?? '').toString(),
      ));
    }
    return devices;
  }

  Future<int> deleteReadyDevice(int id) async {
    final db = await database;
    return db.delete('ready_devices', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> insertMaterialUsage(MaterialUsage usage) async {
    final db = await database;
    final map = await _encryptedMaterialUsageMap(usage);
    map.remove('id');
    return db.transaction((txn) async {
      final rows = await txn.query('purchases',
          where: 'id = ?', whereArgs: [usage.purchaseId], limit: 1);
      if (rows.isEmpty) throw StateError('سجل الشراء المحدد غير موجود.');
      final purchase = await _decryptPurchaseRow(rows.first);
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

  Future<List<MaterialUsage>> getMaterialUsages() async {
    final db = await database;
    final rows = await db.query('material_usages', orderBy: 'id DESC');
    final usages = <MaterialUsage>[];
    for (final source in rows) {
      final row = Map<String, Object?>.from(source);
      row['quantityUsed'] =
          await CredentialVault.decrypt((row['quantityUsed'] ?? '').toString());
      row['notes'] =
          await CredentialVault.decrypt((row['notes'] ?? '').toString());
      usages.add(MaterialUsage(
        id: row['id'] as int?,
        purchaseId: row['purchaseId'] as int,
        quantityUsed: (row['quantityUsed'] ?? '').toString(),
        notes: (row['notes'] ?? '').toString(),
      ));
    }
    return usages;
  }

  Future<int> deleteMaterialUsage(int id) async {
    final db = await database;
    return db.delete('material_usages', where: 'id = ?', whereArgs: [id]);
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
    values['notes'] =
        await CredentialVault.encrypt((values['notes'] ?? '').toString());
    return values;
  }

  Future<Map<String, Object?>> _encryptedPurchaseMap(Purchase purchase) async {
    final values = Map<String, Object?>.from(purchase.toMap());
    for (final entry in values.entries.toList()) {
      if (entry.key != 'id' && entry.key != 'isDemo' && entry.value != null) {
        values[entry.key] =
            await CredentialVault.encrypt(entry.value.toString());
      }
    }
    return values;
  }

  Future<Purchase> _decryptPurchaseRow(Map<String, Object?> row) async {
    final values = Map<String, Object?>.from(row);
    for (final entry in values.entries.toList()) {
      if (entry.key != 'id' && entry.key != 'isDemo' && entry.value != null) {
        values[entry.key] =
            await CredentialVault.decrypt(entry.value.toString());
      }
    }
    return Purchase.fromMap(values);
  }
}
