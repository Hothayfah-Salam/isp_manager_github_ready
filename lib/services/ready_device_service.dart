import 'package:sqflite/sqflite.dart';

import '../core/audit.dart';
import '../core/db.dart';
import '../models/entities.dart';
import '../utils/app_utils.dart' as u;
import '../utils/validators.dart' as v;
import 'inventory_service.dart';

/// A ready unit together with the item it was taken from. For a standalone
/// unit (no purchase) [itemName] is its typed label and [category] is
/// «جهاز جاهز مستقل».
class ReadyDeviceRow {
  final ReadyDevice ready;
  final String itemName;
  final String category;
  const ReadyDeviceRow(this.ready, this.itemName, this.category);
}

/// Configured units kept ready in stock. A unit linked to a purchase
/// deducts one unit from that purchase's ledger balance the moment it is
/// prepared (an adjustment movement explained in its note), so the stock
/// screens show the shelf quantity immediately; deploying it then creates
/// the point asset without touching the ledger again. Deleting a prepared
/// unit refunds the deducted unit. Legacy rows prepared before this policy
/// ([ReadyDevice.stockDeducted] false) only reserve stock: they are issued
/// at deploy time and refunded never. A standalone unit has no purchase:
/// it never touches the ledger and installs as a plain device record.
class ReadyDeviceService {
  ReadyDeviceService._();
  static final instance = ReadyDeviceService._();

  Future<Database> get _db => MakariDb.instance.database;

  /// Legacy (not yet deducted) ready units reserving [purchaseId] stock.
  Future<int> _reservedCount(DatabaseExecutor txn, int purchaseId) async {
    final rows = await txn.rawQuery(
      "SELECT COUNT(*) FROM ready_devices WHERE purchaseId = ? AND status = 'ready' "
      "AND deletedAt IS NULL AND stockDeducted = 0",
      [purchaseId],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  /// Units of [purchaseId] that can still be prepared as ready devices.
  /// Deducted units already left the ledger balance, so only legacy
  /// reservations reduce availability further.
  Future<double> availableForReady(int purchaseId) async {
    final item = await InventoryService.instance.stockItem(purchaseId);
    if (item == null) return 0;
    final db = await _db;
    final reserved = await _reservedCount(db, purchaseId);
    return item.balance - reserved;
  }

  Future<List<ReadyDeviceRow>> list(
    int networkId, {
    bool readyOnly = false,
    String search = '',
    int? pointId,
  }) async {
    final db = await _db;
    final where = <String>['r.networkId = ?', 'r.deletedAt IS NULL'];
    final args = <Object?>[networkId];
    if (readyOnly) where.add("r.status = 'ready'");
    if (pointId != null) {
      where.add('r.pointId = ?');
      args.add(pointId);
    }
    final q = search.trim();
    if (q.isNotEmpty) {
      where.add(
        '(r.ipAddress LIKE ? OR r.macAddress LIKE ? OR r.location LIKE ? '
        'OR p.itemName LIKE ? OR p.category LIKE ? OR r.deviceLabel LIKE ? '
        'OR r.manufacturer LIKE ? OR r.model LIKE ? OR r.notes LIKE ?)',
      );
      args.addAll(List.filled(9, '%$q%'));
    }
    final rows = await db.rawQuery('''
      SELECT r.*, p.itemName AS itemName, p.category AS category
      FROM ready_devices r LEFT JOIN purchases p ON p.id = r.purchaseId
      WHERE ${where.join(' AND ')}
      ORDER BY r.status, r.id DESC
    ''', args);
    return rows.map((r) {
      final ready = ReadyDevice.fromMap(r);
      final itemName = (r['itemName'] ?? '').toString().trim();
      final category = (r['category'] ?? '').toString().trim();
      return ReadyDeviceRow(
        ready,
        itemName.isNotEmpty
            ? itemName
            : (ready.deviceLabel.trim().isNotEmpty
                  ? ready.deviceLabel.trim()
                  : 'جهاز جاهز مستقل'),
        category.isNotEmpty ? category : 'جهاز جاهز مستقل',
      );
    }).toList();
  }

  /// Ready units prepared from one purchase (purchase file section).
  Future<List<ReadyDeviceRow>> forPurchase(int purchaseId) async {
    final db = await _db;
    final rows = await db.rawQuery(
      '''
      SELECT r.*, p.itemName AS itemName, p.category AS category
      FROM ready_devices r LEFT JOIN purchases p ON p.id = r.purchaseId
      WHERE r.purchaseId = ? AND r.deletedAt IS NULL
      ORDER BY r.status, r.id DESC
    ''',
      [purchaseId],
    );
    return rows.map((r) {
      final ready = ReadyDevice.fromMap(r);
      final itemName = (r['itemName'] ?? '').toString().trim();
      return ReadyDeviceRow(
        ready,
        itemName.isNotEmpty
            ? itemName
            : (ready.deviceLabel.trim().isNotEmpty
                  ? ready.deviceLabel.trim()
                  : 'جهاز جاهز مستقل'),
        (r['category'] ?? '').toString().trim().isNotEmpty
            ? (r['category'] ?? '').toString().trim()
            : 'جهاز جاهز مستقل',
      );
    }).toList();
  }

  /// The ready unit a deployed device came from, if any (device file
  /// "مصدر الجهاز" section).
  Future<ReadyDeviceRow?> forDevice(int deviceId) async {
    final db = await _db;
    final rows = await db.rawQuery(
      '''
      SELECT r.*, p.itemName AS itemName, p.category AS category
      FROM ready_devices r LEFT JOIN purchases p ON p.id = r.purchaseId
      WHERE r.deviceId = ? AND r.deletedAt IS NULL
      LIMIT 1
    ''',
      [deviceId],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    final ready = ReadyDevice.fromMap(r);
    final itemName = (r['itemName'] ?? '').toString().trim();
    return ReadyDeviceRow(
      ready,
      itemName.isNotEmpty
          ? itemName
          : (ready.deviceLabel.trim().isNotEmpty
                ? ready.deviceLabel.trim()
                : 'جهاز جاهز مستقل'),
      (r['category'] ?? '').toString().trim().isNotEmpty
          ? (r['category'] ?? '').toString().trim()
          : 'جهاز جاهز مستقل',
    );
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

  /// Purchase categories ready devices are prepared from. «أجهزة بث» is the
  /// pre-v2 category name kept so older purchases stay usable here.
  static const String broadcastCategory = 'أجهزة البث';
  static const Set<String> broadcastCategories = {
    broadcastCategory,
    'أجهزة بث',
  };

  static bool isBroadcastCategory(String category) =>
      broadcastCategories.contains(category.trim());

  /// Purchase categories a ready switch is prepared from.
  static const String switchCategory = 'سويتشات';
  static const Set<String> switchCategories = {switchCategory, 'سويتش'};

  static bool isSwitchCategory(String category) =>
      switchCategories.contains(category.trim());

  /// Whether [purchase] may back a ready unit of [kind].
  static bool categoryMatchesKind(Purchase purchase, ReadyUnitKind kind) =>
      kind == ReadyUnitKind.switch_
      ? isSwitchCategory(purchase.category)
      : isBroadcastCategory(purchase.category);

  /// Validates the optional technical fields of a ready device: IP/MAC must
  /// be well-formed when given, VLAN is free text on this screen.
  static (String, String) _normalizeTechnical(ReadyDevice ready) {
    final ip = v.normalizeIp(ready.ipAddress);
    if (ip == null) throw ArgumentError(v.validateIp(ready.ipAddress)!);
    final mac = v.normalizeMac(ready.macAddress);
    if (mac == null) throw ArgumentError(v.validateMac(ready.macAddress)!);
    return (ip, mac);
  }

  /// Prepares one ready unit. With a purchase link it must match the unit
  /// kind (broadcast units from «أجهزة البث», switches from «سويتشات») and
  /// have a free unit, and one unit is deducted from its ledger balance
  /// right away. Without a link ([ReadyDevice.purchaseId] null) the unit is
  /// standalone: [ReadyDevice.deviceLabel] is required and no stock is
  /// touched.
  Future<int> create(ReadyDevice ready) async {
    final linked = ready.purchaseId != null;
    Purchase? purchase;
    if (linked) {
      purchase = await InventoryService.instance.getPurchase(ready.purchaseId!);
      if (purchase == null) {
        throw StateError('الصنف المرتبط غير موجود في المشتريات.');
      }
      if (!categoryMatchesKind(purchase, ready.unitKind)) {
        throw StateError(
          ready.unitKind == ReadyUnitKind.switch_
              ? 'السويتش الجاهز يُجهَّز من بنود شراء «سويتشات» فقط.'
              : 'الأجهزة المبرمجة الجاهزة تُجهَّز من بنود شراء «أجهزة البث» فقط.',
        );
      }
    } else if (ready.deviceLabel.trim().isEmpty) {
      throw ArgumentError('اكتب وصف الجهاز المستقل (اسمه أو نوعه).');
    }
    final (ip, mac) = _normalizeTechnical(ready);
    final db = await _db;
    final id = await db.transaction((txn) async {
      if (linked) {
        final balanceRows = await txn.rawQuery(
          'SELECT COALESCE(SUM(quantity),0) AS b FROM stock_movements WHERE purchaseId = ?',
          [ready.purchaseId],
        );
        final balance = asDouble(balanceRows.first['b']);
        final reserved = await _reservedCount(txn, ready.purchaseId!);
        if (balance - reserved < 1 - 0.0001) {
          throw StateError(
            'الرصيد المتاح من «${purchase!.itemName}» لا يكفي لتجهيز جهاز آخر. '
            'المتاح فعليًا: ${balance - reserved}.',
          );
        }
      }
      final map = ReadyDevice.fromMap({
        ...ready.toMap(),
        'uuid': ready.uuid.isEmpty ? newUuid() : ready.uuid,
        'networkId': purchase?.networkId ?? ready.networkId,
        'purchaseId': ready.purchaseId,
        'deviceLabel': linked ? '' : ready.deviceLabel.trim(),
        'manufacturer': linked ? '' : ready.manufacturer.trim(),
        'model': linked ? '' : ready.model.trim(),
        'stockDeducted': linked,
        'unitKind': ready.unitKind.db,
        'ipAddress': ip,
        'macAddress': mac,
        'status': 'ready',
        'pointId': null,
        'assetId': null,
        'deviceId': null,
      }).toMap();
      final id = await txn.insert('ready_devices', map);
      if (linked) {
        // Deduct the unit now so purchase/stock balances drop immediately;
        // deploy() must not issue it again (stockDeducted guards that).
        await InventoryService.instance.recordInTransaction(
          txn,
          purchase: purchase!,
          type: MovementType.adjustment,
          quantity: -1,
          note: 'تجهيز جهاز جاهز بالمخزون (${purchase.itemName})',
        );
      }
      await Audit.log(
        txn,
        networkId: purchase?.networkId ?? ready.networkId,
        action: 'create',
        entity: 'ready_device',
        entityId: id,
        summary: linked
            ? 'تجهيز جهاز جاهز من ${purchase!.itemName}'
                  '${ip.isEmpty ? '' : ' ($ip)'} — خُصمت وحدة من الرصيد'
            : 'تجهيز جهاز جاهز مستقل: ${ready.deviceLabel.trim()}'
                  '${ip.isEmpty ? '' : ' ($ip)'}',
      );
      return id;
    });
    AppEvents.notify();
    return id;
  }

  /// Edits the configuration of a ready (not yet installed) unit. The
  /// purchase link itself cannot change here: a linked unit keeps its
  /// deduction, a standalone unit keeps its typed label/manufacturer/model.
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
      final standalone = current.purchaseId == null;
      if (standalone && ready.deviceLabel.trim().isEmpty) {
        throw ArgumentError('اكتب وصف الجهاز المستقل (اسمه أو نوعه).');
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
          if (standalone) ...{
            'deviceLabel': ready.deviceLabel.trim(),
            'manufacturer': ready.manufacturer.trim(),
            'model': ready.model.trim(),
          },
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

  /// Installs a ready unit at a point. Broadcast units return the new
  /// device id; switch units install as a point asset only and return its
  /// asset id (no device record is created for a switch).
  /// Linked units get a stock-linked point asset; the unit was already
  /// deducted at prepare time ([ReadyDevice.stockDeducted]) so no second
  /// issue is recorded — legacy reserved units (not deducted) are issued
  /// here instead. Standalone broadcast units install as a plain device
  /// record with no asset and no ledger movement; standalone switches
  /// install as a manual switch asset. All steps run in one transaction.
  Future<int> deploy({
    required int readyId,
    required int pointId,
    int? clientId,
    DeviceKind kind = DeviceKind.broadcast,
    String deviceName = '',
  }) async {
    final db = await _db;
    late int resultId;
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
      final isSwitch = ready.isSwitch;
      if (isSwitch && (kind == DeviceKind.home || clientId != null)) {
        throw StateError(
          'السويتش يُركَّب كأصل في النقطة دون عميل أو جهاز منزلي.',
        );
      }
      final linked = ready.purchaseId != null;
      Purchase? purchase;
      if (linked) {
        final purchaseRows = await txn.query(
          'purchases',
          where: 'id = ? AND deletedAt IS NULL',
          whereArgs: [ready.purchaseId],
          limit: 1,
        );
        if (purchaseRows.isEmpty) throw StateError('الصنف المرتبط غير موجود.');
        purchase = Purchase.fromMap(purchaseRows.first);
      }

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

      final fallbackName = linked
          ? purchase!.itemName
          : (ready.deviceLabel.trim().isNotEmpty
                ? ready.deviceLabel.trim()
                : 'جهاز جاهز');
      int? assetId;
      if (linked || isSwitch) {
        // Point asset linked to the purchase, inserted inline so the whole
        // deployment stays in this transaction. A standalone switch also
        // becomes a (manual) switch asset so its ports can be registered.
        final asset = PointAsset(
          uuid: newUuid(),
          networkId: ready.networkId,
          pointId: pointId,
          purchaseId: ready.purchaseId,
          name: deviceName.trim().isEmpty ? fallbackName : deviceName.trim(),
          assetType: isSwitch ? AssetType.switch_ : _assetTypeFor(purchase!),
          model: linked ? purchase!.model : ready.model.trim(),
          quantity: 1,
          isManual: !linked,
          notes: ready.location.isEmpty
              ? 'تركيب من الأجهزة الجاهزة'
              : 'تركيب من الأجهزة الجاهزة — ${ready.location}',
        );
        assetId = await txn.insert('point_assets', asset.toMap());
        if (linked && !ready.stockDeducted) {
          // Legacy reserved unit: issue the unit now (throws StateError on
          // insufficient balance, rolling the whole deployment back).
          await InventoryService.instance.recordInTransaction(
            txn,
            purchase: purchase!,
            type: MovementType.issue,
            quantity: 1,
            pointId: pointId,
            note: 'تركيب ${asset.name} في النقطة (من الأجهزة الجاهزة)',
          );
        }
      }

      if (isSwitch) {
        // A switch lives in the point's asset box (with its ports); it is
        // not a network device record.
        await txn.update(
          'ready_devices',
          {
            'status': 'installed',
            'pointId': pointId,
            'assetId': assetId,
            'deviceId': null,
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
          summary: linked
              ? 'تركيب سويتش جاهز (${purchase!.itemName}) في النقطة'
              : 'تركيب سويتش جاهز مستقل (${ready.deviceLabel.trim()}) في النقطة',
        );
        resultId = assetId!;
        return;
      }

      // Broadcast device record, validated against this transaction's reads.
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
        name: deviceName.trim().isEmpty ? fallbackName : deviceName.trim(),
        manufacturer: linked ? purchase!.category : ready.manufacturer.trim(),
        model: linked
            ? (purchase!.model.isEmpty ? purchase.itemName : purchase.model)
            : (ready.model.trim().isNotEmpty
                  ? ready.model.trim()
                  : fallbackName),
        macAddress: mac,
        ipAddress: ip,
        vlanId: ready.vlanId,
        broadcastType: ready.broadcastType,
        location: ready.location,
        installDate: nowIso().substring(0, 10),
        status: DeviceStatus.monitoring,
        notes: 'رُكّب من جهاز جاهز بالمخزون',
      );
      final deviceId = await txn.insert('devices', device.toMap());
      resultId = deviceId;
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
        summary: linked
            ? 'تركيب جهاز جاهز (${purchase!.itemName}) في النقطة'
            : 'تركيب جهاز جاهز مستقل (${ready.deviceLabel.trim()}) في النقطة',
      );
    });
    AppEvents.notify();
    return resultId;
  }

  /// Deletes a not-yet-installed ready unit. A unit whose stock was
  /// deducted at prepare time refunds one unit to its purchase balance;
  /// legacy reserved and standalone units refund nothing. Installed units
  /// cannot be deleted here: removing the point asset returns the quantity
  /// to the warehouse.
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
      if (ready.stockDeducted && ready.purchaseId != null) {
        // Read through the transaction executor: querying the database
        // through a separate connection while this transaction holds the
        // write lock would block until the busy timeout fires.
        final purchaseRows = await txn.query(
          'purchases',
          where: 'id = ?',
          whereArgs: [ready.purchaseId],
          limit: 1,
        );
        final purchase = purchaseRows.isEmpty
            ? null
            : Purchase.fromMap(purchaseRows.first);
        if (purchase != null) {
          await InventoryService.instance.recordInTransaction(
            txn,
            purchase: purchase,
            type: MovementType.adjustment,
            quantity: 1,
            note:
                'حذف جهاز جاهز بالمخزون (${purchase.itemName}) — إرجاع الوحدة',
          );
        }
      }
      await txn.delete('ready_devices', where: 'id = ?', whereArgs: [id]);
      await Audit.log(
        txn,
        networkId: ready.networkId,
        action: 'delete',
        entity: 'ready_device',
        entityId: id,
        summary: ready.stockDeducted
            ? 'حذف جهاز جاهز وإرجاع وحدته لرصيد المشتريات'
            : 'حذف جهاز جاهز',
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
