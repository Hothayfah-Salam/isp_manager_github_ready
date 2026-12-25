import 'package:sqflite/sqflite.dart';

import '../core/audit.dart';
import '../core/db.dart';
import '../models/entities.dart';
import '../utils/app_utils.dart' as u;
import '../utils/validators.dart' as v;
import 'inventory_service.dart';

/// A ready unit together with the item it was taken from.
class ReadyDeviceRow {
  final ReadyDevice ready;
  final String itemName;
  final String category;
  const ReadyDeviceRow(this.ready, this.itemName, this.category);
}

/// Configured units kept ready in stock (merged from the reference build,
/// adapted to the ledger). A ready row only *reserves* one unit of its
/// purchase: availability is `ledger balance − ready (not yet installed)
/// units`. Deploying a unit creates the point asset and issues one unit
/// through the ledger inside the same transaction, plus a device record,
/// so stock, points and devices always reconcile.
class ReadyDeviceService {
  ReadyDeviceService._();
  static final instance = ReadyDeviceService._();

  Future<Database> get _db => MakariDb.instance.database;

  Future<int> _readyCount(DatabaseExecutor txn, int purchaseId) async {
    final rows = await txn.rawQuery(
      "SELECT COUNT(*) FROM ready_devices WHERE purchaseId = ? AND status = 'ready' AND deletedAt IS NULL",
      [purchaseId],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  /// Units of [purchaseId] that can still be prepared as ready devices.
  Future<double> availableForReady(int purchaseId) async {
    final item = await InventoryService.instance.stockItem(purchaseId);
    if (item == null) return 0;
    final db = await _db;
    final ready = await _readyCount(db, purchaseId);
    return item.balance - ready;
  }

  Future<List<ReadyDeviceRow>> list(
    int networkId, {
    bool readyOnly = false,
    String search = '',
  }) async {
    final db = await _db;
    final where = <String>['r.networkId = ?', 'r.deletedAt IS NULL'];
    final args = <Object?>[networkId];
    if (readyOnly) where.add("r.status = 'ready'");
    final q = search.trim();
    if (q.isNotEmpty) {
      where.add(
        '(r.ipAddress LIKE ? OR r.macAddress LIKE ? OR r.location LIKE ? '
        'OR p.itemName LIKE ? OR p.category LIKE ? OR r.notes LIKE ?)',
      );
      args.addAll(List.filled(6, '%$q%'));
    }
    final rows = await db.rawQuery('''
      SELECT r.*, p.itemName AS itemName, p.category AS category
      FROM ready_devices r JOIN purchases p ON p.id = r.purchaseId
      WHERE ${where.join(' AND ')}
      ORDER BY r.status, r.id DESC
    ''', args);
    return rows
        .map(
          (r) => ReadyDeviceRow(
            ReadyDevice.fromMap(r),
            (r['itemName'] ?? '').toString(),
            (r['category'] ?? '').toString(),
          ),
        )
        .toList();
  }

  Future<ReadyDevice?> get(int id) async {
    final db = await _db;
    final rows = await db.query(
      'ready_devices',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : ReadyDevice.fromMap(rows.first);
  }

  /// Reserves one unit of the purchase as a configured, ready device.
  /// Purchase categories ready devices are prepared from. «أجهزة بث» is the
  /// pre-v2 category name kept so older purchases stay usable here.
  static const String broadcastCategory = 'أجهزة البث';
  static const Set<String> broadcastCategories = {
    broadcastCategory,
    'أجهزة بث',
  };

  static bool isBroadcastCategory(String category) =>
      broadcastCategories.contains(category.trim());

  /// Validates the optional technical fields of a ready device: IP/MAC must
  /// be well-formed when given, VLAN is free text on this screen.
  static (String, String) _normalizeTechnical(ReadyDevice ready) {
    final ip = v.normalizeIp(ready.ipAddress);
    if (ip == null) throw ArgumentError(v.validateIp(ready.ipAddress)!);
    final mac = v.normalizeMac(ready.macAddress);
    if (mac == null) throw ArgumentError(v.validateMac(ready.macAddress)!);
    return (ip, mac);
  }

  Future<int> create(ReadyDevice ready) async {
    final purchase = await InventoryService.instance.getPurchase(
      ready.purchaseId,
    );
    if (purchase == null) {
      throw StateError('الصنف المرتبط غير موجود في المشتريات.');
    }
    if (!isBroadcastCategory(purchase.category)) {
      throw StateError(
        'الأجهزة المبرمجة الجاهزة تُجهَّز من بنود شراء «أجهزة البث» فقط.',
      );
    }
    final (ip, mac) = _normalizeTechnical(ready);
    final db = await _db;
    final id = await db.transaction((txn) async {
      final balanceRows = await txn.rawQuery(
        'SELECT COALESCE(SUM(quantity),0) AS b FROM stock_movements WHERE purchaseId = ?',
        [ready.purchaseId],
      );
      final balance = asDouble(balanceRows.first['b']);
      final reserved = await _readyCount(txn, ready.purchaseId);
      if (balance - reserved < 1 - 0.0001) {
        throw StateError(
          'الرصيد المتاح من «${purchase.itemName}» لا يكفي لتجهيز جهاز آخر. '
          'المتاح فعليًا: ${balance - reserved}.',
        );
      }
      final map = ReadyDevice.fromMap({
        ...ready.toMap(),
        'uuid': ready.uuid.isEmpty ? newUuid() : ready.uuid,
        'networkId': purchase.networkId,
        'ipAddress': ip,
        'macAddress': mac,
        'status': 'ready',
        'pointId': null,
        'assetId': null,
        'deviceId': null,
      }).toMap();
      final id = await txn.insert('ready_devices', map);
      await Audit.log(
        txn,
        networkId: purchase.networkId,
        action: 'create',
        entity: 'ready_device',
        entityId: id,
        summary:
            'تجهيز جهاز جاهز من ${purchase.itemName}'
            '${ip.isEmpty ? '' : ' ($ip)'}',
      );
      return id;
    });
    AppEvents.notify();
    return id;
  }

  /// Edits the configuration of a ready (not yet installed) unit.
  Future<void> update(ReadyDevice ready) async {
    final id = ready.id;
    if (id == null) throw ArgumentError('الجهاز الجاهز غير محفوظ.');
    final (ip, mac) = _normalizeTechnical(ready);
    final db = await _db;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'ready_devices',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('الجهاز الجاهز غير موجود.');
      final current = ReadyDevice.fromMap(rows.first);
      if (current.status != ReadyStatus.ready) {
        throw StateError('لا يمكن تعديل جهاز جاهز سبق تركيبه.');
      }
      await txn.update(
        'ready_devices',
        {
          'ipAddress': ip,
          'macAddress': mac,
          'vlanId': ready.vlanId.trim(),
          'broadcastType': ready.broadcastType.db,
          'broadcastTypeLabel': ready.broadcastTypeLabel.trim(),
          'location': ready.location.trim(),
          'notes': ready.notes.trim(),
          'updatedAt': nowIso(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      await Audit.log(
        txn,
        networkId: current.networkId,
        action: 'update',
        entity: 'ready_device',
        entityId: id,
        summary: 'تعديل جهاز جاهز',
      );
    });
    AppEvents.notify();
  }

  /// Installs a ready unit at a point: creates the stock-linked point asset
  /// (issuing one unit through the ledger) and a device record, then marks
  /// the ready row as installed. All steps run in one transaction.
  Future<int> deploy({
    required int readyId,
    required int pointId,
    int? clientId,
    DeviceKind kind = DeviceKind.broadcast,
    String deviceName = '',
  }) async {
    final db = await _db;
    late int deviceId;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'ready_devices',
        where: 'id = ? AND deletedAt IS NULL',
        whereArgs: [readyId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('الجهاز الجاهز غير موجود.');
      final ready = ReadyDevice.fromMap(rows.first);
      if (ready.status != ReadyStatus.ready) {
        throw StateError('هذا الجهاز الجاهز مركّب بالفعل.');
      }
      final purchaseRows = await txn.query(
        'purchases',
        where: 'id = ? AND deletedAt IS NULL',
        whereArgs: [ready.purchaseId],
        limit: 1,
      );
      if (purchaseRows.isEmpty) throw StateError('الصنف المرتبط غير موجود.');
      final purchase = Purchase.fromMap(purchaseRows.first);

      final pointRows = await txn.query(
        'points',
        where: 'id = ? AND deletedAt IS NULL',
        whereArgs: [pointId],
        limit: 1,
      );
      if (pointRows.isEmpty) throw StateError('النقطة غير موجودة.');
      if (asIntOr(pointRows.first['networkId'], 0) != ready.networkId) {
        throw StateError('النقطة لا تنتمي إلى شبكة هذا الجهاز.');
      }

      // Point asset linked to the purchase, inserted inline so the whole
      // deployment stays in this transaction; the ledger issue below is
      // exactly what DistributionService.saveAsset would record.
      final asset = PointAsset(
        uuid: newUuid(),
        networkId: ready.networkId,
        pointId: pointId,
        purchaseId: ready.purchaseId,
        name: deviceName.trim().isEmpty ? purchase.itemName : deviceName.trim(),
        assetType: _assetTypeFor(purchase),
        model: purchase.model,
        quantity: 1,
        isManual: false,
        notes: ready.location.isEmpty
            ? 'تركيب من الأجهزة الجاهزة'
            : 'تركيب من الأجهزة الجاهزة — ${ready.location}',
      );
      final assetId = await txn.insert('point_assets', asset.toMap());
      // recordInTransaction throws StateError on insufficient balance, which
      // rolls the whole deployment back.
      await InventoryService.instance.recordInTransaction(
        txn,
        purchase: purchase,
        type: MovementType.issue,
        quantity: 1,
        pointId: pointId,
        note: 'تركيب ${asset.name} في النقطة (من الأجهزة الجاهزة)',
      );

      // Device record, validated against this transaction's reads.
      if (kind == DeviceKind.home && clientId == null) {
        throw StateError('اختر العميل لتركيب جهاز منزلي جاهز.');
      }
      if (clientId != null) {
        final owner = await txn.query(
          'clients',
          columns: ['id'],
          where: 'id = ? AND networkId = ? AND deletedAt IS NULL',
          whereArgs: [clientId, ready.networkId],
          limit: 1,
        );
        if (owner.isEmpty) throw StateError('العميل المحدد غير موجود.');
      }
      // IP/MAC are optional on ready stock; a non-empty malformed value
      // cannot be installed (create/update already reject those).
      final mac = v.normalizeMac(ready.macAddress);
      if (mac == null) throw StateError('عنوان MAC للجهاز الجاهز غير صالح.');
      final ip = v.normalizeIp(ready.ipAddress);
      if (ip == null) throw StateError('عنوان IP للجهاز الجاهز غير صالح.');
      final device = Device(
        uuid: newUuid(),
        networkId: ready.networkId,
        kind: kind,
        clientId: kind == DeviceKind.home ? clientId : null,
        pointId: pointId,
        name: deviceName,
        manufacturer: purchase.category,
        model: purchase.model.isEmpty ? purchase.itemName : purchase.model,
        macAddress: mac,
        ipAddress: ip,
        vlanId: ready.vlanId,
        broadcastType: ready.broadcastType,
        location: ready.location,
        installDate: nowIso().substring(0, 10),
        status: DeviceStatus.monitoring,
        notes: 'رُكّب من جهاز جاهز بالمخزون',
      );
      deviceId = await txn.insert('devices', device.toMap());
      await Audit.log(
        txn,
        networkId: ready.networkId,
        action: 'create',
        entity: 'device',
        entityId: deviceId,
        summary: 'إضافة ${device.kind.label} ${u.deviceSubtitle(device)}',
      );

      await txn.update(
        'ready_devices',
        {
          'status': 'installed',
          'pointId': pointId,
          'assetId': assetId,
          'deviceId': deviceId,
          'updatedAt': nowIso(),
        },
        where: 'id = ?',
        whereArgs: [readyId],
      );
      await Audit.log(
        txn,
        networkId: ready.networkId,
        action: 'deploy',
        entity: 'ready_device',
        entityId: readyId,
        summary: 'تركيب جهاز جاهز (${purchase.itemName}) في النقطة',
      );
    });
    AppEvents.notify();
    return deviceId;
  }

  /// Returns a ready unit to free stock. Installed units cannot be deleted
  /// here: removing the point asset returns the quantity to the warehouse.
  Future<void> delete(int id) async {
    final db = await _db;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'ready_devices',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final ready = ReadyDevice.fromMap(rows.first);
      if (ready.status == ReadyStatus.installed) {
        throw StateError(
          'هذا الجهاز مركّب في نقطة. احذف الأصل من النقطة ليعود إلى المخزون.',
        );
      }
      await txn.delete('ready_devices', where: 'id = ?', whereArgs: [id]);
      await Audit.log(
        txn,
        networkId: ready.networkId,
        action: 'delete',
        entity: 'ready_device',
        entityId: id,
        summary: 'حذف جهاز جاهز وإرجاع وحدته للمخزون المتاح',
      );
    });
    AppEvents.notify();
  }

  static AssetType _assetTypeFor(Purchase purchase) {
    final text = '${purchase.category} ${purchase.itemName}'.toLowerCase();
    if (text.contains('سويتش')) return AssetType.switch_;
    if (text.contains('راوتر')) return AssetType.router;
    if (text.contains('مودم') || text.contains('onu')) return AssetType.onu;
    if (text.contains('كاميرا')) return AssetType.camera;
    if (text.contains('بث') || text.contains('نقطة وصول')) {
      return AssetType.accessPoint;
    }
    return AssetType.other;
  }
}
