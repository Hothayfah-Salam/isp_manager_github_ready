class MaterialUsage {
  final int? id;
  final int purchaseId;
  final String quantityUsed;
  final String notes;

  const MaterialUsage({
    this.id,
    required this.purchaseId,
    required this.quantityUsed,
    this.notes = '',
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'purchaseId': purchaseId,
        'quantityUsed': quantityUsed,
        'notes': notes,
      };
}
