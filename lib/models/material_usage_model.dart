class MaterialUsage {
  final int? id;
  final int networkId;
  final int purchaseId;
  final String quantityUsed;
  final String notes;

  const MaterialUsage({
    this.id,
    this.networkId = 1,
    required this.purchaseId,
    required this.quantityUsed,
    this.notes = '',
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'networkId': networkId,
        'purchaseId': purchaseId,
        'quantityUsed': quantityUsed,
        'notes': notes,
      };
}
