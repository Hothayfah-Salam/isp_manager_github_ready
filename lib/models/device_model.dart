enum DeviceStatus { active, monitoring, stopped, followUp, damaged }

enum BroadcastType { home, streets }

String broadcastTypeText(BroadcastType type) =>
    type == BroadcastType.home ? 'منزلي' : 'شوارع';

class Device {
  final int? id;
  final String ipAddress;
  final String vlanId;
  final String customerName;
  final String phone;
  final String location;
  final String model;
  final String macAddress;
  final BroadcastType broadcastType;
  final String password;
  final String installDate;
  final DeviceStatus status;
  final String notes;

  const Device({
    this.id,
    required this.ipAddress,
    this.vlanId = '',
    required this.customerName,
    required this.phone,
    required this.location,
    required this.model,
    this.macAddress = '',
    this.broadcastType = BroadcastType.home,
    this.password = '',
    required this.installDate,
    this.status = DeviceStatus.monitoring,
    this.notes = '',
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'ssid': '', 'vlanId': vlanId, 'ipAddress': ipAddress,
        'username': customerName, 'password': password, 'location': location,
        'clientPhone': phone, 'deviceType': model, 'macAddress': macAddress,
        'broadcastType': broadcastType.name, 'installDate': installDate,
        'lastBytesTotal': 0, 'lastActiveDate': '', 'status': status.name,
        'notes': notes,
      };

  factory Device.fromMap(Map<String, dynamic> map) {
    final storedStatus = (map['status'] ?? DeviceStatus.monitoring.name).toString();
    final status = DeviceStatus.values.firstWhere((v) => v.name == storedStatus,
        orElse: () => DeviceStatus.monitoring);
    final storedBroadcast = (map['broadcastType'] ?? BroadcastType.home.name).toString();
    final broadcast = BroadcastType.values.firstWhere((v) => v.name == storedBroadcast,
        orElse: () => BroadcastType.home);
    final storedIp = (map['ipAddress'] ?? '').toString();
    return Device(
      id: map['id'] as int?,
      ipAddress: storedIp.isNotEmpty ? storedIp : (map['ssid'] ?? map['modemId'] ?? '').toString(),
      vlanId: (map['vlanId'] ?? '').toString(),
      customerName: (map['username'] ?? map['customerName'] ?? '').toString(),
      phone: (map['clientPhone'] ?? map['phone'] ?? '').toString(),
      location: (map['location'] ?? '').toString(),
      model: (map['deviceType'] ?? map['model'] ?? '').toString(),
      macAddress: (map['macAddress'] ?? map['mac'] ?? '').toString(),
      broadcastType: broadcast,
      password: (map['password'] ?? '').toString(),
      installDate: (map['installDate'] ?? '').toString(),
      status: status,
      notes: (map['notes'] ?? '').toString(),
    );
  }
}
