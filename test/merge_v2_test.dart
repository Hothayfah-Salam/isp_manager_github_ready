import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:makari_networks/core/credential_vault.dart';
import 'package:makari_networks/core/db.dart';
import 'package:makari_networks/core/schema.dart';
import 'package:makari_networks/models/entities.dart';
import 'package:makari_networks/services/client_service.dart';
import 'package:makari_networks/services/device_excel_service.dart';
import 'package:makari_networks/services/device_service.dart';
import 'package:makari_networks/services/distribution_service.dart';
import 'package:makari_networks/services/inventory_service.dart';
import 'package:makari_networks/services/network_service.dart';
import 'package:makari_networks/services/ready_device_service.dart';
import 'package:makari_networks/utils/app_utils.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;
  late int networkId;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    CredentialVault.instance = CredentialVault(store: MemoryKeyStore());

    dir = await Directory.systemTemp.createTemp('makari_merge_');
    await MakariDb.instance.openForTesting('${dir.path}/test.db');
    networkId = await NetworkService.instance.create(
      name: 'شبكة الاختبار',
      code: 'MKR',
    );
  });

  tearDown(() async {
    await MakariDb.instance.close();
    await dir.delete(recursive: true);
    CredentialVault.instance = CredentialVault();
  });

  Future<int> newPurchase(String item, double qty) =>
      InventoryService.instance.createPurchase(
        Purchase(
          uuid: newUuid(),
          networkId: networkId,
          category: 'أجهزة البث',
          itemName: item,
          quantity: qty,
          unit: 'قطعة',
          unitPrice: 100,
          currency: Currency.yer,
        ),
      );

  Future<int> newCategoryPurchase(String category, String item, double qty) =>
      InventoryService.instance.createPurchase(
        Purchase(
          uuid: newUuid(),
          networkId: networkId,
          category: category,
          itemName: item,
          quantity: qty,
          unit: 'قطعة',
          unitPrice: 100,
          currency: Currency.yer,
        ),
      );

  test('point numbers are generated from the network code', () async {
    final first = await DistributionService.instance.getPoint(
      await DistributionService.instance.savePoint(
        Point(uuid: newUuid(), networkId: networkId, name: 'نقطة أولى'),
      ),
    );
    final second = await DistributionService.instance.getPoint(
      await DistributionService.instance.savePoint(
        Point(uuid: newUuid(), networkId: networkId, name: 'نقطة ثانية'),
      ),
    );
    expect(first?.pointNumber, 'MKR-01');
    expect(second?.pointNumber, 'MKR-02');
    expect(
      DistributionService.nextPointNumber('MKR', ['MKR-09', 'X-3']),
      'MKR-10',
    );
  });

  test(
    'a point can record GPS, sources and owner, and rejects bad GPS',
    () async {
      final id = await DistributionService.instance.savePoint(
        Point(
          uuid: newUuid(),
          networkId: networkId,
          name: 'برج ميداني',
          status: PointStatus.maintenance,
          ownerName: 'مالك الأرض',
          ownerPhone: '0771234567',
          powerSourceType: 'طاقة شمسية',
          powerSourceNote: 'ألواح 550W',
          netSourceType: 'لاسلكي',
          latitude: '15.3694',
          longitude: '44.1910',
        ),
      );
      final point = await DistributionService.instance.getPoint(id);
      expect(point?.hasGps, isTrue);
      expect(point?.status, PointStatus.maintenance);
      expect(point?.ownerName, 'مالك الأرض');

      await expectLater(
        DistributionService.instance.savePoint(
          Point(
            uuid: newUuid(),
            networkId: networkId,
            name: 'إحداثيات خاطئة',
            latitude: '999',
            longitude: '44',
          ),
        ),
        throwsA(isA<ArgumentError>()),
      );
    },
  );

  test(
    'ready devices deduct stock at prepare and deploy into asset + device',
    () async {
      final purchaseId = await newPurchase('مودم ONU جاهز', 3);
      final pointId = await DistributionService.instance.savePoint(
        Point(uuid: newUuid(), networkId: networkId, name: 'نقطة تركيب'),
      );

      final readyId = await ReadyDeviceService.instance.create(
        ReadyDevice(
          uuid: newUuid(),
          networkId: networkId,
          purchaseId: purchaseId,
          ipAddress: '192.168.10.5',
          macAddress: 'AA:BB:CC:DD:EE:01',
          vlanId: '10',
          location: 'صندوق النقطة',
        ),
      );
      // One unit is deducted from the purchase ledger at prepare time:
      // balance drops 3 -> 2 immediately (and only once, see below).
      expect(
        await ReadyDeviceService.instance.availableForReady(purchaseId),
        2,
      );
      expect(
        (await InventoryService.instance.stockItem(purchaseId))?.balance,
        2,
      );
      final prepared = await ReadyDeviceService.instance.get(readyId);
      expect(prepared?.stockDeducted, isTrue);
      expect(prepared?.purchaseId, purchaseId);

      final deviceId = await ReadyDeviceService.instance.deploy(
        readyId: readyId,
        pointId: pointId,
        kind: DeviceKind.broadcast,
      );
      // Deploying must NOT deduct a second time.
      expect(
        (await InventoryService.instance.stockItem(purchaseId))?.balance,
        2,
      );
      final assets = await DistributionService.instance.assets(pointId);
      expect(assets.single.purchaseId, purchaseId);
      final device = await DeviceService.instance.get(deviceId);
      expect(device?.pointId, pointId);
      expect(device?.ipAddress, '192.168.10.5');
      final ready = await ReadyDeviceService.instance.get(readyId);
      expect(ready?.status, ReadyStatus.installed);
      expect(ready?.deviceId, deviceId);
    },
  );

  test(
    'home device keeps its own number and can be saved without a client',
    () async {
      final clientId = await ClientService.instance.create(
        Client(
          uuid: newUuid(),
          networkId: networkId,
          fullName: 'أحمد العميل',
          phone: '0771000001',
        ),
      );
      // Legacy rows previously stored the number in deviceType and the
      // customer's name in name; display the original device number.
      expect(
        DeviceService.displayName(
          Device(
            uuid: newUuid(),
            networkId: networkId,
            kind: DeviceKind.home,
            clientId: clientId,
            name: 'أحمد العميل',
            clientName: 'أحمد العميل',
            deviceType: 'HOME-LEGACY',
          ),
        ),
        'HOME-LEGACY',
      );
      final deviceId = await DeviceService.instance.save(
        Device(
          uuid: newUuid(),
          networkId: networkId,
          kind: DeviceKind.home,
          clientId: clientId,
          name: 'HOME-001',
          clientName: 'أحمد العميل',
          clientPhone: '0771000001',
        ),
      );
      var device = await DeviceService.instance.get(deviceId);
      expect(device?.name, 'HOME-001');
      expect(device?.clientName, 'أحمد العميل');

      // Renaming the customer renames the home device on the next save.
      await ClientService.instance.update(
        Client(
          id: clientId,
          uuid: device!.uuid,
          networkId: networkId,
          fullName: 'أحمد المحدث',
          phone: '0771000001',
        ),
      );
      device = await DeviceService.instance.get(deviceId);
      await DeviceService.instance.save(device!);
      device = await DeviceService.instance.get(deviceId);
      expect(device?.name, 'HOME-001');
      expect(device?.clientName, 'أحمد المحدث');

      final unlinkedId = await DeviceService.instance.save(
        Device(
          uuid: newUuid(),
          networkId: networkId,
          kind: DeviceKind.home,
          name: 'HOME-UNLINKED',
        ),
      );
      final unlinked = await DeviceService.instance.get(unlinkedId);
      expect(unlinked?.name, 'HOME-UNLINKED');
      expect(unlinked?.clientId, isNull);
    },
  );

  test('linking a client port syncs the point onto its home device', () async {
    final pointId = await DistributionService.instance.savePoint(
      Point(uuid: newUuid(), networkId: networkId, name: 'نقطة المنفذ'),
    );
    final switchId = await DistributionService.instance.saveAsset(
      PointAsset(
        uuid: newUuid(),
        networkId: networkId,
        pointId: pointId,
        name: 'سويتش المنفذ',
        assetType: AssetType.switch_,
        isManual: true,
      ),
    );
    final clientId = await ClientService.instance.create(
      Client(
        uuid: newUuid(),
        networkId: networkId,
        fullName: 'عميل المنفذ',
        phone: '0771000002',
      ),
    );
    final deviceId = await DeviceService.instance.save(
      Device(
        uuid: newUuid(),
        networkId: networkId,
        kind: DeviceKind.home,
        clientId: clientId,
        clientName: 'عميل المنفذ',
      ),
    );
    await DistributionService.instance.assignPort(
      SwitchPort(
        uuid: newUuid(),
        networkId: networkId,
        pointId: pointId,
        switchAssetId: switchId,
        portNumber: 3,
        clientId: clientId,
      ),
    );
    // The device row now carries the point, and the device list (filtered
    // by point) shows it under that point's name.
    final device = await DeviceService.instance.get(deviceId);
    expect(device?.pointId, pointId);
    final rows = await DeviceService.instance.list(
      networkId,
      DeviceFilter(kind: DeviceKind.home, pointId: pointId),
    );
    expect(rows.map((r) => r.device.id), contains(deviceId));
    expect(
      rows.singleWhere((r) => r.device.id == deviceId).pointName,
      'نقطة المنفذ',
    );
  });

  test(
    'a ready switch deploys as a point asset only, without a device',
    () async {
      final purchaseId = await newCategoryPurchase('سويتشات', 'سويتش 1000', 2);
      final pointId = await DistributionService.instance.savePoint(
        Point(
          uuid: newUuid(),
          networkId: networkId,
          name: 'نقطة السويتش الجاهز',
        ),
      );
      final readyId = await ReadyDeviceService.instance.create(
        ReadyDevice(
          uuid: newUuid(),
          networkId: networkId,
          purchaseId: purchaseId,
          unitKind: ReadyUnitKind.switch_,
        ),
      );
      // Deducted once at prepare time, like broadcast units.
      expect(
        (await InventoryService.instance.stockItem(purchaseId))?.balance,
        1,
      );

      final assetId = await ReadyDeviceService.instance.deploy(
        readyId: readyId,
        pointId: pointId,
        kind: DeviceKind.broadcast,
      );
      // No second deduction, no device record: only a switch point asset.
      expect(
        (await InventoryService.instance.stockItem(purchaseId))?.balance,
        1,
      );
      final assets = await DistributionService.instance.assets(pointId);
      expect(assets.single.id, assetId);
      expect(assets.single.assetType, AssetType.switch_);
      expect(assets.single.purchaseId, purchaseId);
      final ready = await ReadyDeviceService.instance.get(readyId);
      expect(ready?.status, ReadyStatus.installed);
      expect(ready?.assetId, assetId);
      expect(ready?.deviceId, isNull);
      final devices = await DeviceService.instance.list(
        networkId,
        const DeviceFilter(),
      );
      expect(devices, isEmpty);
    },
  );

  test('a ready switch cannot be prepared from a broadcast purchase', () async {
    final purchaseId = await newPurchase('لاقط بث', 1);
    await expectLater(
      ReadyDeviceService.instance.create(
        ReadyDevice(
          uuid: newUuid(),
          networkId: networkId,
          purchaseId: purchaseId,
          unitKind: ReadyUnitKind.switch_,
        ),
      ),
      throwsA(isA<StateError>()),
    );
    // And the balance is untouched.
    expect((await InventoryService.instance.stockItem(purchaseId))?.balance, 1);
  });

  test('point-box asset categories are purchasable', () async {
    for (final category in [
      'راوترات',
      'نقاط وصول',
      'مودمات / ONU',
      'كاميرات',
    ]) {
      expect(purchaseCategories, contains(category));
    }
    final apId = await newCategoryPurchase('نقاط وصول', 'نقطة وصول خارجية', 4);
    final purchase = await InventoryService.instance.getPurchase(apId);
    expect(purchase?.category, 'نقاط وصول');
    expect((await InventoryService.instance.stockItem(apId))?.balance, 4);
  });

  test('ready reservation cannot exceed the available balance', () async {
    final purchaseId = await newPurchase('صنف واحد', 1);
    await ReadyDeviceService.instance.create(
      ReadyDevice(
        uuid: newUuid(),
        networkId: networkId,
        purchaseId: purchaseId,
        macAddress: 'AA:BB:CC:DD:EE:02',
      ),
    );
    await expectLater(
      ReadyDeviceService.instance.create(
        ReadyDevice(
          uuid: newUuid(),
          networkId: networkId,
          purchaseId: purchaseId,
          macAddress: 'AA:BB:CC:DD:EE:03',
        ),
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('deleting a prepared linked ready unit refunds its unit', () async {
    final purchaseId = await newPurchase('وحدة تُعاد', 2);
    final readyId = await ReadyDeviceService.instance.create(
      ReadyDevice(
        uuid: newUuid(),
        networkId: networkId,
        purchaseId: purchaseId,
        macAddress: 'AA:BB:CC:DD:EE:04',
      ),
    );
    expect((await InventoryService.instance.stockItem(purchaseId))?.balance, 1);
    await ReadyDeviceService.instance.delete(readyId);
    expect((await InventoryService.instance.stockItem(purchaseId))?.balance, 2);
    expect(await ReadyDeviceService.instance.get(readyId), isNull);
  });

  test(
    'a standalone ready device needs no purchase and deploys cleanly',
    () async {
      final pointId = await DistributionService.instance.savePoint(
        Point(uuid: newUuid(), networkId: networkId, name: 'نقطة المستقل'),
      );
      final readyId = await ReadyDeviceService.instance.create(
        ReadyDevice(
          uuid: newUuid(),
          networkId: networkId,
          deviceLabel: 'لاقط مستقل يدوي',
          manufacturer: 'Ubiquiti',
          model: 'NanoStation M5',
          ipAddress: '192.168.20.7',
          macAddress: 'AA:BB:CC:DD:EE:05',
          vlanId: '20',
          location: 'سطح العميل',
        ),
      );
      final ready = await ReadyDeviceService.instance.get(readyId);
      expect(ready?.purchaseId, isNull);
      expect(ready?.stockDeducted, isFalse);
      expect(ready?.deviceLabel, 'لاقط مستقل يدوي');

      final rows = await ReadyDeviceService.instance.list(networkId);
      final row = rows.singleWhere((r) => r.ready.id == readyId);
      expect(row.itemName, 'لاقط مستقل يدوي');
      expect(row.category, 'جهاز جاهز مستقل');

      final deviceId = await ReadyDeviceService.instance.deploy(
        readyId: readyId,
        pointId: pointId,
        kind: DeviceKind.broadcast,
      );
      final device = await DeviceService.instance.get(deviceId);
      expect(device?.pointId, pointId);
      expect(device?.name, 'لاقط مستقل يدوي');
      expect(device?.manufacturer, 'Ubiquiti');
      expect(device?.model, 'NanoStation M5');
      expect(device?.ipAddress, '192.168.20.7');
      // No point asset and no stock movement for a standalone unit.
      expect(await DistributionService.instance.assets(pointId), isEmpty);
      final installed = await ReadyDeviceService.instance.get(readyId);
      expect(installed?.status, ReadyStatus.installed);
      expect(installed?.assetId, isNull);
      expect(installed?.deviceId, deviceId);
    },
  );

  test('a standalone ready device requires a label', () async {
    await expectLater(
      ReadyDeviceService.instance.create(
        ReadyDevice(
          uuid: newUuid(),
          networkId: networkId,
          macAddress: 'AA:BB:CC:DD:EE:06',
        ),
      ),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('a broadcast device links to a switch at its point', () async {
    final pointId = await DistributionService.instance.savePoint(
      Point(uuid: newUuid(), networkId: networkId, name: 'نقطة سويتش'),
    );
    final switchId = await DistributionService.instance.saveAsset(
      PointAsset(
        uuid: newUuid(),
        networkId: networkId,
        pointId: pointId,
        name: 'D-Link 8 Port',
        assetType: AssetType.switch_,
        isManual: true,
      ),
    );
    final deviceId = await DeviceService.instance.save(
      Device(
        uuid: newUuid(),
        networkId: networkId,
        kind: DeviceKind.broadcast,
        pointId: pointId,
        name: 'لاقط البث',
      ),
    );
    await DistributionService.instance.saveBroadcastLink(
      SwitchBroadcastLink(
        uuid: newUuid(),
        networkId: networkId,
        pointId: pointId,
        switchAssetId: switchId,
        deviceId: deviceId,
      ),
    );
    final links = await DistributionService.instance.broadcastLinks(pointId);
    expect(links.single.deviceId, deviceId);
    expect(links.single.switchAssetId, switchId);
  });

  test('device attachments are capped at 4MB and 12 photos', () async {
    final clientId = await ClientService.instance.create(
      Client(
        uuid: newUuid(),
        networkId: networkId,
        fullName: 'عميل',
        phone: '0771234567',
      ),
    );
    final deviceId = await DeviceService.instance.save(
      Device(
        uuid: newUuid(),
        networkId: networkId,
        kind: DeviceKind.home,
        clientId: clientId,
        name: 'جهاز',
      ),
    );
    await expectLater(
      DeviceService.instance.addAttachment(
        entityType: 'device',
        entityId: deviceId,
        networkId: networkId,
        bytes: Uint8List(5 * 1024 * 1024),
      ),
      throwsA(isA<ArgumentError>()),
    );
    for (var i = 0; i < 12; i++) {
      await DeviceService.instance.addAttachment(
        entityType: 'device',
        entityId: deviceId,
        networkId: networkId,
        bytes: Uint8List.fromList([1, 2, 3]),
      );
    }
    await expectLater(
      DeviceService.instance.addAttachment(
        entityType: 'device',
        entityId: deviceId,
        networkId: networkId,
        bytes: Uint8List.fromList([1]),
      ),
      throwsA(isA<StateError>()),
    );
  });

  test(
    'device Excel round-trip: export rows re-import as validated rows',
    () async {
      final clientId = await ClientService.instance.create(
        Client(
          uuid: newUuid(),
          networkId: networkId,
          fullName: 'عميل Excel',
          phone: '0779998887',
        ),
      );
      final pointId = await DistributionService.instance.savePoint(
        Point(uuid: newUuid(), networkId: networkId, name: 'نقطة Excel'),
      );
      await DeviceService.instance.save(
        Device(
          uuid: newUuid(),
          networkId: networkId,
          kind: DeviceKind.home,
          clientId: clientId,
          pointId: pointId,
          model: 'ONU X1',
          ipAddress: '10.0.0.7',
          macAddress: 'AA:BB:CC:DD:EE:09',
          vlanId: '7',
        ),
      );

      final rows = await DeviceService.instance.list(
        networkId,
        const DeviceFilter(),
      );
      final bytes = DeviceExcelService.instance.createBytes(rows);
      expect(bytes.length, greaterThan(100));

      final parsed = DeviceExcelService.instance.readBytes(bytes);
      expect(parsed.length, 1);
      expect(parsed.single.isValid, isTrue, reason: '${parsed.single.errors}');
      expect(parsed.single.values['ipAddress'], '10.0.0.7');
      expect(parsed.single.values['macAddress'], 'aa:bb:cc:dd:ee:09');

      // Importing the same row again is skipped as a duplicate.
      final summary = await DeviceExcelService.instance.importRows(
        networkId,
        parsed,
        kind: DeviceKind.home,
      );
      expect(summary.inserted, 0);
      expect(summary.skipped, 1);
    },
  );

  test(
    'Excel import lands in the kind of the screen it started from',
    () async {
      DeviceImportRow row(int n, String ip, String mac, String model) =>
          DeviceImportRow(
            rowNumber: n,
            values: {
              'ipAddress': ip,
              'macAddress': mac,
              'model': model,
              'customerName': '',
              'phone': '',
              'location': '',
              'vlanId': '',
              'broadcastLabel': '',
              'statusLabel': '',
              'installDate': '',
              'notes': '',
            },
          );

      final broadcastSummary = await DeviceExcelService.instance.importRows(
        networkId,
        [row(2, '10.10.0.1', 'aa:bb:cc:dd:ee:21', 'AP Broadcast')],
        kind: DeviceKind.broadcast,
      );
      expect(broadcastSummary.inserted, 1);
      final broadcast = await DeviceService.instance.list(
        networkId,
        const DeviceFilter(kind: DeviceKind.broadcast),
      );
      expect(broadcast.map((r) => r.device.model), contains('AP Broadcast'));
      final homeAfterBroadcast = await DeviceService.instance.list(
        networkId,
        const DeviceFilter(kind: DeviceKind.home),
      );
      expect(homeAfterBroadcast, isEmpty);

      final homeSummary = await DeviceExcelService.instance.importRows(
        networkId,
        [row(2, '10.10.0.2', 'aa:bb:cc:dd:ee:22', 'ONU Home')],
        kind: DeviceKind.home,
      );
      expect(homeSummary.inserted, 1);
      final home = await DeviceService.instance.list(
        networkId,
        const DeviceFilter(kind: DeviceKind.home),
      );
      expect(home.map((r) => r.device.model), contains('ONU Home'));
      final broadcastAfterHome = await DeviceService.instance.list(
        networkId,
        const DeviceFilter(kind: DeviceKind.broadcast),
      );
      expect(
        broadcastAfterHome.map((r) => r.device.model),
        isNot(contains('ONU Home')),
      );
    },
  );

  test(
    'Excel import accepts incomplete rows and stores empty fields empty',
    () async {
      final summary = await DeviceExcelService.instance.importRows(
        networkId,
        const [
          DeviceImportRow(
            rowNumber: 2,
            values: {
              'ipAddress': '',
              'macAddress': '',
              'model': 'جهاز ناقص البيانات',
              'customerName': '',
              'phone': '',
              'location': '',
              'vlanId': '',
              'broadcastLabel': '',
              'statusLabel': '',
              'installDate': '',
              'notes': '',
            },
          ),
        ],
        kind: DeviceKind.broadcast,
      );
      expect(summary.inserted, 1);
      final rows = await DeviceService.instance.list(
        networkId,
        const DeviceFilter(kind: DeviceKind.broadcast),
      );
      final device = rows.singleWhere(
        (r) => r.device.model == 'جهاز ناقص البيانات',
      );
      expect(device.device.ipAddress, '');
      expect(device.device.macAddress, '');
      expect(device.device.clientId, isNull);

      // A malformed non-empty value is still rejected by the parser.
      final bad = DeviceImportRow(
        rowNumber: 3,
        errors: const ['IP'],
        values: const {'ipAddress': '999.1.1.1', 'model': 'سيئ'},
      );
      final badSummary = await DeviceExcelService.instance.importRows(
        networkId,
        [bad],
        kind: DeviceKind.broadcast,
      );
      expect(badSummary.inserted, 0);
      expect(badSummary.skipped, 1);
    },
  );

  test('area code is saved, normalised and shown back', () async {
    final id = await DistributionService.instance.saveArea(
      Area(
        uuid: newUuid(),
        networkId: networkId,
        name: 'المنطقة الرئيسية الأولى',
        code: ' a-01 ',
      ),
    );
    final rows = await DistributionService.instance.areas(networkId);
    final saved = rows.singleWhere((r) => r.area.id == id);
    expect(saved.area.code, 'A-01');
  });

  test('plaintext v1 database upgrades to v2 keeping its rows', () async {
    final path = '${dir.path}/legacy-v1.db';
    final plaintext = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute(_schemaV1Sql);
          await db.execute(_syncTriggersV1Sql);
          await db.insert('meta', {'key': 'schema_version', 'value': '1'});
        },
      ),
    );
    await plaintext.insert('networks', {
      'uuid': 'v1-network',
      'name': 'شبكة قديمة',
      'createdAt': DateTime.utc(2025).toIso8601String(),
      'updatedAt': DateTime.utc(2025).toIso8601String(),
    });
    await plaintext.insert('points', {
      'uuid': 'v1-point',
      'networkId': 1,
      'name': 'نقطة قديمة',
      'updatedAt': DateTime.utc(2025).toIso8601String(),
    });
    await plaintext.close();

    final db = await MakariDb.instance.openForTesting(path);
    await MakariDb.verifyCurrentSchema(db);
    final networks = await db.query('networks');
    expect(networks.single['name'], 'شبكة قديمة');
    expect((networks.single['code'] as String).isNotEmpty, isTrue);
    final points = await db.query('points');
    expect(points.single['name'], 'نقطة قديمة');
    expect(points.single['status'], 'active');
    final tables = (await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table'",
    )).map((r) => r['name'].toString()).toSet();
    expect(tables, containsAll(['ready_devices', 'switch_broadcast_links']));
  });

  test(
    'home device links to a broadcast device and copies client fields',
    () async {
      final clientId = await ClientService.instance.create(
        Client(
          uuid: newUuid(),
          networkId: networkId,
          fullName: 'عميل مرتبط',
          phone: '0775556667',
        ),
      );
      final broadcastId = await DeviceService.instance.save(
        Device(
          uuid: newUuid(),
          networkId: networkId,
          kind: DeviceKind.broadcast,
          name: 'لاقط البرج',
          model: 'PowerBeam M5',
          ipAddress: '10.0.0.1',
        ),
      );
      final homeId = await DeviceService.instance.save(
        Device(
          uuid: newUuid(),
          networkId: networkId,
          kind: DeviceKind.home,
          clientId: clientId,
          broadcastDeviceId: broadcastId,
          clientName: 'عميل مرتبط',
          clientPhone: '0775556667',
          name: 'مودم المنزل',
        ),
      );
      final home = await DeviceService.instance.get(homeId);
      expect(home?.broadcastDeviceId, broadcastId);
      expect(home?.clientName, 'عميل مرتبط');
      expect(home?.clientPhone, '0775556667');

      // A home device cannot link to another home device.
      await expectLater(
        DeviceService.instance.save(
          Device(
            uuid: newUuid(),
            networkId: networkId,
            kind: DeviceKind.home,
            broadcastDeviceId: homeId,
          ),
        ),
        throwsA(isA<ArgumentError>()),
      );
    },
  );

  test(
    'home device created from name, phone, area and broadcast link only',
    () async {
      final areaId = await DistributionService.instance.saveArea(
        Area(
          uuid: newUuid(),
          networkId: networkId,
          name: 'منطقة العميل الجديد',
          areaType: AreaType.main,
        ),
      );
      final broadcastId = await DeviceService.instance.save(
        Device(
          uuid: newUuid(),
          networkId: networkId,
          kind: DeviceKind.broadcast,
          name: 'لاقط الحي',
        ),
      );
      // Mirrors the simplified home form: the client is created from the
      // entered name/phone/area, then linked to the home device.
      final clientId = await ClientService.instance.create(
        Client(
          uuid: newUuid(),
          networkId: networkId,
          fullName: 'عميل النموذج المبسط',
          phone: '0779998887',
          areaId: areaId,
        ),
      );
      final homeId = await DeviceService.instance.save(
        Device(
          uuid: newUuid(),
          networkId: networkId,
          kind: DeviceKind.home,
          clientId: clientId,
          broadcastDeviceId: broadcastId,
          clientName: 'عميل النموذج المبسط',
          clientPhone: '0779998887',
        ),
      );
      final home = await DeviceService.instance.get(homeId);
      expect(home?.clientId, clientId);
      expect(home?.broadcastDeviceId, broadcastId);
      expect(home?.clientName, 'عميل النموذج المبسط');
      final client = await ClientService.instance.get(clientId);
      expect(client?.areaId, areaId);
      // Saving again with the same phone reuses the same client record.
      final existing = await ClientService.instance.findByPhone(
        networkId,
        '0779998887',
      );
      expect(existing?.id, clientId);
    },
  );

  test(
    'ready devices require a broadcast purchase and accept empty technical fields',
    () async {
      final wiresId = await InventoryService.instance.createPurchase(
        Purchase(
          uuid: newUuid(),
          networkId: networkId,
          category: 'أسلاك',
          itemName: 'سلك بيانات FTP',
          quantity: 10,
          unit: 'متر',
          unitPrice: 100,
          currency: Currency.yer,
        ),
      );
      await expectLater(
        ReadyDeviceService.instance.create(
          ReadyDevice(
            uuid: newUuid(),
            networkId: networkId,
            purchaseId: wiresId,
            macAddress: 'AA:BB:CC:DD:EE:11',
          ),
        ),
        throwsA(isA<StateError>()),
      );

      final broadcastId = await InventoryService.instance.createPurchase(
        Purchase(
          uuid: newUuid(),
          networkId: networkId,
          category: 'أجهزة البث',
          itemName: 'لاقط جاهز',
          quantity: 2,
          unit: 'قطعة',
          unitPrice: 5000,
          currency: Currency.yer,
        ),
      );
      final readyId = await ReadyDeviceService.instance.create(
        ReadyDevice(
          uuid: newUuid(),
          networkId: networkId,
          purchaseId: broadcastId,
          vlanId: 'VLAN-105 حر',
          broadcastTypeLabel: 'بث حر مخصص',
        ),
      );
      final ready = await ReadyDeviceService.instance.get(readyId);
      expect(ready?.ipAddress, '');
      expect(ready?.macAddress, '');
      expect(ready?.vlanId, 'VLAN-105 حر');
      expect(ready?.broadcastTypeText, 'بث حر مخصص');
    },
  );

  test('switch port links a client inside the point area scope', () async {
    final mainAreaId = await DistributionService.instance.saveArea(
      Area(
        uuid: newUuid(),
        networkId: networkId,
        name: 'المنطقة الرئيسية',
        areaType: AreaType.main,
      ),
    );
    final subAreaId = await DistributionService.instance.saveArea(
      Area(
        uuid: newUuid(),
        networkId: networkId,
        name: 'منطقة فرعية',
        parentId: mainAreaId,
        areaType: AreaType.sub,
      ),
    );
    final pointId = await DistributionService.instance.savePoint(
      Point(
        uuid: newUuid(),
        networkId: networkId,
        name: 'نقطة المنفذ',
        areaId: subAreaId,
        placeType: PlaceType.other,
        placeTypeLabel: 'سطح منزل خاص',
      ),
    );
    final point = await DistributionService.instance.getPoint(pointId);
    expect(point?.placeTypeText, 'سطح منزل خاص');
    final switchId = await DistributionService.instance.saveAsset(
      PointAsset(
        uuid: newUuid(),
        networkId: networkId,
        pointId: pointId,
        name: 'سويتش المنفذ',
        assetType: AssetType.switch_,
        isManual: true,
      ),
    );
    final clientId = await ClientService.instance.create(
      Client(
        uuid: newUuid(),
        networkId: networkId,
        fullName: 'عميل المنفذ',
        phone: '0771112223',
        areaId: subAreaId,
      ),
    );
    await DistributionService.instance.assignPort(
      SwitchPort(
        uuid: newUuid(),
        networkId: networkId,
        pointId: pointId,
        switchAssetId: switchId,
        portNumber: 3,
        clientId: clientId,
      ),
    );
    final ports = await DistributionService.instance.ports(pointId);
    expect(ports.single.clientId, clientId);
    expect(ports.single.isOccupied, isTrue);
  });

  test('power source can be a previous point and is stored', () async {
    final sourceId = await DistributionService.instance.savePoint(
      Point(uuid: newUuid(), networkId: networkId, name: 'نقطة المصدر'),
    );
    final pointId = await DistributionService.instance.savePoint(
      Point(
        uuid: newUuid(),
        networkId: networkId,
        name: 'نقطة مغذاة',
        powerSourceType: previousAreaType,
        powerSourcePointId: sourceId,
      ),
    );
    final point = await DistributionService.instance.getPoint(pointId);
    expect(point?.powerSourcePointId, sourceId);
  });

  test('plaintext v3 database upgrades to v4 keeping its rows', () async {
    final path = '${dir.path}/legacy-v3.db';
    final plaintext = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, version) async {
          await db.execute(_schemaV3Sql);
          await db.insert('meta', {'key': 'schema_version', 'value': '3'});
        },
      ),
    );
    await plaintext.insert('networks', {
      'uuid': 'v3-network',
      'name': 'شبكة v3',
      'createdAt': DateTime.utc(2025).toIso8601String(),
      'updatedAt': DateTime.utc(2025).toIso8601String(),
    });
    await plaintext.insert('points', {
      'uuid': 'v3-point',
      'networkId': 1,
      'name': 'نقطة v3',
      'placeType': 'tower',
      'updatedAt': DateTime.utc(2025).toIso8601String(),
    });
    await plaintext.close();

    final db = await MakariDb.instance.openForTesting(path);
    await MakariDb.verifyCurrentSchema(db);
    final points = await db.query('points');
    expect(points.single['name'], 'نقطة v3');
    expect(points.single['placeTypeLabel'], '');
    expect(points.single['powerSourcePointId'], isNull);
    final pointCols = (await db.rawQuery(
      'PRAGMA table_info(points)',
    )).map((r) => r['name'].toString()).toSet();
    expect(pointCols, containsAll(['placeTypeLabel', 'powerSourcePointId']));
    final deviceCols = (await db.rawQuery(
      'PRAGMA table_info(devices)',
    )).map((r) => r['name'].toString()).toSet();
    expect(
      deviceCols,
      containsAll(['broadcastDeviceId', 'clientName', 'clientPhone']),
    );
  });

  test(
    'a v5 database is upgraded to v6: nullable purchase and new columns',
    () async {
      final legacyFile = File('${dir.path}/v5.db');
      final legacy = await databaseFactoryFfi.openDatabase(
        legacyFile.path,
        options: OpenDatabaseOptions(
          version: 5,
          onCreate: (db, version) async {
            // Reproduce a real v5 database: current tables but with the old
            // NOT NULL ready_devices.purchaseId and without the v6 columns.
            // Replace one chunk unique to ready_devices: removing the
            // individual column lines instead would also strip `model`
            // from purchases/devices/point_assets and break their sync
            // triggers (NEW.model would not exist).
            final sql = createSchemaSql.replaceAll(
              'purchaseId INTEGER REFERENCES purchases(id) ON DELETE RESTRICT,\n'
                  "  deviceLabel TEXT NOT NULL DEFAULT '',\n"
                  "  manufacturer TEXT NOT NULL DEFAULT '',\n"
                  "  model TEXT NOT NULL DEFAULT '',\n"
                  '  stockDeducted INTEGER NOT NULL DEFAULT 0,\n',
              'purchaseId INTEGER NOT NULL REFERENCES purchases(id) ON DELETE RESTRICT,\n',
            );
            await db.execute(sql);
            // Triggers for a real v5 database referenced only the v5
            // columns; build them from the v5 column map (current map
            // minus the v6 ready_devices columns) instead of the current
            // syncTriggersSql(), whose NEW.model etc. do not exist yet.
            final v5Tables = {
              for (final e in syncedTables.entries)
                e.key: [
                  for (final c in e.value)
                    if (!{
                          'deviceLabel',
                          'manufacturer',
                          'model',
                          'stockDeducted',
                        }.contains(c) ||
                        e.key != 'ready_devices')
                      c,
                ],
            };
            final triggerBuffer = StringBuffer();
            v5Tables.forEach((table, columns) {
              final columnList = columns.map((c) => "'$c', NEW.$c").join(', ');
              final oldColumnList = columns
                  .map((c) => "'$c', OLD.$c")
                  .join(', ');
              for (final op in const ['INSERT', 'UPDATE', 'DELETE']) {
                final isDelete = op == 'DELETE';
                final ref = isDelete ? 'OLD' : 'NEW';
                final columnsForOp = isDelete ? oldColumnList : columnList;
                final networkRef = table == 'networks'
                    ? '$ref.id'
                    : '$ref.networkId';
                triggerBuffer.writeln('''
CREATE TRIGGER IF NOT EXISTS trg_${table}_${op.toLowerCase()}
AFTER $op ON $table
BEGIN
  INSERT INTO sync_changes(networkId, entity, entityUuid, operation, payload, changedAt)
  VALUES (
    $networkRef,
    '$table',
    $ref.uuid,
    ${isDelete ? "'delete'" : "'upsert'"},
    json_object($columnsForOp),
    strftime('%Y-%m-%dT%H:%M:%fZ','now')
  );
END;
''');
              }
            });
            await db.execute(triggerBuffer.toString());
            await db.insert('meta', {'key': 'schema_version', 'value': '5'});
            await db.insert('networks', {
              'uuid': 'v5-network',
              'name': 'شبكة v5',
              'createdAt': DateTime.utc(2025).toIso8601String(),
              'updatedAt': DateTime.utc(2025).toIso8601String(),
            });
            await db.insert('purchases', {
              'uuid': 'v5-purchase',
              'networkId': 1,
              'category': 'أجهزة البث',
              'itemName': 'لاقط v5',
              'quantity': 5,
              'unit': 'قطعة',
              'unitPrice': 100,
              'currency': 'YER',
              'purchaseDate': '2025-01-01',
              'updatedAt': DateTime.utc(2025).toIso8601String(),
            });
            await db.insert('ready_devices', {
              'uuid': 'v5-ready',
              'networkId': 1,
              'purchaseId': 1,
              'updatedAt': DateTime.utc(2025).toIso8601String(),
            });
          },
        ),
      );
      await legacy.close();

      final upgraded = await MakariDb.instance.openForTesting(legacyFile.path);
      await MakariDb.verifyCurrentSchema(upgraded);
      final cols = (await upgraded.rawQuery(
        'PRAGMA table_info(ready_devices)',
      )).toList();
      expect(
        cols,
        containsAll([
          isA<Map<String, Object?>>().having(
            (r) => r['name'],
            'name',
            'deviceLabel',
          ),
        ]),
      );
      final byName = {for (final c in cols) c['name'].toString(): c};
      expect(byName['purchaseId']?['notnull'], 0);
      expect(byName['stockDeducted']?['dflt_value'].toString(), '0');
      // The v6 -> v7 step also runs on this path: unitKind exists with the
      // broadcast default for pre-existing rows.
      expect(byName['unitKind']?['dflt_value'].toString(), "'broadcast'");
      final rows = await upgraded.query('ready_devices');
      expect(rows.single['uuid'], 'v5-ready');
      expect(rows.single['purchaseId'], 1);
      expect(rows.single['deviceLabel'], '');
      expect(rows.single['unitKind'], 'broadcast');
      final version =
          (await upgraded.rawQuery('PRAGMA user_version')).first.values.first
              as int;
      expect(version, schemaVersion);
    },
  );

  test('a v6 database is upgraded to v7 with ready unit kinds', () async {
    final legacyFile = File('${dir.path}/v6.db');
    final legacy = await databaseFactoryFfi.openDatabase(
      legacyFile.path,
      options: OpenDatabaseOptions(
        version: 6,
        onCreate: (db, version) async {
          // A real v6 database: the current schema minus the v7 column.
          final sql = createSchemaSql.replaceAll(
            "  unitKind TEXT NOT NULL DEFAULT 'broadcast',\n",
            '',
          );
          await db.execute(sql);
          // Triggers for a real v6 database referenced only v6 columns:
          // build them from the current column map minus the v7 column,
          // mirroring the v5 test above (syncTriggersSql() would reference
          // NEW.unitKind, which does not exist in a v6 table yet).
          final v6Tables = {
            for (final e in syncedTables.entries)
              e.key: [
                for (final c in e.value)
                  if (!(e.key == 'ready_devices' && c == 'unitKind')) c,
              ],
          };
          final triggerBuffer = StringBuffer();
          v6Tables.forEach((table, columns) {
            final columnList = columns.map((c) => "'$c', NEW.$c").join(', ');
            final oldColumnList = columns.map((c) => "'$c', OLD.$c").join(', ');
            for (final op in const ['INSERT', 'UPDATE', 'DELETE']) {
              final isDelete = op == 'DELETE';
              final ref = isDelete ? 'OLD' : 'NEW';
              final columnsForOp = isDelete ? oldColumnList : columnList;
              final networkRef = table == 'networks'
                  ? '$ref.id'
                  : '$ref.networkId';
              triggerBuffer.writeln('''
CREATE TRIGGER IF NOT EXISTS trg_${table}_${op.toLowerCase()}
AFTER $op ON $table
BEGIN
  INSERT INTO sync_changes(networkId, entity, entityUuid, operation, payload, changedAt)
  VALUES (
    $networkRef,
    '$table',
    $ref.uuid,
    ${isDelete ? "'delete'" : "'upsert'"},
    json_object($columnsForOp),
    strftime('%Y-%m-%dT%H:%M:%fZ','now')
  );
END;
''');
            }
          });
          await db.execute(triggerBuffer.toString());
          await db.insert('meta', {'key': 'schema_version', 'value': '6'});
          await db.insert('networks', {
            'uuid': 'v6-network',
            'name': 'شبكة v6',
            'createdAt': DateTime.utc(2025).toIso8601String(),
            'updatedAt': DateTime.utc(2025).toIso8601String(),
          });
          await db.insert('purchases', {
            'uuid': 'v6-purchase',
            'networkId': 1,
            'category': 'سويتشات',
            'itemName': 'سويتش v6',
            'quantity': 3,
            'unit': 'قطعة',
            'unitPrice': 100,
            'currency': 'YER',
            'purchaseDate': '2025-01-01',
            'updatedAt': DateTime.utc(2025).toIso8601String(),
          });
          await db.insert('ready_devices', {
            'uuid': 'v6-ready',
            'networkId': 1,
            'purchaseId': 1,
            'updatedAt': DateTime.utc(2025).toIso8601String(),
          });
        },
      ),
    );
    await legacy.close();

    final upgraded = await MakariDb.instance.openForTesting(legacyFile.path);
    await MakariDb.verifyCurrentSchema(upgraded);
    final cols = (await upgraded.rawQuery(
      'PRAGMA table_info(ready_devices)',
    )).toList();
    final byName = {for (final c in cols) c['name'].toString(): c};
    expect(byName['unitKind']?['dflt_value'].toString(), "'broadcast'");
    expect(byName['purchaseId']?['notnull'], 0);
    final rows = await upgraded.query('ready_devices');
    expect(rows.single['uuid'], 'v6-ready');
    expect(rows.single['unitKind'], 'broadcast');
    final version =
        (await upgraded.rawQuery('PRAGMA user_version')).first.values.first
            as int;
    expect(version, schemaVersion);
  });

  test('ready devices accept the legacy broadcast purchase category', () async {
    final legacyId = await InventoryService.instance.createPurchase(
      Purchase(
        uuid: newUuid(),
        networkId: networkId,
        category: 'أجهزة بث',
        itemName: 'لاقط قديم',
        quantity: 1,
        unit: 'قطعة',
        unitPrice: 3000,
        currency: Currency.yer,
      ),
    );
    final readyId = await ReadyDeviceService.instance.create(
      ReadyDevice(uuid: newUuid(), networkId: networkId, purchaseId: legacyId),
    );
    final ready = await ReadyDeviceService.instance.get(readyId);
    expect(ready?.purchaseId, legacyId);
  });
}

/// The v1 schema (tables only), used to build a legacy plaintext database.
const _schemaV1Sql = '''
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE networks (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL UNIQUE COLLATE NOCASE, owner TEXT NOT NULL DEFAULT '',
  location TEXT NOT NULL DEFAULT '', notes TEXT NOT NULL DEFAULT '',
  createdAt TEXT NOT NULL, updatedAt TEXT NOT NULL, deletedAt TEXT);
CREATE TABLE areas (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL, name TEXT NOT NULL COLLATE NOCASE,
  parentId INTEGER NOT NULL DEFAULT 0, areaType TEXT NOT NULL DEFAULT 'main',
  notes TEXT NOT NULL DEFAULT '', updatedAt TEXT NOT NULL, deletedAt TEXT,
  UNIQUE(networkId, parentId, name));
CREATE TABLE points (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL, areaId INTEGER, name TEXT NOT NULL COLLATE NOCASE,
  placeType TEXT NOT NULL DEFAULT 'other', location TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '', updatedAt TEXT NOT NULL, deletedAt TEXT,
  UNIQUE(networkId, name));
CREATE TABLE clients (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL, fullName TEXT NOT NULL COLLATE NOCASE,
  phone TEXT NOT NULL DEFAULT '', phoneHash TEXT NOT NULL DEFAULT '',
  altPhone TEXT NOT NULL DEFAULT '', areaId INTEGER, address TEXT NOT NULL DEFAULT '',
  connectionType TEXT NOT NULL DEFAULT 'wireless', notes TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL, deletedAt TEXT);
CREATE TABLE devices (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL, kind TEXT NOT NULL DEFAULT 'home',
  clientId INTEGER, pointId INTEGER, name TEXT NOT NULL DEFAULT '',
  manufacturer TEXT NOT NULL DEFAULT '', deviceType TEXT NOT NULL DEFAULT '',
  model TEXT NOT NULL DEFAULT '', macAddress TEXT NOT NULL DEFAULT '',
  ipAddress TEXT NOT NULL DEFAULT '', vlanId TEXT NOT NULL DEFAULT '',
  broadcastType TEXT NOT NULL DEFAULT 'home', username TEXT NOT NULL DEFAULT '',
  password TEXT NOT NULL DEFAULT '', location TEXT NOT NULL DEFAULT '',
  installDate TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'monitoring',
  lastCheckDate TEXT NOT NULL DEFAULT '', notes TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL, deletedAt TEXT,
  CHECK(kind IN ('broadcast','home')));
CREATE TABLE purchases (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL, category TEXT NOT NULL COLLATE NOCASE,
  itemName TEXT NOT NULL COLLATE NOCASE, type TEXT NOT NULL DEFAULT '',
  model TEXT NOT NULL DEFAULT '', quantity REAL NOT NULL DEFAULT 0,
  unit TEXT NOT NULL DEFAULT 'قطعة', unitPrice REAL NOT NULL DEFAULT 0,
  currency TEXT NOT NULL DEFAULT 'YER', minQuantity REAL NOT NULL DEFAULT 0,
  invoiceNumber TEXT NOT NULL DEFAULT '', supplier TEXT NOT NULL DEFAULT '',
  purchaseDate TEXT NOT NULL DEFAULT '', notes TEXT NOT NULL DEFAULT '',
  isDemo INTEGER NOT NULL DEFAULT 0, updatedAt TEXT NOT NULL, deletedAt TEXT);
CREATE TABLE stock_movements (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL, purchaseId INTEGER NOT NULL, type TEXT NOT NULL,
  quantity REAL NOT NULL, unitCost REAL NOT NULL DEFAULT 0,
  currency TEXT NOT NULL DEFAULT 'YER', pointId INTEGER, clientId INTEGER,
  deviceId INTEGER, transferRef TEXT NOT NULL DEFAULT '',
  note TEXT NOT NULL DEFAULT '', createdAt TEXT NOT NULL,
  updatedAt TEXT NOT NULL, deletedAt TEXT);
CREATE TABLE point_assets (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL, pointId INTEGER NOT NULL, purchaseId INTEGER,
  name TEXT NOT NULL COLLATE NOCASE, assetType TEXT NOT NULL DEFAULT 'other',
  model TEXT NOT NULL DEFAULT '', quantity REAL NOT NULL DEFAULT 1,
  isManual INTEGER NOT NULL DEFAULT 0, notes TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL, deletedAt TEXT);
CREATE TABLE switch_ports (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL, pointId INTEGER NOT NULL,
  switchAssetId INTEGER NOT NULL, portNumber INTEGER NOT NULL,
  isUplink INTEGER NOT NULL DEFAULT 0, deviceId INTEGER,
  notes TEXT NOT NULL DEFAULT '', updatedAt TEXT NOT NULL, deletedAt TEXT,
  UNIQUE(switchAssetId, portNumber));
CREATE TABLE alerts_state (
  id INTEGER PRIMARY KEY AUTOINCREMENT, networkId INTEGER NOT NULL,
  alertKey TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'snoozed',
  snoozedUntil TEXT, note TEXT NOT NULL DEFAULT '', updatedAt TEXT NOT NULL,
  UNIQUE(networkId, alertKey));
CREATE TABLE attachments (
  id INTEGER PRIMARY KEY AUTOINCREMENT, networkId INTEGER NOT NULL,
  entityType TEXT NOT NULL, entityId INTEGER NOT NULL,
  note TEXT NOT NULL DEFAULT '', data BLOB NOT NULL, createdAt TEXT NOT NULL);
CREATE TABLE audit_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT, networkId INTEGER NOT NULL DEFAULT 0,
  at TEXT NOT NULL, action TEXT NOT NULL, entity TEXT NOT NULL,
  entityId INTEGER, summary TEXT NOT NULL DEFAULT '');
  CREATE TABLE sync_changes (
    id INTEGER PRIMARY KEY AUTOINCREMENT, networkId INTEGER NOT NULL DEFAULT 0,
    entity TEXT NOT NULL, entityUuid TEXT NOT NULL, operation TEXT NOT NULL,
    payload TEXT NOT NULL, changedAt TEXT NOT NULL);
''';

/// Minimal v1 sync triggers (uuid + networkId only) so the fixture database
/// does not reference the v2-only columns before the upgrade runs.
const _syncTriggersV1Sql = '''
CREATE TRIGGER trg_networks_insert AFTER INSERT ON networks BEGIN
  INSERT INTO sync_changes(networkId, entity, entityUuid, operation, payload, changedAt)
  VALUES (NEW.id, 'networks', NEW.uuid, 'upsert', json_object('id', NEW.id, 'uuid', NEW.uuid), strftime('%Y-%m-%dT%H:%M:%fZ','now'));
END;
CREATE TRIGGER trg_points_insert AFTER INSERT ON points BEGIN
  INSERT INTO sync_changes(networkId, entity, entityUuid, operation, payload, changedAt)
  VALUES (NEW.networkId, 'points', NEW.uuid, 'upsert', json_object('id', NEW.id, 'uuid', NEW.uuid), strftime('%Y-%m-%dT%H:%M:%fZ','now'));
END;
''';

/// Minimal v3 schema (all application tables, without the v4 columns), used
/// to build a plaintext v3 database for the v3 -> v4 upgrade test.
const _schemaV3Sql = '''
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE networks (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL UNIQUE COLLATE NOCASE, code TEXT NOT NULL DEFAULT '',
  colorHex TEXT NOT NULL DEFAULT '#0d9488', isActive INTEGER NOT NULL DEFAULT 1,
  owner TEXT NOT NULL DEFAULT '', phone TEXT NOT NULL DEFAULT '',
  area TEXT NOT NULL DEFAULT '', location TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '', createdAt TEXT NOT NULL,
  updatedAt TEXT NOT NULL, deletedAt TEXT);
CREATE TABLE areas (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  name TEXT NOT NULL COLLATE NOCASE, code TEXT NOT NULL DEFAULT '',
  parentId INTEGER NOT NULL DEFAULT 0, areaType TEXT NOT NULL DEFAULT 'main',
  notes TEXT NOT NULL DEFAULT '', updatedAt TEXT NOT NULL, deletedAt TEXT,
  UNIQUE(networkId, parentId, name));
CREATE TABLE points (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  areaId INTEGER REFERENCES areas(id) ON DELETE SET NULL,
  pointNumber TEXT NOT NULL DEFAULT '', name TEXT NOT NULL COLLATE NOCASE,
  placeType TEXT NOT NULL DEFAULT 'other', location TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'active', ownerName TEXT NOT NULL DEFAULT '',
  ownerPhone TEXT NOT NULL DEFAULT '', powerSourceType TEXT NOT NULL DEFAULT '',
  powerSourceNote TEXT NOT NULL DEFAULT '', netSourceType TEXT NOT NULL DEFAULT '',
  netSourceNote TEXT NOT NULL DEFAULT '',
  netSourcePointId INTEGER REFERENCES points(id) ON DELETE SET NULL,
  powerSourceAreaId INTEGER REFERENCES areas(id) ON DELETE SET NULL,
  netSourceAreaId INTEGER REFERENCES areas(id) ON DELETE SET NULL,
  latitude TEXT NOT NULL DEFAULT '', longitude TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '', updatedAt TEXT NOT NULL, deletedAt TEXT,
  UNIQUE(networkId, name));
CREATE TABLE clients (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  fullName TEXT NOT NULL COLLATE NOCASE, phone TEXT NOT NULL DEFAULT '',
  phoneHash TEXT NOT NULL DEFAULT '', altPhone TEXT NOT NULL DEFAULT '',
  areaId INTEGER REFERENCES areas(id) ON DELETE SET NULL,
  address TEXT NOT NULL DEFAULT '', connectionType TEXT NOT NULL DEFAULT 'wireless',
  notes TEXT NOT NULL DEFAULT '', updatedAt TEXT NOT NULL, deletedAt TEXT);
CREATE TABLE devices (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  kind TEXT NOT NULL DEFAULT 'home',
  clientId INTEGER REFERENCES clients(id) ON DELETE SET NULL,
  pointId INTEGER REFERENCES points(id) ON DELETE SET NULL,
  name TEXT NOT NULL DEFAULT '', manufacturer TEXT NOT NULL DEFAULT '',
  deviceType TEXT NOT NULL DEFAULT '', model TEXT NOT NULL DEFAULT '',
  macAddress TEXT NOT NULL DEFAULT '', ipAddress TEXT NOT NULL DEFAULT '',
  vlanId TEXT NOT NULL DEFAULT '', broadcastType TEXT NOT NULL DEFAULT 'home',
  username TEXT NOT NULL DEFAULT '', password TEXT NOT NULL DEFAULT '',
  location TEXT NOT NULL DEFAULT '', installDate TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'monitoring', lastCheckDate TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '', updatedAt TEXT NOT NULL, deletedAt TEXT);
CREATE TABLE purchases (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  category TEXT NOT NULL COLLATE NOCASE, itemName TEXT NOT NULL COLLATE NOCASE,
  type TEXT NOT NULL DEFAULT '', model TEXT NOT NULL DEFAULT '',
  quantity REAL NOT NULL DEFAULT 0 CHECK(quantity >= 0),
  unit TEXT NOT NULL DEFAULT 'قطعة', unitPrice REAL NOT NULL DEFAULT 0 CHECK(unitPrice >= 0),
  currency TEXT NOT NULL DEFAULT 'YER' CHECK(currency IN ('YER','SAR','USD')),
  minQuantity REAL NOT NULL DEFAULT 0 CHECK(minQuantity >= 0),
  invoiceNumber TEXT NOT NULL DEFAULT '', supplier TEXT NOT NULL DEFAULT '',
  purchaseDate TEXT NOT NULL DEFAULT '', notes TEXT NOT NULL DEFAULT '',
  isDemo INTEGER NOT NULL DEFAULT 0, updatedAt TEXT NOT NULL, deletedAt TEXT);
CREATE TABLE stock_movements (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  purchaseId INTEGER NOT NULL REFERENCES purchases(id) ON DELETE RESTRICT,
  type TEXT NOT NULL, quantity REAL NOT NULL CHECK(quantity <> 0),
  unitCost REAL NOT NULL DEFAULT 0, currency TEXT NOT NULL DEFAULT 'YER',
  pointId INTEGER REFERENCES points(id) ON DELETE SET NULL,
  clientId INTEGER REFERENCES clients(id) ON DELETE SET NULL,
  deviceId INTEGER REFERENCES devices(id) ON DELETE SET NULL,
  transferRef TEXT NOT NULL DEFAULT '', note TEXT NOT NULL DEFAULT '',
  createdAt TEXT NOT NULL, updatedAt TEXT NOT NULL, deletedAt TEXT);
CREATE TABLE point_assets (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  pointId INTEGER NOT NULL REFERENCES points(id) ON DELETE CASCADE,
  purchaseId INTEGER REFERENCES purchases(id) ON DELETE SET NULL,
  name TEXT NOT NULL COLLATE NOCASE, assetType TEXT NOT NULL DEFAULT 'other',
  model TEXT NOT NULL DEFAULT '', quantity REAL NOT NULL DEFAULT 1 CHECK(quantity >= 0),
  isManual INTEGER NOT NULL DEFAULT 0, conditionStatus TEXT NOT NULL DEFAULT 'good',
  notes TEXT NOT NULL DEFAULT '', updatedAt TEXT NOT NULL, deletedAt TEXT);
CREATE TABLE switch_ports (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  pointId INTEGER NOT NULL REFERENCES points(id) ON DELETE CASCADE,
  switchAssetId INTEGER NOT NULL REFERENCES point_assets(id) ON DELETE CASCADE,
  portNumber INTEGER NOT NULL CHECK(portNumber > 0),
  isUplink INTEGER NOT NULL DEFAULT 0,
  deviceId INTEGER REFERENCES devices(id) ON DELETE SET NULL,
  customerName TEXT NOT NULL DEFAULT '', modemReference TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '', updatedAt TEXT NOT NULL, deletedAt TEXT,
  UNIQUE(switchAssetId, portNumber));
CREATE TABLE switch_broadcast_links (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  pointId INTEGER NOT NULL REFERENCES points(id) ON DELETE CASCADE,
  switchAssetId INTEGER NOT NULL REFERENCES point_assets(id) ON DELETE CASCADE,
  deviceId INTEGER NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  notes TEXT NOT NULL DEFAULT '', updatedAt TEXT NOT NULL, deletedAt TEXT,
  UNIQUE(switchAssetId, deviceId));
CREATE TABLE ready_devices (
  id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT NOT NULL UNIQUE,
  networkId INTEGER NOT NULL REFERENCES networks(id) ON DELETE CASCADE,
  purchaseId INTEGER NOT NULL REFERENCES purchases(id) ON DELETE RESTRICT,
  ipAddress TEXT NOT NULL DEFAULT '', macAddress TEXT NOT NULL DEFAULT '',
  vlanId TEXT NOT NULL DEFAULT '', broadcastType TEXT NOT NULL DEFAULT 'home',
  location TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'ready',
  pointId INTEGER REFERENCES points(id) ON DELETE SET NULL,
  assetId INTEGER REFERENCES point_assets(id) ON DELETE SET NULL,
  deviceId INTEGER REFERENCES devices(id) ON DELETE SET NULL,
  createdAt TEXT NOT NULL DEFAULT '', notes TEXT NOT NULL DEFAULT '',
  updatedAt TEXT NOT NULL, deletedAt TEXT);
CREATE TABLE alerts_state (
  id INTEGER PRIMARY KEY AUTOINCREMENT, networkId INTEGER NOT NULL,
  alertKey TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'snoozed',
  snoozedUntil TEXT, note TEXT NOT NULL DEFAULT '', updatedAt TEXT NOT NULL,
  UNIQUE(networkId, alertKey));
CREATE TABLE attachments (
  id INTEGER PRIMARY KEY AUTOINCREMENT, networkId INTEGER NOT NULL,
  entityType TEXT NOT NULL, entityId INTEGER NOT NULL,
  note TEXT NOT NULL DEFAULT '', data BLOB NOT NULL, createdAt TEXT NOT NULL);
CREATE TABLE audit_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT, networkId INTEGER NOT NULL DEFAULT 0,
  at TEXT NOT NULL, action TEXT NOT NULL, entity TEXT NOT NULL,
  entityId INTEGER, summary TEXT NOT NULL DEFAULT '');
CREATE TABLE sync_changes (
  id INTEGER PRIMARY KEY AUTOINCREMENT, networkId INTEGER NOT NULL DEFAULT 0,
  entity TEXT NOT NULL, entityUuid TEXT NOT NULL, operation TEXT NOT NULL,
  payload TEXT NOT NULL, changedAt TEXT NOT NULL);
''';
