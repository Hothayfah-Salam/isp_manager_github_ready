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

  static final _codePattern = RegExp(r'^[A-Za-z]{3,4}$');
  static final _colorPattern = RegExp(r'^#[0-9A-Fa-f]{6}$');

  /// Validates and normalises the identity fields merged from the reference
  /// build. An empty code is allowed (legacy rows); a given code must be
  /// 3–4 letters and unique across networks.
  static Network normalizeIdentity(Network network) {
    final code = network.code.trim().toUpperCase();
    if (code.isNotEmpty && !_codePattern.hasMatch(code)) {
      throw ArgumentError('رمز الشبكة يجب أن يكون 3 أو 4 أحرف إنجليزية.');
    }
    final color = network.colorHex.trim().isEmpty
        ? '#0d9488'
        : network.colorHex.trim();
    if (!_colorPattern.hasMatch(color)) {
      throw ArgumentError('لون الشبكة يجب أن يكون بصيغة صحيحة مثل #0D9488.');
    }
    return network.copyWith(code: code, colorHex: color.toLowerCase());
  }

  Future<void> _ensureCodeUnique(
      DatabaseExecutor txn, String code, int? exceptId) async {
    if (code.isEmpty) return;
    final rows = await txn.query('networks',
        columns: ['id'],
        where: "upper(code) = upper(?) AND code <> ''${exceptId == null ? '' : ' AND id <> ?'}",
        whereArgs: [code, ?exceptId],
        limit: 1);
    if (rows.isNotEmpty) {
      throw StateError('رمز الشبكة «$code» مستخدم لشبكة أخرى.');
    }
  }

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

  Future<int> create({
    required String name,
    String code = '',
    String colorHex = '#0d9488',
    bool isActive = true,
    String owner = '',
    String phone = '',
    String area = '',
    String location = '',
    String notes = '',
  }) async {
    final db = await _db;
    final network = normalizeIdentity(Network(
      uuid: newUuid(),
      name: name,
      code: code,
      colorHex: colorHex,
      isActive: isActive,
      owner: owner,
      phone: phone,
      area: area,
      location: location,
      notes: notes,
      createdAt: nowIso(),
      updatedAt: nowIso(),
    ));
    final id = await db.transaction((txn) async {
      await _ensureCodeUnique(txn, network.code, null);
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
    final normalized = normalizeIdentity(network);
    final db = await _db;
    await db.transaction((txn) async {
      await _ensureCodeUnique(txn, normalized.code, id);
      await txn.update('networks', normalized.toMap(), where: 'id = ?', whereArgs: [id]);
      await Audit.log(txn,
          networkId: id, action: 'update', entity: 'network', entityId: id,
          summary: 'تعديل بيانات الشبكة ${normalized.name.trim()}');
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
