import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:sqflite/sqflite.dart';

import '../models/entities.dart';
import 'audit.dart';
import 'credential_vault.dart';
import 'db.dart';

class ImportReport {
  final int networks;
  final int areas;
  final int points;
  final int clients;
  final int devices;
  final int purchases;
  final int assets;
  final List<String> warnings;
  const ImportReport({
    this.networks = 0,
    this.areas = 0,
    this.points = 0,
    this.clients = 0,
    this.devices = 0,
    this.purchases = 0,
    this.assets = 0,
    this.warnings = const [],
  });

  String get summary =>
      '$networks شبكة، $clients عميل، $devices جهاز، $points نقطة، '
      '$areas منطقة، $purchases مشتريات، $assets أصل';
}

/// Converts a decrypted 1.x SQLite database into the 2.0.0 schema. The target
/// database is cleared inside one transaction; any failure rolls back.
/// [dataKey] must already be adopted by [CredentialVault.instance].
class LegacyImporter {
  LegacyImporter._();
  static final instance = LegacyImporter._();

  Future<ImportReport> import(Uint8List legacyBytes, SecretKey dataKey) async {
    final temp = File(
      '${Directory.systemTemp.path}/'
      'makari_legacy_${DateTime.now().microsecondsSinceEpoch}.db',
    );
    await temp.writeAsBytes(legacyBytes, flush: true);
    Database? legacy;
    try {
      legacy = await databaseFactory.openDatabase(
        temp.path,
        options: OpenDatabaseOptions(readOnly: true),
      );
      final version =
          (await legacy.rawQuery('PRAGMA user_version')).first.values.first
              as int;
      if (version < 9) {
        throw StateError(
          'إصدار النسخة القديمة ($version) أقدم من الإصدارات المدعومة للاستيراد.',
        );
      }
      final tables = (await legacy.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table'",
      )).map((r) => r['name'].toString()).toSet();
      if (!tables.containsAll(['networks', 'devices', 'purchases'])) {
        throw const FormatException(
          'قاعدة البيانات القديمة لا تحتوي جداول التطبيق المتوقعة.',
        );
      }
      return await _convert(legacy, tables, dataKey);
    } finally {
      if (legacy != null) await legacy.close();
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<String> _dec(SecretKey key, Object? value) =>
      CredentialVault.decryptLegacyValue(key, (value ?? '').toString());

  Future<ImportReport> _convert(
    Database legacy,
    Set<String> tables,
    SecretKey key,
  ) async {
    final networks = await legacy.query('networks', orderBy: 'id');
    final areas = tables.contains('distribution_areas')
        ? await legacy.query('distribution_areas', orderBy: 'id')
        : const <Map<String, Object?>>[];
    final points = tables.contains('distribution_points')
        ? await legacy.query('distribution_points', orderBy: 'id')
        : const <Map<String, Object?>>[];
    final purchases = await legacy.query('purchases', orderBy: 'id');
    final clients = tables.contains('clients')
        ? await legacy.query('clients', orderBy: 'id')
        : const <Map<String, Object?>>[];
    final devices = await legacy.query('devices', orderBy: 'id');
    final assets = tables.contains('point_assets')
        ? await legacy.query('point_assets', orderBy: 'id')
        : const <Map<String, Object?>>[];
    final ports = tables.contains('switch_ports')
        ? await legacy.query('switch_ports', orderBy: 'id')
        : const <Map<String, Object?>>[];
    final usages = tables.contains('material_usages')
        ? await legacy.query('material_usages', orderBy: 'id')
        : const <Map<String, Object?>>[];
    final photos = tables.contains('device_photos')
        ? await legacy.query('device_photos', orderBy: 'id')
        : const <Map<String, Object?>>[];
    final audit = tables.contains('audit_log')
        ? await legacy.query('audit_log', orderBy: 'id', limit: 1000)
        : const <Map<String, Object?>>[];

    final warnings = <String>[];
    final db = await MakariDb.instance.database;
    var areaCount = 0,
        pointCount = 0,
        clientCount = 0,
        deviceCount = 0,
        purchaseCount = 0,
        assetCount = 0,
        networkCount = 0;

    await db.transaction((txn) async {
      for (final table in [
        'attachments',
        'ready_devices',
        'switch_broadcast_links',
        'switch_ports',
        'point_assets',
        'stock_movements',
        'purchases',
        'devices',
        'clients',
        'points',
        'areas',
        'alerts_state',
        'networks',
        'sync_changes',
        'audit_log',
      ]) {
        await txn.delete(table);
      }

      final networkMap = <int, int>{};
      final usedNames = <String>{};
      final usedCodes = <String>{};
      for (final row in networks) {
        final oldId = asIntOr(row['id'], 1);
        var name = (row['name'] ?? 'شبكة').toString().trim();
        if (name.isEmpty) name = 'شبكة $oldId';
        var candidate = name;
        var suffix = 2;
        while (usedNames.contains(candidate.toLowerCase())) {
          candidate = '$name ($suffix)';
          suffix++;
        }
        usedNames.add(candidate.toLowerCase());
        final owner = await _dec(key, row['phone']);
        // Reference-build identity fields when the legacy row carries them.
        var code = (row['code'] ?? '').toString().trim().toUpperCase();
        if (code.isEmpty) {
          code = oldId == 1 && name.contains('مكاري')
              ? 'MKR'
              : 'N${String.fromCharCode(65 + (oldId % 26))}${oldId % 26}';
        }
        if (!RegExp(r'^[A-Z]{3,4}$').hasMatch(code) ||
            usedCodes.contains(code)) {
          code = 'X$oldId${String.fromCharCode(65 + (oldId % 26))}';
        }
        usedCodes.add(code);
        final id = await txn.insert(
          'networks',
          Network(
            uuid: newUuid(),
            name: candidate,
            code: code,
            colorHex: (row['colorHex'] ?? '#0d9488').toString(),
            isActive: row['isActive'] == null ? true : asBool(row['isActive']),
            owner: owner,
            area: (row['area'] ?? '').toString(),
            createdAt: (row['createdAt'] ?? '').toString().isEmpty
                ? nowIso()
                : row['createdAt'].toString(),
          ).toMap(),
        );
        networkMap[oldId] = id;
      }
      networkCount = networkMap.length;
      if (networkMap.isEmpty) {
        networkMap[1] = await txn.insert(
          'networks',
          Network(uuid: newUuid(), name: 'شبكتي', createdAt: nowIso()).toMap(),
        );
      }
      int net(int? old) => networkMap[old] ?? networkMap.values.first;

      final areaMap = <int, int>{};
      for (final row in areas) {
        final id = await txn.insert(
          'areas',
          Area(
            uuid: newUuid(),
            networkId: net(asInt(row['networkId'])),
            name: (row['name'] ?? '').toString(),
            parentId: asIntOr(row['parentId'], 0),
            areaType: AreaType.parse(row['areaType']?.toString()),
          ).toMap(),
        );
        areaMap[asIntOr(row['id'], 0)] = id;
        areaCount++;
      }
      // Remap parents now that new ids are known.
      final newAreas = await txn.query('areas', columns: ['id', 'parentId']);
      for (final row in newAreas) {
        final oldParent = asIntOr(row['parentId'], 0);
        if (oldParent != 0) {
          await txn.update(
            'areas',
            {'parentId': areaMap[oldParent] ?? 0},
            where: 'id = ?',
            whereArgs: [row['id']],
          );
        }
      }

      final pointMap = <int, int>{};
      final usedPointNames = <String>{};
      for (final row in points) {
        final networkId = net(asInt(row['networkId']));
        var name = (row['name'] ?? '').toString().trim();
        if (name.isEmpty) name = 'نقطة ${row['id']}';
        var candidate = name;
        var suffix = 2;
        while (usedPointNames.contains(
          '$networkId:${candidate.toLowerCase()}',
        )) {
          candidate = '$name ($suffix)';
          suffix++;
        }
        usedPointNames.add('$networkId:${candidate.toLowerCase()}');
        final id = await txn.insert(
          'points',
          Point(
            uuid: newUuid(),
            networkId: networkId,
            areaId: areaMap[asInt(row['areaId'])],
            pointNumber: (row['pointNumber'] ?? '').toString(),
            name: candidate,
            placeType: PlaceType.parse(row['placeType']?.toString()),
            location: (row['location'] ?? '').toString(),
            status: PointStatus.parse(row['status']?.toString()),
            ownerName: (row['ownerName'] ?? '').toString(),
            ownerPhone: (row['ownerPhone'] ?? '').toString(),
            powerSourceType: (row['powerSourceType'] ?? '').toString(),
            powerSourceNote: (row['powerSourceNote'] ?? '').toString(),
            netSourceType: (row['netSourceType'] ?? '').toString(),
            netSourceNote: (row['netSourceNote'] ?? '').toString(),
            netSourcePointId: pointMap[asInt(row['netSourcePointId'])],
            powerSourceAreaId: areaMap[asInt(row['powerSourceAreaId'])],
            netSourceAreaId: areaMap[asInt(row['netSourceAreaId'])],
            latitude: (row['latitude'] ?? '').toString(),
            longitude: (row['longitude'] ?? '').toString(),
            notes: (row['notes'] ?? '').toString(),
          ).toMap(),
        );
        pointMap[asIntOr(row['id'], 0)] = id;
        pointCount++;
      }
      // Second pass: point/area source references may point forward, so they
      // can only be remapped once every new point id is known. Remapping uses
      // the legacy ids stored on the source rows; self and cross-network
      // references are dropped instead of corrupting the data.
      for (final row in points) {
        final newId = pointMap[asIntOr(row['id'], 0)];
        if (newId == null) continue;
        final networkId = net(asInt(row['networkId']));
        final updates = <String, Object?>{};
        final oldSourcePoint = asInt(row['netSourcePointId']);
        if (oldSourcePoint != null && oldSourcePoint != asIntOr(row['id'], 0)) {
          final targetId = pointMap[oldSourcePoint];
          if (targetId != null && targetId != newId) {
            final target = await txn.query(
              'points',
              columns: ['id'],
              where: 'id = ? AND networkId = ? AND deletedAt IS NULL',
              whereArgs: [targetId, networkId],
              limit: 1,
            );
            if (target.isNotEmpty) updates['netSourcePointId'] = targetId;
          }
        }
        final oldPowerPoint = asInt(row['powerSourcePointId']);
        if (oldPowerPoint != null && oldPowerPoint != asIntOr(row['id'], 0)) {
          final targetId = pointMap[oldPowerPoint];
          if (targetId != null && targetId != newId) {
            final target = await txn.query(
              'points',
              columns: ['id'],
              where: 'id = ? AND networkId = ? AND deletedAt IS NULL',
              whereArgs: [targetId, networkId],
              limit: 1,
            );
            if (target.isNotEmpty) updates['powerSourcePointId'] = targetId;
          }
        }
        for (final column in const ['powerSourceAreaId', 'netSourceAreaId']) {
          final oldAreaId = asInt(row[column]);
          if (oldAreaId == null) continue;
          final targetId = areaMap[oldAreaId];
          if (targetId == null) continue;
          final target = await txn.query(
            'areas',
            columns: ['id'],
            where: 'id = ? AND networkId = ? AND deletedAt IS NULL',
            whereArgs: [targetId, networkId],
            limit: 1,
          );
          if (target.isNotEmpty) updates[column] = targetId;
        }
        if (updates.isNotEmpty) {
          await txn.update(
            'points',
            updates,
            where: 'id = ?',
            whereArgs: [newId],
          );
        }
      }

      final purchaseMap = <int, int>{};
      for (final row in purchases) {
        final networkId = net(asInt(row['networkId']));
        final quantity =
            double.tryParse((row['quantity'] ?? '0').toString()) ?? 0;
        final unitPrice =
            double.tryParse(
              (row['unitPrice'] ?? row['meterPrice'] ?? '0').toString(),
            ) ??
            0;
        final minQuantity =
            double.tryParse((row['minimumQuantity'] ?? '0').toString()) ?? 0;
        final itemName = (row['type'] ?? row['model'] ?? row['category'] ?? '')
            .toString();
        final id = await txn.insert(
          'purchases',
          Purchase(
            uuid: newUuid(),
            networkId: networkId,
            category: (row['category'] ?? 'أخرى').toString(),
            itemName: itemName.isEmpty ? 'مشتريات ${row['id']}' : itemName,
            model: (row['model'] ?? '').toString(),
            quantity: quantity < 0 ? 0 : quantity,
            unitPrice: unitPrice < 0 ? 0 : unitPrice,
            currency: Currency.yer,
            minQuantity: minQuantity < 0 ? 0 : minQuantity,
            invoiceNumber: (row['invoiceNumber'] ?? '').toString(),
            purchaseDate: (row['purchaseDate'] ?? '').toString(),
            notes: (row['notes'] ?? '').toString(),
            isDemo: asBool(row['isDemo']),
          ).toMap(),
        );
        purchaseMap[asIntOr(row['id'], 0)] = id;
        purchaseCount++;
        if (quantity > 0) {
          await txn.insert(
            'stock_movements',
            StockMovement(
              uuid: newUuid(),
              networkId: networkId,
              purchaseId: id,
              type: MovementType.opening,
              quantity: quantity,
              unitCost: unitPrice,
              currency: Currency.yer,
              note: 'رصيد افتتاحي (ترحيل من الإصدار 1.x)',
              createdAt: nowIso(),
            ).toMap(),
          );
        }
      }
      for (final row in usages) {
        final oldPurchase = asInt(row['purchaseId']);
        final purchaseId = purchaseMap[oldPurchase];
        final quantity =
            double.tryParse((row['quantityUsed'] ?? '0').toString()) ?? 0;
        if (purchaseId == null || quantity <= 0) continue;
        final purchaseRows = await txn.query(
          'purchases',
          columns: ['networkId'],
          where: 'id = ?',
          whereArgs: [purchaseId],
          limit: 1,
        );
        if (purchaseRows.isEmpty) continue;
        final networkId = asIntOr(purchaseRows.first['networkId'], 0);
        await txn.insert(
          'stock_movements',
          StockMovement(
            uuid: newUuid(),
            networkId: networkId,
            purchaseId: purchaseId,
            type: MovementType.issue,
            quantity: -quantity,
            note: 'صرف سابق (ترحيل): ${row['location'] ?? ''}',
            createdAt: (row['usedAt'] ?? '').toString().isEmpty
                ? nowIso()
                : row['usedAt'].toString(),
          ).toMap(),
        );
      }

      final clientMap = <int, int>{};
      final clientsByNetwork = <int, Map<String, int>>{};
      for (final row in clients) {
        final networkId = net(asInt(row['networkId']));
        final name = (await _dec(key, row['fullName'])).trim();
        final phone = (await _dec(key, row['phone'])).trim();
        final notes = (await _dec(key, row['notes'])).trim();
        final phoneHash = await CredentialVault.blindIndexWith(
          key,
          'client.phone',
          phone,
        );
        final id = await txn.insert(
          'clients',
          Client(
            uuid: newUuid(),
            networkId: networkId,
            fullName: name.isEmpty ? 'عميل ${row['id']}' : name,
            phone: phone,
            altPhone: '',
            areaId: areaMap[asInt(row['areaId'])],
            address: (row['switchPort'] ?? '').toString().isEmpty
                ? ''
                : 'منفذ: ${row['switchPort']}',
            connectionType: ConnectionType.parse(
              row['connectionType']?.toString(),
            ),
            notes: notes,
          ).toMap()..['phoneHash'] = phoneHash,
        );
        clientMap[asIntOr(row['id'], 0)] = id;
        if (phoneHash.isNotEmpty) {
          (clientsByNetwork[networkId] ??= {})[phoneHash] = id;
        }
        clientCount++;
      }

      final deviceMap = <int, int>{};
      for (final row in devices) {
        final networkId = net(asInt(row['networkId']));
        final customerName = (await _dec(
          key,
          row['username'] ?? row['customerName'],
        )).trim();
        final phone = (await _dec(
          key,
          row['clientPhone'] ?? row['phone'],
        )).trim();
        final password = await _dec(key, row['password']);
        final notes = await _dec(key, row['notes']);
        var clientId = clientMap[asInt(row['clientId'])];
        final phoneHash = await CredentialVault.blindIndexWith(
          key,
          'client.phone',
          phone,
        );
        if (clientId == null && phoneHash.isNotEmpty) {
          final existing = clientsByNetwork[networkId]?[phoneHash];
          if (existing != null) {
            clientId = existing;
          } else {
            clientId = await txn.insert(
              'clients',
              Client(
                uuid: newUuid(),
                networkId: networkId,
                fullName: customerName.isEmpty ? 'عميل $phone' : customerName,
                phone: phone,
              ).toMap()..['phoneHash'] = phoneHash,
            );
            (clientsByNetwork[networkId] ??= {})[phoneHash] = clientId;
            clientCount++;
          }
        }
        if (clientId == null) {
          clientId = await txn.insert(
            'clients',
            Client(
              uuid: newUuid(),
              networkId: networkId,
              fullName: customerName.isEmpty ? 'عميل غير معروف' : customerName,
              phone: '',
            ).toMap(),
          );
          clientCount++;
        }
        final mac = (row['macAddress'] ?? '').toString();
        final ip = (row['ipAddress'] ?? '').toString();
        final name = (row['deviceName'] ?? '').toString().trim();
        final deviceType = (row['equipmentType'] ?? row['deviceType'] ?? '')
            .toString();
        final id = await txn.insert(
          'devices',
          Device(
            uuid: newUuid(),
            networkId: networkId,
            kind: DeviceKind.home,
            clientId: clientId,
            pointId: pointMap[asInt(row['pointId'])],
            name: name.isEmpty ? deviceType : name,
            deviceType: deviceType,
            model: deviceType,
            macAddress: mac,
            ipAddress: ip,
            vlanId: (row['vlanId'] ?? '').toString(),
            broadcastType: BroadcastType.parse(
              row['broadcastType']?.toString(),
            ),
            username: await CredentialVault.encryptWith(key, customerName),
            password: await CredentialVault.encryptWith(key, password),
            location: (row['location'] ?? '').toString(),
            installDate: (row['installDate'] ?? '').toString(),
            status: DeviceStatus.parse(row['status']?.toString()),
            lastCheckDate:
                (row['statusChangedAt'] ?? row['lastActiveDate'] ?? '')
                    .toString(),
            notes: notes,
          ).toMap(),
        );
        deviceMap[asIntOr(row['id'], 0)] = id;
        deviceCount++;
      }

      for (final row in assets) {
        final pointId = pointMap[asInt(row['pointId'])];
        if (pointId == null) {
          warnings.add('أصل بدون نقطة تم تجاهله: ${row['name']}');
          continue;
        }
        await txn.insert(
          'point_assets',
          PointAsset(
            uuid: newUuid(),
            networkId: net(asInt(row['networkId'])),
            pointId: pointId,
            name: (row['name'] ?? row['type'] ?? 'أصل').toString(),
            assetType: AssetType.parse(row['assetType']?.toString()),
            model: (row['model'] ?? row['type'] ?? '').toString(),
            quantity: double.tryParse((row['quantity'] ?? '1').toString()) ?? 1,
            isManual: true,
            conditionStatus: AssetCondition.parse(
              row['conditionStatus']?.toString(),
            ),
            notes: '${row['notes'] ?? ''} (ترحيل يدوي)'.trim(),
          ).toMap(),
        );
        assetCount++;
      }

      for (final row in ports) {
        final pointId = pointMap[asInt(row['pointId'])];
        final assetId = asInt(row['switchAssetId']);
        if (pointId == null || assetId == null) continue;
        final match = await txn.query(
          'point_assets',
          columns: ['id'],
          where: 'pointId = ?',
          limit: 1,
          whereArgs: [pointId],
        );
        if (match.isEmpty) continue;
        final portNumber = asInt(row['portNumber']) ?? 0;
        if (portNumber <= 0) continue;
        try {
          await txn.insert(
            'switch_ports',
            SwitchPort(
              uuid: newUuid(),
              networkId: net(asInt(row['networkId'])),
              pointId: pointId,
              switchAssetId: asIntOr(match.first['id'], 0),
              portNumber: portNumber,
              isUplink: asBool(row['isUplink']),
              deviceId: deviceMap[asInt(row['deviceId'])],
              customerName: (row['customerName'] ?? '').toString(),
              modemReference: (row['modemReference'] ?? '').toString(),
              notes: (row['notes'] ?? '').toString(),
            ).toMap(),
          );
        } catch (_) {
          warnings.add('تعارض منفذ $portNumber تم تجاهله.');
        }
      }

      for (final row in photos) {
        final deviceId = deviceMap[asInt(row['deviceId'])];
        final data = row['data'];
        if (deviceId == null || data is! List<int>) continue;
        try {
          final clear = await CredentialVault.decryptBytesWith(key, data);
          final encrypted = await CredentialVault.instance.encryptBytes(clear);
          await txn.insert('attachments', {
            'networkId': net(asInt(row['networkId'])),
            'entityType': 'device',
            'entityId': deviceId,
            'note': 'صورة من الإصدار السابق',
            'data': encrypted,
            'createdAt': (row['createdAt'] ?? '').toString().isEmpty
                ? nowIso()
                : row['createdAt'].toString(),
          });
        } catch (_) {
          warnings.add('صورة جهاز تعذر فك تشفيرها.');
        }
      }

      for (final row in audit) {
        await txn.insert('audit_log', {
          'networkId': net(asInt(row['networkId'])),
          'at': (row['at'] ?? '').toString(),
          'action': (row['action'] ?? '').toString(),
          'entity': (row['entity'] ?? '').toString(),
          'entityId': null,
          'summary': '${row['summary'] ?? ''} (من الإصدار السابق)'.trim(),
        });
      }
      await txn.execute(
        "DELETE FROM sqlite_sequence WHERE name NOT IN ('meta')",
      );
      await Audit.log(
        txn,
        networkId: networkMap.values.first,
        action: 'import',
        entity: 'backup',
        summary: 'استيراد نسخة من الإصدار 1.x',
      );
    });
    AppEvents.notify();
    return ImportReport(
      networks: networkCount,
      areas: areaCount,
      points: pointCount,
      clients: clientCount,
      devices: deviceCount,
      purchases: purchaseCount,
      assets: assetCount,
      warnings: warnings,
    );
  }
}
