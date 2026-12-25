import 'package:sqflite/sqflite.dart';

import '../core/audit.dart';
import '../core/db.dart';
import '../models/entities.dart';
import 'inventory_service.dart';

class AreaRow {
  final Area area;
  final String parentName;
  final int pointCount;
  final int clientCount;
  const AreaRow(this.area, this.parentName, this.pointCount, this.clientCount);
}

class PointRow {
  final Point point;
  final String areaName;
  final String areaParentName;
  final int deviceCount;
  final int assetCount;
  const PointRow(this.point, this.areaName, this.areaParentName, this.deviceCount, this.assetCount);

  String get areaPath {
    if (areaName.isEmpty) return 'بدون منطقة';
    if (areaParentName.isEmpty || areaParentName == areaName) return areaName;
    return '$areaParentName / $areaName';
  }
}

class DistributionService {
  DistributionService._();
  static final instance = DistributionService._();

  Future<Database> get _db => MakariDb.instance.database;

  // -- Areas ---------------------------------------------------------------

  Future<List<AreaRow>> areas(int networkId) async {
    final db = await _db;
    final rows = await db.rawQuery('''
      SELECT a.*, pa.name AS parentName,
        (SELECT COUNT(*) FROM points p WHERE p.areaId = a.id AND p.deletedAt IS NULL) AS pointCount,
        (SELECT COUNT(*) FROM clients c WHERE c.areaId = a.id AND c.deletedAt IS NULL) AS clientCount
      FROM areas a LEFT JOIN areas pa ON pa.id = a.parentId
      WHERE a.networkId = ? AND a.deletedAt IS NULL
      ORDER BY a.areaType DESC, pa.name COLLATE NOCASE, a.name COLLATE NOCASE
    ''', [networkId]);
    return rows
        .map((r) => AreaRow(
              Area.fromMap(r),
              (r['parentName'] ?? '').toString(),
              asIntOr(r['pointCount'], 0),
              asIntOr(r['clientCount'], 0),
            ))
        .toList();
  }

  Future<List<Area>> areasOf(int networkId) async =>
      (await areas(networkId)).map((e) => e.area).toList();

  Future<Map<int, String>> areaNames(int networkId) async {
    final list = await areas(networkId);
    final byId = {for (final row in list) row.area.id!: row};
    return {
      for (final row in list)
        row.area.id!: row.area.parentId != 0 && byId.containsKey(row.area.parentId)
            ? '${byId[row.area.parentId]!.area.name} / ${row.area.name}'
            : row.area.name,
    };
  }

  Future<int> saveArea(Area area) async {
    if (area.name.trim().isEmpty) throw ArgumentError('اسم المنطقة مطلوب.');
    if (area.areaType == AreaType.sub && area.parentId == 0) {
      throw ArgumentError('اختر المنطقة الرئيسية للمنطقة الفرعية.');
    }
    if (area.id != null && area.id == area.parentId) {
      throw ArgumentError('لا يمكن جعل المنطقة فرعية لنفسها.');
    }
    final db = await _db;
    final id = await db.transaction((txn) async {
      int id;
      if (area.id == null) {
        id = await txn.insert('areas', area.toMap());
      } else {
        id = area.id!;
        await txn.update('areas', area.toMap(), where: 'id = ?', whereArgs: [id]);
      }
      await Audit.log(txn,
          networkId: area.networkId,
          action: area.id == null ? 'create' : 'update',
          entity: 'area',
          entityId: id,
          summary: '${area.id == null ? 'إضافة' : 'تعديل'} المنطقة ${area.name.trim()}');
      return id;
    });
    AppEvents.notify();
    return id;
  }

  Future<void> deleteArea(Area area) async {
    final id = area.id;
    if (id == null) return;
    final db = await _db;
    await db.transaction((txn) async {
      final subs = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM areas WHERE parentId = ? AND deletedAt IS NULL', [id])) ??
          0;
      final points = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM points WHERE areaId = ? AND deletedAt IS NULL', [id])) ??
          0;
      final clients = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM clients WHERE areaId = ? AND deletedAt IS NULL', [id])) ??
          0;
      if (subs + points + clients > 0) {
        throw StateError('المنطقة تحتوي على $subs منطقة فرعية و $points نقطة و $clients عميل. '
            'انقلها إلى منطقة أخرى قبل الحذف.');
      }
      await txn.delete('areas', where: 'id = ?', whereArgs: [id]);
      await Audit.log(txn,
          networkId: area.networkId, action: 'delete', entity: 'area', entityId: id,
          summary: 'حذف المنطقة ${area.name}');
    });
    AppEvents.notify();
  }

  // -- Points --------------------------------------------------------------

  Future<List<PointRow>> points(int networkId, {int? areaId, String search = ''}) async {
    final db = await _db;
    final where = <String>['p.networkId = ?', 'p.deletedAt IS NULL'];
    final args = <Object?>[networkId];
    if (areaId != null) {
      where.add('(p.areaId = ? OR a.parentId = ?)');
      args.addAll([areaId, areaId]);
    }
    final q = search.trim();
    if (q.isNotEmpty) {
      where.add('(p.name LIKE ? OR p.location LIKE ? OR a.name LIKE ?)');
      args.addAll(List.filled(3, '%$q%'));
    }
    final rows = await db.rawQuery('''
      SELECT p.*, a.name AS areaName, pa.name AS areaParentName,
        (SELECT COUNT(*) FROM devices d WHERE d.pointId = p.id AND d.deletedAt IS NULL) AS deviceCount,
        (SELECT COUNT(*) FROM point_assets x WHERE x.pointId = p.id AND x.deletedAt IS NULL) AS assetCount
      FROM points p
      LEFT JOIN areas a ON a.id = p.areaId
      LEFT JOIN areas pa ON pa.id = a.parentId
      WHERE ${where.join(' AND ')}
      ORDER BY p.name COLLATE NOCASE
    ''', args);
    return rows
        .map((r) => PointRow(
              Point.fromMap(r),
              (r['areaName'] ?? '').toString(),
              (r['areaParentName'] ?? '').toString(),
              asIntOr(r['deviceCount'], 0),
              asIntOr(r['assetCount'], 0),
            ))
        .toList();
  }

  Future<Point?> getPoint(int id) async {
    final db = await _db;
    final rows = await db.query('points', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Point.fromMap(rows.first);
  }

  Future<PointRow?> pointRow(int id) async {
    final all = await points(await _networkOfPoint(id));
    for (final row in all) {
      if (row.point.id == id) return row;
    }
    return null;
  }

  Future<int> _networkOfPoint(int id) async {
    final db = await _db;
    final rows = await db.query('points', columns: ['networkId'], where: 'id = ?', whereArgs: [id]);
    return asIntOr(rows.first['networkId'], 0);
  }

  Future<int> savePoint(Point point) async {
    if (point.name.trim().isEmpty) throw ArgumentError('اسم النقطة مطلوب.');
    final db = await _db;
    final id = await db.transaction((txn) async {
      int id;
      if (point.id == null) {
        id = await txn.insert('points', point.toMap());
      } else {
        id = point.id!;
        await txn.update('points', point.toMap(), where: 'id = ?', whereArgs: [id]);
      }
      await Audit.log(txn,
          networkId: point.networkId,
          action: point.id == null ? 'create' : 'update',
          entity: 'point',
          entityId: id,
          summary: '${point.id == null ? 'إضافة' : 'تعديل'} النقطة ${point.name.trim()}');
      return id;
    });
    AppEvents.notify();
    return id;
  }

  /// A point with installed devices cannot be deleted silently.
  Future<void> deletePoint(Point point) async {
    final id = point.id;
    if (id == null) return;
    final db = await _db;
    await db.transaction((txn) async {
      final devices = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM devices WHERE pointId = ? AND deletedAt IS NULL', [id])) ??
          0;
      if (devices > 0) {
        throw StateError('النقطة عليها $devices جهاز. انقل الأجهزة أو احذفها أولًا.');
      }
      final rows = await txn.query('point_assets', columns: ['id'], where: 'pointId = ?', whereArgs: [id]);
      for (final asset in rows) {
        await _deleteAssetInTransaction(txn, asIntOr(asset['id'], 0));
      }
      await txn.delete('points', where: 'id = ?', whereArgs: [id]);
      await Audit.log(txn,
          networkId: point.networkId, action: 'delete', entity: 'point', entityId: id,
          summary: 'حذف النقطة ${point.name}');
    });
    AppEvents.notify();
  }

  // -- Point assets linked to stock ---------------------------------------

  Future<List<PointAsset>> assets(int pointId) async {
    final db = await _db;
    final rows = await db.query('point_assets',
        where: 'pointId = ? AND deletedAt IS NULL', whereArgs: [pointId], orderBy: 'assetType, name');
    return rows.map(PointAsset.fromMap).toList();
  }

  /// Adds or updates an installed asset. Stock-linked assets create an issue
  /// movement for the added quantity and an adjustment for quantity edits.
  Future<int> saveAsset(PointAsset asset, {bool keepSwitchPorts = true}) async {
    if (asset.name.trim().isEmpty) throw ArgumentError('اسم الجهاز/القطعة مطلوب.');
    if (asset.quantity < 0) throw ArgumentError('الكمية لا يمكن أن تكون سالبة.');
    final inventory = InventoryService.instance;
    Purchase? purchase;
    if (asset.purchaseId != null) {
      purchase = await inventory.getPurchase(asset.purchaseId!);
      if (purchase == null) throw ArgumentError('الصنف المرتبط غير موجود في المشتريات.');
      asset = PointAsset.fromMap({
        ...asset.toMap(),
        'id': asset.id,
        'uuid': asset.uuid,
        'isManual': false,
      });
    }
    final db = await _db;
    final id = await db.transaction((txn) async {
      int id;
      if (asset.id == null) {
        id = await txn.insert('point_assets', asset.toMap());
        if (purchase != null && asset.quantity > 0) {
          await inventory.recordInTransaction(txn,
              purchase: purchase,
              type: MovementType.issue,
              quantity: asset.quantity,
              pointId: asset.pointId,
              note: 'تركيب ${asset.name.trim()} في النقطة');
        }
      } else {
        id = asset.id!;
        final rows = await txn.query('point_assets', where: 'id = ?', whereArgs: [id], limit: 1);
        if (rows.isEmpty) throw StateError('الجهاز/القطعة غير موجودة.');
        final old = PointAsset.fromMap(rows.first);
        await txn.update('point_assets', asset.toMap(), where: 'id = ?', whereArgs: [id]);
        if (old.purchaseId != asset.purchaseId) {
          final oldPurchase = old.purchaseId == null ? null : await inventory.getPurchase(old.purchaseId!);
          if (oldPurchase != null && old.quantity > 0) {
            await inventory.recordInTransaction(txn,
                purchase: oldPurchase,
                type: MovementType.return_,
                quantity: old.quantity,
                pointId: old.pointId,
                note: 'إلغاء ربط ${old.name} بالمخزون');
          }
          if (purchase != null && asset.quantity > 0) {
            await inventory.recordInTransaction(txn,
                purchase: purchase,
                type: MovementType.issue,
                quantity: asset.quantity,
                pointId: asset.pointId,
                note: 'ربط ${asset.name.trim()} بالمخزون');
          }
        } else if (purchase != null) {
          final delta = asset.quantity - old.quantity;
          if (delta.abs() > 0.0001) {
            // The asset was already issued to the point, so the change is
            // expressed as issue/return at that point; the warehouse balance
            // follows the same movement and stays reconciled.
            await inventory.recordInTransaction(txn,
                purchase: purchase,
                type: delta > 0 ? MovementType.issue : MovementType.return_,
                quantity: delta.abs(),
                pointId: asset.pointId,
                note: delta < 0
                    ? 'خفض كمية ${asset.name.trim()} في النقطة'
                    : 'زيادة كمية ${asset.name.trim()} في النقطة');
          }
        }
      }
      await Audit.log(txn,
          networkId: asset.networkId,
          action: asset.id == null ? 'create' : 'update',
          entity: 'point_asset',
          entityId: id,
          summary: '${asset.id == null ? 'تركيب' : 'تعديل'} ${asset.name.trim()} في النقطة');
      return id;
    });
    AppEvents.notify();
    return id;
  }

  Future<void> _deleteAssetInTransaction(DatabaseExecutor txn, int assetId) async {
    final rows = await txn.query('point_assets', where: 'id = ?', whereArgs: [assetId], limit: 1);
    if (rows.isEmpty) return;
    final asset = PointAsset.fromMap(rows.first);
    if (asset.purchaseId != null && asset.quantity > 0) {
      final purchase = await InventoryService.instance.getPurchase(asset.purchaseId!);
      if (purchase != null) {
        await InventoryService.instance.recordInTransaction(txn,
            purchase: purchase,
            type: MovementType.return_,
            quantity: asset.quantity,
            pointId: asset.pointId,
            note: 'سحب ${asset.name} من النقطة وإرجاعه للمخزون');
      }
    }
    await txn.delete('switch_ports', where: 'switchAssetId = ?', whereArgs: [assetId]);
    await txn.delete('point_assets', where: 'id = ?', whereArgs: [assetId]);
  }

  Future<void> deleteAsset(PointAsset asset) async {
    final id = asset.id;
    if (id == null) return;
    final db = await _db;
    await db.transaction((txn) async {
      await _deleteAssetInTransaction(txn, id);
      await Audit.log(txn,
          networkId: asset.networkId, action: 'delete', entity: 'point_asset', entityId: id,
          summary: 'حذف ${asset.name} من النقطة');
    });
    AppEvents.notify();
  }

  // -- Switch ports --------------------------------------------------------

  Future<List<SwitchPort>> ports(int pointId) async {
    final db = await _db;
    final rows = await db.query('switch_ports',
        where: 'pointId = ?', whereArgs: [pointId], orderBy: 'switchAssetId, portNumber');
    return rows.map(SwitchPort.fromMap).toList();
  }

  /// Reserves a port. The UNIQUE(switchAssetId, portNumber) index guarantees
  /// that two devices can never share one port, even after a restore.
  Future<int> assignPort(SwitchPort port) async {
    if (port.portNumber <= 0) throw ArgumentError('رقم المنفذ مطلوب.');
    final db = await _db;
    final id = await db.transaction((txn) async {
      if (port.deviceId != null) {
        final existing = await txn.query('switch_ports',
            where: 'deviceId = ? AND id <> ?', whereArgs: [port.deviceId, port.id ?? -1], limit: 1);
        if (existing.isNotEmpty) {
          throw StateError('هذا الجهاز مرتبط بمنفذ آخر. حرر المنفذ السابق أولًا.');
        }
      }
      // The switch+port pair is unique: re-assigning an existing port updates
      // that row instead of inserting a duplicate.
      final samePort = await txn.query('switch_ports',
          where: 'switchAssetId = ? AND portNumber = ? AND id <> ?',
          whereArgs: [port.switchAssetId, port.portNumber, port.id ?? -1],
          limit: 1);
      if (samePort.isNotEmpty) {
        final row = samePort.first;
        final occupant = asIntOr(row['deviceId'], 0);
        if (port.deviceId == null) {
          throw StateError('المنفذ ${port.portNumber} مستخدم بالفعل.');
        }
        if (occupant != 0 && occupant != port.deviceId) {
          throw StateError('المنفذ ${port.portNumber} مرتبط بجهاز آخر. حرره أولًا.');
        }
        await txn.update('switch_ports', {'deviceId': port.deviceId, 'isUplink': port.isUplink ? 1 : 0},
            where: 'id = ?', whereArgs: [row['id']]);
        await Audit.log(txn,
            networkId: port.networkId,
            action: 'port',
            entity: 'switch_port',
            entityId: asIntOr(row['id'], 0),
            summary: 'ربط المنفذ ${port.portNumber} في النقطة');
        return asIntOr(row['id'], 0);
      }
      int id;
      if (port.id == null) {
        id = await txn.insert('switch_ports', port.toMap());
      } else {
        id = port.id!;
        await txn.update('switch_ports', port.toMap(), where: 'id = ?', whereArgs: [id]);
      }
      await Audit.log(txn,
          networkId: port.networkId,
          action: 'port',
          entity: 'switch_port',
          entityId: id,
          summary: '${port.deviceId == null ? 'تحديد' : 'ربط'} المنفذ ${port.portNumber} في النقطة');
      return id;
    });
    AppEvents.notify();
    return id;
  }

  Future<void> deletePort(SwitchPort port) async {
    final id = port.id;
    if (id == null) return;
    final db = await _db;
    await db.transaction((txn) async {
      await txn.delete('switch_ports', where: 'id = ?', whereArgs: [id]);
      await Audit.log(txn,
          networkId: port.networkId, action: 'port_delete', entity: 'switch_port', entityId: id,
          summary: 'حذف منفذ ${port.portNumber} من النقطة');
    });
    AppEvents.notify();
  }
}
