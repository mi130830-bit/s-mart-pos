class CartItem {
  final String id;
  final String productId;
  final String productName;
  final int targetQuantity;
  final String defaultUnit;
  final DateTime addedAt;

  CartItem({
    required this.id,
    required this.productId,
    required this.productName,
    this.targetQuantity = 1,
    this.defaultUnit = 'ชิ้น',
    required this.addedAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'product_id': productId,
      'product_name': productName,
      'target_quantity': targetQuantity,
      'default_unit': defaultUnit,
      'added_at': addedAt.toIso8601String(),
    };
  }

  factory CartItem.fromMap(Map<String, dynamic> map) {
    return CartItem(
      id: map['id'] as String,
      productId: map['product_id'] as String,
      productName: map['product_name'] as String,
      targetQuantity: (map['target_quantity'] as int?) ?? 1,
      defaultUnit: (map['default_unit'] as String?) ?? 'ชิ้น',
      addedAt: DateTime.tryParse(map['added_at'] as String? ?? '') ?? DateTime.now(),
    );
  }

  CartItem copyWith({
    String? id,
    String? productId,
    String? productName,
    int? targetQuantity,
    String? defaultUnit,
    DateTime? addedAt,
  }) {
    return CartItem(
      id: id ?? this.id,
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      targetQuantity: targetQuantity ?? this.targetQuantity,
      defaultUnit: defaultUnit ?? this.defaultUnit,
      addedAt: addedAt ?? this.addedAt,
    );
  }
}
