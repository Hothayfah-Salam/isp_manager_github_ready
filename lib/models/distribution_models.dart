// Typed views over the distribution tables. The service layer still returns
// decrypted maps (older screens use them); new code reads through these.

int? _int(Object? v) => (v as num?)?.toInt();
String _str(Object? v) => (v ?? '').toString();

class DistributionArea {
  final int id;
  final int networkId;
  final int? parentId;
  final String name;
  final String areaType;
  const DistributionArea({
    required this.id,
    required this.networkId,
    required this.parentId,
    required this.name,
    required this.areaType,
  });
  factory DistributionArea.fromMap(Map<String, Object?> m) => DistributionArea(
        id: _int(m['id'])!,
        networkId: _int(m['networkId']) ?? 1,
        parentId: _int(m['parentId']),
        name: _str(m['name']),
        areaType: _str(m['areaType']),
      );
}

class DistributionPoint {
  final int id;
  final int networkId;
  final int? areaId;
  final String pointNumber;
  final String name;
  final String placeType;
  final String location;
  final String notes;
  final String siteCode;
  final String regionCode;
  final String ownerName;
  final String ownerPhone;
  final double? latitude;
  final double? longitude;
  final String powerSourceType;
  final String powerSourceNote;
  final String netSourceType;
  final int? netSourceSiteId;
  final String netSourceNote;
  final String status;
  const DistributionPoint({
    required this.id,
    required this.networkId,
    required this.areaId,
    required this.pointNumber,
    required this.name,
    required this.placeType,
    required this.location,
    required this.notes,
    this.siteCode = '',
    this.regionCode = '',
    this.ownerName = '',
    this.ownerPhone = '',
    this.latitude,
    this.longitude,
    this.powerSourceType = '',
    this.powerSourceNote = '',
    this.netSourceType = '',
    this.netSourceSiteId,
    this.netSourceNote = '',
    this.status = 'active',
  });
  factory DistributionPoint.fromMap(Map<String, Object?> m) =>
      DistributionPoint(
        id: _int(m['id'])!,
        networkId: _int(m['networkId']) ?? 1,
        areaId: _int(m['areaId']),
        pointNumber: _str(m['pointNumber']),
        name: _str(m['name']),
        placeType: _str(m['placeType']),
        location: _str(m['location']),
        notes: _str(m['notes']),
        siteCode: _str(m['siteCode'] ?? m['pointNumber']),
        regionCode: _str(m['regionCode']),
        ownerName: _str(m['ownerName']),
        ownerPhone: _str(m['ownerPhone']),
        latitude: (m['latitude'] as num?)?.toDouble(),
        longitude: (m['longitude'] as num?)?.toDouble(),
        powerSourceType: _str(m['powerSourceType']),
        powerSourceNote: _str(m['powerSourceNote']),
        netSourceType: _str(m['netSourceType']),
        netSourceSiteId: _int(m['netSourceSiteId']),
        netSourceNote: _str(m['netSourceNote']),
        status: _str(m['status']),
      );
}

class PointAsset {
  final int id;
  final int networkId;
  final int pointId;
  final String assetType;
  final String name;
  final String type;
  final String model;
  final double quantity;
  final String notes;
  final int? purchaseId;
  const PointAsset({
    required this.id,
    required this.networkId,
    required this.pointId,
    required this.assetType,
    required this.name,
    required this.type,
    required this.model,
    required this.quantity,
    required this.notes,
    required this.purchaseId,
  });
  bool get isSwitch => assetType == 'switch';
  factory PointAsset.fromMap(Map<String, Object?> m) => PointAsset(
        id: _int(m['id'])!,
        networkId: _int(m['networkId']) ?? 1,
        pointId: _int(m['pointId'])!,
        assetType: _str(m['assetType']),
        name: _str(m['name']),
        type: _str(m['type']),
        model: _str(m['model']),
        quantity: (m['quantity'] as num?)?.toDouble() ?? 0,
        notes: _str(m['notes']),
        purchaseId: _int(m['purchaseId']),
      );
}

class SwitchPort {
  final int id;
  final int switchAssetId;
  final int portNumber;
  final bool isUplink;
  final String customerName;
  final String modemReference;
  final int? deviceId;
  final String notes;
  const SwitchPort({
    required this.id,
    required this.switchAssetId,
    required this.portNumber,
    required this.isUplink,
    required this.customerName,
    required this.modemReference,
    required this.deviceId,
    required this.notes,
  });
  bool get isAssigned =>
      deviceId != null || customerName.isNotEmpty || modemReference.isNotEmpty;
  bool get isFree => !isUplink && !isAssigned;
  factory SwitchPort.fromMap(Map<String, Object?> m) => SwitchPort(
        id: _int(m['id'])!,
        switchAssetId: _int(m['switchAssetId'])!,
        portNumber: _int(m['portNumber']) ?? 0,
        isUplink: (m['isUplink'] as num? ?? 0) == 1,
        customerName: _str(m['customerName']),
        modemReference: _str(m['modemReference']),
        deviceId: _int(m['deviceId']),
        notes: _str(m['notes']),
      );
}

class BroadcastLink {
  final int id;
  final int switchAssetId;
  final int deviceId;
  final String notes;
  const BroadcastLink({
    required this.id,
    required this.switchAssetId,
    required this.deviceId,
    required this.notes,
  });
  factory BroadcastLink.fromMap(Map<String, Object?> m) => BroadcastLink(
        id: _int(m['id'])!,
        switchAssetId: _int(m['switchAssetId'])!,
        deviceId: _int(m['deviceId'])!,
        notes: _str(m['notes']),
      );
}

/// One stock line consumed by a point (device, switch, cable or box).
class PointMaterialLine {
  final int pointId;
  final int assetId;
  final String assetName;
  final String assetType;
  final double quantity;
  final String unit;
  final double cost;
  final String currency;
  const PointMaterialLine({
    required this.pointId,
    required this.assetId,
    required this.assetName,
    required this.assetType,
    required this.quantity,
    required this.unit,
    required this.cost,
    required this.currency,
  });
}

/// Port usage of one switch (the uplink port is not counted as assignable).
class SwitchOccupancy {
  final int pointId;
  final String pointName;
  final int switchId;
  final String switchName;
  final int assignable;
  final int used;
  const SwitchOccupancy({
    required this.pointId,
    required this.pointName,
    required this.switchId,
    required this.switchName,
    required this.assignable,
    required this.used,
  });
  int get free => assignable - used;
  double get ratio => assignable <= 0 ? 1 : used / assignable;
}
