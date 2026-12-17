enum DeviceStatus { active, monitoring, stopped, followUp, damaged }

class Device {
  final int? id;
  final String ipAddress;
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
    required this.ipAddress,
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
        // Keep legacy columns so existing SQLite databases upgrade in place.
        'ssid': '',
        'vlanId': vlanId,
        'ipAddress': ipAddress,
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
    final storedIp = (map['ipAddress'] ?? '').toString();
    return Device(
      id: map['id'] as int?,
      // ssid/modemId fallback supports rows before the v4 migration.
      ipAddress: storedIp.isNotEmpty
          ? storedIp
          : (map['ssid'] ?? map['modemId'] ?? '').toString(),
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
