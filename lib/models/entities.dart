import 'dart:math';

/// Record identifiers. Each record keeps an integer id for local ordering and a
/// random UUID that survives backups, restores and future synchronisation.
String newUuid() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

String nowIso() => DateTime.now().toUtc().toIso8601String();

int? asInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString());
}

int asIntOr(dynamic value, int fallback) => asInt(value) ?? fallback;

double asDouble(dynamic value) {
  if (value == null) return 0;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().replaceAll(',', '.')) ?? 0;
}

bool asBool(dynamic value) =>
    value == true || value == 1 || value?.toString() == '1';

// ---------------------------------------------------------------------------
// Network
// ---------------------------------------------------------------------------

class Network {
  final int? id;
  final String uuid;
  final String name;
  final String code;
  final String colorHex;
  final bool isActive;
  final String owner;
  final String phone;
  final String area;
  final String location;
  final String notes;
  final String createdAt;
  final String updatedAt;
  final String? deletedAt;

  const Network({
    this.id,
    required this.uuid,
    required this.name,
    this.code = '',
    this.colorHex = '#0d9488',
    this.isActive = true,
    this.owner = '',
    this.phone = '',
    this.area = '',
    this.location = '',
    this.notes = '',
    this.createdAt = '',
    this.updatedAt = '',
    this.deletedAt,
  });

  Network copyWith({
    int? id,
    String? name,
    String? code,
    String? colorHex,
    bool? isActive,
    String? owner,
    String? phone,
    String? area,
    String? location,
    String? notes,
  }) => Network(
    id: id ?? this.id,
    uuid: uuid,
    name: name ?? this.name,
    code: code ?? this.code,
    colorHex: colorHex ?? this.colorHex,
    isActive: isActive ?? this.isActive,
    owner: owner ?? this.owner,
    phone: phone ?? this.phone,
    area: area ?? this.area,
    location: location ?? this.location,
    notes: notes ?? this.notes,
    createdAt: createdAt,
    updatedAt: updatedAt,
    deletedAt: deletedAt,
  );

  factory Network.fromMap(Map<String, Object?> m) => Network(
    id: asInt(m['id']),
    uuid: (m['uuid'] ?? newUuid()).toString(),
    name: (m['name'] ?? '').toString(),
    code: (m['code'] ?? '').toString().trim().toUpperCase(),
    colorHex: (m['colorHex'] ?? '#0d9488').toString(),
    isActive: m['isActive'] == null ? true : asBool(m['isActive']),
    owner: (m['owner'] ?? '').toString(),
    phone: (m['phone'] ?? '').toString(),
    area: (m['area'] ?? '').toString(),
    location: (m['location'] ?? '').toString(),
    notes: (m['notes'] ?? '').toString(),
    createdAt: (m['createdAt'] ?? '').toString(),
    updatedAt: (m['updatedAt'] ?? '').toString(),
    deletedAt: m['deletedAt']?.toString(),
  );

  Map<String, Object?> toMap() => {
    'uuid': uuid,
    'name': name.trim(),
    'code': code.trim().toUpperCase(),
    'colorHex': colorHex.trim().isEmpty ? '#0d9488' : colorHex.trim(),
    'isActive': isActive ? 1 : 0,
    'owner': owner.trim(),
    'phone': phone.trim(),
    'area': area.trim(),
    'location': location.trim(),
    'notes': notes.trim(),
    'createdAt': createdAt.isEmpty ? nowIso() : createdAt,
    'updatedAt': nowIso(),
  };
}

// ---------------------------------------------------------------------------
// Distribution: areas and points
// ---------------------------------------------------------------------------

enum AreaType {
  main('main', 'رئيسية'),
  sub('sub', 'فرعية');

  final String db;
  final String label;
  const AreaType(this.db, this.label);

  static AreaType parse(String? value) =>
      values.firstWhere((e) => e.db == value, orElse: () => AreaType.main);
}

class Area {
  final int? id;
  final String uuid;
  final int networkId;
  final String name;
  final String code;
  final int parentId;
  final AreaType areaType;
  final String notes;

  const Area({
    this.id,
    required this.uuid,
    required this.networkId,
    required this.name,
    this.code = '',
    this.parentId = 0,
    this.areaType = AreaType.main,
    this.notes = '',
  });

  factory Area.fromMap(Map<String, Object?> m) => Area(
    id: asInt(m['id']),
    uuid: (m['uuid'] ?? newUuid()).toString(),
    networkId: asIntOr(m['networkId'], 1),
    name: (m['name'] ?? '').toString(),
    code: (m['code'] ?? '').toString().trim().toUpperCase(),
    parentId: asIntOr(m['parentId'], 0),
    areaType: AreaType.parse(m['areaType']?.toString()),
    notes: (m['notes'] ?? '').toString(),
  );

  Map<String, Object?> toMap() => {
    'uuid': uuid,
    'networkId': networkId,
    'name': name.trim(),
    'code': code.trim().toUpperCase(),
    'parentId': areaType == AreaType.main ? 0 : parentId,
    'areaType': areaType.db,
    'notes': notes.trim(),
    'updatedAt': nowIso(),
  };
}

enum PlaceType {
  roof('roof', 'سطح'),
  tower('tower', 'برج'),
  house('house', 'منزل'),
  shop('shop', 'محل'),
  pole('pole', 'عمود'),
  other('other', 'أخرى');

  final String db;
  final String label;
  const PlaceType(this.db, this.label);

  static PlaceType parse(String? value) =>
      values.firstWhere((e) => e.db == value, orElse: () => PlaceType.other);
}

/// Place types offered in the point form: سطح / منزل / عمود / أخرى (free text).
const List<PlaceType> placeTypeOptions = [
  PlaceType.roof,
  PlaceType.house,
  PlaceType.pole,
  PlaceType.other,
];

enum PointStatus {
  active('active', 'تعمل'),
  maintenance('maintenance', 'صيانة'),
  down('down', 'متوقفة');

  final String db;
  final String label;
  const PointStatus(this.db, this.label);

  static PointStatus parse(String? value) =>
      values.firstWhere((e) => e.db == value, orElse: () => PointStatus.active);
}

/// Power source options offered for a point (merged from the reference build).
const List<String> powerSourceTypes = [
  'طاقة شمسية',
  'كهرباء عامة',
  'بطارية',
  'مولد',
  'اشتراك',
  previousAreaType,
];

/// Internet (backhaul) source options offered for a point.
const List<String> netSourceTypes = [
  'لاسلكي',
  'كابل شبكة',
  'فايبر',
  'راوتر رئيسي',
  previousAreaType,
];

/// Source option meaning "fed from an earlier distribution area".
const String previousAreaType = 'نقطة توزيع سابقة';

class Point {
  final int? id;
  final String uuid;
  final int networkId;
  final int? areaId;
  final String pointNumber;
  final String name;
  final PlaceType placeType;

  /// Free-text place type written when [placeType] is [PlaceType.other].
  final String placeTypeLabel;
  final String location;
  final PointStatus status;
  final String ownerName;
  final String ownerPhone;
  final String powerSourceType;
  final String powerSourceNote;
  final String netSourceType;
  final String netSourceNote;
  final int? netSourcePointId;
  final int? powerSourcePointId;
  final int? powerSourceAreaId;
  final int? netSourceAreaId;
  final String latitude;
  final String longitude;
  final String notes;

  const Point({
    this.id,
    required this.uuid,
    required this.networkId,
    this.areaId,
    this.pointNumber = '',
    required this.name,
    this.placeType = PlaceType.other,
    this.placeTypeLabel = '',
    this.location = '',
    this.status = PointStatus.active,
    this.ownerName = '',
    this.ownerPhone = '',
    this.powerSourceType = '',
    this.powerSourceNote = '',
    this.netSourceType = '',
    this.netSourceNote = '',
    this.netSourcePointId,
    this.powerSourcePointId,
    this.powerSourceAreaId,
    this.netSourceAreaId,
    this.latitude = '',
    this.longitude = '',
    this.notes = '',
  });

  bool get hasGps => latitude.trim().isNotEmpty && longitude.trim().isNotEmpty;

  /// Human-readable place type: the free text when "أخرى" was chosen.
  String get placeTypeText =>
      placeType == PlaceType.other && placeTypeLabel.trim().isNotEmpty
      ? placeTypeLabel.trim()
      : placeType.label;

  String get displayNumber =>
      pointNumber.trim().isNotEmpty ? pointNumber.trim() : name;

  factory Point.fromMap(Map<String, Object?> m) => Point(
    id: asInt(m['id']),
    uuid: (m['uuid'] ?? newUuid()).toString(),
    networkId: asIntOr(m['networkId'], 1),
    areaId: asInt(m['areaId']),
    pointNumber: (m['pointNumber'] ?? '').toString(),
    name: (m['name'] ?? '').toString(),
    placeType: PlaceType.parse(m['placeType']?.toString()),
    placeTypeLabel: (m['placeTypeLabel'] ?? '').toString(),
    location: (m['location'] ?? '').toString(),
    status: PointStatus.parse(m['status']?.toString()),
    ownerName: (m['ownerName'] ?? '').toString(),
    ownerPhone: (m['ownerPhone'] ?? '').toString(),
    powerSourceType: (m['powerSourceType'] ?? '').toString(),
    powerSourceNote: (m['powerSourceNote'] ?? '').toString(),
    netSourceType: (m['netSourceType'] ?? '').toString(),
    netSourceNote: (m['netSourceNote'] ?? '').toString(),
    netSourcePointId: asInt(m['netSourcePointId']),
    powerSourcePointId: asInt(m['powerSourcePointId']),
    powerSourceAreaId: asInt(m['powerSourceAreaId']),
    netSourceAreaId: asInt(m['netSourceAreaId']),
    latitude: (m['latitude'] ?? '').toString(),
    longitude: (m['longitude'] ?? '').toString(),
    notes: (m['notes'] ?? '').toString(),
  );

  Map<String, Object?> toMap() => {
    'uuid': uuid,
    'networkId': networkId,
    'areaId': areaId,
    'pointNumber': pointNumber.trim(),
    'name': name.trim(),
    'placeType': placeType.db,
    'placeTypeLabel': placeTypeLabel.trim(),
    'location': location.trim(),
    'status': status.db,
    'ownerName': ownerName.trim(),
    'ownerPhone': ownerPhone.trim(),
    'powerSourceType': powerSourceType.trim(),
    'powerSourceNote': powerSourceNote.trim(),
    'netSourceType': netSourceType.trim(),
    'netSourceNote': netSourceNote.trim(),
    'netSourcePointId': netSourcePointId,
    'powerSourcePointId': powerSourcePointId,
    'powerSourceAreaId': powerSourceAreaId,
    'netSourceAreaId': netSourceAreaId,
    'latitude': latitude.trim(),
    'longitude': longitude.trim(),
    'notes': notes.trim(),
    'updatedAt': nowIso(),
  };
}

enum AssetType {
  switch_('switch', 'سويتش'),
  router('router', 'راوتر'),
  accessPoint('ap', 'نقطة وصول'),
  onu('onu', 'مودم/ONU'),
  camera('camera', 'كاميرا'),
  other('other', 'أخرى');

  final String db;
  final String label;
  const AssetType(this.db, this.label);

  static AssetType parse(String? value) =>
      values.firstWhere((e) => e.db == value, orElse: () => AssetType.other);
}

enum AssetCondition {
  good('good', 'جيد'),
  replace('replace', 'يحتاج استبدال'),
  borrowed('borrowed', 'مستعار');

  final String db;
  final String label;
  const AssetCondition(this.db, this.label);

  static AssetCondition parse(String? value) => values.firstWhere(
    (e) => e.db == value,
    orElse: () => AssetCondition.good,
  );
}

/// Equipment installed at a point. When [purchaseId] is set the asset consumes
/// stock from that purchase and every quantity change is written as a stock
/// movement, so point equipment and inventory always reconcile.
class PointAsset {
  final int? id;
  final String uuid;
  final int networkId;
  final int pointId;
  final int? purchaseId;
  final String name;
  final AssetType assetType;
  final String model;
  final double quantity;
  final bool isManual;
  final AssetCondition conditionStatus;
  final String notes;

  const PointAsset({
    this.id,
    required this.uuid,
    required this.networkId,
    required this.pointId,
    this.purchaseId,
    required this.name,
    this.assetType = AssetType.other,
    this.model = '',
    this.quantity = 1,
    this.isManual = false,
    this.conditionStatus = AssetCondition.good,
    this.notes = '',
  });

  factory PointAsset.fromMap(Map<String, Object?> m) => PointAsset(
    id: asInt(m['id']),
    uuid: (m['uuid'] ?? newUuid()).toString(),
    networkId: asIntOr(m['networkId'], 1),
    pointId: asIntOr(m['pointId'], 0),
    purchaseId: asInt(m['purchaseId']),
    name: (m['name'] ?? '').toString(),
    assetType: AssetType.parse(m['assetType']?.toString()),
    model: (m['model'] ?? '').toString(),
    quantity: asDouble(m['quantity']),
    isManual: asBool(m['isManual']),
    conditionStatus: AssetCondition.parse(m['conditionStatus']?.toString()),
    notes: (m['notes'] ?? '').toString(),
  );

  Map<String, Object?> toMap() => {
    'uuid': uuid,
    'networkId': networkId,
    'pointId': pointId,
    'purchaseId': purchaseId,
    'name': name.trim(),
    'assetType': assetType.db,
    'model': model.trim(),
    'quantity': quantity,
    'isManual': isManual ? 1 : 0,
    'conditionStatus': conditionStatus.db,
    'notes': notes.trim(),
    'updatedAt': nowIso(),
  };
}

class SwitchPort {
  final int? id;
  final String uuid;
  final int networkId;
  final int pointId;
  final int switchAssetId;
  final int portNumber;
  final bool isUplink;
  final int? deviceId;
  final int? clientId;
  final String customerName;
  final String modemReference;
  final String notes;

  const SwitchPort({
    this.id,
    required this.uuid,
    required this.networkId,
    required this.pointId,
    required this.switchAssetId,
    required this.portNumber,
    this.isUplink = false,
    this.deviceId,
    this.clientId,
    this.customerName = '',
    this.modemReference = '',
    this.notes = '',
  });

  /// A port counts as occupied when it carries a device, a customer name or
  /// a modem reference (uplinks are infrastructure, not customer ports).
  bool get isOccupied =>
      deviceId != null || clientId != null || customerName.trim().isNotEmpty;

  factory SwitchPort.fromMap(Map<String, Object?> m) => SwitchPort(
    id: asInt(m['id']),
    uuid: (m['uuid'] ?? newUuid()).toString(),
    networkId: asIntOr(m['networkId'], 1),
    pointId: asIntOr(m['pointId'], 0),
    switchAssetId: asIntOr(m['switchAssetId'], 0),
    portNumber: asIntOr(m['portNumber'], 0),
    isUplink: asBool(m['isUplink']),
    deviceId: asInt(m['deviceId']),
    clientId: asInt(m['clientId']),
    customerName: (m['customerName'] ?? '').toString(),
    modemReference: (m['modemReference'] ?? '').toString(),
    notes: (m['notes'] ?? '').toString(),
  );

  Map<String, Object?> toMap() => {
    'uuid': uuid,
    'networkId': networkId,
    'pointId': pointId,
    'switchAssetId': switchAssetId,
    'portNumber': portNumber,
    'isUplink': isUplink ? 1 : 0,
    'deviceId': deviceId,
    'clientId': clientId,
    'customerName': customerName.trim(),
    'modemReference': modemReference.trim(),
    'notes': notes.trim(),
    'updatedAt': nowIso(),
  };
}

/// Links a broadcast device to the switch port (asset) feeding it at a point.
class SwitchBroadcastLink {
  final int? id;
  final String uuid;
  final int networkId;
  final int pointId;
  final int switchAssetId;
  final int deviceId;
  final String notes;

  const SwitchBroadcastLink({
    this.id,
    required this.uuid,
    required this.networkId,
    required this.pointId,
    required this.switchAssetId,
    required this.deviceId,
    this.notes = '',
  });

  factory SwitchBroadcastLink.fromMap(Map<String, Object?> m) =>
      SwitchBroadcastLink(
        id: asInt(m['id']),
        uuid: (m['uuid'] ?? newUuid()).toString(),
        networkId: asIntOr(m['networkId'], 1),
        pointId: asIntOr(m['pointId'], 0),
        switchAssetId: asIntOr(m['switchAssetId'], 0),
        deviceId: asIntOr(m['deviceId'], 0),
        notes: (m['notes'] ?? '').toString(),
      );

  Map<String, Object?> toMap() => {
    'uuid': uuid,
    'networkId': networkId,
    'pointId': pointId,
    'switchAssetId': switchAssetId,
    'deviceId': deviceId,
    'notes': notes.trim(),
    'updatedAt': nowIso(),
  };
}

enum ReadyStatus {
  ready('ready', 'جاهز'),
  installed('installed', 'مركّب');

  final String db;
  final String label;
  const ReadyStatus(this.db, this.label);

  static ReadyStatus parse(String? value) =>
      values.firstWhere((e) => e.db == value, orElse: () => ReadyStatus.ready);
}

/// What a ready unit is: a broadcast device (installed as a device record)
/// or a switch (installed as a point asset carrying its ports).
enum ReadyUnitKind {
  broadcast('broadcast', 'جهاز بث'),
  switch_('switch', 'سويتش');

  final String db;
  final String label;
  const ReadyUnitKind(this.db, this.label);

  static ReadyUnitKind parse(String? value) => values.firstWhere(
    (e) => e.db == value,
    orElse: () => ReadyUnitKind.broadcast,
  );
}

/// One configured unit kept in stock until it is installed. When linked to
/// a purchase ([purchaseId] != null), preparing it deducts one unit from
/// the purchase ledger immediately (see ReadyDeviceService.create), so the
/// purchase balance always matches what is on the shelf. A standalone unit
/// has no purchase and never touches the stock ledger. Deploying creates a
/// point asset (linked ones only) and a device record.
class ReadyDevice {
  final int? id;
  final String uuid;
  final int networkId;
  final int? purchaseId;
  final String ipAddress;
  final String macAddress;
  final String vlanId;
  final BroadcastType broadcastType;

  /// Free-text broadcast type used on the ready-stock screen; when empty the
  /// [broadcastType] enum label is displayed instead.
  final String broadcastTypeLabel;
  final String location;
  final ReadyStatus status;
  final int? pointId;
  final int? assetId;
  final int? deviceId;
  final String createdAt;
  final String notes;

  /// Standalone-unit description used when [purchaseId] is null (shown in
  /// lists instead of a purchase item name) and reused as the device name
  /// when the unit is installed.
  final String deviceLabel;

  /// Manufacturer / model typed for a standalone unit; for linked units
  /// these stay empty and the purchase values are used at deploy time.
  final String manufacturer;
  final String model;

  /// True when one unit was already deducted from [purchaseId] at prepare
  /// time. Legacy rows prepared before that policy was introduced have
  /// this false: they only reserve stock, so deployment still issues the
  /// unit (and deleting them does not refund anything).
  final bool stockDeducted;

  /// Kind of unit: broadcast device or switch (see [ReadyUnitKind]).
  final ReadyUnitKind unitKind;

  const ReadyDevice({
    this.id,
    required this.uuid,
    required this.networkId,
    this.purchaseId,
    this.deviceLabel = '',
    this.manufacturer = '',
    this.model = '',
    this.stockDeducted = false,
    this.unitKind = ReadyUnitKind.broadcast,
    this.ipAddress = '',
    this.macAddress = '',
    this.vlanId = '',
    this.broadcastType = BroadcastType.home,
    this.broadcastTypeLabel = '',
    this.location = '',
    this.status = ReadyStatus.ready,
    this.pointId,
    this.assetId,
    this.deviceId,
    this.createdAt = '',
    this.notes = '',
  });

  bool get isReady => status == ReadyStatus.ready;

  bool get isSwitch => unitKind == ReadyUnitKind.switch_;

  /// Display text for the broadcast type (free text wins over the enum).
  String get broadcastTypeText => broadcastTypeLabel.trim().isNotEmpty
      ? broadcastTypeLabel.trim()
      : broadcastType.label;

  factory ReadyDevice.fromMap(Map<String, Object?> m) => ReadyDevice(
    id: asInt(m['id']),
    uuid: (m['uuid'] ?? newUuid()).toString(),
    networkId: asIntOr(m['networkId'], 1),
    purchaseId: asInt(m['purchaseId']),
    deviceLabel: (m['deviceLabel'] ?? '').toString(),
    manufacturer: (m['manufacturer'] ?? '').toString(),
    model: (m['model'] ?? '').toString(),
    stockDeducted: asBool(m['stockDeducted']),
    unitKind: ReadyUnitKind.parse(m['unitKind']?.toString()),
    ipAddress: (m['ipAddress'] ?? '').toString(),
    macAddress: (m['macAddress'] ?? '').toString(),
    vlanId: (m['vlanId'] ?? '').toString(),
    broadcastType: BroadcastType.parse(m['broadcastType']?.toString()),
    broadcastTypeLabel: (m['broadcastTypeLabel'] ?? '').toString(),
    location: (m['location'] ?? '').toString(),
    status: ReadyStatus.parse(m['status']?.toString()),
    pointId: asInt(m['pointId']),
    assetId: asInt(m['assetId']),
    deviceId: asInt(m['deviceId']),
    createdAt: (m['createdAt'] ?? '').toString(),
    notes: (m['notes'] ?? '').toString(),
  );

  Map<String, Object?> toMap() => {
    'uuid': uuid,
    'networkId': networkId,
    'purchaseId': purchaseId,
    'ipAddress': ipAddress.trim(),
    'macAddress': macAddress.trim(),
    'vlanId': vlanId.trim(),
    'broadcastType': broadcastType.db,
    'broadcastTypeLabel': broadcastTypeLabel.trim(),
    'location': location.trim(),
    'status': status.db,
    'pointId': pointId,
    'assetId': assetId,
    'deviceId': deviceId,
    'createdAt': createdAt.isEmpty ? nowIso() : createdAt,
    'notes': notes.trim(),
    'deviceLabel': deviceLabel.trim(),
    'manufacturer': manufacturer.trim(),
    'model': model.trim(),
    'stockDeducted': stockDeducted ? 1 : 0,
    'unitKind': unitKind.db,
    'updatedAt': nowIso(),
  };
}

// ---------------------------------------------------------------------------
// Clients and devices
// ---------------------------------------------------------------------------

enum ConnectionType {
  wireless('wireless', 'لاسلكي'),
  wired('wired', 'سلكي'),
  fiber('fiber', 'فايبر');

  final String db;
  final String label;
  const ConnectionType(this.db, this.label);

  static ConnectionType parse(String? value) => values.firstWhere(
    (e) => e.db == value,
    orElse: () => ConnectionType.wireless,
  );
}

class Client {
  final int? id;
  final String uuid;
  final int networkId;
  final String fullName;
  final String phone;
  final String altPhone;
  final int? areaId;
  final String address;
  final ConnectionType connectionType;
  final String notes;

  const Client({
    this.id,
    required this.uuid,
    required this.networkId,
    required this.fullName,
    required this.phone,
    this.altPhone = '',
    this.areaId,
    this.address = '',
    this.connectionType = ConnectionType.wireless,
    this.notes = '',
  });

  factory Client.fromMap(Map<String, Object?> m) => Client(
    id: asInt(m['id']),
    uuid: (m['uuid'] ?? newUuid()).toString(),
    networkId: asIntOr(m['networkId'], 1),
    fullName: (m['fullName'] ?? '').toString(),
    phone: (m['phone'] ?? '').toString(),
    altPhone: (m['altPhone'] ?? '').toString(),
    areaId: asInt(m['areaId']),
    address: (m['address'] ?? '').toString(),
    connectionType: ConnectionType.parse(m['connectionType']?.toString()),
    notes: (m['notes'] ?? '').toString(),
  );

  Map<String, Object?> toMap() => {
    'uuid': uuid,
    'networkId': networkId,
    'fullName': fullName.trim(),
    'phone': phone.trim(),
    'altPhone': altPhone.trim(),
    'areaId': areaId,
    'address': address.trim(),
    'connectionType': connectionType.db,
    'notes': notes.trim(),
    'updatedAt': nowIso(),
  };
}

enum DeviceKind {
  broadcast('broadcast', 'جهاز بث', 'أجهزة البث'),
  home('home', 'جهاز منزلي', 'الأجهزة المنزلية');

  final String db;
  final String label;
  final String plural;
  const DeviceKind(this.db, this.label, this.plural);

  static DeviceKind parse(String? value) =>
      values.firstWhere((e) => e.db == value, orElse: () => DeviceKind.home);
}

enum DeviceStatus {
  active('نشط / شغال', 'يعمل حسب آخر متابعة ميدانية.'),
  monitoring('تحت المراقبة', 'حالته غير مؤكدة ويحتاج فحصًا.'),
  stopped('واقف / متوقف', 'متوقف حسب الفحص اليدوي.'),
  followUp('متابعة وسحب', 'يحتاج التواصل مع العميل أو سحب الجهاز.'),
  damaged('تالف', 'الجهاز تالف ويحتاج إصلاحًا أو استبدالًا.');

  final String label;
  final String description;
  const DeviceStatus(this.label, this.description);

  static DeviceStatus parse(String? value) => values.firstWhere(
    (e) => e.name == value,
    orElse: () => DeviceStatus.monitoring,
  );
}

enum BroadcastType {
  home('home', 'منزلي'),
  streets('streets', 'شوارع');

  final String db;
  final String label;
  const BroadcastType(this.db, this.label);

  static BroadcastType parse(String? value) =>
      values.firstWhere((e) => e.db == value, orElse: () => BroadcastType.home);
}

/// Manufacturers offered when adding a broadcast device. `other` lets the
/// owner type a manufacturer that is not listed.
const List<String> broadcastManufacturers = [
  'UBNT',
  'OpenWrt',
  'D-Link',
  'TP-Link',
  'Netis',
];

class Device {
  final int? id;
  final String uuid;
  final int networkId;
  final DeviceKind kind;
  final int? clientId;
  final int? pointId;

  /// Broadcast device this home device is linked to (home devices only).
  final int? broadcastDeviceId;

  /// Customer name copied onto the linked device (home devices only).
  final String clientName;

  /// Customer phone copied onto the linked device (home devices only).
  final String clientPhone;
  final String name;
  final String manufacturer;
  final String deviceType;
  final String model;
  final String macAddress;
  final String ipAddress;
  final String vlanId;
  final BroadcastType broadcastType;
  final String username;
  final String password;
  final String location;
  final String installDate;
  final DeviceStatus status;
  final String lastCheckDate;
  final String notes;

  const Device({
    this.id,
    required this.uuid,
    required this.networkId,
    required this.kind,
    this.clientId,
    this.pointId,
    this.broadcastDeviceId,
    this.clientName = '',
    this.clientPhone = '',
    this.name = '',
    this.manufacturer = '',
    this.deviceType = '',
    this.model = '',
    this.macAddress = '',
    this.ipAddress = '',
    this.vlanId = '',
    this.broadcastType = BroadcastType.home,
    this.username = '',
    this.password = '',
    this.location = '',
    this.installDate = '',
    this.status = DeviceStatus.monitoring,
    this.lastCheckDate = '',
    this.notes = '',
  });

  bool get isBroadcast => kind == DeviceKind.broadcast;

  factory Device.fromMap(Map<String, Object?> m) => Device(
    id: asInt(m['id']),
    uuid: (m['uuid'] ?? newUuid()).toString(),
    networkId: asIntOr(m['networkId'], 1),
    kind: DeviceKind.parse(m['kind']?.toString()),
    clientId: asInt(m['clientId']),
    pointId: asInt(m['pointId']),
    broadcastDeviceId: asInt(m['broadcastDeviceId']),
    clientName: (m['clientName'] ?? '').toString(),
    clientPhone: (m['clientPhone'] ?? '').toString(),
    name: (m['name'] ?? '').toString(),
    manufacturer: (m['manufacturer'] ?? '').toString(),
    deviceType: (m['deviceType'] ?? '').toString(),
    model: (m['model'] ?? '').toString(),
    macAddress: (m['macAddress'] ?? '').toString(),
    ipAddress: (m['ipAddress'] ?? '').toString(),
    vlanId: (m['vlanId'] ?? '').toString(),
    broadcastType: BroadcastType.parse(m['broadcastType']?.toString()),
    username: (m['username'] ?? '').toString(),
    password: (m['password'] ?? '').toString(),
    location: (m['location'] ?? '').toString(),
    installDate: (m['installDate'] ?? '').toString(),
    status: DeviceStatus.parse(m['status']?.toString()),
    lastCheckDate: (m['lastCheckDate'] ?? '').toString(),
    notes: (m['notes'] ?? '').toString(),
  );

  Map<String, Object?> toMap() => {
    'uuid': uuid,
    'networkId': networkId,
    'kind': kind.db,
    'clientId': clientId,
    'pointId': pointId,
    'broadcastDeviceId': broadcastDeviceId,
    'clientName': clientName.trim(),
    'clientPhone': clientPhone.trim(),
    'name': name.trim(),
    'manufacturer': manufacturer.trim(),
    'deviceType': deviceType.trim(),
    'model': model.trim(),
    'macAddress': macAddress.trim(),
    'ipAddress': ipAddress.trim(),
    'vlanId': vlanId.trim(),
    'broadcastType': broadcastType.db,
    'username': username,
    'password': password,
    'location': location.trim(),
    'installDate': installDate.trim(),
    'status': status.name,
    'lastCheckDate': lastCheckDate.trim(),
    'notes': notes.trim(),
    'updatedAt': nowIso(),
  };

  Device copyWith({
    int? id,
    int? clientId,
    bool clearClient = false,
    int? broadcastDeviceId,
    bool clearBroadcast = false,
    String? clientName,
    String? clientPhone,
  }) => Device(
    id: id ?? this.id,
    uuid: uuid,
    networkId: networkId,
    kind: kind,
    clientId: clearClient ? null : (clientId ?? this.clientId),
    pointId: pointId,
    broadcastDeviceId: clearBroadcast
        ? null
        : (broadcastDeviceId ?? this.broadcastDeviceId),
    clientName: clientName ?? this.clientName,
    clientPhone: clientPhone ?? this.clientPhone,
    name: name,
    manufacturer: manufacturer,
    deviceType: deviceType,
    model: model,
    macAddress: macAddress,
    ipAddress: ipAddress,
    vlanId: vlanId,
    broadcastType: broadcastType,
    username: username,
    password: password,
    location: location,
    installDate: installDate,
    status: status,
    lastCheckDate: lastCheckDate,
    notes: notes,
  );
}

// ---------------------------------------------------------------------------
// Money and inventory
// ---------------------------------------------------------------------------

enum Currency {
  yer('YER', 'ريال يمني', 'ر.ي', 0),
  sar('SAR', 'ريال سعودي', 'ر.س', 2),
  usd('USD', 'دولار أمريكي', r'$', 2);

  final String code;
  final String label;
  final String symbol;
  final int decimals;
  const Currency(this.code, this.label, this.symbol, this.decimals);

  static Currency parse(String? value) => values.firstWhere(
    (e) => e.code == value || e.name == value,
    orElse: () => Currency.yer,
  );
}

class Purchase {
  final int? id;
  final String uuid;
  final int networkId;
  final String category;
  final String itemName;
  final String type;
  final String model;
  final double quantity;
  final String unit;
  final double unitPrice;
  final Currency currency;
  final double minQuantity;
  final String invoiceNumber;
  final String supplier;
  final String purchaseDate;
  final String notes;
  final bool isDemo;

  const Purchase({
    this.id,
    required this.uuid,
    required this.networkId,
    required this.category,
    required this.itemName,
    this.type = '',
    this.model = '',
    this.quantity = 0,
    this.unit = 'قطعة',
    this.unitPrice = 0,
    this.currency = Currency.yer,
    this.minQuantity = 0,
    this.invoiceNumber = '',
    this.supplier = '',
    this.purchaseDate = '',
    this.notes = '',
    this.isDemo = false,
  });

  factory Purchase.fromMap(Map<String, Object?> m) => Purchase(
    id: asInt(m['id']),
    uuid: (m['uuid'] ?? newUuid()).toString(),
    networkId: asIntOr(m['networkId'], 1),
    category: (m['category'] ?? '').toString(),
    itemName: (m['itemName'] ?? '').toString(),
    type: (m['type'] ?? '').toString(),
    model: (m['model'] ?? '').toString(),
    quantity: asDouble(m['quantity']),
    unit: (m['unit'] ?? 'قطعة').toString(),
    unitPrice: asDouble(m['unitPrice']),
    currency: Currency.parse(m['currency']?.toString()),
    minQuantity: asDouble(m['minQuantity']),
    invoiceNumber: (m['invoiceNumber'] ?? '').toString(),
    supplier: (m['supplier'] ?? '').toString(),
    purchaseDate: (m['purchaseDate'] ?? '').toString(),
    notes: (m['notes'] ?? '').toString(),
    isDemo: asBool(m['isDemo']),
  );

  Map<String, Object?> toMap() => {
    'uuid': uuid,
    'networkId': networkId,
    'category': category.trim(),
    'itemName': itemName.trim(),
    'type': type.trim(),
    'model': model.trim(),
    'quantity': quantity,
    'unit': unit.trim(),
    'unitPrice': unitPrice,
    'currency': currency.code,
    'minQuantity': minQuantity,
    'invoiceNumber': invoiceNumber.trim(),
    'supplier': supplier.trim(),
    'purchaseDate': purchaseDate.trim(),
    'notes': notes.trim(),
    'isDemo': isDemo ? 1 : 0,
    'updatedAt': nowIso(),
  };
}

enum MovementType {
  receipt('receipt', 'استلام شراء', 1),
  issue('issue', 'صرف', -1),
  return_('return', 'إرجاع', 1),
  transferOut('transfer_out', 'تحويل صادر', -1),
  transferIn('transfer_in', 'تحويل وارد', 1),
  adjustment('adjustment', 'تسوية جرد', 1),
  opening('opening', 'رصيد افتتاحي', 1);

  final String db;
  final String label;

  /// 1 when the quantity is added, -1 when it is removed. Adjustments may
  /// carry either sign; the stored [StockMovement.quantity] is always signed.
  final int direction;
  const MovementType(this.db, this.label, this.direction);

  static MovementType parse(String? value) => values.firstWhere(
    (e) => e.db == value,
    orElse: () => MovementType.adjustment,
  );
}

/// An immutable stock ledger entry. Balances are always derived from these
/// rows, never stored as a mutable counter, so history and stock agree.
class StockMovement {
  final int? id;
  final String uuid;
  final int networkId;
  final int purchaseId;
  final MovementType type;
  final double quantity;
  final double unitCost;
  final Currency currency;
  final int? pointId;
  final int? clientId;
  final int? deviceId;
  final String transferRef;
  final String note;
  final String createdAt;

  const StockMovement({
    this.id,
    required this.uuid,
    required this.networkId,
    required this.purchaseId,
    required this.type,
    required this.quantity,
    this.unitCost = 0,
    this.currency = Currency.yer,
    this.pointId,
    this.clientId,
    this.deviceId,
    this.transferRef = '',
    this.note = '',
    this.createdAt = '',
  });

  /// Positive when stock is added, negative when it is removed.
  double get signedQuantity => quantity;

  factory StockMovement.fromMap(Map<String, Object?> m) => StockMovement(
    id: asInt(m['id']),
    uuid: (m['uuid'] ?? newUuid()).toString(),
    networkId: asIntOr(m['networkId'], 1),
    purchaseId: asIntOr(m['purchaseId'], 0),
    type: MovementType.parse(m['type']?.toString()),
    quantity: asDouble(m['quantity']),
    unitCost: asDouble(m['unitCost']),
    currency: Currency.parse(m['currency']?.toString()),
    pointId: asInt(m['pointId']),
    clientId: asInt(m['clientId']),
    deviceId: asInt(m['deviceId']),
    transferRef: (m['transferRef'] ?? '').toString(),
    note: (m['note'] ?? '').toString(),
    createdAt: (m['createdAt'] ?? '').toString(),
  );

  Map<String, Object?> toMap() => {
    'uuid': uuid,
    'networkId': networkId,
    'purchaseId': purchaseId,
    'type': type.db,
    'quantity': quantity,
    'unitCost': unitCost,
    'currency': currency.code,
    'pointId': pointId,
    'clientId': clientId,
    'deviceId': deviceId,
    'transferRef': transferRef,
    'note': note.trim(),
    'createdAt': createdAt.isEmpty ? nowIso() : createdAt,
    'updatedAt': nowIso(),
  };
}

/// One purchase item together with its derived balance.
class StockItem {
  final Purchase purchase;
  final double balance;
  final double issuedToPoints;
  final double issuedToClients;

  const StockItem({
    required this.purchase,
    required this.balance,
    this.issuedToPoints = 0,
    this.issuedToClients = 0,
  });

  bool get isLow => purchase.minQuantity > 0 && balance <= purchase.minQuantity;
  double get stockValue => balance * purchase.unitPrice;
}
