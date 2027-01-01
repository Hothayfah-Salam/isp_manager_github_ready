import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../core/audit.dart';
import '../core/credential_vault.dart';
import '../core/db.dart';
import '../models/entities.dart';
import '../utils/validators.dart' as v;

class DeviceRow {
  final Device device;
  final String clientName;
  final String clientPhone;
  final String pointName;
  final String broadcastDeviceName;
  final String broadcastDeviceIp;
  final String areaName;
  const DeviceRow(
    this.device,
    this.clientName,
    this.clientPhone,
    this.pointName,
    this.broadcastDeviceName, [
    this.broadcastDeviceIp = '',
    this.areaName = '',
  ]);
}

class DeviceFilter {
  final DeviceKind? kind;
  final DeviceStatus? status;
  final int? pointId;
  final int? clientId;
  final int? broadcastDeviceId;
  final String search;
  final String manufacturer;
  const DeviceFilter({
    this.kind,
    this.status,
    this.pointId,
    this.clientId,
    this.broadcastDeviceId,
    this.search = '',
    this.manufacturer = '',
  });
}

class Attachment {
  final int id;
  final int entityId;
  final String entityType;
  final String note;
  final String createdAt;
  const Attachment(
    this.id,
    this.entityId,
    this.entityType,
    this.note,
    this.createdAt,
  );
}

class DeviceService {
  DeviceService._();
  static final instance = DeviceService._();

  CredentialVault get _vault => CredentialVault.instance;
  Future<Database> get _db => MakariDb.instance.database;

  Future<List<DeviceRow>> list(int networkId, DeviceFilter filter) async {
    final db = await _db;
    final where = <String>['d.networkId = ?', 'd.deletedAt IS NULL'];
    final args = <Object?>[networkId];
    if (filter.kind != null) {
      where.add('d.kind = ?');
      args.add(filter.kind!.db);
    }
    if (filter.status != null) {
      where.add('d.status = ?');
      args.add(filter.status!.name);
    }
    if (filter.pointId != null) {
      // A device also belongs to the point whose switch port carries it
      // (linked by device, or by its client) even when its own pointId is
      // still empty.
      where.add(
        '(d.pointId = ? OR EXISTS (SELECT 1 FROM switch_ports sp '
        'WHERE sp.pointId = ? AND sp.deletedAt IS NULL '
        'AND (sp.deviceId = d.id OR (d.clientId IS NOT NULL AND sp.clientId = d.clientId))))',
      );
      args.addAll([filter.pointId, filter.pointId]);
    }
    if (filter.clientId != null) {
      where.add('d.clientId = ?');
      args.add(filter.clientId);
    }
    if (filter.broadcastDeviceId != null) {
      where.add('d.broadcastDeviceId = ?');
      args.add(filter.broadcastDeviceId);
    }
    if (filter.manufacturer.isNotEmpty) {
      if (filter.manufacturer == 'UBNT') {
        // Older rows saved before the VBNT->UBNT rename still match.
        where.add("(d.manufacturer = ? OR d.manufacturer = 'VBNT')");
        args.add('UBNT');
      } else {
        where.add('d.manufacturer = ?');
        args.add(filter.manufacturer);
      }
    }
    final q = filter.search.trim();
    if (q.isNotEmpty) {
      where.add(
        '(d.name LIKE ? OR d.model LIKE ? OR d.ipAddress LIKE ? '
        'OR d.macAddress LIKE ? OR d.vlanId LIKE ? OR c.fullName LIKE ? '
        'OR c.phone LIKE ? OR p.name LIKE ? OR d.location LIKE ? '
        'OR d.manufacturer LIKE ? OR d.deviceType LIKE ? '
        'OR d.clientName LIKE ? OR d.clientPhone LIKE ? '
        'OR b.name LIKE ? OR b.model LIKE ? OR b.ipAddress LIKE ? '
        'OR b.macAddress LIKE ? OR b.manufacturer LIKE ? OR b.deviceType LIKE ? '
        'OR ca.name LIKE ? OR pa.name LIKE ? OR pp.name LIKE ? '
        'OR pp.pointNumber LIKE ?)',
      );
      // 13 device/client/point fields + 6 broadcast-device fields + 2 area
      // fields + 2 effective-port-point fields: one placeholder each.
      args.addAll(List.filled(23, '%$q%'));
    }
    final rows = await db.rawQuery('''
      SELECT d.*, COALESCE(c.fullName, d.clientName, '') AS clientName,
             COALESCE(c.phone, d.clientPhone, '') AS clientPhone,
             COALESCE(p.name, pp.name, '') AS pointName,
             COALESCE(b.name, b.model, b.ipAddress, '') AS broadcastDeviceName,
             COALESCE(b.ipAddress, '') AS broadcastDeviceIp,
             CASE
               WHEN ca.id IS NULL THEN ''
               WHEN pa.id IS NULL THEN ca.name
               ELSE pa.name || ' / ' || ca.name
             END AS areaName
      FROM devices d
      LEFT JOIN clients c ON c.id = d.clientId
      LEFT JOIN points p ON p.id = d.pointId
      LEFT JOIN switch_ports sp ON sp.deletedAt IS NULL
        AND (sp.deviceId = d.id OR (d.clientId IS NOT NULL AND sp.clientId = d.clientId))
      LEFT JOIN points pp ON pp.id = sp.pointId AND pp.deletedAt IS NULL
      LEFT JOIN devices b ON b.id = d.broadcastDeviceId AND b.deletedAt IS NULL
      LEFT JOIN areas ca ON ca.id = c.areaId AND ca.deletedAt IS NULL
      LEFT JOIN areas pa ON pa.id = ca.parentId AND pa.deletedAt IS NULL
      WHERE ${where.join(' AND ')}
      GROUP BY d.id
      ORDER BY d.kind DESC, d.name COLLATE NOCASE, d.ipAddress
    ''', args);
    return rows
        .map(
          (r) => DeviceRow(
            Device.fromMap(r),
            (r['clientName'] ?? '').toString(),
            (r['clientPhone'] ?? '').toString(),
            (r['pointName'] ?? '').toString(),
            (r['broadcastDeviceName'] ?? '').toString(),
            (r['broadcastDeviceIp'] ?? '').toString(),
            (r['areaName'] ?? '').toString(),
          ),
        )
        .toList();
  }

  Future<Device?> get(int id) async {
    final db = await _db;
    final rows = await db.query(
      'devices',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : _decrypt(Device.fromMap(rows.first));
  }

  Future<Device> _decrypt(Device device) async {
    return Device.fromMap({
      ...device.toMap(),
      'id': device.id,
      'username': await _vault.decrypt(device.username),
      'password': await _vault.decrypt(device.password),
      'updatedAt': '',
    });
  }

  Future<String> revealPassword(Device device) async {
    final fresh = device.id == null
        ? device
        : (await get(device.id!)) ?? device;
    return fresh.password;
  }

  /// Normalises and validates a device before it is written.
  ///
  /// Empty IP/MAC values are accepted (imported devices may be incomplete and
  /// completed later from the edit screen); only a non-empty value with a bad
  /// format is rejected. A home device may also have no client yet.
  Future<Device> prepare(Device device) async {
    final mac = v.normalizeMac(device.macAddress);
    if (mac == null) {
      throw ArgumentError(
        v.validateMac(device.macAddress) ?? 'عنوان MAC غير صالح.',
      );
    }
    final ip = v.normalizeIp(device.ipAddress);
    if (ip == null) {
      throw ArgumentError(
        v.validateIp(device.ipAddress) ?? 'عنوان IP غير صالح.',
      );
    }
    if (v.validateVlan(device.vlanId) != null) {
      throw ArgumentError(v.validateVlan(device.vlanId)!);
    }
    if (device.kind == DeviceKind.broadcast && device.clientId != null) {
      throw ArgumentError('جهاز البث لا يُنسب إلى عميل.');
    }
    if (device.broadcastDeviceId != null) {
      if (device.kind != DeviceKind.home) {
        throw ArgumentError('ربط جهاز البث متاح للأجهزة المنزلية فقط.');
      }
      if (device.broadcastDeviceId == device.id) {
        throw ArgumentError('لا يمكن ربط الجهاز بنفسه.');
      }
    }
    final db = await _db;
    // Keep the entered device number as the device name. Client fields below
    // are only a linked snapshot and must never rename the physical device.
    final effectiveName = device.name.trim();
    var effectiveClientName = device.clientName.trim();
    var effectiveClientPhone = device.clientPhone.trim();
    if (device.kind == DeviceKind.home && device.clientId != null) {
      final owner = await db.query(
        'clients',
        columns: ['fullName', 'phone'],
        where: 'id = ? AND networkId = ? AND deletedAt IS NULL',
        whereArgs: [device.clientId, device.networkId],
        limit: 1,
      );
      if (owner.isNotEmpty) {
        effectiveClientName = (owner.first['fullName'] ?? '').toString().trim();
        effectiveClientPhone = (owner.first['phone'] ?? '').toString().trim();
      }
    }
    if (device.clientId != null) {
      final owner = await db.query(
        'clients',
        where: 'id = ? AND networkId = ? AND deletedAt IS NULL',
        whereArgs: [device.clientId, device.networkId],
        limit: 1,
      );
      if (owner.isEmpty) throw ArgumentError('العميل المحدد غير موجود.');
    }
    if (device.broadcastDeviceId != null) {
      final linked = await db.query(
        'devices',
        where:
            "id = ? AND networkId = ? AND kind = 'broadcast' AND deletedAt IS NULL",
        whereArgs: [device.broadcastDeviceId, device.networkId],
        limit: 1,
      );
      if (linked.isEmpty) {
        throw ArgumentError('جهاز البث المرتبط غير موجود في هذه الشبكة.');
      }
    }
    if (device.pointId != null) {
      final point = await db.query(
        'points',
        where: 'id = ? AND networkId = ? AND deletedAt IS NULL',
        whereArgs: [device.pointId, device.networkId],
        limit: 1,
      );
      if (point.isEmpty) throw ArgumentError('النقطة المحددة غير موجودة.');
    }
    return Device.fromMap({
      ...device.toMap(),
      'id': device.id,
      'uuid': device.uuid,
      'name': effectiveName,
      'clientName': effectiveClientName,
      'clientPhone': effectiveClientPhone,
      'manufacturer': device.manufacturer == 'VBNT'
          ? 'UBNT'
          : device.manufacturer,
      'macAddress': mac,
      'ipAddress': ip,
      'vlanId': device.vlanId.trim(),
      'username': device.username,
      'password': device.password,
    });
  }

  Future<int> save(Device device) async {
    final prepared = await prepare(device);
    final map = prepared.toMap();
    map['username'] = await _vault.encrypt(prepared.username);
    map['password'] = await _vault.encrypt(prepared.password);
    final db = await _db;
    final id = await db.transaction((txn) async {
      int id;
      if (prepared.id == null) {
        id = await txn.insert('devices', map);
      } else {
        id = prepared.id!;
        await txn.update('devices', map, where: 'id = ?', whereArgs: [id]);
      }
      await Audit.log(
        txn,
        networkId: prepared.networkId,
        action: prepared.id == null ? 'create' : 'update',
        entity: 'device',
        entityId: id,
        summary:
            '${prepared.id == null ? 'إضافة' : 'تعديل'} '
            '${prepared.kind.label} ${displayName(prepared)}',
      );
      return id;
    });
    AppEvents.notify();
    return id;
  }

  static String displayName(Device device) {
    final name = device.name.trim();
    // Older home-device forms stored the device number in deviceType while
    // using the customer's name as the row name. Prefer that number.
    if (device.kind == DeviceKind.home &&
        device.deviceType.trim().isNotEmpty &&
        (device.name.trim().isEmpty ||
            device.name.trim() == device.clientName.trim())) {
      return device.deviceType.trim();
    }
    if (name.isNotEmpty) return name;
    if (device.model.trim().isNotEmpty) return device.model.trim();
    if (device.ipAddress.isNotEmpty) return device.ipAddress;
    return 'بدون اسم';
  }

  Future<void> changeStatus(
    Device device,
    DeviceStatus status, {
    String note = '',
  }) async {
    final id = device.id;
    if (id == null) return;
    final db = await _db;
    await db.transaction((txn) async {
      await txn.update(
        'devices',
        {
          'status': status.name,
          'lastCheckDate': nowIso(),
          'updatedAt': nowIso(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      await Audit.log(
        txn,
        networkId: device.networkId,
        action: 'status',
        entity: 'device',
        entityId: id,
        summary:
            'تغيير حالة ${displayName(device)} إلى ${status.label}'
            '${note.trim().isEmpty ? '' : ' — $note'}',
      );
    });
    AppEvents.notify();
  }

  Future<void> markChecked(Device device, {String note = ''}) async {
    final id = device.id;
    if (id == null) return;
    final db = await _db;
    await db.transaction((txn) async {
      await txn.update(
        'devices',
        {'lastCheckDate': nowIso(), 'updatedAt': nowIso()},
        where: 'id = ?',
        whereArgs: [id],
      );
      await Audit.log(
        txn,
        networkId: device.networkId,
        action: 'check',
        entity: 'device',
        entityId: id,
        summary:
            'تسجيل فحص ${displayName(device)}'
            '${note.trim().isEmpty ? '' : ' — $note'}',
      );
    });
    AppEvents.notify();
  }

  /// Deletes a device and releases its switch port. Attachments are removed
  /// with it because they belong to the record.
  Future<void> delete(Device device) async {
    final id = device.id;
    if (id == null) return;
    final db = await _db;
    await db.transaction((txn) async {
      final linked =
          Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COUNT(*) FROM devices WHERE broadcastDeviceId = ? AND deletedAt IS NULL',
              [id],
            ),
          ) ??
          0;
      if (linked > 0) {
        throw StateError(
          'جهاز البث مرتبط بـ $linked جهاز منزلي. فكّ ارتباطها أو احذفها أولًا.',
        );
      }
      await txn.update(
        'switch_ports',
        {'deviceId': null, 'updatedAt': nowIso()},
        where: 'deviceId = ?',
        whereArgs: [id],
      );
      await txn.delete(
        'attachments',
        where: "entityType = 'device' AND entityId = ?",
        whereArgs: [id],
      );
      await txn.delete('devices', where: 'id = ?', whereArgs: [id]);
      await Audit.log(
        txn,
        networkId: device.networkId,
        action: 'delete',
        entity: 'device',
        entityId: id,
        summary: 'حذف ${device.kind.label} ${displayName(device)}',
      );
    });
    AppEvents.notify();
  }

  // -- Attachments (photos, scanned receipts) ------------------------------

  Future<int> addAttachment({
    required String entityType,
    required int entityId,
    required int networkId,
    required Uint8List bytes,
    String note = '',
  }) async {
    if (bytes.length > 4 * 1024 * 1024) {
      throw ArgumentError('حجم الصورة يتجاوز الحد الأقصى (4 ميجابايت).');
    }
    if (entityType == 'device') {
      final existing = await attachments(entityType, entityId);
      if (existing.length >= 12) {
        throw StateError(
          'وصلت صور هذا الجهاز إلى الحد الأقصى (12 صورة). احذف صورة أولًا.',
        );
      }
    }
    final encrypted = await _vault.encryptBytes(bytes);
    final db = await _db;
    final id = await db.insert('attachments', {
      'networkId': networkId,
      'entityType': entityType,
      'entityId': entityId,
      'note': note.trim(),
      'data': encrypted,
      'createdAt': nowIso(),
    });
    await Audit.log(
      db,
      networkId: networkId,
      action: 'attach',
      entity: entityType,
      entityId: entityId,
      summary: 'إضافة صورة مرفقة',
    );
    AppEvents.notify();
    return id;
  }

  Future<List<Attachment>> attachments(String entityType, int entityId) async {
    final db = await _db;
    final rows = await db.query(
      'attachments',
      where: 'entityType = ? AND entityId = ?',
      whereArgs: [entityType, entityId],
      orderBy: 'id DESC',
    );
    return rows
        .map(
          (r) => Attachment(
            asIntOr(r['id'], 0),
            asIntOr(r['entityId'], 0),
            (r['entityType'] ?? '').toString(),
            (r['note'] ?? '').toString(),
            (r['createdAt'] ?? '').toString(),
          ),
        )
        .toList();
  }

  Future<Uint8List> attachmentBytes(int id) async {
    final db = await _db;
    final rows = await db.query(
      'attachments',
      columns: ['data'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return _vault.decryptBytes(rows.first['data'] as List<int>);
  }

  Future<void> deleteAttachment(int id, {required int networkId}) async {
    final db = await _db;
    await db.delete('attachments', where: 'id = ?', whereArgs: [id]);
    await Audit.log(
      db,
      networkId: networkId,
      action: 'attach_delete',
      entity: 'attachment',
      entityId: id,
      summary: 'حذف صورة مرفقة',
    );
    AppEvents.notify();
  }
}
