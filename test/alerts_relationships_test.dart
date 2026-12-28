import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:makari_networks/core/credential_vault.dart';
import 'package:makari_networks/core/db.dart';
import 'package:makari_networks/core/schema.dart';
import 'package:makari_networks/models/entities.dart';
import 'package:makari_networks/services/alert_service.dart';
import 'package:makari_networks/services/client_service.dart';
import 'package:makari_networks/services/device_service.dart';
import 'package:makari_networks/services/distribution_service.dart';
import 'package:makari_networks/services/inventory_service.dart';
import 'package:makari_networks/services/network_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;
  late int networkId;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    CredentialVault.instance = CredentialVault(store: MemoryKeyStore());

    dir = await Directory.systemTemp.createTemp('makari_alert_links_');
    await MakariDb.instance.openForTesting('${dir.path}/test.db');
    networkId = await NetworkService.instance.create(
      name: 'شبكة التنبيهات والروابط',
      code: 'ALR',
    );
  });

  tearDown(() async {
    await MakariDb.instance.close();
    await dir.delete(recursive: true);
    CredentialVault.instance = CredentialVault();
  });

  Future<int> lowStockPurchase() => InventoryService.instance.createPurchase(
    Purchase(
      uuid: newUuid(),
      networkId: networkId,
      category: 'أخرى',
      itemName: 'كابل اختبار',
      quantity: 2,
      unit: 'متر',
      unitPrice: 10,
      currency: Currency.yer,
      minQuantity: 5,
    ),
  );

  test(
    'resolved alerts disappear and return when the fingerprint changes',
    () async {
      final purchaseId = await lowStockPurchase();
      var alerts = await AlertService.instance.active(networkId);
      final alert = alerts.singleWhere((a) => a.key == 'low:$purchaseId');
      expect(alert.type, AlertType.lowStock);

      await AlertService.instance.resolve(alert);
      alerts = await AlertService.instance.active(networkId);
      expect(alerts.any((a) => a.key == alert.key), isFalse);
      expect(await AlertService.instance.count(networkId), 0);

      final handled = await AlertService.instance.active(
        networkId,
        includeResolved: true,
      );
      expect(handled.singleWhere((a) => a.key == alert.key).isResolved, isTrue);

      // Reopening makes the same condition visible again.
      await AlertService.instance.reopen(alert);
      alerts = await AlertService.instance.active(networkId);
      expect(alerts.any((a) => a.key == alert.key), isTrue);

      // Resolve again, then raise the balance above the threshold and lower it
      // to a different balance: the changed fingerprint must re-raise it.
      alerts = await AlertService.instance.active(networkId);
      await AlertService.instance.resolve(
        alerts.singleWhere((a) => a.key == alert.key),
      );
      // Balance 2 -> 3 is still below the minimum of 5, but the fingerprint
      // changes (2.000 -> 3.000), so the handled alert must reappear.
      await InventoryService.instance.adjust(
        purchaseId: purchaseId,
        newBalance: 3,
        reason: 'اختبار تغير البصمة',
      );
      alerts = await AlertService.instance.active(networkId);
      expect(alerts.any((a) => a.key == alert.key), isTrue);
    },
  );

  test('a handled device alert disappears after its status is fixed', () async {
    final deviceId = await DeviceService.instance.save(
      Device(
        uuid: newUuid(),
        networkId: networkId,
        kind: DeviceKind.home,
        ipAddress: '192.168.50.10',
        status: DeviceStatus.followUp,
      ),
    );
    var alerts = await AlertService.instance.active(networkId);
    final alert = alerts.singleWhere((a) => a.key == 'follow:$deviceId');

    await AlertService.instance.resolve(alert);
    alerts = await AlertService.instance.active(networkId);
    // The device still has no point, so a *new* unassigned alert may exist,
    // but the handled follow-up alert itself must be gone.
    expect(alerts.any((a) => a.key == 'follow:$deviceId'), isFalse);

    final device = await DeviceService.instance.get(deviceId);
    await DeviceService.instance.changeStatus(device!, DeviceStatus.monitoring);
    alerts = await AlertService.instance.active(networkId);
    expect(alerts.any((a) => a.key == 'follow:$deviceId'), isFalse);
  });

  test('device rows expose client, broadcast device and area links', () async {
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
        name: 'حي الروابط',
        areaType: AreaType.sub,
        parentId: mainAreaId,
      ),
    );
    final clientId = await ClientService.instance.create(
      Client(
        uuid: newUuid(),
        networkId: networkId,
        fullName: 'عميل الروابط',
        phone: '0777000111',
        areaId: subAreaId,
      ),
    );
    final broadcastId = await DeviceService.instance.save(
      Device(
        uuid: newUuid(),
        networkId: networkId,
        kind: DeviceKind.broadcast,
        name: 'لاقط البرج',
        model: 'UBNT X1',
        ipAddress: '192.168.60.1',
      ),
    );
    final homeId = await DeviceService.instance.save(
      Device(
        uuid: newUuid(),
        networkId: networkId,
        kind: DeviceKind.home,
        clientId: clientId,
        broadcastDeviceId: broadcastId,
        clientName: 'عميل الروابط',
        clientPhone: '0777000111',
        ipAddress: '192.168.60.20',
      ),
    );

    final rows = await DeviceService.instance.list(
      networkId,
      DeviceFilter(kind: DeviceKind.home, clientId: clientId),
    );
    final row = rows.singleWhere((r) => r.device.id == homeId);
    expect(row.clientName, 'عميل الروابط');
    expect(row.clientPhone, '0777000111');
    expect(row.broadcastDeviceName, 'لاقط البرج');
    expect(row.broadcastDeviceIp, '192.168.60.1');
    expect(row.areaName, 'المنطقة الرئيسية / حي الروابط');

    // Search by the linked broadcast device name finds the home device.
    final found = await DeviceService.instance.list(
      networkId,
      DeviceFilter(kind: DeviceKind.home, search: 'لاقط البرج'),
    );
    expect(found.map((r) => r.device.id), contains(homeId));

    // Editing the client syncs copied name/phone onto the linked device.
    final client = await ClientService.instance.get(clientId);
    await ClientService.instance.update(
      Client(
        id: client!.id,
        uuid: client.uuid,
        networkId: client.networkId,
        fullName: 'عميل الروابط المحدث',
        phone: '0777000222',
        altPhone: client.altPhone,
        areaId: client.areaId,
        address: client.address,
        connectionType: client.connectionType,
        notes: client.notes,
      ),
    );
    final updated = await DeviceService.instance.get(homeId);
    expect(updated?.clientName, 'عميل الروابط المحدث');
    expect(updated?.clientPhone, '0777000222');

    // A broadcast device with linked home devices cannot be deleted.
    final broadcast = await DeviceService.instance.get(broadcastId);
    await expectLater(
      DeviceService.instance.delete(broadcast!),
      throwsA(isA<StateError>()),
    );
  });

  test(
    'device search covers every field without a parameter mismatch',
    () async {
      await DeviceService.instance.save(
        Device(
          uuid: newUuid(),
          networkId: networkId,
          kind: DeviceKind.broadcast,
          name: 'جهاز بحث شامل',
          model: 'بحث-موديل',
          ipAddress: '192.168.70.1',
          macAddress: 'AA:BB:CC:DD:EE:01',
          manufacturer: 'شركة بحث',
          deviceType: 'لاقط بحث',
        ),
      );
      for (final term in [
        'جهاز بحث شامل',
        'بحث-موديل',
        '192.168.70.1',
        'AA:BB:CC:DD:EE:01',
        'شركة بحث',
        'لاقط بحث',
      ]) {
        final found = await DeviceService.instance.list(
          networkId,
          DeviceFilter(search: term),
        );
        expect(found, isNotEmpty, reason: 'search term: $term');
      }
    },
  );

  test('asset save rejects a purchase or point from another network', () async {
    final otherNetworkId = await NetworkService.instance.create(
      name: 'شبكة أخرى للأصول',
      code: 'OTH',
    );
    final foreignPurchaseId = await InventoryService.instance.createPurchase(
      Purchase(
        uuid: newUuid(),
        networkId: otherNetworkId,
        category: 'أخرى',
        itemName: 'صنف أجنبي',
        quantity: 5,
        unit: 'قطعة',
        unitPrice: 1,
        currency: Currency.yer,
      ),
    );
    final pointId = await DistributionService.instance.savePoint(
      Point(uuid: newUuid(), networkId: networkId, name: 'نقطة حماية الأصول'),
    );
    await expectLater(
      DistributionService.instance.saveAsset(
        PointAsset(
          uuid: newUuid(),
          networkId: networkId,
          pointId: pointId,
          purchaseId: foreignPurchaseId,
          name: 'أصل عبر الشبكات',
        ),
      ),
      throwsA(isA<StateError>()),
    );
    final foreignPointId = await DistributionService.instance.savePoint(
      Point(
        uuid: newUuid(),
        networkId: otherNetworkId,
        name: 'نقطة الشبكة الأخرى',
      ),
    );
    await expectLater(
      DistributionService.instance.saveAsset(
        PointAsset(
          uuid: newUuid(),
          networkId: networkId,
          pointId: foreignPointId,
          name: 'أصل بنقطة أجنبية',
          isManual: true,
        ),
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('assignPort requires the switch asset to belong to the point', () async {
    final pointId = await DistributionService.instance.savePoint(
      Point(uuid: newUuid(), networkId: networkId, name: 'نقطة المنافذ'),
    );
    final otherPointId = await DistributionService.instance.savePoint(
      Point(uuid: newUuid(), networkId: networkId, name: 'نقطة المنافذ الأخرى'),
    );
    final switchId = await DistributionService.instance.saveAsset(
      PointAsset(
        uuid: newUuid(),
        networkId: networkId,
        pointId: pointId,
        name: 'سويتش الحماية',
        assetType: AssetType.switch_,
        isManual: true,
      ),
    );
    await expectLater(
      DistributionService.instance.assignPort(
        SwitchPort(
          uuid: newUuid(),
          networkId: networkId,
          pointId: otherPointId,
          switchAssetId: switchId,
          portNumber: 1,
        ),
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('assignPort rejects a client that does not own the device', () async {
    final pointId = await DistributionService.instance.savePoint(
      Point(uuid: newUuid(), networkId: networkId, name: 'نقطة تطابق العميل'),
    );
    final switchId = await DistributionService.instance.saveAsset(
      PointAsset(
        uuid: newUuid(),
        networkId: networkId,
        pointId: pointId,
        name: 'سويتش تطابق العميل',
        assetType: AssetType.switch_,
        isManual: true,
      ),
    );
    final ownerId = await ClientService.instance.create(
      Client(
        uuid: newUuid(),
        networkId: networkId,
        fullName: 'المالك الصحيح',
        phone: '0777000333',
      ),
    );
    final otherId = await ClientService.instance.create(
      Client(
        uuid: newUuid(),
        networkId: networkId,
        fullName: 'عميل آخر',
        phone: '0777000444',
      ),
    );
    final deviceId = await DeviceService.instance.save(
      Device(
        uuid: newUuid(),
        networkId: networkId,
        kind: DeviceKind.home,
        clientId: ownerId,
        ipAddress: '192.168.80.10',
      ),
    );
    await expectLater(
      DistributionService.instance.assignPort(
        SwitchPort(
          uuid: newUuid(),
          networkId: networkId,
          pointId: pointId,
          switchAssetId: switchId,
          portNumber: 2,
          deviceId: deviceId,
          clientId: otherId,
        ),
      ),
      throwsA(isA<StateError>()),
    );
    // The correct owner is accepted.
    await DistributionService.instance.assignPort(
      SwitchPort(
        uuid: newUuid(),
        networkId: networkId,
        pointId: pointId,
        switchAssetId: switchId,
        portNumber: 2,
        deviceId: deviceId,
        clientId: ownerId,
      ),
    );
  });

  test('deleting an asset with an installed ready unit is refused', () async {
    final purchaseId = await InventoryService.instance.createPurchase(
      Purchase(
        uuid: newUuid(),
        networkId: networkId,
        category: 'أجهزة البث',
        itemName: 'جهاز بث جاهز',
        quantity: 3,
        unit: 'قطعة',
        unitPrice: 10,
        currency: Currency.yer,
      ),
    );
    final pointId = await DistributionService.instance.savePoint(
      Point(uuid: newUuid(), networkId: networkId, name: 'نقطة الجهاز الجاهز'),
    );
    final assetId = await DistributionService.instance.saveAsset(
      PointAsset(
        uuid: newUuid(),
        networkId: networkId,
        pointId: pointId,
        purchaseId: purchaseId,
        name: 'أصل الجهاز الجاهز',
        quantity: 1,
      ),
    );
    final db = await MakariDb.instance.database;
    await db.insert('ready_devices', {
      'uuid': newUuid(),
      'networkId': networkId,
      'purchaseId': purchaseId,
      'status': 'installed',
      'pointId': pointId,
      'assetId': assetId,
      'updatedAt': nowIso(),
    });
    final asset = (await DistributionService.instance.assets(
      pointId,
    )).singleWhere((a) => a.id == assetId);
    await expectLater(
      DistributionService.instance.deleteAsset(asset),
      throwsA(isA<StateError>()),
    );
    // The asset and its stock issue remain untouched after the refusal.
    final remaining = await DistributionService.instance.assets(pointId);
    expect(remaining.map((a) => a.id), contains(assetId));
  });

  test('a v4 database is upgraded to v5 with the fingerprint column', () async {
    final legacyFile = File('${dir.path}/v4.db');
    final legacy = await databaseFactoryFfi.openDatabase(
      legacyFile.path,
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (db, version) async {
          // Reproduce a real v4 database: current tables but without the
          // fingerprint column that fresh v5 installs have.
          await db.execute(
            createSchemaSql.replaceAll(
              "  fingerprint TEXT NOT NULL DEFAULT '',\n",
              '',
            ),
          );
          await db.execute(syncTriggersSql());
          await db.insert('meta', {'key': 'schema_version', 'value': '4'});
        },
      ),
    );
    await legacy.close();

    final upgraded = await MakariDb.instance.openForTesting(legacyFile.path);
    final columns = (await upgraded.rawQuery(
      'PRAGMA table_info(alerts_state)',
    )).map((r) => r['name'].toString()).toSet();
    expect(columns, contains('fingerprint'));
    final version =
        (await upgraded.rawQuery('PRAGMA user_version')).first.values.first
            as int;
    expect(version, schemaVersion);
    // The lenient daily-open verification passes...
    await MakariDb.verifyCurrentSchema(upgraded);
    // ...and the strict restore verification passes on a clean database.
    await MakariDb.verifyCurrentSchema(upgraded, checkForeignKeys: true);
  });
}
