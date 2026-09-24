class Store {
  final String id;
  final String name;
  final String? branch;
  final String? colorHex;
  final bool isCustom;
  final DateTime createdAt;

  Store({
    required this.id,
    required this.name,
    this.branch,
    this.colorHex,
    this.isCustom = false,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'branch': branch,
      'color_hex': colorHex,
      'is_custom': isCustom ? 1 : 0,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory Store.fromMap(Map<String, dynamic> map) {
    return Store(
      id: map['id'] as String,
      name: map['name'] as String,
      branch: map['branch'] as String?,
      colorHex: map['color_hex'] as String?,
      isCustom: (map['is_custom'] as int? ?? 0) == 1,
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? '') ?? DateTime.now(),
    );
  }
}
