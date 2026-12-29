import 'package:sqflite/sqflite.dart';

import '../core/audit.dart';
import '../core/db.dart';
import '../models/entities.dart';

class MovementRow {
  final StockMovement movement;
  final String itemName;
  final String unit;
  final Currency itemCurrency;
  final String pointName;
  final String clientName;
  final String deviceName;
  const MovementRow({
    required this.movement,
    required this.itemName,
    required this.unit,
    required this.itemCurrency,
    this.pointName = '',
    this.clientName = '',
    this.deviceName = '',
  });
}

class PointStock {
  final Purchase purchase;

  /// Net quantity currently at the point/client (always positive here).
  final double quantity;
  const PointStock(this.purchase, this.quantity);
}

/// The stock ledger. Every change of quantity is a [StockMovement]; balances
/// are sums of those rows, so deleting a movement or editing a purchase can
/// never silently change stock.
class InventoryService {
  InventoryService._();
  static final instance = InventoryService._();

  Future<Database> get _db => MakariDb.instance.database;

  Future<List<StockItem>> stock(
    int networkId, {
    String search = '',
    String category = '',
    bool lowOnly = false,
  }) async {
    final db = await _db;
    final where = <String>['p.networkId = ?', 'p.deletedAt IS NULL'];
    final args = <Object?>[networkId];
    final q = search.trim();
    if (q.isNotEmpty) {
      where.add(
        '(p.itemName LIKE ? OR p.category LIKE ? OR p.model LIKE ? OR p.invoiceNumber LIKE ? OR p.supplier LIKE ?)',
      );
      args.addAll(List.filled(5, '%$q%'));
    }
    if (category.isNotEmpty) {
      where.add('p.category = ?');
      args.add(category);
    }
    final rows = await db.rawQuery('''
      SELECT p.*,
        COALESCE((SELECT SUM(m.quantity) FROM stock_movements m WHERE m.purchaseId = p.id), 0) AS balance,
        COALESCE((SELECT -SUM(m.quantity) FROM stock_movements m
                  WHERE m.purchaseId = p.id AND m.type = 'issue' AND m.pointId IS NOT NULL), 0) AS toPoints,
        COALESCE((SELECT -SUM(m.quantity) FROM stock_movements m
                  WHERE m.purchaseId = p.id AND m.type = 'issue' AND m.clientId IS NOT NULL), 0) AS toClients
      FROM purchases p
      WHERE ${where.join(' AND ')}
      ORDER BY p.category COLLATE NOCASE, p.itemName COLLATE NOCASE
    ''', args);
    final items = rows
        .map(
          (r) => StockItem(
            purchase: Purchase.fromMap(r),
            balance: asDouble(r['balance']),
            issuedToPoints: asDouble(r['toPoints']),
            issuedToClients: asDouble(r['toClients']),
          ),
        )
        .toList();
    return lowOnly ? items.where((i) => i.isLow).toList() : items;
  }

  Future<StockItem?> stockItem(int purchaseId) async {
    final purchase = await getPurchase(purchaseId);
    if (purchase == null) return null;
    final db = await _db;
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(quantity),0) AS balance FROM stock_movements WHERE purchaseId = ?',
      [purchaseId],
    );
    return StockItem(
      purchase: purchase,
      balance: asDouble(rows.first['balance']),
    );
  }

  Future<Purchase?> getPurchase(int id) async {
    final db = await _db;
    final rows = await db.query(
      'purchases',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : Purchase.fromMap(rows.first);
  }

  Future<List<StockItem>> purchases(
    int networkId, {
    String search = '',
    String category = '',
    String? from,
    String? to,
  }) async {
    final db = await _db;
    final where = <String>['p.networkId = ?', 'p.deletedAt IS NULL'];
    final args = <Object?>[networkId];
    final q = search.trim();
    if (q.isNotEmpty) {
      where.add(
        '(p.itemName LIKE ? OR p.category LIKE ? OR p.model LIKE ? OR p.invoiceNumber LIKE ? OR p.supplier LIKE ?)',
      );
      args.addAll(List.filled(5, '%$q%'));
    }
    if (category.isNotEmpty) {
      where.add('p.category = ?');
      args.add(category);
    }
    if (from != null && from.isNotEmpty) {
      where.add('p.purchaseDate >= ?');
      args.add(from);
    }
    if (to != null && to.isNotEmpty) {
      where.add('p.purchaseDate <= ?');
      args.add(to);
    }
    final rows = await db.rawQuery('''
      SELECT p.*,
        COALESCE((SELECT SUM(m.quantity) FROM stock_movements m WHERE m.purchaseId = p.id), 0) AS balance
      FROM purchases p
      WHERE ${where.join(' AND ')}
      ORDER BY p.purchaseDate DESC, p.id DESC
    ''', args);
    return rows
        .map(
          (r) => StockItem(
            purchase: Purchase.fromMap(r),
            balance: asDouble(r['balance']),
          ),
        )
        .toList();
  }

  Future<Map<Currency, double>> purchaseTotals(List<StockItem> items) async {
    final totals = {for (final c in Currency.values) c: 0.0};
    for (final item in items) {
      totals[item.purchase.currency] =
          totals[item.purchase.currency]! +
          item.purchase.quantity * item.purchase.unitPrice;
    }
    return totals;
  }

  Future<Map<Currency, double>> stockValue(int networkId) async {
    final items = await stock(networkId);
    final totals = {for (final c in Currency.values) c: 0.0};
    for (final item in items) {
      totals[item.purchase.currency] =
          totals[item.purchase.currency]! + item.stockValue;
    }
    return totals;
  }

  Future<int> createPurchase(Purchase purchase, {bool opening = false}) async {
    if (purchase.quantity <= 0) {
      throw ArgumentError('كمية الشراء يجب أن تكون أكبر من صفر.');
    }
    if (purchase.unitPrice < 0) {
      throw ArgumentError('سعر الوحدة لا يمكن أن يكون سالبًا.');
    }
    final db = await _db;
    final id = await db.transaction((txn) async {
      final id = await txn.insert('purchases', purchase.toMap());
      await txn.insert(
        'stock_movements',
        StockMovement(
          uuid: newUuid(),
          networkId: purchase.networkId,
          purchaseId: id,
          type: opening ? MovementType.opening : MovementType.receipt,
          quantity: purchase.quantity,
          unitCost: purchase.unitPrice,
          currency: purchase.currency,
          note: opening ? 'رصيد افتتاحي' : 'استلام شراء',
          createdAt: nowIso(),
        ).toMap(),
      );
      await Audit.log(
        txn,
        networkId: purchase.networkId,
        action: 'create',
        entity: 'purchase',
        entityId: id,
        summary:
            '${opening ? 'رصيد افتتاحي' : 'شراء'} ${purchase.itemName.trim()} '
            '(${formatQty(purchase.quantity)})',
      );
      return id;
    });
    AppEvents.notify();
    return id;
  }

  /// Edits the descriptive fields. A quantity change is recorded as an
  /// adjustment movement so the ledger explains the new balance.
  Future<void> updatePurchase(Purchase purchase) async {
    final id = purchase.id;
    if (id == null) throw ArgumentError('المشتريات غير محفوظة.');
    final old = await getPurchase(id);
    if (old == null) throw StateError('المشتريات غير موجودة.');
    final db = await _db;
    await db.transaction((txn) async {
      final map = purchase.toMap()..remove('quantity');
      await txn.update('purchases', map, where: 'id = ?', whereArgs: [id]);
      final delta = purchase.quantity - old.quantity;
      if (delta != 0) {
        final balance = await _balance(txn, id);
        if (balance + delta < -0.0001) {
          throw StateError(
            'الكمية الجديدة أقل من المصروف والمتبقي. المتاح: ${formatQty(balance)}',
          );
        }
        await txn.insert(
          'stock_movements',
          StockMovement(
            uuid: newUuid(),
            networkId: purchase.networkId,
            purchaseId: id,
            type: MovementType.adjustment,
            quantity: delta,
            unitCost: purchase.unitPrice,
            currency: purchase.currency,
            note: 'تعديل كمية الشراء',
            createdAt: nowIso(),
          ).toMap(),
        );
      }
      await Audit.log(
        txn,
        networkId: purchase.networkId,
        action: 'update',
        entity: 'purchase',
        entityId: id,
        summary:
            'تعديل ${purchase.itemName.trim()}'
            '${delta == 0 ? '' : ' (تعديل كمية ${formatQty(delta)})'}',
      );
    });
    AppEvents.notify();
  }

  /// A purchase can be deleted only while none of its quantity has been used.
  Future<void> deletePurchase(int id) async {
    final purchase = await getPurchase(id);
    if (purchase == null) return;
    final db = await _db;
    await db.transaction((txn) async {
      final used =
          Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COUNT(*) FROM stock_movements WHERE purchaseId = ? AND type <> \'receipt\' AND type <> \'opening\'',
              [id],
            ),
          ) ??
          0;
      if (used > 0) {
        throw StateError(
          'لا يمكن حذف مشتريات سبق صرفها أو تحويلها أو استخدامها في نقطة. استخدم التسوية لتعديل الرصيد.',
        );
      }
      await txn.delete(
        'stock_movements',
        where: 'purchaseId = ?',
        whereArgs: [id],
      );
      await txn.delete('purchases', where: 'id = ?', whereArgs: [id]);
      await Audit.log(
        txn,
        networkId: purchase.networkId,
        action: 'delete',
        entity: 'purchase',
        entityId: id,
        summary: 'حذف مشتريات ${purchase.itemName}',
      );
    });
    AppEvents.notify();
  }

  Future<double> _balance(DatabaseExecutor txn, int purchaseId) async {
    final rows = await txn.rawQuery(
      'SELECT COALESCE(SUM(quantity),0) FROM stock_movements WHERE purchaseId = ?',
      [purchaseId],
    );
    return (rows.first.values.first as num?)?.toDouble() ?? 0;
  }

  /// Internal API used inside a transaction by other services (point assets).
  Future<void> recordInTransaction(
    DatabaseExecutor txn, {
    required Purchase purchase,
    required MovementType type,
    required double quantity,
    int? pointId,
    int? clientId,
    int? deviceId,
    String transferRef = '',
    String note = '',
  }) async {
    if (quantity == 0) return;
    if (type == MovementType.issue && pointId == null && clientId == null) {
      throw ArgumentError(
        'كل صرف من المخزون يجب أن يكون مرتبطًا بنقطة أو عميل.',
      );
    }
    if (type != MovementType.adjustment && quantity < 0) {
      throw ArgumentError(
        type.direction < 0
            ? 'الكمية يجب أن تكون موجبة لنوع الصرف.'
            : 'الكمية يجب أن تكون موجبة لهذا النوع.',
      );
    }
    final signed = type == MovementType.adjustment
        ? quantity
        : quantity.abs() * type.direction;
    if (signed < 0) {
      final balance = await _balance(txn, purchase.id!);
      if (balance + signed < -0.0001) {
        throw StateError(
          'الرصيد المتاح من ${purchase.itemName} هو ${formatQty(balance)} فقط.',
        );
      }
    }
    if (pointId != null &&
        (type == MovementType.issue ||
            type == MovementType.transferOut ||
            type == MovementType.transferIn)) {
      // Signed point balance is negative for net issued stock.
      final atPoint = await pointBalanceInTransaction(
        txn,
        purchase.id!,
        pointId,
      );
      final pointDelta =
          type == MovementType.transferOut || type == MovementType.transferIn
          ? -signed
          : signed;
      if (atPoint + pointDelta > 0.0001) {
        throw StateError(
          'المتوفر من ${purchase.itemName} في هذه النقطة ${formatQty(-atPoint)} فقط.',
        );
      }
    }
    await txn.insert(
      'stock_movements',
      StockMovement(
        uuid: newUuid(),
        networkId: purchase.networkId,
        purchaseId: purchase.id!,
        type: type,
        quantity: signed,
        unitCost: purchase.unitPrice,
        currency: purchase.currency,
        pointId: pointId,
        clientId: clientId,
        deviceId: deviceId,
        transferRef: transferRef,
        note: note,
        createdAt: nowIso(),
      ).toMap(),
    );
  }

  /// Point stock convention: negative = stock at the point. Transfers are
  /// stored in warehouse direction, so both legs are inverted for points.
  static const String _pointQuantitySql =
      "CASE WHEN type IN ('transfer_out', 'transfer_in') THEN -quantity ELSE quantity END";

  static Future<double> pointBalanceInTransaction(
    DatabaseExecutor txn,
    int purchaseId,
    int pointId,
  ) async {
    final rows = await txn.rawQuery(
      'SELECT COALESCE(SUM($_pointQuantitySql),0) FROM stock_movements'
      ' WHERE purchaseId = ? AND pointId = ?',
      [purchaseId, pointId],
    );
    return (rows.first.values.first as num?)?.toDouble() ?? 0;
  }

  Future<void> issue({
    required int purchaseId,
    required double quantity,
    int? pointId,
    int? clientId,
    int? deviceId,
    String note = '',
  }) async {
    if (quantity <= 0) throw ArgumentError('الكمية يجب أن تكون أكبر من صفر.');
    final purchase = await getPurchase(purchaseId);
    if (purchase == null) throw StateError('الصنف غير موجود.');
    final db = await _db;
    await db.transaction((txn) async {
      await recordInTransaction(
        txn,
        purchase: purchase,
        type: MovementType.issue,
        quantity: quantity,
        pointId: pointId,
        clientId: clientId,
        deviceId: deviceId,
        note: note,
      );
      await Audit.log(
        txn,
        networkId: purchase.networkId,
        action: 'issue',
        entity: 'stock_movement',
        entityId: purchaseId,
        summary:
            'صرف ${formatQty(quantity)} ${purchase.unit} من ${purchase.itemName}',
      );
    });
    AppEvents.notify();
  }

  Future<void> returnStock({
    required int purchaseId,
    required double quantity,
    int? pointId,
    int? clientId,
    String note = '',
  }) async {
    if (quantity <= 0) throw ArgumentError('الكمية يجب أن تكون أكبر من صفر.');
    final purchase = await getPurchase(purchaseId);
    if (purchase == null) throw StateError('الصنف غير موجود.');
    final db = await _db;
    await db.transaction((txn) async {
      if (pointId != null) {
        final atPoint = await pointBalanceInTransaction(
          txn,
          purchaseId,
          pointId,
        );
        // Net issued at the point is -atPoint.
        if (-atPoint < quantity - 0.0001) {
          throw StateError(
            'لا يمكن إرجاع أكثر من الموجود في النقطة (${formatQty(-atPoint)}).',
          );
        }
      }
      await recordInTransaction(
        txn,
        purchase: purchase,
        type: MovementType.return_,
        quantity: quantity,
        pointId: pointId,
        clientId: clientId,
        note: note,
      );
      await Audit.log(
        txn,
        networkId: purchase.networkId,
        action: 'return',
        entity: 'stock_movement',
        entityId: purchaseId,
        summary: 'إرجاع ${formatQty(quantity)} من ${purchase.itemName}',
      );
    });
    AppEvents.notify();
  }

  Future<void> transfer({
    required int purchaseId,
    required double quantity,
    required int fromPointId,
    required int toPointId,
    String note = '',
  }) async {
    if (quantity <= 0) throw ArgumentError('الكمية يجب أن تكون أكبر من صفر.');
    if (fromPointId == toPointId) {
      throw ArgumentError('اختر نقطتين مختلفتين للتحويل.');
    }
    final purchase = await getPurchase(purchaseId);
    if (purchase == null) throw StateError('الصنف غير موجود.');
    final db = await _db;
    final ref = newUuid();
    await db.transaction((txn) async {
      await recordInTransaction(
        txn,
        purchase: purchase,
        type: MovementType.transferOut,
        quantity: quantity,
        pointId: fromPointId,
        transferRef: ref,
        note: note,
      );
      await recordInTransaction(
        txn,
        purchase: purchase,
        type: MovementType.transferIn,
        quantity: quantity,
        pointId: toPointId,
        transferRef: ref,
        note: note,
      );
      await Audit.log(
        txn,
        networkId: purchase.networkId,
        action: 'transfer',
        entity: 'stock_movement',
        entityId: purchaseId,
        summary:
            'تحويل ${formatQty(quantity)} من ${purchase.itemName} بين نقطتين',
      );
    });
    AppEvents.notify();
  }

  /// Sets the warehouse (unassigned) balance of an item to [newBalance].
  Future<void> adjust({
    required int purchaseId,
    required double newBalance,
    String reason = '',
  }) async {
    if (newBalance < 0) throw ArgumentError('الرصيد لا يمكن أن يكون سالبًا.');
    if (reason.trim().isEmpty) {
      throw ArgumentError('اذكر سبب التسوية (مثل جرد أو تلف).');
    }
    final purchase = await getPurchase(purchaseId);
    if (purchase == null) throw StateError('الصنف غير موجود.');
    final db = await _db;
    await db.transaction((txn) async {
      final balance = await _balance(txn, purchaseId);
      final delta = newBalance - balance;
      if (delta.abs() < 0.0001) return;
      await recordInTransaction(
        txn,
        purchase: purchase,
        type: MovementType.adjustment,
        quantity: delta,
        note: 'تسوية: ${reason.trim()}',
      );
      await Audit.log(
        txn,
        networkId: purchase.networkId,
        action: 'adjust',
        entity: 'stock_movement',
        entityId: purchaseId,
        summary:
            'تسوية ${purchase.itemName} إلى ${formatQty(newBalance)} — ${reason.trim()}',
      );
    });
    AppEvents.notify();
  }

  Future<List<PointStock>> pointStock(int pointId) async {
    final db = await _db;
    final rows = await db.rawQuery(
      '''
      SELECT p.*, -SUM(CASE WHEN m.type IN ('transfer_out', 'transfer_in') THEN -m.quantity ELSE m.quantity END) AS qty
      FROM stock_movements m JOIN purchases p ON p.id = m.purchaseId
      WHERE m.pointId = ? AND p.deletedAt IS NULL
      GROUP BY p.id HAVING SUM(CASE WHEN m.type IN ('transfer_out', 'transfer_in') THEN -m.quantity ELSE m.quantity END) < -0.0001
      ORDER BY p.itemName COLLATE NOCASE
    ''',
      [pointId],
    );
    return rows
        .map((r) => PointStock(Purchase.fromMap(r), asDouble(r['qty'])))
        .toList();
  }

  /// Net quantities of this purchase currently held at points/clients,
  /// grouped by holder (purchase file "أين ذهبت الوحدات" section).
  Future<List<PointStock>> purchaseHolders(int purchaseId) async {
    final purchase = await getPurchase(purchaseId);
    if (purchase == null) return const [];
    final db = await _db;
    final rows = await db.rawQuery(
      '''
      SELECT COALESCE(pt.id, 0) AS pid, COALESCE(c.id, 0) AS cid,
             pt.name AS pointName, c.fullName AS clientName,
             -SUM(CASE WHEN m.type IN ('transfer_out', 'transfer_in') THEN -m.quantity ELSE m.quantity END) AS qty
      FROM stock_movements m
      LEFT JOIN points pt ON pt.id = m.pointId
      LEFT JOIN clients c ON c.id = m.clientId
      WHERE m.purchaseId = ?
        AND (m.pointId IS NOT NULL OR m.clientId IS NOT NULL)
      GROUP BY pid, cid
      HAVING SUM(CASE WHEN m.type IN ('transfer_out', 'transfer_in') THEN -m.quantity ELSE m.quantity END) < -0.0001
      ORDER BY qty DESC
    ''',
      [purchaseId],
    );
    return rows.map((r) {
      final label = ((r['pointName'] ?? '').toString().trim().isNotEmpty)
          ? (r['pointName'] ?? '').toString()
          : (r['clientName'] ?? '').toString();
      return PointStock(
        Purchase.fromMap({
          ...purchase.toMap(),
          'id': purchase.id,
          'uuid': purchase.uuid,
          'itemName': label.isEmpty ? 'جهة غير مسماة' : label,
          'category': asIntOr(r['pid'], 0) != 0 ? 'نقطة' : 'عميل',
        }),
        asDouble(r['qty']),
      );
    }).toList();
  }

  Future<List<PointStock>> clientStock(int clientId) async {
    final db = await _db;
    final rows = await db.rawQuery(
      '''
      SELECT p.*, -SUM(CASE WHEN m.type IN ('transfer_out', 'transfer_in') THEN -m.quantity ELSE m.quantity END) AS qty
      FROM stock_movements m JOIN purchases p ON p.id = m.purchaseId
      WHERE m.clientId = ? AND p.deletedAt IS NULL
      GROUP BY p.id HAVING SUM(CASE WHEN m.type IN ('transfer_out', 'transfer_in') THEN -m.quantity ELSE m.quantity END) < -0.0001
      ORDER BY p.itemName COLLATE NOCASE
    ''',
      [clientId],
    );
    return rows
        .map((r) => PointStock(Purchase.fromMap(r), asDouble(r['qty'])))
        .toList();
  }

  Future<List<MovementRow>> history(
    int networkId, {
    int? purchaseId,
    int? pointId,
    int? clientId,
    int? deviceId,
    MovementType? type,
    String? from,
    String? to,
    int limit = 500,
  }) async {
    final db = await _db;
    final where = <String>['m.networkId = ?'];
    final args = <Object?>[networkId];
    if (purchaseId != null) {
      where.add('m.purchaseId = ?');
      args.add(purchaseId);
    }
    if (pointId != null) {
      where.add('m.pointId = ?');
      args.add(pointId);
    }
    if (clientId != null) {
      where.add('m.clientId = ?');
      args.add(clientId);
    }
    if (deviceId != null) {
      where.add('m.deviceId = ?');
      args.add(deviceId);
    }
    if (type != null) {
      where.add('m.type = ?');
      args.add(type.db);
    }
    if (from != null && from.isNotEmpty) {
      where.add('substr(m.createdAt,1,10) >= ?');
      args.add(from);
    }
    if (to != null && to.isNotEmpty) {
      where.add('substr(m.createdAt,1,10) <= ?');
      args.add(to);
    }
    final rows = await db.rawQuery('''
      SELECT m.*, p.itemName, p.unit, p.currency AS itemCurrency,
             pt.name AS pointName, c.fullName AS clientName, d.name AS deviceName
      FROM stock_movements m
      JOIN purchases p ON p.id = m.purchaseId
      LEFT JOIN points pt ON pt.id = m.pointId
      LEFT JOIN clients c ON c.id = m.clientId
      LEFT JOIN devices d ON d.id = m.deviceId
      WHERE ${where.join(' AND ')}
      ORDER BY m.createdAt DESC, m.id DESC
      LIMIT $limit
    ''', args);
    return rows
        .map(
          (r) => MovementRow(
            movement: StockMovement.fromMap(r),
            itemName: (r['itemName'] ?? '').toString(),
            unit: (r['unit'] ?? '').toString(),
            itemCurrency: Currency.parse(r['itemCurrency']?.toString()),
            pointName: (r['pointName'] ?? '').toString(),
            clientName: (r['clientName'] ?? '').toString(),
            deviceName: (r['deviceName'] ?? '').toString(),
          ),
        )
        .toList();
  }
}

String formatQty(double q) {
  if (q == q.roundToDouble()) return q.toInt().toString();
  return q.toStringAsFixed(2);
}
