import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/device_model.dart';
import '../services/credential_vault.dart';
import '../services/db_helper.dart';

class DistributionService {
  DistributionService._();
  static final instance = DistributionService._();

  Future<Database> get _db async => DbHelper.instance.database;

  Future<Map<String, Object?>> _decrypt(
      Map<String, Object?> source, Iterable<String> fields) async {
    final row = Map<String, Object?>.from(source);
    for (final field in fields) {
      row[field] = await CredentialVault.decrypt((row[field] ?? '').toString());
    }
    return row;
  }

  Future<Map<String, Object?>> _encrypt(
      Map<String, Object?> source, Iterable<String> fields) async {
    final row = Map<String, Object?>.from(source);
    for (final field in fields) {
      row[field] = await CredentialVault.encrypt((row[field] ?? '').toString());
    }
    return row;
  }

  Future<bool> _exists(DatabaseExecutor db, String table, int id,
      {int? networkId}) async {
    final rows = await db.query(table,
        columns: ['id'],
        where: networkId == null ? 'id = ?' : 'id = ? AND networkId = ?',
        whereArgs: networkId == null ? [id] : [id, networkId],
        limit: 1);
    return rows.isNotEmpty;
  }

  Future<List<Map<String, Object?>>> getAreas(int networkId) async {
    final db = await _db;
    final rows = await db.query('distribution_areas',
        where: 'networkId = ?',
        whereArgs: [networkId],
        orderBy: 'areaType DESC, id ASC');
    final result = <Map<String, Object?>>[];
    for (final row in rows) {
      result.add(await _decrypt(row, const ['name']));
    }
    return result;
  }

  Future<int> saveArea(
      {int? id,
      required int networkId,
      int? parentId,
      required String name,
      required String areaType}) async {
    final db = await _db;
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('اسم المنطقة مطلوب.');
    if (parentId != null &&
        !await _exists(db, 'distribution_areas', parentId,
            networkId: networkId)) {
      throw StateError('المنطقة الرئيسية غير موجودة في الشبكة المحددة.');
    }
    final values = await _encrypt({
      'networkId': networkId,
      'parentId': parentId,
      'name': clean,
      'areaType': areaType
    }, const [
      'name'
    ]);
    if (id == null) return db.insert('distribution_areas', values);
    return db.update('distribution_areas', values,
        where: 'id = ? AND networkId = ?', whereArgs: [id, networkId]);
  }

  Future<void> deleteArea(int id, int networkId) async {
    final db = await _db;
    final children = await db.rawQuery(
        'SELECT COUNT(*) AS count FROM distribution_areas WHERE parentId = ? AND networkId = ?',
        [id, networkId]);
    final points = await db.rawQuery(
        'SELECT COUNT(*) AS count FROM distribution_points WHERE areaId = ? AND networkId = ?',
        [id, networkId]);
    if (((children.first['count'] as num?)?.toInt() ?? 0) > 0 ||
        ((points.first['count'] as num?)?.toInt() ?? 0) > 0) {
      throw StateError('لا يمكن حذف منطقة مرتبطة بمنطقة فرعية أو نقطة.');
    }
    await db.delete('distribution_areas',
        where: 'id = ? AND networkId = ?', whereArgs: [id, networkId]);
  }

  Future<List<Map<String, Object?>>> getPoints(int networkId) async {
    final db = await _db;
    final rows = await db.query('distribution_points',
        where: 'networkId = ?', whereArgs: [networkId], orderBy: 'id DESC');
    final result = <Map<String, Object?>>[];
    for (final row in rows) {
      result.add(await _decrypt(row, const [
        'name',
        'location',
        'notes',
        'ownerName',
        'ownerPhone',
        'powerSourceType',
        'powerSourceNote',
        'netSourceType',
        'netSourceNote',
      ]));
    }
    return result;
  }

  Future<int> savePoint(
      {int? id,
      required int networkId,
      int? areaId,
      required String pointNumber,
      required String name,
      required String placeType,
      required String location,
      required String notes,
      double? latitude,
      double? longitude,
      String ownerName = '',
      String ownerPhone = '',
      String powerSourceType = '',
      String powerSourceNote = '',
      String netSourceType = '',
      int? netSourcePointId,
      String netSourceNote = '',
      String status = 'active'}) async {
    final db = await _db;
    if (areaId != null &&
        !await _exists(db, 'distribution_areas', areaId,
            networkId: networkId)) {
      throw StateError('المنطقة المختارة غير موجودة.');
    }
    if (name.trim().isEmpty) throw ArgumentError('اسم نقطة التوزيع مطلوب.');
    final values = await _encrypt({
      'networkId': networkId,
      'areaId': areaId,
      'pointNumber': pointNumber.trim(),
      'name': name.trim(),
      'placeType': placeType,
      'location': location.trim(),
      'notes': notes.trim(),
      'latitude': latitude,
      'longitude': longitude,
      'ownerName': ownerName.trim(),
      'ownerPhone': ownerPhone.trim(),
      'powerSourceType': powerSourceType.trim(),
      'powerSourceNote': powerSourceNote.trim(),
      'netSourceType': netSourceType.trim(),
      'netSourcePointId': netSourcePointId,
      'netSourceNote': netSourceNote.trim(),
      'status': status,
    }, const [
      'name',
      'location',
      'notes',
      'ownerName',
      'ownerPhone',
      'powerSourceType',
      'powerSourceNote',
      'netSourceType',
      'netSourceNote',
    ]);
    if (id == null) return db.insert('distribution_points', values);
    return db.update('distribution_points', values,
        where: 'id = ? AND networkId = ?', whereArgs: [id, networkId]);
  }

  Future<void> deletePoint(int id, int networkId) async {
    final db = await _db;
    await db.transaction((txn) async {
      await txn.delete('ready_devices',
          where: 'pointId = ? AND networkId = ?', whereArgs: [id, networkId]);
      await txn.delete('material_usages',
          where: 'pointId = ? AND networkId = ?', whereArgs: [id, networkId]);
      await txn.delete('switch_broadcast_links',
          where: 'pointId = ? AND networkId = ?', whereArgs: [id, networkId]);
      await txn.delete('switch_ports',
          where: 'pointId = ? AND networkId = ?', whereArgs: [id, networkId]);
      await txn.delete('point_assets',
          where: 'pointId = ? AND networkId = ?', whereArgs: [id, networkId]);
      await txn.delete('distribution_points',
          where: 'id = ? AND networkId = ?', whereArgs: [id, networkId]);
    });
  }

  Future<List<Map<String, Object?>>> getAssets(int pointId) async {
    final db = await _db;
    final rows = await db.query('point_assets',
        where: 'pointId = ?', whereArgs: [pointId], orderBy: 'id DESC');
    final result = <Map<String, Object?>>[];
    for (final row in rows) {
      result.add(await _decrypt(row, const ['name', 'type', 'model', 'notes']));
    }
    return result;
  }

  Future<int> saveAsset(
      {int? id,
      required int networkId,
      required int pointId,
      required String assetType,
      required String name,
      required String type,
      required String model,
      required double quantity,
      required String notes}) async {
    final db = await _db;
    if (!await _exists(db, 'distribution_points', pointId,
        networkId: networkId))
      throw StateError('النقطة غير موجودة في الشبكة المحددة.');
    if (assetType == 'switch')
      throw StateError('أضف السويتش من خيار إدارة السويتشات حتى تُنشأ منافذه.');
    if (quantity <= 0) throw ArgumentError('الكمية يجب أن تكون أكبر من صفر.');
    final values = await _encrypt({
      'networkId': networkId,
      'pointId': pointId,
      'assetType': assetType,
      'name': name.trim(),
      'type': type.trim(),
      'model': model.trim(),
      'quantity': quantity,
      'notes': notes.trim()
    }, const [
      'name',
      'type',
      'model',
      'notes'
    ]);
    if (id == null) return db.insert('point_assets', values);
    return db.update('point_assets', values,
        where: 'id = ? AND pointId = ? AND networkId = ?',
        whereArgs: [id, pointId, networkId]);
  }

  Future<void> deleteAsset(int id, int networkId) async {
    final db = await _db;
    final ports = await db.rawQuery(
        'SELECT COUNT(*) AS count FROM switch_ports WHERE switchAssetId = ? AND networkId = ?',
        [id, networkId]);
    if (((ports.first['count'] as num?)?.toInt() ?? 0) > 0)
      throw StateError('احذف منافذ السويتش وروابطه أولًا.');
    await db.delete('switch_broadcast_links',
        where: 'switchAssetId = ? AND networkId = ?',
        whereArgs: [id, networkId]);
    await db.delete('point_assets',
        where: 'id = ? AND networkId = ?', whereArgs: [id, networkId]);
  }

  Future<int> addSwitch(
      {required int networkId,
      required int pointId,
      required String name,
      required String model,
      required String speed,
      required int portCount,
      required int uplinkPort,
      required String notes}) async {
    if (portCount < 1 || portCount > 96)
      throw ArgumentError('عدد المنافذ يجب أن يكون بين 1 و96.');
    if (uplinkPort < 1 || uplinkPort > portCount)
      throw ArgumentError('رقم منفذ المصدر الرئيسي خارج عدد المنافذ.');
    final db = await _db;
    if (!await _exists(db, 'distribution_points', pointId,
        networkId: networkId))
      throw StateError('النقطة غير موجودة في الشبكة المحددة.');
    final fields = await _encrypt({
      'networkId': networkId,
      'pointId': pointId,
      'assetType': 'switch',
      'name': name.trim().isEmpty ? 'سويتش' : name.trim(),
      'type': speed.trim(),
      'model': model.trim(),
      'quantity': 1.0,
      'notes': notes.trim()
    }, const [
      'name',
      'type',
      'model',
      'notes'
    ]);
    return db.transaction((txn) async {
      final switchId = await txn.insert('point_assets', fields);
      for (var port = 1; port <= portCount; port++) {
        await txn.insert('switch_ports', {
          'networkId': networkId,
          'pointId': pointId,
          'switchAssetId': switchId,
          'portNumber': port,
          'isUplink': port == uplinkPort ? 1 : 0
        });
      }
      return switchId;
    });
  }

  Future<List<Map<String, Object?>>> getSwitches(int pointId) async {
    final db = await _db;
    final rows = await db.query('point_assets',
        where: 'pointId = ? AND assetType = ?',
        whereArgs: [pointId, 'switch'],
        orderBy: 'id DESC');
    final result = <Map<String, Object?>>[];
    for (final source in rows) {
      final row =
          await _decrypt(source, const ['name', 'type', 'model', 'notes']);
      final ports = await db.query('switch_ports',
          where: 'switchAssetId = ?',
          whereArgs: [row['id']],
          orderBy: 'portNumber ASC');
      row['portCount'] = ports.length;
      row['freeCount'] = ports
          .where((p) =>
              (p['isUplink'] as num? ?? 0) == 0 &&
              (p['deviceId'] == null) &&
              (p['customerName'] ?? '').toString().isEmpty &&
              (p['modemReference'] ?? '').toString().isEmpty)
          .length;
      row['ports'] = ports;
      result.add(row);
    }
    return result;
  }

  Future<void> updateSwitch({
    required int switchId,
    required int networkId,
    required int pointId,
    required String name,
    required String model,
    required String speed,
    required int portCount,
    required int uplinkPort,
    required String notes,
  }) async {
    if (portCount < 1 || portCount > 96) {
      throw ArgumentError('عدد المنافذ يجب أن يكون بين 1 و96.');
    }
    if (uplinkPort < 1 || uplinkPort > portCount) {
      throw ArgumentError('رقم منفذ المصدر الرئيسي خارج عدد المنافذ.');
    }
    final db = await _db;
    final encrypted = await _encrypt({
      'name': name.trim().isEmpty ? 'سويتش' : name.trim(),
      'type': speed.trim(),
      'model': model.trim(),
      'notes': notes.trim(),
    }, const [
      'name',
      'type',
      'model',
      'notes'
    ]);
    await db.transaction((txn) async {
      final switches = await txn.query('point_assets',
          where: 'id = ? AND networkId = ? AND pointId = ? AND assetType = ?',
          whereArgs: [switchId, networkId, pointId, 'switch'],
          limit: 1);
      if (switches.isEmpty) throw StateError('السويتش غير موجود في النقطة.');
      final ports = await txn.query('switch_ports',
          where: 'switchAssetId = ? AND networkId = ?',
          whereArgs: [switchId, networkId],
          orderBy: 'portNumber ASC');
      final removed =
          ports.where((p) => ((p['portNumber'] as num).toInt() > portCount));
      for (final port in removed) {
        final assigned = (port['isUplink'] as num? ?? 0) == 1 ||
            port['deviceId'] != null ||
            (port['customerName'] ?? '').toString().isNotEmpty ||
            (port['modemReference'] ?? '').toString().isNotEmpty;
        if (assigned) {
          throw StateError(
              'لا يمكن تقليل عدد المنافذ؛ المنفذ ${port['portNumber']} محجوز أو مخصص.');
        }
      }
      final selectedUplink = ports
          .where((p) => (p['portNumber'] as num).toInt() == uplinkPort)
          .firstOrNull;
      if (selectedUplink != null &&
          (selectedUplink['isUplink'] as num? ?? 0) != 1 &&
          (selectedUplink['deviceId'] != null ||
              (selectedUplink['customerName'] ?? '').toString().isNotEmpty ||
              (selectedUplink['modemReference'] ?? '').toString().isNotEmpty)) {
        throw StateError('لا يمكن تعيين منفذ مستخدم كمصدر رئيسي.');
      }
      await txn.update('point_assets', encrypted,
          where: 'id = ? AND networkId = ? AND pointId = ?',
          whereArgs: [switchId, networkId, pointId]);
      await txn.delete('switch_ports',
          where: 'switchAssetId = ? AND portNumber > ? AND networkId = ?',
          whereArgs: [switchId, portCount, networkId]);
      for (var port = ports.length + 1; port <= portCount; port++) {
        await txn.insert('switch_ports', {
          'networkId': networkId,
          'pointId': pointId,
          'switchAssetId': switchId,
          'portNumber': port,
        });
      }
      await txn.update('switch_ports', {'isUplink': 0},
          where: 'switchAssetId = ? AND networkId = ?',
          whereArgs: [switchId, networkId]);
      await txn.update('switch_ports', {'isUplink': 1},
          where: 'switchAssetId = ? AND portNumber = ? AND networkId = ?',
          whereArgs: [switchId, uplinkPort, networkId]);
    });
  }

  Future<void> deleteSwitch(
      {required int switchId,
      required int networkId,
      required int pointId}) async {
    final db = await _db;
    await db.transaction((txn) async {
      final ports = await txn.query('switch_ports',
          where: 'switchAssetId = ? AND networkId = ?',
          whereArgs: [switchId, networkId]);
      final assigned = ports.where((port) =>
          port['deviceId'] != null ||
          (port['customerName'] ?? '').toString().isNotEmpty ||
          (port['modemReference'] ?? '').toString().isNotEmpty);
      if (assigned.isNotEmpty) {
        throw StateError('لا يمكن حذف السويتش قبل تفريغ منافذه المخصصة.');
      }
      final links = await txn.query('switch_broadcast_links',
          columns: ['id'],
          where: 'switchAssetId = ? AND networkId = ?',
          whereArgs: [switchId, networkId],
          limit: 1);
      if (links.isNotEmpty) {
        throw StateError('أزل روابط أجهزة البث قبل حذف السويتش.');
      }
      await txn.delete('switch_ports',
          where: 'switchAssetId = ? AND pointId = ? AND networkId = ?',
          whereArgs: [switchId, pointId, networkId]);
      await txn.delete('point_assets',
          where: 'id = ? AND pointId = ? AND networkId = ? AND assetType = ?',
          whereArgs: [switchId, pointId, networkId, 'switch']);
    });
  }

  Future<List<Map<String, Object?>>> getSwitchPorts(int switchId) async {
    final db = await _db;
    final rows = await db.query('switch_ports',
        where: 'switchAssetId = ?',
        whereArgs: [switchId],
        orderBy: 'portNumber ASC');
    final result = <Map<String, Object?>>[];
    for (final row in rows) {
      result.add(await _decrypt(
          row, const ['customerName', 'modemReference', 'notes']));
    }
    return result;
  }

  Future<void> updateSwitchPort(
      {required int id,
      required String customerName,
      required String modemReference,
      int? deviceId,
      required String notes}) async {
    final db = await _db;
    final rows = await db.query('switch_ports',
        where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) throw StateError('منفذ السويتش غير موجود.');
    final row = rows.first;
    if ((row['isUplink'] as num? ?? 0) == 1)
      throw StateError('هذا هو منفذ المصدر الرئيسي؛ لا يُخصص لعميل.');
    if (deviceId != null) {
      final linked = await db.query('devices',
          columns: ['id'],
          where: 'id = ? AND networkId = ?',
          whereArgs: [deviceId, row['networkId']],
          limit: 1);
      if (linked.isEmpty)
        throw StateError('الجهاز المختار غير تابع للشبكة نفسها.');
    }
    final values = await _encrypt({
      'customerName': customerName.trim(),
      'modemReference': modemReference.trim(),
      'deviceId': deviceId,
      'notes': notes.trim()
    }, const [
      'customerName',
      'modemReference',
      'notes'
    ]);
    await db.update('switch_ports', values, where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, Object?>>> getBroadcastLinks(int switchId) async {
    final db = await _db;
    final rows = await db.query('switch_broadcast_links',
        where: 'switchAssetId = ?', whereArgs: [switchId]);
    final result = <Map<String, Object?>>[];
    for (final row in rows) {
      result.add(await _decrypt(row, const ['notes']));
    }
    return result;
  }

  Future<void> addBroadcastLink(
      {required int networkId,
      required int pointId,
      required int switchId,
      required int deviceId,
      required String notes}) async {
    final db = await _db;
    final switchRows = await db.query('point_assets',
        columns: ['id'],
        where: 'id = ? AND pointId = ? AND networkId = ? AND assetType = ?',
        whereArgs: [switchId, pointId, networkId, 'switch'],
        limit: 1);
    if (switchRows.isEmpty)
      throw StateError('السويتش غير موجود في هذه النقطة.');
    final devices = await db.query('devices',
        columns: ['id'],
        where: 'id = ? AND networkId = ?',
        whereArgs: [deviceId, networkId],
        limit: 1);
    if (devices.isEmpty) throw StateError('جهاز البث غير تابع للشبكة نفسها.');
    final values = await _encrypt({
      'networkId': networkId,
      'pointId': pointId,
      'switchAssetId': switchId,
      'deviceId': deviceId,
      'notes': notes.trim()
    }, const [
      'notes'
    ]);
    final exists = await db.query('switch_broadcast_links',
        columns: ['id'],
        where: 'switchAssetId = ? AND deviceId = ?',
        whereArgs: [switchId, deviceId],
        limit: 1);
    if (exists.isNotEmpty) throw StateError('هذا الربط مسجل مسبقًا.');
    await db.insert('switch_broadcast_links', values);
  }

  Future<void> deleteBroadcastLink(int id) async {
    final db = await _db;
    await db.delete('switch_broadcast_links', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Device>> getNetworkDevices(int networkId) =>
      DbHelper.instance.getAll(networkId: networkId);

  Future<String> areaLabel(
      int? areaId, List<Map<String, Object?>> areas) async {
    if (areaId == null) return 'غير محددة';
    final area = areas.where((row) => row['id'] == areaId).firstOrNull;
    if (area == null) return 'منطقة محذوفة';
    final name = (area['name'] ?? '').toString();
    final parentId = area['parentId'] as int?;
    if (parentId == null) return name;
    final parent = areas.where((row) => row['id'] == parentId).firstOrNull;
    return parent == null ? name : '${parent['name']} / $name';
  }
}
