enum DeviceStatus { active, monitoring, stopped, followUp, damaged }

enum BroadcastType { home, streets }

extension BroadcastTypeLabel on BroadcastType {
  String get label => this == BroadcastType.home ? 'منزلي' : 'شوارع';
}

const Object _keep = Object();

class Device {
  final int? id;
  final int networkId;
  final String ipAddress;
  final String macAddress;
  final BroadcastType broadcastType;
  final String vlanId;
  final String customerName;
  final String phone;
  final String location;
  final String model;
  final String password;
  final String installDate;
  final DeviceStatus status;
  final String notes;

  /// ISO date of the last status change; empty for rows created before v11.
  final String statusChangedAt;

  /// Distribution point (site) and client this device belongs to, if any.
  final int? pointId;
  final int? clientId;

  /// Equipment type (router, switch, access point...) and its given name.
  final String deviceType;
  final String deviceName;

  const Device({
    this.id,
    this.networkId = 1,
    required this.ipAddress,
    this.macAddress = '',
    this.broadcastType = BroadcastType.home,
    required this.vlanId,
    required this.customerName,
    required this.phone,
    required this.location,
    required this.model,
    this.password = '',
    required this.installDate,
    this.status = DeviceStatus.monitoring,
    this.notes = '',
    this.statusChangedAt = '',
    this.pointId,
    this.clientId,
    this.deviceType = '',
    this.deviceName = '',
  });

  Device copyWith({
    int? id,
    int? networkId,
    String? ipAddress,
    String? macAddress,
    BroadcastType? broadcastType,
    String? vlanId,
    String? customerName,
    String? phone,
    String? location,
    String? model,
    String? password,
    String? installDate,
    DeviceStatus? status,
    String? notes,
    String? statusChangedAt,
    Object? pointId = _keep,
    Object? clientId = _keep,
    String? deviceType,
    String? deviceName,
  }) =>
      Device(
        id: id ?? this.id,
        networkId: networkId ?? this.networkId,
        ipAddress: ipAddress ?? this.ipAddress,
        macAddress: macAddress ?? this.macAddress,
        broadcastType: broadcastType ?? this.broadcastType,
        vlanId: vlanId ?? this.vlanId,
        customerName: customerName ?? this.customerName,
        phone: phone ?? this.phone,
        location: location ?? this.location,
        model: model ?? this.model,
        password: password ?? this.password,
        installDate: installDate ?? this.installDate,
        status: status ?? this.status,
        notes: notes ?? this.notes,
        statusChangedAt: statusChangedAt ?? this.statusChangedAt,
        pointId: identical(pointId, _keep) ? this.pointId : pointId as int?,
        clientId: identical(clientId, _keep) ? this.clientId : clientId as int?,
        deviceType: deviceType ?? this.deviceType,
        deviceName: deviceName ?? this.deviceName,
      );

  /// Best label for lists: the given name, else the client, else the model.
  String get displayName => deviceName.isNotEmpty
      ? deviceName
      : customerName.isNotEmpty
          ? customerName
          : model;

  /// The date the device entered its current state (falls back to install date).
  DateTime? get stateSince =>
      DateTime.tryParse(statusChangedAt) ?? DateTime.tryParse(installDate);

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'networkId': networkId,
        // Keep legacy columns so existing SQLite databases upgrade in place.
        'ssid': '',
        'vlanId': vlanId,
        'ipAddress': ipAddress,
        'macAddress': macAddress,
        'broadcastType': broadcastType.name,
        'username': customerName,
        'password': password,
        'location': location,
        'clientPhone': phone,
        'deviceType': model,
        'installDate': installDate,
        'lastBytesTotal': 0,
        'lastActiveDate': '',
        'status': status.name,
        'notes': notes,
        'statusChangedAt': statusChangedAt,
        'pointId': pointId,
        'clientId': clientId,
        'equipmentType': deviceType,
        'deviceName': deviceName,
      };

  factory Device.fromMap(Map<String, dynamic> map) {
    final storedStatus =
        (map['status'] ?? DeviceStatus.monitoring.name).toString();
    final status = DeviceStatus.values.firstWhere(
      (value) => value.name == storedStatus,
      orElse: () => DeviceStatus.monitoring,
    );
    final broadcastType = BroadcastType.values.firstWhere(
      (value) => value.name == (map['broadcastType'] ?? '').toString(),
      orElse: () => BroadcastType.home,
    );
    final storedIp = (map['ipAddress'] ?? '').toString();
    return Device(
      id: map['id'] as int?,
      networkId: (map['networkId'] as num?)?.toInt() ?? 1,
      // ssid/modemId fallback supports rows before the v4 migration.
      ipAddress: storedIp.isNotEmpty
          ? storedIp
          : (map['ssid'] ?? map['modemId'] ?? '').toString(),
      macAddress: (map['macAddress'] ?? '').toString(),
      broadcastType: broadcastType,
      vlanId: (map['vlanId'] ?? '').toString(),
      customerName: (map['username'] ?? map['customerName'] ?? '').toString(),
      phone: (map['clientPhone'] ?? map['phone'] ?? '').toString(),
      location: (map['location'] ?? '').toString(),
      model: (map['deviceType'] ?? map['model'] ?? '').toString(),
      password: (map['password'] ?? '').toString(),
      installDate: (map['installDate'] ?? '').toString(),
      status: status,
      notes: (map['notes'] ?? '').toString(),
      statusChangedAt: (map['statusChangedAt'] ?? '').toString(),
      pointId: (map['pointId'] as num?)?.toInt(),
      clientId: (map['clientId'] as num?)?.toInt(),
      deviceType: (map['equipmentType'] ?? '').toString(),
      deviceName: (map['deviceName'] ?? '').toString(),
    );
  }
}
