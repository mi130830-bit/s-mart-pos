class Product {
  final String id;
  final String name;
  final String? barcode;
  final String? category;
  final String defaultUnit; // เช่น ถุง, ขวด, กระป๋อง, แพ็ค
  final double? unitSize;   // เช่น 1400, 600, 1
  final String? unitType;   // เช่น ml, g, ชิ้น
  final DateTime createdAt;

  Product({
    required this.id,
    required this.name,
    this.barcode,
    this.category,
    this.defaultUnit = 'ชิ้น',
    this.unitSize,
    this.unitType,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'barcode': barcode,
      'category': category,
      'default_unit': defaultUnit,
      'unit_size': unitSize,
      'unit_type': unitType,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory Product.fromMap(Map<String, dynamic> map) {
    return Product(
      id: map['id'] as String,
      name: map['name'] as String,
      barcode: map['barcode'] as String?,
      category: map['category'] as String?,
      defaultUnit: (map['default_unit'] as String?) ?? 'ชิ้น',
      unitSize: map['unit_size'] != null ? (map['unit_size'] as num).toDouble() : null,
      unitType: map['unit_type'] as String?,
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? '') ?? DateTime.now(),
    );
  }

  Product copyWith({
    String? id,
    String? name,
    String? barcode,
    String? category,
    String? defaultUnit,
    double? unitSize,
    String? unitType,
    DateTime? createdAt,
  }) {
    return Product(
      id: id ?? this.id,
      name: name ?? this.name,
      barcode: barcode ?? this.barcode,
      category: category ?? this.category,
      defaultUnit: defaultUnit ?? this.defaultUnit,
      unitSize: unitSize ?? this.unitSize,
      unitType: unitType ?? this.unitType,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
