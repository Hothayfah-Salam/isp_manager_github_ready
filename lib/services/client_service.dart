import 'package:sqflite/sqflite.dart';

import '../core/audit.dart';
import '../core/credential_vault.dart';
import '../core/db.dart';
import '../models/entities.dart';
import '../utils/validators.dart' as v;

class ClientSummary {
  final Client client;
  final int deviceCount;
  final String areaName;
  const ClientSummary(this.client, this.deviceCount, this.areaName);
}

class ClientService {
  ClientService._();
  static final instance = ClientService._();

  CredentialVault get _vault => CredentialVault.instance;
  Future<Database> get _db => MakariDb.instance.database;

  Future<List<ClientSummary>> list(
    int networkId, {
    String search = '',
    int? areaId,
  }) async {
    final db = await _db;
    final where = <String>['c.networkId = ?', 'c.deletedAt IS NULL'];
    final args = <Object?>[networkId];
    if (areaId != null) {
      where.add('c.areaId = ?');
      args.add(areaId);
    }
    final q = search.trim();
    if (q.isNotEmpty) {
      where.add('(c.fullName LIKE ? OR c.phone LIKE ? OR c.address LIKE ?)');
      args.addAll(['%$q%', '%$q%', '%$q%']);
    }
    final rows = await db.rawQuery('''
      SELECT c.*, a.name AS areaName,
        (SELECT COUNT(*) FROM devices d
          WHERE d.clientId = c.id AND d.kind = 'home' AND d.deletedAt IS NULL) AS deviceCount
      FROM clients c LEFT JOIN areas a ON a.id = c.areaId
      WHERE ${where.join(' AND ')}
      ORDER BY c.fullName COLLATE NOCASE
    ''', args);
    return rows
        .map(
          (r) => ClientSummary(
            Client.fromMap(r),
            asIntOr(r['deviceCount'], 0),
            (r['areaName'] ?? '').toString(),
          ),
        )
        .toList();
  }

  Future<Client?> get(int id) async {
    final db = await _db;
    final rows = await db.query(
      'clients',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : Client.fromMap(rows.first);
  }

  /// Finds a client by phone in the same network (used to link old records).
  Future<Client?> findByPhone(int networkId, String phone) async {
    final normalized = v.normalizePhone(phone);
    if (normalized.isEmpty) return null;
    final hash = await _vault.blindIndex('client.phone', normalized);
    final db = await _db;
    final rows = await db.query(
      'clients',
      where: 'networkId = ? AND phoneHash = ? AND deletedAt IS NULL',
      whereArgs: [networkId, hash],
      limit: 1,
    );
    return rows.isEmpty ? null : Client.fromMap(rows.first);
  }

  Future<int> create(Client client) async {
    _validate(client);
    final normalized = v.normalizePhone(client.phone);
    final hash = await _vault.blindIndex('client.phone', normalized);
    final db = await _db;
    final id = await db.transaction((txn) async {
      await _ensurePhoneUnique(txn, client.networkId, hash, null);
      final map = client.toMap();
      map['phone'] = normalized;
      map['phoneHash'] = hash;
      final id = await txn.insert('clients', map);
      await Audit.log(
        txn,
        networkId: client.networkId,
        action: 'create',
        entity: 'client',
        entityId: id,
        summary: 'إضافة العميل ${client.fullName.trim()}',
      );
      return id;
    });
    AppEvents.notify();
    return id;
  }

  Future<void> update(Client client) async {
    _validate(client);
    final id = client.id;
    if (id == null) throw ArgumentError('العميل غير محفوظ.');
    final normalized = v.normalizePhone(client.phone);
    final hash = await _vault.blindIndex('client.phone', normalized);
    final db = await _db;
    await db.transaction((txn) async {
      await _ensurePhoneUnique(txn, client.networkId, hash, id);
      final map = client.toMap();
      map['phone'] = normalized;
      map['phoneHash'] = hash;
      await txn.update('clients', map, where: 'id = ?', whereArgs: [id]);
      // Keep the copied customer name/phone on linked home devices in sync;
      // lists and search fall back to these fields for unlinked imports.
      await txn.update(
        'devices',
        {
          'clientName': client.fullName.trim(),
          'clientPhone': normalized,
          'updatedAt': nowIso(),
        },
        where: 'clientId = ? AND kind = ? AND deletedAt IS NULL',
        whereArgs: [id, DeviceKind.home.db],
      );
      await Audit.log(
        txn,
        networkId: client.networkId,
        action: 'update',
        entity: 'client',
        entityId: id,
        summary: 'تعديل العميل ${client.fullName.trim()}',
      );
    });
    AppEvents.notify();
  }

  /// Deletes a client only when it has no devices; otherwise the devices would
  /// lose their owner silently.
  Future<void> delete(Client client) async {
    final id = client.id;
    if (id == null) return;
    final db = await _db;
    await db.transaction((txn) async {
      final count =
          Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COUNT(*) FROM devices WHERE clientId = ? AND deletedAt IS NULL',
              [id],
            ),
          ) ??
          0;
      if (count > 0) {
        throw StateError(
          'العميل لديه $count جهاز/أجهزة منزلية. احذف الأجهزة أو انقلها لعميل آخر أولًا.',
        );
      }
      await txn.delete('clients', where: 'id = ?', whereArgs: [id]);
      await Audit.log(
        txn,
        networkId: client.networkId,
        action: 'delete',
        entity: 'client',
        entityId: id,
        summary: 'حذف العميل ${client.fullName}',
      );
    });
    AppEvents.notify();
  }

  Future<void> _ensurePhoneUnique(
    DatabaseExecutor txn,
    int networkId,
    String hash,
    int? exceptId,
  ) async {
    if (hash.isEmpty) return;
    final rows = await txn.query(
      'clients',
      where:
          'networkId = ? AND phoneHash = ? AND deletedAt IS NULL'
          '${exceptId == null ? '' : ' AND id <> ?'}',
      whereArgs: [networkId, hash, ?exceptId],
      columns: ['id', 'fullName'],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      throw StateError(
        'رقم الهاتف مسجل لعميل آخر (${rows.first['fullName']}).',
      );
    }
  }

  void _validate(Client client) {
    if (client.fullName.trim().isEmpty) {
      throw ArgumentError('اسم العميل مطلوب.');
    }
    if (v.validatePhone(client.phone) != null) {
      throw ArgumentError(v.validatePhone(client.phone)!);
    }
  }
}
