class Client {
  final int? id;
  final int networkId;
  final int? pointId;
  final String fullName;
  final String phone;

  /// `cable` or `wireless`.
  final String connectionType;
  final String switchPort;
  final String notes;

  /// Main or sub-area the client belongs to, and the equipment they use.
  final int? areaId;
  final int? deviceId;

  const Client({
    this.id,
    this.networkId = 1,
    this.pointId,
    required this.fullName,
    this.phone = '',
    this.connectionType = 'wireless',
    this.switchPort = '',
    this.notes = '',
    this.areaId,
    this.deviceId,
  });

  static const connectionLabels = {'cable': 'كابل شبكة', 'wireless': 'لاسلكي'};
  String get connectionLabel => connectionLabels[connectionType] ?? connectionType;

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'networkId': networkId,
        'pointId': pointId,
        'fullName': fullName,
        'phone': phone,
        'connectionType': connectionType,
        'switchPort': switchPort,
        'notes': notes,
        'areaId': areaId,
        'deviceId': deviceId,
      };

  factory Client.fromMap(Map<String, Object?> map) => Client(
        id: (map['id'] as num?)?.toInt(),
        networkId: (map['networkId'] as num?)?.toInt() ?? 1,
        pointId: (map['pointId'] as num?)?.toInt(),
        fullName: (map['fullName'] ?? '').toString(),
        phone: (map['phone'] ?? '').toString(),
        connectionType: (map['connectionType'] ?? 'wireless').toString(),
        switchPort: (map['switchPort'] ?? '').toString(),
        notes: (map['notes'] ?? '').toString(),
        areaId: (map['areaId'] as num?)?.toInt(),
        deviceId: (map['deviceId'] as num?)?.toInt(),
      );
}
