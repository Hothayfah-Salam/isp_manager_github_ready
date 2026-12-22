import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/client_model.dart';
import 'audit_service.dart';
import 'credential_vault.dart';
import 'db_helper.dart';

/// Clients (subscribers) of a network, optionally tied to a distribution point.
class ClientsService {
  ClientsService._();
  static final instance = ClientsService._();

  Future<Database> get _db => DbHelper.instance.database;

  Future<Client> _decrypt(Map<String, Object?> row) async => Client.fromMap({
        ...row,
        'fullName': await CredentialVault.decrypt('${row['fullName'] ?? ''}'),
        'phone': await CredentialVault.decrypt('${row['phone'] ?? ''}'),
        'notes': await CredentialVault.decrypt('${row['notes'] ?? ''}'),
      });

  Future<List<Client>> getClients(int networkId,
      {int? pointId, String query = ''}) async {
    final db = await _db;
    final rows = await db.query('clients',
        where: pointId == null ? 'networkId = ?' : 'networkId = ? AND pointId = ?',
        whereArgs: [networkId, if (pointId != null) pointId],
        orderBy: 'id DESC');
    final clients = <Client>[];
    for (final row in rows) {
      clients.add(await _decrypt(row));
    }
    final q = query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? clients
        : clients
            .where((c) =>
                c.fullName.toLowerCase().contains(q) ||
                c.phone.contains(q) ||
                c.switchPort.toLowerCase().contains(q))
            .toList();
    filtered.sort((a, b) => a.fullName.compareTo(b.fullName));
    return filtered;
  }

  /// Clients registered in [areaId] or in any of its sub-areas.
  Future<List<Client>> getClientsInArea(int networkId, int areaId) async {
    final db = await _db;
    final ids = <int>{areaId};
    final children = await db.query('distribution_areas',
        columns: ['id'],
        where: 'parentId = ? AND networkId = ?',
        whereArgs: [areaId, networkId]);
    ids.addAll(children.map((r) => (r['id'] as num).toInt()));
    final all = await getClients(networkId);
    return all.where((c) => ids.contains(c.areaId)).toList();
  }

  Future<Client?> getById(int id) async {
    final db = await _db;
    final rows =
        await db.query('clients', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : _decrypt(rows.first);
  }

  Future<int> saveClient(Client client) async {
    final db = await _db;
    final name = client.fullName.trim();
    if (name.isEmpty) throw ArgumentError('اسم العميل مطلوب.');
    if (!Client.connectionLabels.containsKey(client.connectionType)) {
      throw ArgumentError('نوع الربط غير معروف.');
    }
    final port = client.switchPort.trim();
    final pointId = client.pointId;
    if (pointId != null) {
      final point = await db.query('distribution_points',
          columns: ['id'],
          where: 'id = ? AND networkId = ?',
          whereArgs: [pointId, client.networkId],
          limit: 1);
      if (point.isEmpty) throw StateError('النقطة غير موجودة في هذه الشبكة.');
      if (port.isNotEmpty) {
        final clash = await db.query('clients',
            columns: ['id'],
            where:
                'pointId = ? AND switchPort = ?${client.id == null ? '' : ' AND id != ?'}',
            whereArgs: [pointId, port, if (client.id != null) client.id],
            limit: 1);
        if (clash.isNotEmpty) {
          throw StateError('منفذ السويتش $port مستخدم لعميل آخر في النقطة نفسها.');
        }
      }
    }
    if (client.areaId != null) {
      final area = await db.query('distribution_areas',
          columns: ['id'],
          where: 'id = ? AND networkId = ?',
          whereArgs: [client.areaId, client.networkId],
          limit: 1);
      if (area.isEmpty) throw StateError('المنطقة غير موجودة في هذه الشبكة.');
    }
    // Older records may have the relationship stored only on devices.clientId
    // (before clients.deviceId was introduced). When editing such a client,
    // a missing deviceId means "keep the existing relationship", not detach
    // it. Once clients.deviceId is populated, passing null remains the
    // explicit way to detach the device.
    Client? previous;
    if (client.id != null) {
      final rows = await db.query('clients',
          where: 'id = ? AND networkId = ?',
          whereArgs: [client.id, client.networkId],
          limit: 1);
      if (rows.isNotEmpty) previous = await _decrypt(rows.first);
    }
    var deviceId = client.deviceId;
    if (client.id != null &&
        deviceId == null &&
        previous?.deviceId == null) {
      final linked = await db.query('devices',
          columns: ['id'],
          where: 'clientId = ? AND networkId = ?',
          whereArgs: [client.id, client.networkId],
          limit: 1);
      if (linked.isNotEmpty) deviceId = (linked.first['id'] as num).toInt();
    }
    if (deviceId != null) {
      final device = await DbHelper.instance.getById(deviceId);
      if (device == null || device.networkId != client.networkId) {
        throw StateError('الجهاز المختار غير موجود في هذه الشبكة.');
      }
      if (device.clientId != null && device.clientId != client.id) {
        throw StateError('هذا الجهاز مرتبط بعميل آخر.');
      }
    }
    final values = <String, Object?>{
      'networkId': client.networkId,
      'pointId': pointId,
      'areaId': client.areaId,
      'deviceId': deviceId,
      'fullName': await CredentialVault.encrypt(name),
      'phone': await CredentialVault.encrypt(client.phone.trim()),
      'connectionType': client.connectionType,
      'switchPort': port,
      'notes': await CredentialVault.encrypt(client.notes.trim()),
    };
    final id = await db.transaction((txn) async {
      late final int clientId;
      if (client.id == null) {
        values['createdAt'] = DateTime.now().toIso8601String();
        clientId = await txn.insert('clients', values);
      } else {
        final count = await txn.update('clients', values,
            where: 'id = ? AND networkId = ?',
            whereArgs: [client.id, client.networkId]);
        if (count == 0) throw StateError('العميل غير موجود في هذه الشبكة.');
        clientId = client.id!;
      }
      await AuditService.log(txn,
          networkId: client.networkId,
          action: client.id == null ? 'create' : 'update',
          entity: 'client',
          entityId: clientId,
          summary: '${client.id == null ? 'إضافة' : 'تعديل'} عميل: $name');
      return clientId;
    });
    await _syncDevices(client.networkId, id, deviceId, name, client.phone.trim());
    return id;
  }

  /// Keeps exactly the chosen device linked to the client and copies the
  /// client's name and phone onto it; any previously linked device is freed.
  Future<void> _syncDevices(int networkId, int clientId, int? deviceId,
      String name, String phone) async {
    final devices = await DbHelper.instance.getAll(networkId: networkId);
    for (final d in devices.where((d) => d.clientId == clientId)) {
      if (d.id != deviceId) {
        await DbHelper.instance
            .update(d.copyWith(clientId: null, customerName: '', phone: ''));
      }
    }
    final linked = devices.where((d) => d.id == deviceId).firstOrNull;
    if (linked != null &&
        (linked.clientId != clientId ||
            linked.customerName != name ||
            linked.phone != phone)) {
      await DbHelper.instance.update(
          linked.copyWith(clientId: clientId, customerName: name, phone: phone));
    }
  }

  Future<void> deleteClient(int id, int networkId) async {
    final db = await _db;
    await db.transaction((txn) async {
      await txn.update('devices', {'clientId': null},
          where: 'clientId = ?', whereArgs: [id]);
      await txn.delete('clients',
          where: 'id = ? AND networkId = ?', whereArgs: [id, networkId]);
      await AuditService.log(txn,
          networkId: networkId,
          action: 'delete',
          entity: 'client',
          entityId: id,
          summary: 'حذف عميل');
    });
    DbHelper.clearCache();
  }
}
