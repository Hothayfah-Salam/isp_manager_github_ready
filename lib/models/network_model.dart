class Network {
  final int? id;
  final String name;

  const Network({this.id, required this.name});

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
      };

  factory Network.fromMap(Map<String, Object?> map) => Network(
        id: (map['id'] as num?)?.toInt(),
        name: (map['name'] ?? '').toString(),
      );
}
