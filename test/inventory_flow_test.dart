import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:makari_networks/core/credential_vault.dart';
import 'package:makari_networks/core/db.dart';
import 'package:makari_networks/models/entities.dart';
import 'package:makari_networks/services/client_service.dart';
import 'package:makari_networks/services/device_service.dart';
import 'package:makari_networks/services/distribution_service.dart';
import 'package:makari_networks/services/inventory_service.dart';
import 'package:makari_networks/services/network_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;
  late int networkId;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    CredentialVault.instance = CredentialVault(store: MemoryKeyStore());

    dir = await Directory.systemTemp.createTemp('makari_test_');
    await MakariDb.instance.openForTesting('${dir.path}/test.db');
    networkId = await NetworkService.instance.create(name: 'شبكة الاختبار');
  });

  tearDown(() async {
    await MakariDb.instance.close();
    await dir.delete(recursive: true);
    CredentialVault.instance = CredentialVault();
  });

  Future<int> newPoint(String name) => DistributionService.instance.savePoint(
      Point(uuid: newUuid(), networkId: networkId, name: name));

  Future<int> newClient(String name, String phone) => ClientService.instance.create(
      Client(uuid: newUuid(), networkId: networkId, fullName: name, phone: phone));

  Purchase stockItem(double qty) => Purchase(
        uuid: newUuid(),
        networkId: networkId,
        category: 'كابل',
        itemName: 'كابل شبكة',
        quantity: qty,
        unit: 'متر',
        unitPrice: 250,
        currency: Currency.yer,
        minQuantity: 20,
      );

  test('stock balance is derived from every movement', () async {
    final id = await InventoryService.instance.createPurchase(stockItem(100));
    final pointId = await newPoint('برج الرئيسي');

    await InventoryService.instance.issue(purchaseId: id, quantity: 30, pointId: pointId);
    await InventoryService.instance.issue(purchaseId: id, quantity: 10, pointId: pointId);
    await InventoryService.instance.returnStock(purchaseId: id, quantity: 5, pointId: pointId);

    final item = (await InventoryService.instance.stock(networkId)).single;
    expect(item.balance, 65);
    expect(item.issuedToPoints, 40);

    final atPoint = await InventoryService.instance.pointStock(pointId);
    expect(atPoint.single.quantity, 35);

    final history = await InventoryService.instance.history(networkId);
    expect(history.length, 4, reason: 'استلام + صرف + صرف + إرجاع');
  });

  test('issuing more than the balance is refused and changes nothing', () async {
    final id = await InventoryService.instance.createPurchase(stockItem(10));
    final pointId = await newPoint('نقطة');

    await expectLater(
      InventoryService.instance.issue(purchaseId: id, quantity: 11, pointId: pointId),
      throwsA(isA<StateError>()),
    );
    final item = (await InventoryService.instance.stock(networkId)).single;
    expect(item.balance, 10);
  });

  test('issuing without a point or client is refused', () async {
    final id = await InventoryService.instance.createPurchase(stockItem(10));
    await expectLater(
      InventoryService.instance.issue(purchaseId: id, quantity: 1),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('manual old assets do not touch the stock ledger', () async {
    await InventoryService.instance.createPurchase(stockItem(10));
    final pointId = await newPoint('نقطة قديمة');
    await DistributionService.instance.saveAsset(
      PointAsset(uuid: newUuid(), networkId: networkId, pointId: pointId, name: 'سويتش قديم', isManual: true),
    );
    final item = (await InventoryService.instance.stock(networkId)).single;
    expect(item.balance, 10);
    final assets = await DistributionService.instance.assets(pointId);
    expect(assets.single.isManual, isTrue);
  });

  test('a client can own several home devices', () async {
    final clientId = await newClient('علي سعيد', '0771234567');
    for (var i = 0; i < 3; i++) {
      await DeviceService.instance.save(Device(
        uuid: newUuid(),
        networkId: networkId,
        kind: DeviceKind.home,
        clientId: clientId,
        name: 'جهاز $i',
        manufacturer: 'TP-Link',
        password: 'secret-$i',
      ));
    }
    final rows = await DeviceService.instance.list(
        networkId, DeviceFilter(kind: DeviceKind.home, clientId: clientId));
    expect(rows.length, 3);
    final revealed = await DeviceService.instance.revealPassword(rows.first.device);
    expect(revealed, matches(r'^secret-\d$'));
  });

  test('duplicate client phone is rejected inside one network', () async {
    await newClient('أحمد', '0771234567');
    await expectLater(
      newClient('أحمد آخر', '0771 234 567'),
      throwsA(isA<StateError>()),
    );
  });

  test('a switch port cannot be assigned to two devices', () async {
    final pointId = await newPoint('نقطة سويتش');
    final switchId = await DistributionService.instance.saveAsset(
      PointAsset(uuid: newUuid(), networkId: networkId, pointId: pointId, name: 'سويتش', assetType: AssetType.switch_, isManual: true),
    );
    final clientId = await newClient('عميل', '0770000001');
    final d1 = await DeviceService.instance.save(Device(
        uuid: newUuid(), networkId: networkId, kind: DeviceKind.home, clientId: clientId, name: 'أ'));
    final d2 = await DeviceService.instance.save(Device(
        uuid: newUuid(), networkId: networkId, kind: DeviceKind.home, clientId: clientId, name: 'ب'));

    await DistributionService.instance.assignPort(SwitchPort(
        uuid: newUuid(), networkId: networkId, pointId: pointId, switchAssetId: switchId, portNumber: 1, deviceId: d1));
    await expectLater(
      DistributionService.instance.assignPort(SwitchPort(
          uuid: newUuid(), networkId: networkId, pointId: pointId, switchAssetId: switchId, portNumber: 1, deviceId: d2)),
      throwsA(isA<StateError>()),
    );
  });

  test('transferring stock moves it between points and keeps totals', () async {
    final id = await InventoryService.instance.createPurchase(stockItem(50));
    final a = await newPoint('نقطة أ');
    final b = await newPoint('نقطة ب');
    await InventoryService.instance.issue(purchaseId: id, quantity: 20, pointId: a);
    await InventoryService.instance.transfer(purchaseId: id, quantity: 8, fromPointId: a, toPointId: b);
    expect((await InventoryService.instance.pointStock(a)).single.quantity, 12);
    expect((await InventoryService.instance.pointStock(b)).single.quantity, 8);
    expect((await InventoryService.instance.stock(networkId)).single.balance, 30);
    await expectLater(
      InventoryService.instance.transfer(purchaseId: id, quantity: 30, fromPointId: a, toPointId: b),
      throwsA(isA<StateError>()),
    );
  });

  test('stock-linked point assets issue and reconcile with the warehouse', () async {
    final id = await InventoryService.instance.createPurchase(stockItem(20));
    final pointId = await newPoint('نقطة تركيب');
    final assetId = await DistributionService.instance.saveAsset(PointAsset(
        uuid: newUuid(), networkId: networkId, pointId: pointId, purchaseId: id, name: 'مودم ONU', quantity: 5));
    expect((await InventoryService.instance.stock(networkId)).single.balance, 15);
    expect((await InventoryService.instance.pointStock(pointId)).single.quantity, 5);

    final asset = (await DistributionService.instance.assets(pointId)).single;
    expect(asset.isManual, isFalse);
    await DistributionService.instance.saveAsset(PointAsset.fromMap({
      ...asset.toMap(),
      'id': assetId,
      'uuid': asset.uuid,
      'quantity': 3,
    }));
    expect((await InventoryService.instance.stock(networkId)).single.balance, 17);
    expect((await InventoryService.instance.pointStock(pointId)).single.quantity, 3);
  });
}
