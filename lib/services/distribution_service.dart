import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/device_model.dart';
import '../models/distribution_models.dart';
import '../models/purchase_model.dart';
import '../services/audit_service.dart';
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


  Future<String> _pointName(DatabaseExecutor db, int pointId) async {
    final rows = await db.query('distribution_points',
        columns: ['name'], where: 'id = ?', whereArgs: [pointId], limit: 1);
    if (rows.isEmpty) return '';
    return CredentialVault.decrypt('${rows.first['name'] ?? ''}');
  }

  Future<void> _audit(DatabaseExecutor db, int networkId, String action,
      String entity, int? entityId, String summary) {
    return AuditService.log(db,
        networkId: networkId,
        action: action,
        entity: entity,
        entityId: entityId,
        summary: summary);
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
      result.add(await _decrypt(row, _pointTextFields));
    }
    return result;
  }

  Future<Map<String, Object?>?> getPoint(int id, int networkId) async {
    final db = await _db;
    final rows = await db.query('distribution_points',
        where: 'id = ? AND networkId = ?', whereArgs: [id, networkId], limit: 1);
    if (rows.isEmpty) return null;
    return _decrypt(rows.first, _pointTextFields);
  }

  static const _pointTextFields = [
    'name',
    'location',
    'notes',
    'ownerName',
    'ownerPhone',
    'powerSourceNote',
    'netSourceNote',
    'latitude',
    'longitude',
  ];

  static const pointStatusLabels = {
    'active': 'تعمل',
    'maintenance': 'صيانة',
    'down': 'متوقفة',
  };
  static const powerSourceTypes = [
    'طاقة شمسية',
    'كهرباء عامة',
    'بطارية',
    'مولد',
    'اشتراك',
    previousAreaType,
  ];
  static const netSourceTypes = [
    'لاسلكي',
    'كابل شبكة',
    'فايبر',
    'راوتر رئيسي',
    previousAreaType,
  ];

  /// Source option meaning "fed from an earlier distribution area".
  static const previousAreaType = 'نقطة توزيع سابقة';
  static const conditionLabels = {
    'good': 'جيد',
    'replace': 'يحتاج استبدال',
    'borrowed': 'مستعار',
  };

  Future<int> savePoint(
      {int? id,
      required int networkId,
      int? areaId,
      required String pointNumber,
      required String name,
      required String placeType,
      required String location,
      required String notes,
      String ownerName = '',
      String ownerPhone = '',
      String powerSourceType = '',
      String powerSourceNote = '',
      String netSourceType = '',
      int? netSourcePointId,
      String netSourceNote = '',
      String latitude = '',
      String longitude = '',
      String status = 'active',
      int? powerSourceAreaId,
      int? netSourceAreaId}) async {
    final db = await _db;
    final lat = latitude.trim();
    final lng = longitude.trim();
    if (lat.isNotEmpty || lng.isNotEmpty) {
      final la = double.tryParse(lat);
      final lo = double.tryParse(lng);
      if (la == null || lo == null || la.abs() > 90 || lo.abs() > 180) {
        throw ArgumentError('إحداثيات GPS غير صالحة.');
      }
    }
    if (netSourcePointId != null) {
      if (netSourcePointId == id) {
        throw ArgumentError('لا يمكن أن تكون النقطة مصدرًا لنفسها.');
      }
      if (!await _exists(db, 'distribution_points', netSourcePointId,
          networkId: networkId)) {
        throw StateError('نقطة المصدر غير موجودة في الشبكة نفسها.');
      }
    }
    for (final areaRef in [powerSourceAreaId, netSourceAreaId]) {
      if (areaRef != null &&
          !await _exists(db, 'distribution_areas', areaRef,
              networkId: networkId)) {
        throw StateError('منطقة التوزيع السابقة غير موجودة في هذه الشبكة.');
      }
    }
    if (!pointStatusLabels.containsKey(status)) {
      throw ArgumentError('حالة النقطة غير معروفة.');
    }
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
      'ownerName': ownerName.trim(),
      'ownerPhone': ownerPhone.trim(),
      'powerSourceType': powerSourceType.trim(),
      'powerSourceNote': powerSourceNote.trim(),
      'netSourceType': netSourceType.trim(),
      'netSourcePointId': netSourcePointId,
      'netSourceNote': netSourceNote.trim(),
      'latitude': lat,
      'longitude': lng,
      'status': status,
      'powerSourceAreaId': powerSourceAreaId,
      'netSourceAreaId': netSourceAreaId,
    }, _pointTextFields);
    if (id == null) {
      return db.transaction((txn) async {
        final newId = await txn.insert('distribution_points', values);
        await _audit(txn, networkId, 'create', 'point', newId,
            'إضافة نقطة توزيع: ${name.trim()}');
        return newId;
      });
    }
    return db.transaction((txn) async {
      final count = await txn.update('distribution_points', values,
          where: 'id = ? AND networkId = ?', whereArgs: [id, networkId]);
      await _audit(txn, networkId, 'update', 'point', id,
          'تعديل نقطة توزيع: ${name.trim()}');
      return count;
    });
  }

  Future<void> deletePoint(int id, int networkId) async {
    final db = await _db;
    await db.transaction((txn) async {
      final name = await _pointName(txn, id);
      final assets = await txn.query('point_assets',
          columns: ['id'],
          where: 'pointId = ? AND networkId = ?',
          whereArgs: [id, networkId]);
      for (final asset in assets) {
        await DbHelper.instance
            .releaseAssetStock(txn, (asset['id'] as num).toInt());
      }
      await txn.delete('switch_broadcast_links',
          where: 'pointId = ? AND networkId = ?', whereArgs: [id, networkId]);
      await txn.delete('switch_ports',
          where: 'pointId = ? AND networkId = ?', whereArgs: [id, networkId]);
      await txn.delete('point_assets',
          where: 'pointId = ? AND networkId = ?', whereArgs: [id, networkId]);
      await txn.delete('distribution_points',
          where: 'id = ? AND networkId = ?', whereArgs: [id, networkId]);
      await _audit(txn, networkId, 'delete', 'point', id,
          'حذف نقطة توزيع: $name (أُعيدت موادها إلى المخزون)');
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
      required String notes,
      int? purchaseId,
      String conditionStatus = 'good'}) async {
    final db = await _db;
    if (!await _exists(db, 'distribution_points', pointId,
        networkId: networkId)) {
      throw StateError('النقطة غير موجودة في الشبكة المحددة.');
    }
    if (!conditionLabels.containsKey(conditionStatus)) {
      throw ArgumentError('حالة القطعة غير معروفة.');
    }
    if (quantity <= 0) throw ArgumentError('الكمية يجب أن تكون أكبر من صفر.');
    final values = await _encrypt({
      'networkId': networkId,
      'pointId': pointId,
      'assetType': assetType,
      'name': name.trim(),
      'type': type.trim(),
      'model': model.trim(),
      'quantity': quantity,
      'notes': notes.trim(),
      'purchaseId': purchaseId,
      'conditionStatus': conditionStatus,
    }, const [
      'name',
      'type',
      'model',
      'notes'
    ]);
    return db.transaction((txn) async {
      final pointName = await _pointName(txn, pointId);
      late final int assetId;
      if (id == null) {
        assetId = await txn.insert('point_assets', values);
      } else {
        final count = await txn.update('point_assets', values,
            where: 'id = ? AND pointId = ? AND networkId = ?',
            whereArgs: [id, pointId, networkId]);
        if (count == 0) throw StateError('المحتوى غير موجود في هذه النقطة.');
        assetId = id;
      }
      await DbHelper.instance.syncAssetStock(txn,
          networkId: networkId,
          pointId: pointId,
          assetId: assetId,
          purchaseId: purchaseId,
          quantity: quantity,
          pointName: pointName);
      await _audit(
          txn,
          networkId,
          id == null ? 'create' : 'update',
          'asset',
          assetId,
          '${id == null ? 'إضافة' : 'تعديل'} محتوى في $pointName: ${name.trim()} × ${quantity.toString().replaceAll(RegExp(r"\.0$"), "")}${purchaseId == null ? ' (إدخال يدوي)' : ' (من المشتريات)'}');
      return assetId;
    });
  }

  Future<void> deleteAsset(int id, int networkId) async {
    final db = await _db;
    await db.transaction((txn) async {
      final ports = await txn.rawQuery(
          'SELECT COUNT(*) AS count FROM switch_ports WHERE switchAssetId = ? AND networkId = ?',
          [id, networkId]);
      if (((ports.first['count'] as num?)?.toInt() ?? 0) > 0) {
        throw StateError('احذف منافذ السويتش وروابطه أولًا.');
      }
      final rows = await txn.query('point_assets',
          where: 'id = ? AND networkId = ?', whereArgs: [id, networkId], limit: 1);
      final pointId = rows.isEmpty ? 0 : (rows.first['pointId'] as num).toInt();
      final name = rows.isEmpty
          ? ''
          : await CredentialVault.decrypt('${rows.first['name'] ?? ''}');
      await txn.delete('switch_broadcast_links',
          where: 'switchAssetId = ? AND networkId = ?',
          whereArgs: [id, networkId]);
      await DbHelper.instance.releaseAssetStock(txn, id);
      await txn.delete('point_assets',
          where: 'id = ? AND networkId = ?', whereArgs: [id, networkId]);
      await _audit(txn, networkId, 'delete', 'asset', id,
          'حذف محتوى من ${await _pointName(txn, pointId)}: $name (عادت كميته إلى المخزون)');
    });
  }

  Future<int> addSwitch(
      {required int networkId,
      required int pointId,
      required String name,
      required String model,
      required String speed,
      required int portCount,
      required int uplinkPort,
      required String notes,
      int? purchaseId}) async {
    if (portCount < 1 || portCount > 96) {
      throw ArgumentError('عدد المنافذ يجب أن يكون بين 1 و96.');
    }
    if (uplinkPort < 1 || uplinkPort > portCount) {
      throw ArgumentError('رقم منفذ المصدر الرئيسي خارج عدد المنافذ.');
    }
    final db = await _db;
    if (!await _exists(db, 'distribution_points', pointId,
        networkId: networkId)) {
      throw StateError('النقطة غير موجودة في الشبكة المحددة.');
    }
    final cleanName = name.trim().isEmpty ? 'سويتش' : name.trim();
    final fields = await _encrypt({
      'networkId': networkId,
      'pointId': pointId,
      'assetType': 'switch',
      'name': cleanName,
      'type': speed.trim(),
      'model': model.trim(),
      'quantity': 1.0,
      'notes': notes.trim(),
      'purchaseId': purchaseId,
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
      final pointName = await _pointName(txn, pointId);
      await DbHelper.instance.syncAssetStock(txn,
          networkId: networkId,
          pointId: pointId,
          assetId: switchId,
          purchaseId: purchaseId,
          quantity: 1,
          pointName: pointName);
      await _audit(txn, networkId, 'create', 'switch', switchId,
          'إضافة سويتش "$cleanName" ($portCount منفذ) في $pointName${purchaseId == null ? '' : ' من المشتريات'}');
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
      await DbHelper.instance.releaseAssetStock(txn, switchId);
      await txn.delete('point_assets',
          where: 'id = ? AND pointId = ? AND networkId = ? AND assetType = ?',
          whereArgs: [switchId, pointId, networkId, 'switch']);
      await _audit(txn, networkId, 'delete', 'switch', switchId,
          'حذف سويتش من ${await _pointName(txn, pointId)} (عادت وحدته إلى المخزون)');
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
      required int networkId,
      required String customerName,
      required String modemReference,
      int? deviceId,
      required String notes}) async {
    final db = await _db;
    final rows = await db.query('switch_ports',
        where: 'id = ? AND networkId = ?',
        whereArgs: [id, networkId],
        limit: 1);
    if (rows.isEmpty) throw StateError('منفذ السويتش غير موجود في هذه الشبكة.');
    final row = rows.first;
    if ((row['isUplink'] as num? ?? 0) == 1) {
      throw StateError('هذا هو منفذ المصدر الرئيسي؛ لا يُخصص لعميل.');
    }
    if (deviceId != null) {
      final linked = await db.query('devices',
          columns: ['id'],
          where: 'id = ? AND networkId = ?',
          whereArgs: [deviceId, networkId],
          limit: 1);
      if (linked.isEmpty) {
        throw StateError('الجهاز المختار غير تابع للشبكة نفسها.');
      }
      final taken = await db.query('switch_ports',
          columns: ['id', 'portNumber'],
          where: 'deviceId = ? AND id != ?',
          whereArgs: [deviceId, id],
          limit: 1);
      if (taken.isNotEmpty) {
        throw StateError(
            'هذا الجهاز مخصص بالفعل لمنفذ آخر (رقم ${taken.first['portNumber']}).');
      }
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
    await db.transaction((txn) async {
      await txn.update('switch_ports', values,
          where: 'id = ? AND networkId = ?', whereArgs: [id, networkId]);
      await _audit(txn, networkId, 'assign', 'port', id,
          'منفذ ${row['portNumber']}: ${customerName.trim().isEmpty && deviceId == null ? 'تفريغ' : 'تخصيص ${customerName.trim()}'}');
    });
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

  Future<void> deleteBroadcastLink(int id, int networkId) async {
    final db = await _db;
    await db.transaction((txn) async {
      await txn.delete('switch_broadcast_links',
          where: 'id = ? AND networkId = ?', whereArgs: [id, networkId]);
      await _audit(txn, networkId, 'delete', 'link', id, 'حذف ربط جهاز بث');
    });
  }


  // ---------------------------------------------------------------------------
  // Material report, occupancy
  // ---------------------------------------------------------------------------

  String unitLabelFor(PurchaseCategory category) {
    switch (category) {
      case PurchaseCategory.cable:
        return 'متر';
      case PurchaseCategory.box:
        return 'صندوق';
      default:
        return 'وحدة';
    }
  }

  /// Everything the points of a network took from purchases, with its cost.
  Future<List<PointMaterialLine>> getPointMaterials(
      {required int networkId, int? pointId}) async {
    final db = await _db;
    final rows = await db.query('point_assets',
        where:
            'networkId = ? AND purchaseId IS NOT NULL${pointId == null ? '' : ' AND pointId = ?'}',
        whereArgs: [networkId, if (pointId != null) pointId],
        orderBy: 'pointId ASC, id ASC');
    if (rows.isEmpty) return const [];
    final purchases = {
      for (final p in await DbHelper.instance.getAllPurchases(networkId: networkId))
        if (p.id != null) p.id!: p
    };
    final lines = <PointMaterialLine>[];
    for (final row in rows) {
      final purchase = purchases[(row['purchaseId'] as num).toInt()];
      if (purchase == null) continue;
      final name = await CredentialVault.decrypt('${row['name'] ?? ''}');
      final quantity = (row['quantity'] as num?)?.toDouble() ?? 0;
      lines.add(PointMaterialLine(
        pointId: (row['pointId'] as num).toInt(),
        assetId: (row['id'] as num).toInt(),
        assetName: name.isEmpty ? describePurchase(purchase) : name,
        assetType: '${row['assetType']}',
        quantity: quantity,
        unit: unitLabelFor(purchase.category),
        cost: quantity * unitCostOf(purchase),
        currency: purchase.currency,
      ));
    }
    return lines;
  }


  /// Counters for the point header: clients (and their devices) registered in
  /// the point's area.
  Future<({int devices, int clients})> getPointCounters(
      int pointId, int networkId) async {
    final db = await _db;
    final point = await db.query('distribution_points',
        columns: ['areaId'],
        where: 'id = ? AND networkId = ?',
        whereArgs: [pointId, networkId],
        limit: 1);
    final areaId = point.isEmpty ? null : point.first['areaId'] as int?;
    if (areaId == null) return (devices: 0, clients: 0);
    // A point on a main area covers the clients of its sub-areas too.
    final ids = <int>{areaId};
    final children = await db.query('distribution_areas',
        columns: ['id'],
        where: 'parentId = ? AND networkId = ?',
        whereArgs: [areaId, networkId]);
    ids.addAll(children.map((r) => (r['id'] as num).toInt()));
    final marks = List.filled(ids.length, '?').join(',');
    final rows = await db.rawQuery(
        'SELECT COUNT(*) AS c, SUM(CASE WHEN deviceId IS NOT NULL THEN 1 ELSE 0 END) AS d FROM clients WHERE networkId = ? AND areaId IN ($marks)',
        [networkId, ...ids]);
    return (
      devices: (rows.first['d'] as num?)?.toInt() ?? 0,
      clients: (rows.first['c'] as num?)?.toInt() ?? 0,
    );
  }

  /// Main areas with their sub-areas, for the cascading pickers.
  Future<List<Map<String, Object?>>> getPointsOfArea(
      int networkId, int? areaId) async {
    final points = await getPoints(networkId);
    if (areaId == null) return points;
    return points.where((p) => p['areaId'] == areaId).toList();
  }

  /// Per-switch port usage across a network (the uplink is excluded).
  Future<List<SwitchOccupancy>> getSwitchOccupancy(int networkId) async {
    final db = await _db;
    final switches = await db.query('point_assets',
        where: 'networkId = ? AND assetType = ?',
        whereArgs: [networkId, 'switch']);
    final result = <SwitchOccupancy>[];
    for (final sw in switches) {
      final id = (sw['id'] as num).toInt();
      final counts = await db.rawQuery(
          "SELECT COUNT(*) AS total, SUM(CASE WHEN deviceId IS NOT NULL OR customerName != '' OR modemReference != '' THEN 1 ELSE 0 END) AS used FROM switch_ports WHERE switchAssetId = ? AND isUplink = 0",
          [id]);
      final pointId = (sw['pointId'] as num).toInt();
      result.add(SwitchOccupancy(
        pointId: pointId,
        pointName: await _pointName(db, pointId),
        switchId: id,
        switchName: await CredentialVault.decrypt('${sw['name'] ?? ''}'),
        assignable: (counts.first['total'] as num?)?.toInt() ?? 0,
        used: (counts.first['used'] as num?)?.toInt() ?? 0,
      ));
    }
    return result;
  }

  /// Number of customers (assigned ports) per point.
  Future<Map<int, int>> customersPerPoint(int networkId) async {
    final db = await _db;
    final rows = await db.rawQuery(
        "SELECT pointId, COUNT(*) AS used FROM switch_ports WHERE networkId = ? AND isUplink = 0 AND (deviceId IS NOT NULL OR customerName != '' OR modemReference != '') GROUP BY pointId",
        [networkId]);
    return {
      for (final r in rows)
        (r['pointId'] as num).toInt(): (r['used'] as num).toInt()
    };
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
