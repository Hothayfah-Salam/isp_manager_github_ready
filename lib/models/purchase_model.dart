enum PurchaseCategory { broadcastingDevices, cables, switches, boxes, other }

String purchaseCategoryText(PurchaseCategory value) {
  switch (value) {
    case PurchaseCategory.broadcastingDevices: return 'أجهزة البث';
    case PurchaseCategory.cables: return 'أسلاك';
    case PurchaseCategory.switches: return 'سويتشات';
    case PurchaseCategory.boxes: return 'الصناديق';
    case PurchaseCategory.other: return 'أخرى';
  }
}

class Purchase {
  final int? id;
  final PurchaseCategory category;
  final String invoiceNumber;
  final String purchaseDate;
  final String notes;
  final String deviceType;
  final String model;
  final String cableType;
  final double meterQuantity;
  final double meterPrice;
  final String switchClass;
  final double quantity;
  final String type;
  final String size;
  final double price;

  const Purchase({
    this.id,
    required this.category,
    required this.invoiceNumber,
    required this.purchaseDate,
    this.notes = '',
    this.deviceType = '', this.model = '', this.cableType = '',
    this.meterQuantity = 0, this.meterPrice = 0, this.switchClass = '',
    this.quantity = 0, this.type = '', this.size = '', this.price = 0,
  });

  double get total => category == PurchaseCategory.cables
      ? meterQuantity * meterPrice
      : quantity * price > 0 ? quantity * price : price;

  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id, 'category': category.name,
    'invoiceNumber': invoiceNumber, 'purchaseDate': purchaseDate, 'notes': notes,
    'deviceType': deviceType, 'model': model, 'cableType': cableType,
    'meterQuantity': meterQuantity, 'meterPrice': meterPrice,
    'switchClass': switchClass, 'quantity': quantity, 'type': type,
    'size': size, 'price': price,
  };

  factory Purchase.fromMap(Map<String, dynamic> map) {
    final categoryName = (map['category'] ?? PurchaseCategory.other.name).toString();
    final category = PurchaseCategory.values.firstWhere((v) => v.name == categoryName,
      orElse: () => PurchaseCategory.other);
    double number(Object? value) => double.tryParse((value ?? 0).toString()) ?? 0;
    return Purchase(id: map['id'] as int?, category: category,
      invoiceNumber: (map['invoiceNumber'] ?? '').toString(),
      purchaseDate: (map['purchaseDate'] ?? '').toString(),
      notes: (map['notes'] ?? '').toString(), deviceType: (map['deviceType'] ?? '').toString(),
      model: (map['model'] ?? '').toString(), cableType: (map['cableType'] ?? '').toString(),
      meterQuantity: number(map['meterQuantity']), meterPrice: number(map['meterPrice']),
      switchClass: (map['switchClass'] ?? '').toString(), quantity: number(map['quantity']),
      type: (map['type'] ?? '').toString(), size: (map['size'] ?? '').toString(),
      price: number(map['price']));
  }
}
