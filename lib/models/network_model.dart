class Network {
  final int? id;
  final String name;
  final String code;
  final String colorHex;
  final bool isActive;
  final String area;
  final String phone;
  final String notes;
  final String createdAt;

  const Network({
    this.id,
    required this.name,
    this.code = '',
    this.colorHex = '#0d9488',
    this.isActive = true,
    this.area = '',
    this.phone = '',
    this.notes = '',
    this.createdAt = '',
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'code': code,
        'colorHex': colorHex,
        'isActive': isActive ? 1 : 0,
        'area': area,
        'phone': phone,
        'notes': notes,
        'createdAt': createdAt,
      };

  factory Network.fromMap(Map<String, Object?> map) => Network(
        id: (map['id'] as num?)?.toInt(),
        name: (map['name'] ?? '').toString(),
        code: (map['code'] ?? '').toString(),
        colorHex: (map['colorHex'] ?? '#0d9488').toString(),
        isActive: ((map['isActive'] as num?)?.toInt() ?? 1) == 1,
        area: (map['area'] ?? '').toString(),
        phone: (map['phone'] ?? '').toString(),
        notes: (map['notes'] ?? '').toString(),
        createdAt: (map['createdAt'] ?? '').toString(),
      );
}
