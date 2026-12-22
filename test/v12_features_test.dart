import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isp_manager/models/client_model.dart';
import 'package:isp_manager/models/device_model.dart';
import 'package:isp_manager/models/network_model.dart';
import 'package:isp_manager/services/clients_service.dart';
import 'package:isp_manager/services/db_helper.dart';
import 'package:isp_manager/services/distribution_service.dart';
import 'package:isp_manager/utils/active_network.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  final dbh = DbHelper.instance;
  final dist = DistributionService.instance;
  final clients = ClientsService.instance;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    FlutterSecureStorage.setMockInitialValues({});
  });

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 13,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) => dbh.createSchema(db),
    );
    DbHelper.useDatabaseForTesting(db);
  });

  tearDown(() async => db.close());

  Future<int> newPoint({String name = 'نقطة', int networkId = 1}) =>
      dist.savePoint(
          networkId: networkId,
          pointNumber: 'MKR-01',
          name: name,
          placeType: 'roof',
          location: '',
          notes: '');

  group('networks', () {
    test('the default network gets a code, colour and active flag', () async {
      final networks = await dbh.getNetworks();
      expect(networks.single.code, 'MKR');
      expect(networks.single.isActive, isTrue);
      expect(networks.single.colorHex, '#0d9488');
    });

    test('code must be 3-4 letters, unique, and colour must be hex', () async {
      await expectLater(
          dbh.insertNetwork(const Network(name: 'أ', code: 'AB')),
          throwsA(isA<ArgumentError>()));
      await expectLater(
          dbh.insertNetwork(const Network(name: 'أ', code: 'AB12')),
          throwsA(isA<ArgumentError>()));
      await expectLater(
          dbh.insertNetwork(
              const Network(name: 'أ', code: 'RAD', colorHex: 'red')),
          throwsA(isA<ArgumentError>()));
      final id = await dbh.insertNetwork(
          const Network(name: 'الرائد', code: 'rad', colorHex: '#3B82F6'));
      expect((await dbh.getNetworks()).last.code, 'RAD');
      await expectLater(
          dbh.insertNetwork(const Network(name: 'ثانية', code: 'RAD')),
          throwsA(isA<StateError>()));
      await dbh.updateNetwork(Network(
          id: id, name: 'الرائد 2', code: 'RAD', isActive: false, phone: '77'));
      final updated =
          (await dbh.getNetworks()).firstWhere((n) => n.id == id);
      expect(updated.isActive, isFalse);
      expect(updated.name, 'الرائد 2');
    });

    test('while a network is open only that network is visible', () async {
      final other = await dbh.insertNetwork(
          const Network(name: 'الثانية', code: 'SEC'));
      expect(await dbh.getNetworks(), hasLength(2));
      ActiveNetwork.id = other;
      addTearDown(() => ActiveNetwork.id = null);
      final visible = await dbh.getNetworks();
      expect(visible.map((n) => n.id), [other]);
      expect(await dbh.getNetworks(all: true), hasLength(2));
    });

    test('the last network can be deleted', () async {
      await dbh.deleteNetwork(1);
      expect(await dbh.getNetworks(), isEmpty);
    });

    test('stats count points, devices and clients of the network', () async {
      final point = await newPoint();
      await clients.saveClient(
          Client(networkId: 1, pointId: point, fullName: 'عميل'));
      await dbh.insert(const Device(
          ipAddress: '10.0.0.1',
          vlanId: '',
          customerName: 'عميل',
          phone: '',
          location: 'x',
          model: 'm',
          installDate: '2026-12-01'));
      final stats = await dbh.getNetworkStats(1);
      expect((stats.points, stats.devices, stats.clients), (1, 1, 1));
    });
  });

  group('points as sites', () {
    test('owner, sources and GPS survive a round trip', () async {
      final other = await newPoint(name: 'المرسِلة');
      final id = await dist.savePoint(
          networkId: 1,
          pointNumber: 'MKR-02',
          name: 'وادي',
          placeType: 'house',
          location: 'قرب المسجد',
          notes: '',
          ownerName: 'علي',
          ownerPhone: '771234567',
          powerSourceType: 'طاقة شمسية',
          powerSourceNote: 'بطارية 200Ah',
          netSourceType: 'لاسلكي',
          netSourcePointId: other,
          netSourceNote: 'VLAN 105',
          latitude: '15.3482',
          longitude: '44.2067',
          status: 'maintenance');
      final point = (await dist.getPoint(id, 1))!;
      expect(point['ownerName'], 'علي');
      expect(point['powerSourceType'], 'طاقة شمسية');
      expect(point['netSourcePointId'], other);
      expect(point['latitude'], '15.3482');
      expect(point['status'], 'maintenance');
    });

    test('invalid GPS, self source and unknown status are rejected', () async {
      final id = await newPoint();
      Future<int> save(
              {String lat = '',
              String lng = '',
              int? source,
              String status = 'active'}) =>
          dist.savePoint(
              id: id,
              networkId: 1,
              pointNumber: 'MKR-01',
              name: 'نقطة',
              placeType: 'roof',
              location: '',
              notes: '',
              latitude: lat,
              longitude: lng,
              netSourcePointId: source,
              status: status);
      await expectLater(save(lat: '95', lng: '10'), throwsA(isA<ArgumentError>()));
      await expectLater(save(lat: '10'), throwsA(isA<ArgumentError>()));
      await expectLater(save(source: id), throwsA(isA<ArgumentError>()));
      await expectLater(save(status: 'weird'), throwsA(isA<ArgumentError>()));
    });

    test('previous distribution areas are stored for both sources', () async {
      final main = await dist.saveArea(
          networkId: 1, name: 'الوادي', areaType: 'main');
      final sub = await dist.saveArea(
          networkId: 1, parentId: main, name: 'm1', areaType: 'sub');
      final id = await dist.savePoint(
          networkId: 1,
          pointNumber: 'MKR-03',
          name: 'نقطة',
          placeType: 'roof',
          location: '',
          notes: '',
          powerSourceType: DistributionService.previousAreaType,
          powerSourceAreaId: sub,
          powerSourceNote: 'من نقطة m1',
          netSourceType: DistributionService.previousAreaType,
          netSourceAreaId: main);
      final point = (await dist.getPoint(id, 1))!;
      expect(point['powerSourceAreaId'], sub);
      expect(point['netSourceAreaId'], main);
      await expectLater(
          dist.savePoint(
              id: id,
              networkId: 1,
              pointNumber: 'MKR-03',
              name: 'نقطة',
              placeType: 'roof',
              location: '',
              notes: '',
              powerSourceAreaId: 9999),
          throwsA(isA<StateError>()));
    });

    test('point counters count the clients of its area and sub-areas',
        () async {
      final main = await dist.saveArea(
          networkId: 1, name: 'الوادي', areaType: 'main');
      final sub = await dist.saveArea(
          networkId: 1, parentId: main, name: 'm1', areaType: 'sub');
      final point = await dist.savePoint(
          networkId: 1,
          areaId: main,
          pointNumber: 'MKR-01',
          name: 'نقطة',
          placeType: 'roof',
          location: '',
          notes: '');
      final deviceId = await dbh.insert(const Device(
          ipAddress: '10.0.0.7',
          vlanId: '120',
          customerName: '',
          phone: '',
          location: '',
          model: 'm',
          installDate: '2026-12-01'));
      await clients.saveClient(Client(
          networkId: 1, areaId: sub, fullName: 'عميل', deviceId: deviceId));
      await clients.saveClient(
          const Client(networkId: 1, fullName: 'بلا منطقة'));
      final counters = await dist.getPointCounters(point, 1);
      expect(counters.clients, 1);
      expect(counters.devices, 1);
    });
  });

  group('clients', () {
    test('a switch port can only be used once per point', () async {
      final point = await newPoint();
      await clients.saveClient(Client(
          networkId: 1, pointId: point, fullName: 'أول', switchPort: '3'));
      await expectLater(
          clients.saveClient(Client(
              networkId: 1, pointId: point, fullName: 'ثان', switchPort: '3')),
          throwsA(isA<StateError>()));
      final other = await newPoint(name: 'أخرى');
      await clients.saveClient(Client(
          networkId: 1, pointId: other, fullName: 'ثالث', switchPort: '3'));
    });

    test('renaming a client updates its devices and deleting detaches them',
        () async {
      final id = await clients.saveClient(
          const Client(networkId: 1, fullName: 'قديم', phone: '700'));
      final deviceId = await dbh.insert(Device(
          ipAddress: '10.0.0.9',
          vlanId: '',
          customerName: 'قديم',
          phone: '700',
          location: 'x',
          model: 'm',
          installDate: '2026-12-01',
          clientId: id));
      await clients.saveClient(
          Client(id: id, networkId: 1, fullName: 'جديد', phone: '700'));
      expect((await dbh.getById(deviceId))!.customerName, 'جديد');
      await clients.deleteClient(id, 1);
      expect((await dbh.getById(deviceId))!.clientId, isNull);
      expect(await clients.getClients(1), isEmpty);
    });

    test('a client is linked to one device, which gets its name and phone',
        () async {
      final area =
          await dist.saveArea(networkId: 1, name: 'منطقة', areaType: 'main');
      final deviceId = await dbh.insert(const Device(
          ipAddress: '10.0.0.20',
          vlanId: '',
          customerName: '',
          phone: '',
          location: '',
          model: 'نانو',
          installDate: '2026-12-01',
          deviceName: 'جهاز 1'));
      final first = await clients.saveClient(Client(
          networkId: 1,
          areaId: area,
          fullName: 'أول',
          phone: '777',
          deviceId: deviceId));
      var device = (await dbh.getById(deviceId))!;
      expect((device.clientId, device.customerName, device.phone),
          (first, 'أول', '777'));
      await expectLater(
          clients.saveClient(Client(
              networkId: 1, areaId: area, fullName: 'ثان', deviceId: deviceId)),
          throwsA(isA<StateError>()));
      await clients.saveClient(
          Client(id: first, networkId: 1, areaId: area, fullName: 'أول'));
      device = (await dbh.getById(deviceId))!;
      expect(device.clientId, isNull);
    });

    test('search matches name, phone and port', () async {
      await clients.saveClient(const Client(
          networkId: 1, fullName: 'محمد صالح', phone: '777111222'));
      expect(await clients.getClients(1, query: 'صالح'), hasLength(1));
      expect(await clients.getClients(1, query: '111'), hasLength(1));
      expect(await clients.getClients(1, query: 'zzz'), isEmpty);
    });
  });
}
