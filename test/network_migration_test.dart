import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:isp_manager/services/db_helper.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('legacy rows migrate to Makari Net and network filters stay isolated',
      () async {
    final db = await openDatabase(
      inMemoryDatabasePath,
      version: 7,
      onCreate: (db, version) async {
        await db.execute(
            'CREATE TABLE devices (id INTEGER PRIMARY KEY, customer TEXT NOT NULL)');
        await db.execute(
            'CREATE TABLE purchases (id INTEGER PRIMARY KEY, invoice TEXT NOT NULL)');
        await db.execute(
            'CREATE TABLE ready_devices (id INTEGER PRIMARY KEY, purchaseId INTEGER NOT NULL)');
        await db.execute(
            'CREATE TABLE material_usages (id INTEGER PRIMARY KEY, purchaseId INTEGER NOT NULL)');
        await db.insert('devices', {'id': 10, 'customer': 'عميل سابق'});
        await db.insert('purchases', {'id': 20, 'invoice': 'فاتورة سابقة'});
        await db.insert('ready_devices', {'id': 30, 'purchaseId': 20});
        await db.insert('material_usages', {'id': 40, 'purchaseId': 20});
      },
    );

    await DbHelper.instance.migrateNetworks(db);

    final networks = await db.query('networks');
    expect(networks, hasLength(1));
    expect(networks.single['id'], 1);
    expect(networks.single['name'], 'مكاري نت');

    for (final table in [
      'devices',
      'purchases',
      'ready_devices',
      'material_usages',
    ]) {
      final rows = await db.query(table);
      expect(rows.single['networkId'], 1, reason: '$table legacy row');
    }
    expect((await db.query('devices')).single['customer'], 'عميل سابق');
    expect((await db.query('purchases')).single['invoice'], 'فاتورة سابقة');

    final secondNetworkId = await db.insert('networks', {
      'name': 'الرائد',
      'createdAt': DateTime.now().toIso8601String(),
    });
    await db.insert(
        'devices', {'customer': 'عميل جديد', 'networkId': secondNetworkId});
    expect(await db.query('devices', where: 'networkId = ?', whereArgs: [1]),
        hasLength(1));
    expect(
        await db.query('devices',
            where: 'networkId = ?', whereArgs: [secondNetworkId]),
        hasLength(1));

    await db.close();
  });

  test('v9 inventory migrates to v10 distribution tables safely', () async {
    final db = await openDatabase(
      inMemoryDatabasePath,
      version: 9,
      onCreate: (db, version) async {
        await db.execute(
            'CREATE TABLE purchases (id INTEGER PRIMARY KEY, category TEXT NOT NULL, purchaseDate TEXT NOT NULL)');
        await db.execute(
            'CREATE TABLE material_usages (id INTEGER PRIMARY KEY, purchaseId INTEGER NOT NULL, quantityUsed TEXT NOT NULL)');
        await db.execute(
            'CREATE TABLE ready_devices (id INTEGER PRIMARY KEY, purchaseId INTEGER NOT NULL)');
        await db.execute(
            'CREATE TABLE devices (id INTEGER PRIMARY KEY, networkId INTEGER NOT NULL DEFAULT 1)');
        await db.insert('purchases', {
          'id': 5,
          'category': 'cable',
          'purchaseDate': '2025-01-01',
        });
        await db.insert('material_usages', {
          'id': 7,
          'purchaseId': 5,
          'quantityUsed': '12',
        });
      },
    );

    await DbHelper.instance.migrateNetworks(db);
    await DbHelper.instance.migrateInventoryEnhancements(db);
    await DbHelper.instance.migrateDistributionTables(db);

    final purchaseColumns = await db.rawQuery('PRAGMA table_info(purchases)');
    final usageColumns =
        await db.rawQuery('PRAGMA table_info(material_usages)');
    final readyColumns = await db.rawQuery('PRAGMA table_info(ready_devices)');
    expect(
        purchaseColumns.map((row) => row['name']), contains('minimumQuantity'));
    expect(usageColumns.map((row) => row['name']),
        containsAll(['usedAt', 'location']));
    expect(readyColumns.map((row) => row['name']),
        containsAll(['createdAt', 'location']));
    expect((await db.query('material_usages')).single['usedAt'], '');

    final tables = (await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    ))
        .map((row) => row['name'])
        .toSet();
    expect(
        tables,
        containsAll([
          'distribution_areas',
          'distribution_points',
          'point_assets',
          'switch_ports',
          'switch_broadcast_links',
        ]));
    final columns = await db.rawQuery('PRAGMA table_info(switch_ports)');
    expect(columns.map((row) => row['name']), contains('networkId'));
    await db.insert('distribution_points', {
      'networkId': 1,
      'name': 'نقطة أ',
    });
    await db.insert('distribution_points', {
      'networkId': 2,
      'name': 'نقطة ب',
    });
    expect(
        await db.query('distribution_points',
            where: 'networkId = ?', whereArgs: [1]),
        hasLength(1));
    await db.close();
  });

  test('v12 point source migration is additive and idempotent', () async {
    final db = await openDatabase(inMemoryDatabasePath,
        version: 1,
        onCreate: (db, version) async {
          await db.execute('CREATE TABLE distribution_points (id INTEGER PRIMARY KEY, networkId INTEGER NOT NULL DEFAULT 1, name TEXT NOT NULL)');
          await db.insert('distribution_points', {'id': 7, 'name': 'قديمة'});
        });
    await DbHelper.instance.migrateV12(db);
    await DbHelper.instance.migrateV12(db);
    final columns = (await db.rawQuery('PRAGMA table_info(distribution_points)'))
        .map((row) => row['name']).toSet();
    expect(columns, containsAll([
      'regionCode', 'powerSourceAreaId', 'powerSourceNotes',
      'internetSourceAreaId', 'internetSourceNotes'
    ]));
    expect((await db.query('distribution_points')).single['name'], 'قديمة');
    await db.close();
  });
}
