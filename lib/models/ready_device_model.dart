class ReadyDevice {
  final int? id;
  final int networkId;
  final int purchaseId;
  final String ipAddress;
  final String macAddress;
  final String vlanId;
  final String broadcastType;
  final String notes;

  const ReadyDevice({
    this.id,
    this.networkId = 1,
    required this.purchaseId,
    this.ipAddress = '',
    this.macAddress = '',
    this.vlanId = '',
    this.broadcastType = '',
    this.notes = '',
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'networkId': networkId,
        'purchaseId': purchaseId,
        'ipAddress': ipAddress,
        'macAddress': macAddress,
        'vlanId': vlanId,
        'broadcastType': broadcastType,
        'notes': notes,
      };
}
