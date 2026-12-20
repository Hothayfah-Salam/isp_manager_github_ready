class MaterialUsage {
  final int? id;
  final int networkId;
  final int? pointId;
  final int purchaseId;
  final String quantityUsed;
  final String usedAt;
  final String location;
  final String notes;

  const MaterialUsage({
    this.id,
    this.networkId = 1,
    this.pointId,
    required this.purchaseId,
    required this.quantityUsed,
    this.usedAt = '',
    this.location = '',
    this.notes = '',
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'networkId': networkId,
        'pointId': pointId,
        'purchaseId': purchaseId,
        'quantityUsed': quantityUsed,
        'usedAt': usedAt,
        'location': location,
        'notes': notes,
      };
}
