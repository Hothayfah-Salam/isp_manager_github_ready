import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isp_manager/models/device_model.dart';
import 'package:isp_manager/models/inventory_stock.dart';
import 'package:isp_manager/models/purchase_model.dart';
import 'package:isp_manager/services/db_helper.dart';
import 'package:isp_manager/services/distribution_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Device _device(String ip, String mac, {int networkId = 1, String name = 'عميل'}) =>
    Device(
      networkId: networkId,
      ipAddress: ip,
      macAddress: mac,
      vlanId: '',
      customerName: name,
      phone: '',
      location: 'موقع',
      model: 'جهاز',
      installDate: '2026-12-01',
    );

void main() {
  late Database db;
  final dbh = DbHelper.instance;
  final dist = DistributionService.instance;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    FlutterSecureStorage.setMockInitialValues({});
  });

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 11,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) => dbh.createSchema(db),
    );
    DbHelper.useDatabaseForTesting(db);
  });

  tearDown(() async => db.close());

  Future<double> available(int purchaseId) => dbh.getAvailableQuantity(purchaseId);

  group('duplicates and ordering', () {
    test('same MAC or IP is rejected inside a network, in any spelling',
        () async {
      await dbh.insert(_device('10.0.0.9', 'AA-BB-CC-DD-EE-01'));
      await expectLater(
          dbh.insert(_device('10.0.0.50', 'aa:bb:cc:dd:ee:01')),
          throwsA(isA<StateError>()));
      await expectLater(
          dbh.insert(_device('10.0.0.9', 'aa:bb:cc:dd:ee:02')),
          throwsA(isA<StateError>()));
      await dbh.insert(_device('', ''));
      await dbh.insert(_device('', ''));
    });

    test('another network may reuse the same addresses', () async {
      await db.insert('networks', {'id': 2, 'name': 'ثانية', 'createdAt': ''});
      await dbh.insert(_device('10.0.0.9', 'aa:bb:cc:dd:ee:01'));
      await dbh.insert(
          _device('10.0.0.9', 'aa:bb:cc:dd:ee:01', networkId: 2));
    });

    test('editing a device does not clash with itself and IPs sort numerically',
        () async {
      final id = await dbh.insert(_device('10.0.0.10', 'aa:bb:cc:dd:ee:01'));
      await dbh.insert(_device('10.0.0.9', 'aa:bb:cc:dd:ee:02'));
      final stored = (await dbh.getById(id))!;
      await dbh.update(stored.copyWith(customerName: 'اسم جديد'));
      final all = await dbh.getAll(networkId: 1);
      expect(all.map((d) => d.ipAddress), ['10.0.0.9', '10.0.0.10']);
      expect(all.last.customerName, 'اسم جديد');
    });

    test('status changes are timestamped and written to the audit log',
        () async {
      final id = await dbh.insert(_device('10.0.0.1', ''));
      final stored = (await dbh.getById(id))!;
      expect(stored.statusChangedAt, isNotEmpty);
      await dbh.update(stored.copyWith(status: DeviceStatus.stopped));
      final log = await dbh.getAuditLog(networkId: 1);
      expect(log.map((e) => e.action), containsAll(['create', 'status']));
    });
  });

  group('points consume purchases', () {
    late int pointId;
    late int cableId;
    late int switchPurchaseId;

    setUp(() async {
      pointId = await dist.savePoint(
          networkId: 1,
          pointNumber: '1',
          name: 'نقطة 1',
          placeType: 'roof',
          location: '',
          notes: '');
      cableId = await dbh.insertPurchase(const Purchase(
          category: PurchaseCategory.cable,
          purchaseDate: '2026-12-01',
          lengthMeters: '100',
          meterPrice: '2',
          currency: 'YER'));
      switchPurchaseId = await dbh.insertPurchase(const Purchase(
          category: PurchaseCategory.networkSwitch,
          purchaseDate: '2026-12-01',
          type: 'سويتش',
          model: 'S8',
          quantity: '2',
          unitPrice: '50',
          currency: 'SAR'));
    });

    test('cable metres are deducted, adjusted on edit and returned on delete',
        () async {
      final assetId = await dist.saveAsset(
          networkId: 1,
          pointId: pointId,
          assetType: 'cable',
          name: 'سلك',
          type: 'كهرباء',
          model: '',
          quantity: 30,
          notes: '',
          purchaseId: cableId);
      expect(await available(cableId), 70);

      await dist.saveAsset(
          id: assetId,
          networkId: 1,
          pointId: pointId,
          assetType: 'cable',
          name: 'سلك',
          type: 'كهرباء',
          model: '',
          quantity: 50,
          notes: '',
          purchaseId: cableId);
      expect(await available(cableId), 50);

      await expectLater(
          dist.saveAsset(
              id: assetId,
              networkId: 1,
              pointId: pointId,
              assetType: 'cable',
              name: 'سلك',
              type: 'كهرباء',
              model: '',
              quantity: 150,
              notes: '',
              purchaseId: cableId),
          throwsA(isA<StateError>()));
      expect(await available(cableId), 50, reason: 'failed edit changes nothing');

      final lines = await dist.getPointMaterials(networkId: 1);
      expect(lines.single.cost, 100);
      expect(lines.single.currency, 'YER');

      await dist.deleteAsset(assetId, 1);
      expect(await available(cableId), 100);
    });

    test('a switch from stock takes one unit and gives it back when deleted',
        () async {
      final switchId = await dist.addSwitch(
          networkId: 1,
          pointId: pointId,
          name: 'S',
          model: '',
          speed: '1000 Mbps',
          portCount: 8,
          uplinkPort: 1,
          notes: '',
          purchaseId: switchPurchaseId);
      expect(await available(switchPurchaseId), 1);
      await dist.deleteSwitch(
          switchId: switchId, networkId: 1, pointId: pointId);
      expect(await available(switchPurchaseId), 2);
    });

    test('stock linked to a point cannot be deleted from the inventory side',
        () async {
      await dist.saveAsset(
          networkId: 1,
          pointId: pointId,
          assetType: 'cable',
          name: 'سلك',
          type: '',
          model: '',
          quantity: 10,
          notes: '',
          purchaseId: cableId);
      final usage = (await db.query('material_usages')).single;
      await expectLater(dbh.deleteMaterialUsage(usage['id'] as int),
          throwsA(isA<StateError>()));
      await expectLater(
          dbh.deletePurchase(cableId), throwsA(isA<StateError>()));
    });

    test('deleting a point returns everything it consumed', () async {
      await dist.saveAsset(
          networkId: 1,
          pointId: pointId,
          assetType: 'cable',
          name: 'سلك',
          type: '',
          model: '',
          quantity: 40,
          notes: '',
          purchaseId: cableId);
      await dist.addSwitch(
          networkId: 1,
          pointId: pointId,
          name: 'S',
          model: '',
          speed: '',
          portCount: 4,
          uplinkPort: 1,
          notes: '',
          purchaseId: switchPurchaseId);
      await dist.deletePoint(pointId, 1);
      expect(await available(cableId), 100);
      expect(await available(switchPurchaseId), 2);
      expect(InventoryStock.tolerance, greaterThan(0));
    });

    test('stock cannot be taken from another network', () async {
      await db.insert('networks', {'id': 2, 'name': 'ثانية', 'createdAt': ''});
      final other = await dist.savePoint(
          networkId: 2,
          pointNumber: '1',
          name: 'نقطة أخرى',
          placeType: 'roof',
          location: '',
          notes: '');
      await expectLater(
          dist.saveAsset(
              networkId: 2,
              pointId: other,
              assetType: 'cable',
              name: 'سلك',
              type: '',
              model: '',
              quantity: 5,
              notes: '',
              purchaseId: cableId),
          throwsA(isA<StateError>()));
    });
  });
}
