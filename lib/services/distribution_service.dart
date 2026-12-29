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

/// A switch port together with the switch, point and linked
/// device/client names, for search results and the client file.
class PortRow {
  final SwitchPort port;
  final String switchName;
  final String pointName;
  final String deviceName;
  final String clientName;
  const PortRow(
    this.port,
    this.switchName,
    this.pointName,
    this.deviceName,
    this.clientName,
  );
}

/// A point asset together with its point name, for search results and the
/// purchase file.
class AssetRow {
  final PointAsset asset;
  final String pointName;
  const AssetRow(this.asset, this.pointName);
}

class PointRow {
  final Point point;
  final String areaName;
  final String areaParentName;
  final int deviceCount;
  final int assetCount;
  const PointRow(
    this.point,
    this.areaName,
    this.areaParentName,
    this.deviceCount,
    this.assetCount,
  );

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
    final rows = await db.rawQuery(
      '''
      SELECT a.*, pa.name AS parentName,
        (SELECT COUNT(*) FROM points p WHERE p.areaId = a.id AND p.deletedAt IS NULL) AS pointCount,
        (SELECT COUNT(*) FROM clients c WHERE c.areaId = a.id AND c.deletedAt IS NULL) AS clientCount
      FROM areas a LEFT JOIN areas pa ON pa.id = a.parentId
      WHERE a.networkId = ? AND a.deletedAt IS NULL
      ORDER BY a.areaType DESC, pa.name COLLATE NOCASE, a.name COLLATE NOCASE
    ''',
      [networkId],
    );
    return rows
        .map(
          (r) => AreaRow(
            Area.fromMap(r),
            (r['parentName'] ?? '').toString(),
            asIntOr(r['pointCount'], 0),
            asIntOr(r['clientCount'], 0),
          ),
        )
        .toList();
  }

  Future<List<Area>> areasOf(int networkId) async =>
      (await areas(networkId)).map((e) => e.area).toList();

  Future<Map<int, String>> areaNames(int networkId) async {
    final list = await areas(networkId);
    final byId = {for (final row in list) row.area.id!: row};
    return {
      for (final row in list)
        row.area.id!:
            row.area.parentId != 0 && byId.containsKey(row.area.parentId)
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
      if (area.parentId != 0) {
        final parents = await txn.query(
          'areas',
          columns: ['areaType'],
          where: 'id = ? AND networkId = ? AND deletedAt IS NULL',
          whereArgs: [area.parentId, area.networkId],
          limit: 1,
        );
        if (parents.isEmpty) {
          throw StateError(
            'المنطقة الرئيسية المحددة غير موجودة في هذه الشبكة.',
          );
        }
        if (AreaType.parse(parents.first['areaType']?.toString()) !=
            AreaType.main) {
          throw StateError('المنطقة الأب يجب أن تكون منطقة رئيسية.');
        }
      }
      if (area.id != null) {
        final existing = await txn.query(
          'areas',
          columns: ['networkId'],
          where: 'id = ? AND deletedAt IS NULL',
          whereArgs: [area.id],
          limit: 1,
        );
        if (existing.isEmpty ||
            asIntOr(existing.first['networkId'], 0) != area.networkId) {
          throw StateError('المنطقة غير موجودة في هذه الشبكة.');
        }
        if (area.areaType == AreaType.sub) {
          final children =
              Sqflite.firstIntValue(
                await txn.rawQuery(
                  'SELECT COUNT(*) FROM areas WHERE parentId = ? AND deletedAt IS NULL',
                  [area.id],
                ),
              ) ??
              0;
          if (children > 0) {
            throw StateError(
              'لا يمكن تحويل منطقة رئيسية بها مناطق فرعية إلى منطقة فرعية.',
            );
          }
        }
      }
      int id;
      if (area.id == null) {
        id = await txn.insert('areas', area.toMap());
      } else {
        id = area.id!;
        final updated = await txn.update(
          'areas',
          area.toMap(),
          where: 'id = ?',
          whereArgs: [id],
        );
        if (updated == 0) throw StateError('المنطقة غير موجودة.');
      }
      await Audit.log(
        txn,
        networkId: area.networkId,
        action: area.id == null ? 'create' : 'update',
        entity: 'area',
        entityId: id,
        summary:
            '${area.id == null ? 'إضافة' : 'تعديل'} المنطقة ${area.name.trim()}',
      );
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
      final subs =
          Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COUNT(*) FROM areas WHERE parentId = ? AND deletedAt IS NULL',
              [id],
            ),
          ) ??
          0;
      final points =
          Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COUNT(*) FROM points WHERE areaId = ? AND deletedAt IS NULL',
              [id],
            ),
          ) ??
          0;
      final clients =
          Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COUNT(*) FROM clients WHERE areaId = ? AND deletedAt IS NULL',
              [id],
            ),
          ) ??
          0;
      if (subs + points + clients > 0) {
        throw StateError(
          'المنطقة تحتوي على $subs منطقة فرعية و $points نقطة و $clients عميل. '
          'انقلها إلى منطقة أخرى قبل الحذف.',
        );
      }
      await txn.delete('areas', where: 'id = ?', whereArgs: [id]);
      await Audit.log(
        txn,
        networkId: area.networkId,
        action: 'delete',
        entity: 'area',
        entityId: id,
        summary: 'حذف المنطقة ${area.name}',
      );
    });
    AppEvents.notify();
  }

  // -- Points --------------------------------------------------------------

  Future<List<PointRow>> points(
    int networkId, {
    int? areaId,
    String search = '',
  }) async {
    final db = await _db;
    final where = <String>['p.networkId = ?', 'p.deletedAt IS NULL'];
    final args = <Object?>[networkId];
    if (areaId != null) {
      where.add('(p.areaId = ? OR a.parentId = ?)');
      args.addAll([areaId, areaId]);
    }
    final q = search.trim();
    if (q.isNotEmpty) {
      where.add(
        '(p.name LIKE ? OR p.location LIKE ? OR a.name LIKE ? '
        'OR p.pointNumber LIKE ? OR p.ownerName LIKE ? OR p.ownerPhone LIKE ?)',
      );
      args.addAll(List.filled(6, '%$q%'));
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
        .map(
          (r) => PointRow(
            Point.fromMap(r),
            (r['areaName'] ?? '').toString(),
            (r['areaParentName'] ?? '').toString(),
            asIntOr(r['deviceCount'], 0),
            asIntOr(r['assetCount'], 0),
          ),
        )
        .toList();
  }

  Future<Point?> getPoint(int id) async {
    final db = await _db;
    final rows = await db.query(
      'points',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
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
    final rows = await db.query(
      'points',
      columns: ['networkId'],
      where: 'id = ?',
      whereArgs: [id],
    );
    return asIntOr(rows.first['networkId'], 0);
  }

  /// Next free `CODE-NN` number for the network (e.g. `MKR-01`).
  static String nextPointNumber(String networkCode, Iterable<String> existing) {
    final prefix = networkCode.trim().isEmpty
        ? 'PT'
        : networkCode.trim().toUpperCase();
    var max = 0;
    final pattern = RegExp('^${RegExp.escape(prefix)}-(\\d+)\$');
    for (final value in existing) {
      final match = pattern.firstMatch(value.trim());
      if (match != null) {
        final n = int.parse(match.group(1)!);
        if (n > max) max = n;
      }
    }
    return '$prefix-${(max + 1).toString().padLeft(2, '0')}';
  }

  /// Validates the merged site fields before a point is written.
  static void validatePointFields(Point point) {
    final lat = point.latitude.trim();
    final lon = point.longitude.trim();
    if (lat.isNotEmpty || lon.isNotEmpty) {
      final la = double.tryParse(lat);
      final lo = double.tryParse(lon);
      if (la == null ||
          lo == null ||
          la < -90 ||
          la > 90 ||
          lo < -180 ||
          lo > 180) {
        throw ArgumentError('إحداثيات GPS غير صحيحة.');
      }
    }
    if (point.netSourceType.trim() == previousAreaType &&
        point.netSourceAreaId == null) {
      throw ArgumentError('اختر منطقة التغذية السابقة لمصدر الإنترنت.');
    }
    if (point.netSourcePointId != null && point.netSourcePointId == point.id) {
      throw ArgumentError('لا يمكن جعل النقطة مصدرًا لنفسها.');
    }
    if (point.powerSourcePointId != null &&
        point.powerSourcePointId == point.id) {
      throw ArgumentError('لا يمكن جعل النقطة مصدرًا لنفسها.');
    }
    if (point.powerSourceType.trim() == previousAreaType &&
        point.powerSourceAreaId == null &&
        point.powerSourcePointId == null) {
      throw ArgumentError(
        'اختر نقطة التغذية السابقة أو منطقتها لمصدر الكهرباء.',
      );
    }
  }

  Future<int> savePoint(Point point) async {
    if (point.name.trim().isEmpty) throw ArgumentError('اسم النقطة مطلوب.');
    validatePointFields(point);
    final db = await _db;
    final id = await db.transaction((txn) async {
      // Referenced areas/points must belong to the same network.
      Future<void> ensureInNetwork(
        String table,
        int? refId,
        String what,
      ) async {
        if (refId == null) return;
        final rows = await txn.query(
          table,
          columns: ['id'],
          where: 'id = ? AND networkId = ? AND deletedAt IS NULL',
          whereArgs: [refId, point.networkId],
          limit: 1,
        );
        if (rows.isEmpty) {
          throw StateError('$what المحدد غير موجود في هذه الشبكة.');
        }
      }

      await ensureInNetwork('areas', point.areaId, 'المنطقة');
      await ensureInNetwork(
        'areas',
        point.powerSourceAreaId,
        'منطقة مصدر الكهرباء',
      );
      await ensureInNetwork(
        'areas',
        point.netSourceAreaId,
        'منطقة مصدر الإنترنت',
      );
      await ensureInNetwork(
        'points',
        point.netSourcePointId,
        'نقطة مصدر الإنترنت',
      );
      await ensureInNetwork(
        'points',
        point.powerSourcePointId,
        'نقطة مصدر الكهرباء',
      );
      int id;
      if (point.id == null) {
        var effective = point;
        if (effective.pointNumber.trim().isEmpty) {
          final netRows = await txn.query(
            'networks',
            columns: ['code'],
            where: 'id = ?',
            whereArgs: [point.networkId],
            limit: 1,
          );
          final code = netRows.isEmpty ? '' : '${netRows.first['code'] ?? ''}';
          final existing = await txn.query(
            'points',
            columns: ['pointNumber'],
            where: 'networkId = ? AND deletedAt IS NULL',
            whereArgs: [point.networkId],
          );
          effective = Point.fromMap({
            ...point.toMap(),
            'pointNumber': nextPointNumber(
              code,
              existing.map((r) => '${r['pointNumber'] ?? ''}'),
            ),
          });
        }
        id = await txn.insert('points', effective.toMap());
      } else {
        id = point.id!;
        final existing = await txn.query(
          'points',
          columns: ['networkId'],
          where: 'id = ? AND deletedAt IS NULL',
          whereArgs: [id],
          limit: 1,
        );
        if (existing.isEmpty ||
            asIntOr(existing.first['networkId'], 0) != point.networkId) {
          throw StateError('النقطة غير موجودة في هذه الشبكة.');
        }
        final updated = await txn.update(
          'points',
          point.toMap(),
          where: 'id = ?',
          whereArgs: [id],
        );
        if (updated == 0) throw StateError('النقطة غير موجودة.');
      }
      await Audit.log(
        txn,
        networkId: point.networkId,
        action: point.id == null ? 'create' : 'update',
        entity: 'point',
        entityId: id,
        summary:
            '${point.id == null ? 'إضافة' : 'تعديل'} النقطة ${point.name.trim()}',
      );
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
      final devices =
          Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COUNT(*) FROM devices WHERE pointId = ? AND deletedAt IS NULL',
              [id],
            ),
          ) ??
          0;
      if (devices > 0) {
        throw StateError(
          'النقطة عليها $devices جهاز. انقل الأجهزة أو احذفها أولًا.',
        );
      }
      final rows = await txn.query(
        'point_assets',
        columns: ['id'],
        where: 'pointId = ?',
        whereArgs: [id],
      );
      for (final asset in rows) {
        await _deleteAssetInTransaction(txn, asIntOr(asset['id'], 0));
      }
      await txn.delete('points', where: 'id = ?', whereArgs: [id]);
      await Audit.log(
        txn,
        networkId: point.networkId,
        action: 'delete',
        entity: 'point',
        entityId: id,
        summary: 'حذف النقطة ${point.name}',
      );
    });
    AppEvents.notify();
  }

  // -- Point assets linked to stock ---------------------------------------

  Future<List<PointAsset>> assets(int pointId) async {
    final db = await _db;
    final rows = await db.query(
      'point_assets',
      where: 'pointId = ? AND deletedAt IS NULL',
      whereArgs: [pointId],
      orderBy: 'assetType, name',
    );
    return rows.map(PointAsset.fromMap).toList();
  }

  /// Adds or updates an installed asset. Stock-linked assets create an issue
  /// movement for the added quantity and an adjustment for quantity edits.
  Future<int> saveAsset(PointAsset asset, {bool keepSwitchPorts = true}) async {
    if (asset.name.trim().isEmpty) {
      throw ArgumentError('اسم الجهاز/القطعة مطلوب.');
    }
    if (asset.quantity < 0) {
      throw ArgumentError('الكمية لا يمكن أن تكون سالبة.');
    }
    final db = await _db;
    // The point and the linked purchase must live in the asset's own network;
    // otherwise the issue movement would be booked against the wrong network
    // and the stock ledger would disagree with the point's reports.
    final pointRows = await db.query(
      'points',
      columns: ['networkId'],
      where: 'id = ? AND deletedAt IS NULL',
      whereArgs: [asset.pointId],
      limit: 1,
    );
    if (pointRows.isEmpty ||
        asIntOr(pointRows.first['networkId'], 0) != asset.networkId) {
      throw StateError('النقطة غير موجودة في هذه الشبكة.');
    }
    final inventory = InventoryService.instance;
    Purchase? purchase;
    if (asset.purchaseId != null) {
      purchase = await inventory.getPurchase(asset.purchaseId!);
      if (purchase == null) {
        throw ArgumentError('الصنف المرتبط غير موجود في المشتريات.');
      }
      if (purchase.networkId != asset.networkId) {
        throw StateError('الصنف المرتبط لا ينتمي إلى شبكة هذه النقطة.');
      }
      asset = PointAsset.fromMap({
        ...asset.toMap(),
        'id': asset.id,
        'uuid': asset.uuid,
        'isManual': false,
      });
    }
    final id = await db.transaction((txn) async {
      int id;
      if (asset.id == null) {
        id = await txn.insert('point_assets', asset.toMap());
        if (purchase != null && asset.quantity > 0) {
          await inventory.recordInTransaction(
            txn,
            purchase: purchase,
            type: MovementType.issue,
            quantity: asset.quantity,
            pointId: asset.pointId,
            note: 'تركيب ${asset.name.trim()} في النقطة',
          );
        }
      } else {
        id = asset.id!;
        final rows = await txn.query(
          'point_assets',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isEmpty) throw StateError('الجهاز/القطعة غير موجودة.');
        final old = PointAsset.fromMap(rows.first);
        await txn.update(
          'point_assets',
          asset.toMap(),
          where: 'id = ?',
          whereArgs: [id],
        );
        if (old.purchaseId != asset.purchaseId) {
          final oldPurchase = old.purchaseId == null
              ? null
              : await inventory.getPurchase(old.purchaseId!);
          if (oldPurchase != null && old.quantity > 0) {
            await inventory.recordInTransaction(
              txn,
              purchase: oldPurchase,
              type: MovementType.return_,
              quantity: old.quantity,
              pointId: old.pointId,
              note: 'إلغاء ربط ${old.name} بالمخزون',
            );
          }
          if (purchase != null && asset.quantity > 0) {
            await inventory.recordInTransaction(
              txn,
              purchase: purchase,
              type: MovementType.issue,
              quantity: asset.quantity,
              pointId: asset.pointId,
              note: 'ربط ${asset.name.trim()} بالمخزون',
            );
          }
        } else if (purchase != null) {
          final delta = asset.quantity - old.quantity;
          if (delta.abs() > 0.0001) {
            // The asset was already issued to the point, so the change is
            // expressed as issue/return at that point; the warehouse balance
            // follows the same movement and stays reconciled.
            await inventory.recordInTransaction(
              txn,
              purchase: purchase,
              type: delta > 0 ? MovementType.issue : MovementType.return_,
              quantity: delta.abs(),
              pointId: asset.pointId,
              note: delta < 0
                  ? 'خفض كمية ${asset.name.trim()} في النقطة'
                  : 'زيادة كمية ${asset.name.trim()} في النقطة',
            );
          }
        }
      }
      await Audit.log(
        txn,
        networkId: asset.networkId,
        action: asset.id == null ? 'create' : 'update',
        entity: 'point_asset',
        entityId: id,
        summary:
            '${asset.id == null ? 'تركيب' : 'تعديل'} ${asset.name.trim()} في النقطة',
      );
      return id;
    });
    AppEvents.notify();
    return id;
  }

  Future<void> _deleteAssetInTransaction(
    DatabaseExecutor txn,
    int assetId,
  ) async {
    final rows = await txn.query(
      'point_assets',
      where: 'id = ?',
      whereArgs: [assetId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final asset = PointAsset.fromMap(rows.first);
    // A ready unit deployed through this asset must be uninstalled through
    // its own flow; deleting the asset would leave its ready record stuck in
    // the "installed" state with no asset behind it.
    final deployed =
        Sqflite.firstIntValue(
          await txn.rawQuery(
            "SELECT COUNT(*) FROM ready_devices WHERE assetId = ? AND status = 'installed' AND deletedAt IS NULL",
            [assetId],
          ),
        ) ??
        0;
    if (deployed > 0) {
      throw StateError(
        'هذا الأصل مرتبط بجهاز جاهز مثبت. أعد الجهاز من شاشة المخزون الجاهز أولًا.',
      );
    }
    if (asset.purchaseId != null && asset.quantity > 0) {
      final purchase = await InventoryService.instance.getPurchase(
        asset.purchaseId!,
      );
      if (purchase != null) {
        await InventoryService.instance.recordInTransaction(
          txn,
          purchase: purchase,
          type: MovementType.return_,
          quantity: asset.quantity,
          pointId: asset.pointId,
          note: 'سحب ${asset.name} من النقطة وإرجاعه للمخزون',
        );
      }
    }
    await txn.delete(
      'switch_ports',
      where: 'switchAssetId = ?',
      whereArgs: [assetId],
    );
    await txn.delete('point_assets', where: 'id = ?', whereArgs: [assetId]);
  }

  Future<void> deleteAsset(PointAsset asset) async {
    final id = asset.id;
    if (id == null) return;
    final db = await _db;
    await db.transaction((txn) async {
      await _deleteAssetInTransaction(txn, id);
      await Audit.log(
        txn,
        networkId: asset.networkId,
        action: 'delete',
        entity: 'point_asset',
        entityId: id,
        summary: 'حذف ${asset.name} من النقطة',
      );
    });
    AppEvents.notify();
  }

  // -- Switch ports --------------------------------------------------------

  Future<List<SwitchPort>> ports(int pointId) async {
    final db = await _db;
    final rows = await db.query(
      'switch_ports',
      where: 'pointId = ?',
      whereArgs: [pointId],
      orderBy: 'switchAssetId, portNumber',
    );
    return rows.map(SwitchPort.fromMap).toList();
  }

  /// Reserves a port. The UNIQUE(switchAssetId, portNumber) index guarantees
  /// that two devices can never share one port, even after a restore.
  Future<int> assignPort(SwitchPort port) async {
    if (port.portNumber <= 0) throw ArgumentError('رقم المنفذ مطلوب.');
    if (port.isUplink &&
        (port.deviceId != null ||
            port.clientId != null ||
            port.customerName.trim().isNotEmpty)) {
      throw StateError('منفذ التغذية (Uplink) لا يُربط بجهاز أو عميل.');
    }
    final db = await _db;
    final id = await db.transaction((txn) async {
      // The switch asset must belong to this point and network: a port booked
      // against another point's switch corrupts both points' port maps.
      final assetRows = await txn.query(
        'point_assets',
        columns: ['networkId', 'pointId', 'assetType'],
        where: 'id = ? AND deletedAt IS NULL',
        whereArgs: [port.switchAssetId],
        limit: 1,
      );
      if (assetRows.isEmpty) {
        throw StateError('السويتش غير موجود.');
      }
      final asset = assetRows.first;
      if (asIntOr(asset['pointId'], 0) != port.pointId ||
          asIntOr(asset['networkId'], 0) != port.networkId) {
        throw StateError('السويتش لا ينتمي إلى نقطة هذا المنفذ.');
      }
      if (asset['assetType'] != 'switch') {
        throw StateError('الأصل المحدد ليس سويتشًا.');
      }
      // Linked device/client must belong to the point's network and area
      // scope: the point itself, or an area at/above the point's area. A
      // missing area on either side is unconstrained (legacy rows may have
      // no area assigned yet); the scope only bites when both are set.
      if (port.deviceId != null || port.clientId != null) {
        final pointRows = await txn.query(
          'points',
          columns: ['networkId', 'areaId'],
          where: 'id = ? AND deletedAt IS NULL',
          whereArgs: [port.pointId],
          limit: 1,
        );
        if (pointRows.isEmpty) throw StateError('النقطة غير موجودة.');
        final networkId = asIntOr(pointRows.first['networkId'], 0);
        final pointAreaId = asInt(pointRows.first['areaId']);
        final allowedAreas = <int?>{pointAreaId};
        if (pointAreaId != null) {
          final areaRows = await txn.query(
            'areas',
            columns: ['parentId'],
            where: 'id = ?',
            whereArgs: [pointAreaId],
            limit: 1,
          );
          if (areaRows.isNotEmpty) {
            final parent = asInt(areaRows.first['parentId']);
            if (parent != null && parent != 0) allowedAreas.add(parent);
          }
        }
        bool inScope(int? areaId) =>
            areaId == null ||
            pointAreaId == null ||
            allowedAreas.contains(areaId);
        if (port.deviceId != null) {
          final rows = await txn.query(
            'devices',
            columns: ['networkId', 'pointId', 'clientId'],
            where: 'id = ? AND deletedAt IS NULL',
            whereArgs: [port.deviceId],
            limit: 1,
          );
          if (rows.isEmpty) throw StateError('الجهاز المرتبط غير موجود.');
          final dev = rows.first;
          if (asIntOr(dev['networkId'], 0) != networkId) {
            throw StateError('الجهاز المرتبط لا ينتمي إلى شبكة هذه النقطة.');
          }
          final devClientId = asInt(dev['clientId']);
          final devPointId = asInt(dev['pointId']);
          bool ok = devPointId == port.pointId;
          if (!ok && devClientId != null) {
            final cRows = await txn.query(
              'clients',
              columns: ['areaId'],
              where: 'id = ? AND deletedAt IS NULL',
              whereArgs: [devClientId],
              limit: 1,
            );
            ok = cRows.isNotEmpty && inScope(asInt(cRows.first['areaId']));
          }
          // A device with no point and no client has no area to compare, so
          // it cannot be out of scope.
          if (!ok && (devPointId != null || devClientId != null)) {
            throw StateError('الجهاز المرتبط خارج نطاق منطقة هذه النقطة.');
          }
          // When both a device and a client are named, the client must be
          // the device's owner; a device with no owner can only be linked
          // without a client (assign the client to the device first).
          if (port.clientId != null && devClientId != port.clientId) {
            throw StateError(
              'العميل المحدد لا يطابق عميل الجهاز المرتبط بهذا المنفذ.',
            );
          }
        }
        if (port.clientId != null) {
          final rows = await txn.query(
            'clients',
            columns: ['networkId', 'areaId'],
            where: 'id = ? AND deletedAt IS NULL',
            whereArgs: [port.clientId],
            limit: 1,
          );
          if (rows.isEmpty) throw StateError('العميل المرتبط غير موجود.');
          if (asIntOr(rows.first['networkId'], 0) != networkId) {
            throw StateError('العميل المرتبط لا ينتمي إلى شبكة هذه النقطة.');
          }
          if (!inScope(asInt(rows.first['areaId']))) {
            throw StateError('العميل المرتبط خارج نطاق منطقة هذه النقطة.');
          }
        }
      }
      if (port.deviceId != null) {
        final existing = await txn.query(
          'switch_ports',
          where: 'deviceId = ? AND id <> ?',
          whereArgs: [port.deviceId, port.id ?? -1],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          throw StateError(
            'هذا الجهاز مرتبط بمنفذ آخر. حرر المنفذ السابق أولًا.',
          );
        }
      }
      // Linking a port to a device/client in this point also records the
      // point on that device when it has none yet, so the home/broadcast
      // lists and the point file agree without a second manual step. An
      // existing explicit point is never overwritten here.
      Future<void> syncDevicePoint(int? deviceId, int? clientId) async {
        if (deviceId != null) {
          await txn.rawUpdate(
            'UPDATE devices SET pointId = ?, updatedAt = ? '
            'WHERE id = ? AND pointId IS NULL AND deletedAt IS NULL',
            [port.pointId, nowIso(), deviceId],
          );
        } else if (clientId != null) {
          await txn.rawUpdate(
            'UPDATE devices SET pointId = ?, updatedAt = ? '
            'WHERE clientId = ? AND pointId IS NULL AND deletedAt IS NULL',
            [port.pointId, nowIso(), clientId],
          );
        }
      }

      // The switch+port pair is unique: re-assigning an existing port updates
      // that row instead of inserting a duplicate.
      final samePort = await txn.query(
        'switch_ports',
        where: 'switchAssetId = ? AND portNumber = ? AND id <> ?',
        whereArgs: [port.switchAssetId, port.portNumber, port.id ?? -1],
        limit: 1,
      );
      if (samePort.isNotEmpty) {
        final row = samePort.first;
        final occupant = asIntOr(row['deviceId'], 0);
        if (port.deviceId == null) {
          throw StateError(
            'المنفذ ${port.portNumber} محجوز بالفعل على هذا السويتش.',
          );
        }
        if (occupant != 0 && occupant != port.deviceId) {
          throw StateError(
            'المنفذ ${port.portNumber} مرتبط بجهاز آخر. حرره أولًا.',
          );
        }
        await txn.update(
          'switch_ports',
          {
            'deviceId': port.deviceId,
            'clientId': port.clientId,
            'isUplink': port.isUplink ? 1 : 0,
            'customerName': port.customerName.trim(),
            'modemReference': port.modemReference.trim(),
            'notes': port.notes.trim(),
            'updatedAt': nowIso(),
          },
          where: 'id = ?',
          whereArgs: [row['id']],
        );
        await syncDevicePoint(port.deviceId, port.clientId);
        await Audit.log(
          txn,
          networkId: port.networkId,
          action: 'port',
          entity: 'switch_port',
          entityId: asIntOr(row['id'], 0),
          summary: 'ربط المنفذ ${port.portNumber} في النقطة',
        );
        return asIntOr(row['id'], 0);
      }
      int id;
      if (port.id == null) {
        id = await txn.insert('switch_ports', port.toMap());
      } else {
        id = port.id!;
        await txn.update(
          'switch_ports',
          port.toMap(),
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      await syncDevicePoint(port.deviceId, port.clientId);
      await Audit.log(
        txn,
        networkId: port.networkId,
        action: 'port',
        entity: 'switch_port',
        entityId: id,
        summary:
            '${port.deviceId == null ? 'تحديد' : 'ربط'} المنفذ ${port.portNumber} في النقطة',
      );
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
      await Audit.log(
        txn,
        networkId: port.networkId,
        action: 'port_delete',
        entity: 'switch_port',
        entityId: id,
        summary: 'حذف منفذ ${port.portNumber} من النقطة',
      );
    });
    AppEvents.notify();
  }

  // -- Switch <-> broadcast links ------------------------------------------

  Future<List<SwitchBroadcastLink>> broadcastLinks(int pointId) async {
    final db = await _db;
    final rows = await db.query(
      'switch_broadcast_links',
      where: 'pointId = ? AND deletedAt IS NULL',
      whereArgs: [pointId],
      orderBy: 'switchAssetId',
    );
    return rows.map(SwitchBroadcastLink.fromMap).toList();
  }

  /// All switch assets of a network (with their point), used to link a
  /// broadcast device to the switch feeding it from the point screen.
  Future<List<PointAsset>> switchesOfNetwork(int networkId) async {
    final db = await _db;
    final rows = await db.query(
      'point_assets',
      where: "networkId = ? AND assetType = 'switch' AND deletedAt IS NULL",
      whereArgs: [networkId],
      orderBy: 'pointId, name',
    );
    return rows.map(PointAsset.fromMap).toList();
  }

  /// Links a broadcast device to a switch asset at the same point. The
  /// (switch, device) pair is unique, so re-linking updates the row.
  Future<int> saveBroadcastLink(SwitchBroadcastLink link) async {
    final db = await _db;
    final id = await db.transaction((txn) async {
      final deviceRows = await txn.query(
        'devices',
        columns: ['id', 'kind', 'pointId'],
        where: 'id = ? AND networkId = ? AND deletedAt IS NULL',
        whereArgs: [link.deviceId, link.networkId],
        limit: 1,
      );
      if (deviceRows.isEmpty) throw StateError('جهاز البث غير موجود.');
      if (deviceRows.first['kind'] != 'broadcast') {
        throw StateError('يمكن ربط أجهزة البث فقط بالسويتش.');
      }
      if (deviceRows.first['pointId'] != null &&
          deviceRows.first['pointId'] != link.pointId) {
        throw StateError('جهاز البث مثبت في نقطة أخرى.');
      }
      final assetRows = await txn.query(
        'point_assets',
        columns: ['id', 'assetType', 'pointId'],
        where: 'id = ? AND deletedAt IS NULL',
        whereArgs: [link.switchAssetId],
        limit: 1,
      );
      if (assetRows.isEmpty) {
        throw StateError('السويتش غير موجود في هذه النقطة.');
      }
      if (assetRows.first['assetType'] != 'switch') {
        throw StateError('الأصل المحدد ليس سويتشًا.');
      }
      if (assetRows.first['pointId'] != link.pointId) {
        throw StateError('السويتش لا ينتمي إلى هذه النقطة.');
      }
      final existing = await txn.query(
        'switch_broadcast_links',
        where: 'switchAssetId = ? AND deviceId = ?',
        whereArgs: [link.switchAssetId, link.deviceId],
        limit: 1,
      );
      int id;
      if (existing.isNotEmpty) {
        id = asIntOr(existing.first['id'], 0);
        await txn.update(
          'switch_broadcast_links',
          link.toMap(),
          where: 'id = ?',
          whereArgs: [id],
        );
      } else {
        id = await txn.insert('switch_broadcast_links', link.toMap());
      }
      await Audit.log(
        txn,
        networkId: link.networkId,
        action: 'link',
        entity: 'switch_broadcast_link',
        entityId: id,
        summary: 'ربط جهاز بث بسويتش في النقطة',
      );
      return id;
    });
    AppEvents.notify();
    return id;
  }

  /// Ports linked to one client (shown in the client file).
  Future<List<PortRow>> portsForClient(int clientId) async {
    final db = await _db;
    final rows = await db.rawQuery(
      '''
      SELECT sp.*, a.name AS switchName, p.name AS pointName,
             COALESCE(d.name, d.model, d.ipAddress, '') AS deviceName,
             COALESCE(c.fullName, '') AS clientName
      FROM switch_ports sp
      JOIN point_assets a ON a.id = sp.switchAssetId
      JOIN points p ON p.id = sp.pointId
      LEFT JOIN devices d ON d.id = sp.deviceId AND d.deletedAt IS NULL
      LEFT JOIN clients c ON c.id = sp.clientId AND c.deletedAt IS NULL
      WHERE sp.clientId = ?
      ORDER BY p.name COLLATE NOCASE, a.name COLLATE NOCASE, sp.portNumber
    ''',
      [clientId],
    );
    return rows.map((r) => _portRow(r)).toList();
  }

  PortRow _portRow(Map<String, Object?> r) => PortRow(
    SwitchPort.fromMap(r),
    (r['switchName'] ?? '').toString(),
    (r['pointName'] ?? '').toString(),
    (r['deviceName'] ?? '').toString(),
    (r['clientName'] ?? '').toString(),
  );

  /// Global search over switch ports by linked device/client data.
  Future<List<PortRow>> searchPorts(int networkId, String query) async {
    final q = '%${query.trim()}%';
    if (q == '%%') return const [];
    final db = await _db;
    final rows = await db.rawQuery(
      '''
      SELECT sp.*, a.name AS switchName, p.name AS pointName,
             COALESCE(d.name, d.model, d.ipAddress, '') AS deviceName,
             COALESCE(c.fullName, sp.customerName, '') AS clientName
      FROM switch_ports sp
      JOIN point_assets a ON a.id = sp.switchAssetId AND a.deletedAt IS NULL
      JOIN points p ON p.id = sp.pointId AND p.deletedAt IS NULL
      LEFT JOIN devices d ON d.id = sp.deviceId AND d.deletedAt IS NULL
      LEFT JOIN clients c ON c.id = sp.clientId AND c.deletedAt IS NULL
      WHERE sp.networkId = ?
        AND (d.ipAddress LIKE ? OR d.macAddress LIKE ? OR d.vlanId LIKE ?
             OR d.name LIKE ? OR d.model LIKE ? OR c.fullName LIKE ?
             OR c.phone LIKE ? OR sp.customerName LIKE ?
             OR sp.modemReference LIKE ? OR CAST(sp.portNumber AS TEXT) = ?)
      ORDER BY p.name COLLATE NOCASE, a.name COLLATE NOCASE, sp.portNumber
      LIMIT 60
    ''',
      [networkId, q, q, q, q, q, q, q, q, q, query.trim()],
    );
    return rows.map((r) => _portRow(r)).toList();
  }

  /// Global search over point assets (switches, routers, modems...).
  Future<List<AssetRow>> searchAssets(int networkId, String query) async {
    final q = '%${query.trim()}%';
    if (q == '%%') return const [];
    final db = await _db;
    final rows = await db.rawQuery(
      '''
      SELECT a.*, p.name AS pointName
      FROM point_assets a JOIN points p ON p.id = a.pointId AND p.deletedAt IS NULL
      WHERE a.networkId = ? AND a.deletedAt IS NULL
        AND (a.name LIKE ? OR a.model LIKE ? OR p.name LIKE ? OR p.location LIKE ?)
      ORDER BY p.name COLLATE NOCASE, a.name COLLATE NOCASE
      LIMIT 60
    ''',
      [networkId, q, q, q, q],
    );
    return rows
        .map(
          (r) => AssetRow(
            PointAsset.fromMap(r),
            (r['pointName'] ?? '').toString(),
          ),
        )
        .toList();
  }

  /// Assets bought from one purchase (shown in the purchase file).
  Future<List<AssetRow>> assetsByPurchase(int purchaseId) async {
    final db = await _db;
    final rows = await db.rawQuery(
      '''
      SELECT a.*, p.name AS pointName
      FROM point_assets a JOIN points p ON p.id = a.pointId AND p.deletedAt IS NULL
      WHERE a.purchaseId = ? AND a.deletedAt IS NULL
      ORDER BY p.name COLLATE NOCASE, a.name COLLATE NOCASE
    ''',
      [purchaseId],
    );
    return rows
        .map(
          (r) => AssetRow(
            PointAsset.fromMap(r),
            (r['pointName'] ?? '').toString(),
          ),
        )
        .toList();
  }

  Future<void> deleteBroadcastLink(SwitchBroadcastLink link) async {
    final id = link.id;
    if (id == null) return;
    final db = await _db;
    await db.transaction((txn) async {
      await txn.delete(
        'switch_broadcast_links',
        where: 'id = ?',
        whereArgs: [id],
      );
      await Audit.log(
        txn,
        networkId: link.networkId,
        action: 'unlink',
        entity: 'switch_broadcast_link',
        entityId: id,
        summary: 'فك ربط جهاز بث عن سويتش',
      );
    });
    AppEvents.notify();
  }
}
