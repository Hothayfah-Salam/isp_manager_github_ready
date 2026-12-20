import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'audit_service.dart';
import 'credential_vault.dart';
import 'db_helper.dart';

class ClientService {
  ClientService._();
  static final instance = ClientService._();
  Future<Database> get _db async => DbHelper.instance.database;

  Future<List<Map<String, Object?>>> getClients(int networkId) async {
    final db = await _db;
    final rows = await db.rawQuery('''
      SELECT clients.*, distribution_points.name AS siteName
      FROM clients
      LEFT JOIN distribution_points ON distribution_points.id = clients.siteId
      WHERE clients.networkId = ?
      ORDER BY clients.id DESC
    ''', [networkId]);
    final result = <Map<String, Object?>>[];
    for (final source in rows) {
      final row = Map<String, Object?>.from(source);
      for (final field in const ['fullName', 'phone', 'switchPort', 'notes', 'siteName']) {
        row[field] = await CredentialVault.decrypt('${row[field] ?? ''}');
      }
      result.add(row);
    }
    return result;
  }

  Future<int> saveClient({
    int? id,
    required int networkId,
    required int siteId,
    required String fullName,
    required String phone,
    required String connectionType,
    String switchPort = '',
    String notes = '',
  }) async {
    final name = fullName.trim();
    final port = switchPort.trim();
    if (name.isEmpty) throw ArgumentError('اسم العميل مطلوب.');
    if (!const {'wired', 'wireless'}.contains(connectionType)) {
      throw ArgumentError('نوع الاتصال غير صالح.');
    }
    final db = await _db;
    final site = await db.query('distribution_points', columns: ['id'],
        where: 'id = ? AND networkId = ?', whereArgs: [siteId, networkId], limit: 1);
    if (site.isEmpty) throw StateError('نقطة البث المختارة لا تتبع الشبكة المحددة.');
    final values = <String, Object?>{
      'networkId': networkId,
      'siteId': siteId,
      'fullName': await CredentialVault.encrypt(name),
      'phone': await CredentialVault.encrypt(phone.trim()),
      'connectionType': connectionType,
      'switchPort': await CredentialVault.encrypt(port),
      'notes': await CredentialVault.encrypt(notes.trim()),
    };
    return db.transaction((txn) async {
      if (port.isNotEmpty) {
        final existing = await txn.query('clients',
            columns: ['id', 'switchPort'],
            where: 'networkId = ? AND siteId = ?${id == null ? '' : ' AND id != ?'}',
            whereArgs: [networkId, siteId, if (id != null) id]);
        for (final row in existing) {
          final savedPort = await CredentialVault.decrypt('${row['switchPort'] ?? ''}');
          if (savedPort.trim().toLowerCase() == port.toLowerCase()) {
            throw StateError('رقم منفذ السويتش مستخدم بالفعل في نقطة البث هذه.');
          }
        }
      }
      final clientId = id == null
          ? await txn.insert('clients', values)
          : (await txn.update('clients', values,
                      where: 'id = ? AND networkId = ?', whereArgs: [id, networkId]) >
                  0
              ? id
              : throw StateError('العميل غير موجود.'));
      await AuditService.log(txn,
          networkId: networkId,
          action: id == null ? 'create' : 'update',
          entity: 'client',
          entityId: clientId,
          summary: '${id == null ? 'إضافة' : 'تعديل'} سجل عميل');
      return clientId;
    });
  }

  Future<void> deleteClient(int id, int networkId) async {
    final db = await _db;
    await db.transaction((txn) async {
      final linked = await txn.query('devices', columns: ['id'],
          where: 'clientId = ? AND networkId = ?', whereArgs: [id, networkId], limit: 1);
      if (linked.isNotEmpty) throw StateError('لا يمكن حذف عميل مرتبط بجهاز. افصل الجهاز أولًا.');
      await txn.delete('clients', where: 'id = ? AND networkId = ?', whereArgs: [id, networkId]);
      await AuditService.log(txn, networkId: networkId, action: 'delete', entity: 'client', entityId: id, summary: 'حذف سجل عميل');
    });
  }
}
