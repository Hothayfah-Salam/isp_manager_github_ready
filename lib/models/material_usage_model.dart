class MaterialUsage {
  final int? id;
  final int networkId;
  final int purchaseId;
  final String quantityUsed;
  final String usedAt;
  final String location;
  final String notes;
  final int? pointId;
  final int? assetId;

  const MaterialUsage({
    this.id,
    this.networkId = 1,
    required this.purchaseId,
    required this.quantityUsed,
    this.usedAt = '',
    this.location = '',
    this.notes = '',
    this.pointId,
    this.assetId,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'networkId': networkId,
        'purchaseId': purchaseId,
        'quantityUsed': quantityUsed,
        'usedAt': usedAt,
        'location': location,
        'notes': notes,
        'pointId': pointId,
        'assetId': assetId,
      };
}
