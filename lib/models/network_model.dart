import 'package:flutter/material.dart';

class Network {
  final int? id;
  final String name;

  /// Short unique code (3-4 English letters) used when numbering points.
  final String code;
  final String colorHex;
  final bool isActive;
  final String area;
  final String phone;
  final String notes;

  const Network({
    this.id,
    required this.name,
    this.code = '',
    this.colorHex = '#0d9488',
    this.isActive = true,
    this.area = '',
    this.phone = '',
    this.notes = '',
  });

  Color get color => parseHexColor(colorHex);

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'code': code,
        'colorHex': colorHex,
        'isActive': isActive ? 1 : 0,
        'area': area,
        'phone': phone,
        'notes': notes,
      };

  factory Network.fromMap(Map<String, Object?> map) => Network(
        id: (map['id'] as num?)?.toInt(),
        name: (map['name'] ?? '').toString(),
        code: (map['code'] ?? '').toString(),
        colorHex: (map['colorHex'] ?? '').toString().isEmpty
            ? '#0d9488'
            : map['colorHex'].toString(),
        isActive: (map['isActive'] ?? 1).toString() != '0',
        area: (map['area'] ?? '').toString(),
        phone: (map['phone'] ?? '').toString(),
        notes: (map['notes'] ?? '').toString(),
      );
}

Color parseHexColor(String hex) {
  final clean = hex.replaceAll('#', '').trim();
  final value = int.tryParse(clean.length == 6 ? 'FF$clean' : clean, radix: 16);
  return Color(value ?? 0xFF0D9488);
}

/// Totals shown on a network card and on the networks home screen.
class NetworkStats {
  final int points;
  final int devices;
  final int clients;
  const NetworkStats({this.points = 0, this.devices = 0, this.clients = 0});
}
