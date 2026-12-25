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
  final String owner;
  final String location;
  final String notes;
  final String createdAt;
  final String updatedAt;
  final String? deletedAt;

  const Network({
    this.id,
    required this.uuid,
    required this.name,
    this.owner = '',
    this.location = '',
    this.notes = '',
    this.createdAt = '',
    this.updatedAt = '',
    this.deletedAt,
  });

  Network copyWith({
    int? id,
    String? name,
    String? owner,
    String? location,
    String? notes,
  }) =>
      Network(
        id: id ?? this.id,
        uuid: uuid,
        name: name ?? this.name,
        owner: owner ?? this.owner,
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
        owner: (m['owner'] ?? '').toString(),
        location: (m['location'] ?? '').toString(),
        notes: (m['notes'] ?? '').toString(),
        createdAt: (m['createdAt'] ?? '').toString(),
        updatedAt: (m['updatedAt'] ?? '').toString(),
        deletedAt: m['deletedAt']?.toString(),
      );

  Map<String, Object?> toMap() => {
        'uuid': uuid,
        'name': name.trim(),
        'owner': owner.trim(),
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
  final int parentId;
  final AreaType areaType;
  final String notes;

  const Area({
    this.id,
    required this.uuid,
    required this.networkId,
    required this.name,
    this.parentId = 0,
    this.areaType = AreaType.main,
    this.notes = '',
  });

  factory Area.fromMap(Map<String, Object?> m) => Area(
        id: asInt(m['id']),
        uuid: (m['uuid'] ?? newUuid()).toString(),
        networkId: asIntOr(m['networkId'], 1),
        name: (m['name'] ?? '').toString(),
        parentId: asIntOr(m['parentId'], 0),
        areaType: AreaType.parse(m['areaType']?.toString()),
        notes: (m['notes'] ?? '').toString(),
      );

  Map<String, Object?> toMap() => {
        'uuid': uuid,
        'networkId': networkId,
        'name': name.trim(),
        'parentId': areaType == AreaType.main ? 0 : parentId,
        'areaType': areaType.db,
        'notes': notes.trim(),
        'updatedAt': nowIso(),
      };
}

enum PlaceType {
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

class Point {
  final int? id;
  final String uuid;
  final int networkId;
  final int? areaId;
  final String name;
  final PlaceType placeType;
  final String location;
  final String notes;

  const Point({
    this.id,
    required this.uuid,
    required this.networkId,
    this.areaId,
    required this.name,
    this.placeType = PlaceType.other,
    this.location = '',
    this.notes = '',
  });

  factory Point.fromMap(Map<String, Object?> m) => Point(
        id: asInt(m['id']),
        uuid: (m['uuid'] ?? newUuid()).toString(),
        networkId: asIntOr(m['networkId'], 1),
        areaId: asInt(m['areaId']),
        name: (m['name'] ?? '').toString(),
        placeType: PlaceType.parse(m['placeType']?.toString()),
        location: (m['location'] ?? '').toString(),
        notes: (m['notes'] ?? '').toString(),
      );

  Map<String, Object?> toMap() => {
        'uuid': uuid,
        'networkId': networkId,
        'areaId': areaId,
        'name': name.trim(),
        'placeType': placeType.db,
        'location': location.trim(),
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
    this.notes = '',
  });

  factory SwitchPort.fromMap(Map<String, Object?> m) => SwitchPort(
        id: asInt(m['id']),
        uuid: (m['uuid'] ?? newUuid()).toString(),
        networkId: asIntOr(m['networkId'], 1),
        pointId: asIntOr(m['pointId'], 0),
        switchAssetId: asIntOr(m['switchAssetId'], 0),
        portNumber: asIntOr(m['portNumber'], 0),
        isUplink: asBool(m['isUplink']),
        deviceId: asInt(m['deviceId']),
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
        'notes': notes.trim(),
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

  static ConnectionType parse(String? value) =>
      values.firstWhere((e) => e.db == value, orElse: () => ConnectionType.wireless);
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
  followUp('محتاج متابعة وسحب', 'يحتاج التواصل مع العميل أو سحب الجهاز.'),
  damaged('تالف', 'الجهاز تالف ويحتاج إصلاحًا أو استبدالًا.');

  final String label;
  final String description;
  const DeviceStatus(this.label, this.description);

  static DeviceStatus parse(String? value) =>
      values.firstWhere((e) => e.name == value, orElse: () => DeviceStatus.monitoring);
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
  'VBNT',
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

  Device copyWith({int? id, int? clientId, bool clearClient = false}) => Device(
        id: id ?? this.id,
        uuid: uuid,
        networkId: networkId,
        kind: kind,
        clientId: clearClient ? null : (clientId ?? this.clientId),
        pointId: pointId,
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

  static MovementType parse(String? value) =>
      values.firstWhere((e) => e.db == value, orElse: () => MovementType.adjustment);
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
