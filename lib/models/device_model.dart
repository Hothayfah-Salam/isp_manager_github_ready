enum DeviceStatus { active, maintenance, monitoring, stopped, followUp, damaged }

enum BroadcastType { home, streets }

extension BroadcastTypeLabel on BroadcastType {
  String get label => this == BroadcastType.home ? 'منزلي' : 'شوارع';
}

class Device {
  final int? id;
  final int networkId;
  final int? siteId;
  final int? clientId;
  final String deviceType;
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

  const Device({
    this.id,
    this.networkId = 1,
    this.siteId,
    this.clientId,
    this.deviceType = '',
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
  });

  Device copyWith({
    int? id,
    int? networkId,
    int? siteId,
    int? clientId,
    String? deviceType,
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
  }) =>
      Device(
        id: id ?? this.id,
        networkId: networkId ?? this.networkId,
        siteId: siteId ?? this.siteId,
        clientId: clientId ?? this.clientId,
        deviceType: deviceType ?? this.deviceType,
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
      );

  /// The date the device entered its current state (falls back to install date).
  DateTime? get stateSince =>
      DateTime.tryParse(statusChangedAt) ?? DateTime.tryParse(installDate);

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'networkId': networkId,
        'siteId': siteId,
        'clientId': clientId,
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
        'deviceType': deviceType.isEmpty ? model : deviceType,
        'modelName': model,
        'installDate': installDate,
        'lastBytesTotal': 0,
        'lastActiveDate': '',
        'status': status.name,
        'notes': notes,
        'statusChangedAt': statusChangedAt,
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
    final storedModel = (map['modelName'] ?? '').toString();
    return Device(
      id: map['id'] as int?,
      networkId: (map['networkId'] as num?)?.toInt() ?? 1,
      siteId: (map['siteId'] as num?)?.toInt(),
      clientId: (map['clientId'] as num?)?.toInt(),
      deviceType: (map['deviceType'] ?? '').toString(),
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
      model: storedModel.isNotEmpty
          ? storedModel
          : (map['model'] ?? map['deviceType'] ?? '').toString(),
      password: (map['password'] ?? '').toString(),
      installDate: (map['installDate'] ?? '').toString(),
      status: status,
      notes: (map['notes'] ?? '').toString(),
      statusChangedAt: (map['statusChangedAt'] ?? '').toString(),
    );
  }
}
