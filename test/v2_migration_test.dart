import 'package:flutter_test/flutter_test.dart';
import 'package:isp_manager/services/db_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  final helper = DbHelper.instance;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = await openDatabase(
      ':memory:',
      version: 12,
      onConfigure: (database) => database.execute('PRAGMA foreign_keys = ON'),
      onCreate: (database, _) async {
        await database.execute('''
          CREATE TABLE networks (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            createdAt TEXT NOT NULL DEFAULT ''
          )
        ''');
        await database.execute('''
          CREATE TABLE distribution_points (
            id INTEGER PRIMARY KEY,
            networkId INTEGER NOT NULL,
            name TEXT NOT NULL
          )
        ''');
        await database.execute('''
          CREATE TABLE devices (
            id INTEGER PRIMARY KEY,
            networkId INTEGER NOT NULL
          )
        ''');
        await database.insert('networks', {'id': 1, 'name': 'Legacy'});
        await database.insert('distribution_points', {
          'id': 7,
          'networkId': 1,
          'name': 'Old site',
        });
        await database.insert('devices', {'id': 9, 'networkId': 1});
      },
    );
  });

  tearDown(() async => db.close());

  test('V13 adds schema idempotently and preserves legacy rows and relations', () async {
    await helper.migrateV13(db);
    await helper.migrateV13(db);

    final oldNetwork = (await db.query('networks', where: 'id = ?', whereArgs: [1])).single;
    final oldSite = (await db.query('distribution_points', where: 'id = ?', whereArgs: [7])).single;
    final oldDevice = (await db.query('devices', where: 'id = ?', whereArgs: [9])).single;
    expect(oldNetwork['name'], 'Legacy');
    expect(oldNetwork['code'], 'N001');
    expect(oldSite['name'], 'Old site');
    expect(oldDevice['networkId'], 1);
    expect((await db.rawQuery('PRAGMA foreign_keys')).single['foreign_keys'], 1);

    final clientId = await db.insert('clients', {
      'networkId': 1,
      'siteId': 7,
      'fullName': 'encrypted value',
    });
    expect(clientId, greaterThan(0));
    await expectLater(
      db.delete('distribution_points', where: 'id = ?', whereArgs: [7]),
      throwsA(isA<DatabaseException>()),
    );
    expect(await db.query('clients', where: 'id = ?', whereArgs: [clientId]), hasLength(1));
    expect((await db.rawQuery('PRAGMA table_info(distribution_points)'))
        .where((column) => column['name'] == 'netSourceSiteId'), hasLength(1));
  });
}
