enum PurchaseCategory { broadcastDevice, cable, networkSwitch, box, other }

extension PurchaseCategoryLabel on PurchaseCategory {
  String get label {
    switch (this) {
      case PurchaseCategory.broadcastDevice:
        return 'أجهزة البث';
      case PurchaseCategory.cable:
        return 'أسلاك';
      case PurchaseCategory.networkSwitch:
        return 'سويتشات';
      case PurchaseCategory.box:
        return 'الصناديق';
      case PurchaseCategory.other:
        return 'أخرى';
    }
  }
}

class Purchase {
  final int? id;
  final int networkId;
  final PurchaseCategory category;
  final String invoiceNumber;
  final String purchaseDate;
  final String notes;
  final String type;
  final String model;
  final String unitPrice;
  final String cableType;
  final String lengthMeters;
  final String meterPrice;
  final String switchSpeed;
  final String quantity;
  final String boxSize;
  final String minimumQuantity;
  final bool isDemo;

  const Purchase({
    this.id,
    this.networkId = 1,
    required this.category,
    this.invoiceNumber = '',
    required this.purchaseDate,
    this.notes = '',
    this.type = '',
    this.model = '',
    this.unitPrice = '',
    this.cableType = '',
    this.lengthMeters = '',
    this.meterPrice = '',
    this.switchSpeed = '',
    this.quantity = '',
    this.boxSize = '',
    this.minimumQuantity = '0',
    this.isDemo = false,
  });

  double get total {
    double number(String value) =>
        double.tryParse(value.trim().replaceAll(',', '.')) ?? 0;
    switch (category) {
      case PurchaseCategory.broadcastDevice:
        return number(quantity.isEmpty ? '1' : quantity) * number(unitPrice);
      case PurchaseCategory.cable:
        return number(lengthMeters) * number(meterPrice);
      case PurchaseCategory.networkSwitch:
      case PurchaseCategory.box:
      case PurchaseCategory.other:
        return number(quantity) * number(unitPrice);
    }
  }

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'networkId': networkId,
        'category': category.name,
        'invoiceNumber': invoiceNumber,
        'purchaseDate': purchaseDate,
        'notes': notes,
        'type': type,
        'model': model,
        'unitPrice': unitPrice,
        'cableType': cableType,
        'lengthMeters': lengthMeters,
        'meterPrice': meterPrice,
        'switchSpeed': switchSpeed,
        'quantity': quantity,
        'boxSize': boxSize,
        'minimumQuantity': minimumQuantity,
        'isDemo': isDemo ? 1 : 0,
      };

  factory Purchase.fromMap(Map<String, Object?> map) {
    final categoryName = (map['category'] ?? '').toString();
    final category = PurchaseCategory.values.firstWhere(
      (value) => value.name == categoryName,
      orElse: () => PurchaseCategory.other,
    );
    return Purchase(
      id: map['id'] as int?,
      networkId: (map['networkId'] as num?)?.toInt() ?? 1,
      category: category,
      invoiceNumber: (map['invoiceNumber'] ?? '').toString(),
      purchaseDate: (map['purchaseDate'] ?? '').toString(),
      notes: (map['notes'] ?? '').toString(),
      type: (map['type'] ?? '').toString(),
      model: (map['model'] ?? '').toString(),
      unitPrice: (map['unitPrice'] ?? '').toString(),
      cableType: (map['cableType'] ?? '').toString(),
      lengthMeters: (map['lengthMeters'] ?? '').toString(),
      meterPrice: (map['meterPrice'] ?? '').toString(),
      switchSpeed: (map['switchSpeed'] ?? '').toString(),
      quantity: (map['quantity'] ?? '').toString(),
      boxSize: (map['boxSize'] ?? '').toString(),
      minimumQuantity: (map['minimumQuantity'] ?? '0').toString(),
      isDemo: (map['isDemo'] ?? 0).toString() == '1' ||
          (map['isDemo'] ?? false) == true,
    );
  }
}
