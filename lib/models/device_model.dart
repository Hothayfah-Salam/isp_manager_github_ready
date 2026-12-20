enum DeviceStatus { active, monitoring, stopped, followUp, damaged }

enum BroadcastType { home, streets }

extension BroadcastTypeLabel on BroadcastType {
  String get label => this == BroadcastType.home ? 'منزلي' : 'شوارع';
}

class Device {
  final int? id;
  final int networkId;
  final int? siteId;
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

  const Device({
    this.id,
    this.networkId = 1,
    this.siteId,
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
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'networkId': networkId,
        'siteId': siteId,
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
      siteId: (map['siteId'] as num?)?.toInt(),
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
    );
  }
}
