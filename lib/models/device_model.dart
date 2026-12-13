class Device {
  final int? id;
  final String ssid;
  final String vlanId;
  final String ipAddress;
  final String username;
  final String password;
  final String location;
  final String clientPhone;
  final String deviceType;
  final String installDate;
  final int lastBytesTotal;
  final String lastActiveDate;

  const Device({
    this.id,
    required this.ssid,
    required this.vlanId,
    required this.ipAddress,
    required this.username,
    required this.password,
    required this.location,
    required this.clientPhone,
    required this.deviceType,
    required this.installDate,
    this.lastBytesTotal = 0,
    required this.lastActiveDate,
  });

  Device copyWith({
    int? id,
    String? ssid,
    String? vlanId,
    String? ipAddress,
    String? username,
    String? password,
    String? location,
    String? clientPhone,
    String? deviceType,
    String? installDate,
    int? lastBytesTotal,
    String? lastActiveDate,
  }) {
    return Device(
      id: id ?? this.id,
      ssid: ssid ?? this.ssid,
      vlanId: vlanId ?? this.vlanId,
      ipAddress: ipAddress ?? this.ipAddress,
      username: username ?? this.username,
      password: password ?? this.password,
      location: location ?? this.location,
      clientPhone: clientPhone ?? this.clientPhone,
      deviceType: deviceType ?? this.deviceType,
      installDate: installDate ?? this.installDate,
      lastBytesTotal: lastBytesTotal ?? this.lastBytesTotal,
      lastActiveDate: lastActiveDate ?? this.lastActiveDate,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'ssid': ssid,
      'vlanId': vlanId,
      'ipAddress': ipAddress,
      'username': username,
      'password': password,
      'location': location,
      'clientPhone': clientPhone,
      'deviceType': deviceType,
      'installDate': installDate,
      'lastBytesTotal': lastBytesTotal,
      'lastActiveDate': lastActiveDate,
    };
  }

  factory Device.fromMap(Map<String, dynamic> m) {
    return Device(
      id: m['id'] as int?,
      ssid: (m['ssid'] ?? '') as String,
      vlanId: (m['vlanId'] ?? '') as String,
      ipAddress: (m['ipAddress'] ?? '') as String,
      username: (m['username'] ?? '') as String,
      password: (m['password'] ?? '') as String,
      location: (m['location'] ?? '') as String,
      clientPhone: (m['clientPhone'] ?? '') as String,
      deviceType: (m['deviceType'] ?? '') as String,
      installDate: (m['installDate'] ?? '') as String,
      lastBytesTotal: (m['lastBytesTotal'] ?? 0) as int,
      lastActiveDate: (m['lastActiveDate'] ?? '') as String,
    );
  }

  /// Time elapsed since the last REAL traffic increase (falls back to install date).
  Duration get _sinceActive {
    final base = DateTime.tryParse(lastActiveDate) ??
        DateTime.tryParse(installDate) ??
        DateTime.now();
    final diff = DateTime.now().difference(base);
    return diff.isNegative ? Duration.zero : diff;
  }

  int get daysSinceActive => _sinceActive.inDays;

  bool isIdle(int thresholdDays) =>
      _sinceActive > Duration(days: thresholdDays);

  DateTime? get lastActive => DateTime.tryParse(lastActiveDate);
}
