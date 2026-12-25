import 'package:sqflite/sqflite.dart';

import '../core/audit.dart';
import '../core/db.dart';
import '../models/entities.dart';

class NetworkStats {
  final int broadcastDevices;
  final int homeDevices;
  final int clients;
  final int points;
  final int areas;
  final int purchases;
  final int lowStock;
  final int followUp;
  const NetworkStats({
    this.broadcastDevices = 0,
    this.homeDevices = 0,
    this.clients = 0,
    this.points = 0,
    this.areas = 0,
    this.purchases = 0,
    this.lowStock = 0,
    this.followUp = 0,
  });
}

class NetworkService {
  NetworkService._();
  static final instance = NetworkService._();

  Future<Database> get _db => MakariDb.instance.database;

  Future<List<Network>> list() async {
    final db = await _db;
    final rows = await db.query('networks',
        where: 'deletedAt IS NULL', orderBy: 'name COLLATE NOCASE');
    return rows.map(Network.fromMap).toList();
  }

  Future<Network?> get(int id) async {
    final db = await _db;
    final rows = await db.query('networks', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Network.fromMap(rows.first);
  }

  Future<int> create({required String name, String owner = '', String location = '', String notes = ''}) async {
    final db = await _db;
    final network = Network(
      uuid: newUuid(),
      name: name,
      owner: owner,
      location: location,
      notes: notes,
      createdAt: nowIso(),
      updatedAt: nowIso(),
    );
    final id = await db.transaction((txn) async {
      final id = await txn.insert('networks', network.toMap());
      await Audit.log(txn,
          networkId: id, action: 'create', entity: 'network', entityId: id,
          summary: 'إضافة شبكة ${network.name.trim()}');
      return id;
    });
    AppEvents.notify();
    return id;
  }

  Future<void> update(Network network) async {
    final id = network.id;
    if (id == null) throw ArgumentError('الشبكة غير محفوظة.');
    final db = await _db;
    await db.transaction((txn) async {
      await txn.update('networks', network.toMap(), where: 'id = ?', whereArgs: [id]);
      await Audit.log(txn,
          networkId: id, action: 'update', entity: 'network', entityId: id,
          summary: 'تعديل بيانات الشبكة ${network.name.trim()}');
    });
    AppEvents.notify();
  }

  /// Removes the network with every record that belongs to it.
  Future<void> delete(int id) async {
    final db = await _db;
    final network = await get(id);
    if (network == null) return;
    await db.transaction((txn) async {
      await Audit.log(txn,
          networkId: 0, action: 'delete', entity: 'network', entityId: id,
          summary: 'حذف الشبكة ${network.name} مع كل بياناتها');
      await txn.delete('networks', where: 'id = ?', whereArgs: [id]);
    });
    AppEvents.notify();
  }

  Future<NetworkStats> stats(int networkId) async {
    final db = await _db;
    Future<int> count(String sql, [List<Object?> args = const []]) async {
      final rows = await db.rawQuery(sql, [networkId, ...args]);
      return (rows.first.values.first as num?)?.toInt() ?? 0;
    }

    final broadcast = await count(
        "SELECT COUNT(*) FROM devices WHERE networkId = ? AND kind='broadcast' AND deletedAt IS NULL");
    final home = await count(
        "SELECT COUNT(*) FROM devices WHERE networkId = ? AND kind='home' AND deletedAt IS NULL");
    final clients =
        await count('SELECT COUNT(*) FROM clients WHERE networkId = ? AND deletedAt IS NULL');
    final points =
        await count('SELECT COUNT(*) FROM points WHERE networkId = ? AND deletedAt IS NULL');
    final areas =
        await count('SELECT COUNT(*) FROM areas WHERE networkId = ? AND deletedAt IS NULL');
    final purchases =
        await count('SELECT COUNT(*) FROM purchases WHERE networkId = ? AND deletedAt IS NULL');
    final followUp = await count(
        "SELECT COUNT(*) FROM devices WHERE networkId = ? AND deletedAt IS NULL AND status IN ('followUp','stopped','damaged')");
    final low = await db.rawQuery('''
      SELECT COUNT(*) FROM purchases p
      WHERE p.networkId = ? AND p.deletedAt IS NULL AND p.minQuantity > 0
        AND COALESCE((SELECT SUM(m.quantity) FROM stock_movements m WHERE m.purchaseId = p.id), 0)
            <= p.minQuantity
    ''', [networkId]);
    return NetworkStats(
      broadcastDevices: broadcast,
      homeDevices: home,
      clients: clients,
      points: points,
      areas: areas,
      purchases: purchases,
      lowStock: (low.first.values.first as num?)?.toInt() ?? 0,
      followUp: followUp,
    );
  }
}
