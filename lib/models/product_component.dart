class ProductComponent {
  final int id;
  final int parentProductId;
  final int childProductId;
  final double quantity;

  // Optional: For UI display (parent -> child)
  final String? childProductName;
  final String? childProductBarcode;
  final double? childProductCost;
  final String? childProductUnit;
  final double? childProductStock;
  final bool? childIsActive;

  // Optional: For UI display (child -> parent)
  final String? parentProductName;
  final String? parentProductBarcode;
  final String? parentProductUnit;
  final double? parentProductStock;
  final bool? parentIsActive;

  ProductComponent({
    required this.id,
    required this.parentProductId,
    required this.childProductId,
    required this.quantity,
    this.childProductName,
    this.childProductBarcode,
    this.childProductCost,
    this.childProductUnit,
    this.childProductStock,
    this.childIsActive,
    this.parentProductName,
    this.parentProductBarcode,
    this.parentProductUnit,
    this.parentProductStock,
    this.parentIsActive,
  });

  static bool? _parseNullableBool(dynamic val) {
    if (val == null) return null;
    if (val is bool) return val;
    if (val is num) return val != 0;
    final s = val.toString().trim().toLowerCase();
    if (s == '1' || s == 'true') return true;
    if (s == '0' || s == 'false') return false;
    return null;
  }

  factory ProductComponent.fromJson(Map<String, dynamic> json) {
    return ProductComponent(
      id: int.tryParse(json['id'].toString()) ?? 0,
      parentProductId: int.tryParse(json['parent_product_id'].toString()) ?? 0,
      childProductId: int.tryParse(json['child_product_id'].toString()) ?? 0,
      quantity: double.tryParse(json['quantity'].toString()) ?? 0.0,
      childProductName: json['child_name']?.toString(),
      childProductBarcode: json['child_barcode']?.toString(),
      childProductCost: double.tryParse(json['child_cost']?.toString() ??
              json['costPrice']?.toString() ??
              '0') ??
          0.0,
      childProductUnit: json['child_unit']?.toString(),
      childProductStock:
          double.tryParse(json['child_stock']?.toString() ?? '0') ?? 0.0,
      childIsActive: _parseNullableBool(json['child_is_active']),
      parentProductName: json['parent_name']?.toString(),
      parentProductBarcode: json['parent_barcode']?.toString(),
      parentProductUnit: json['parent_unit']?.toString(),
      parentProductStock: json['parent_stock'] != null
          ? double.tryParse(json['parent_stock'].toString())
          : null,
      parentIsActive: _parseNullableBool(json['parent_is_active']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'parent_product_id': parentProductId,
      'child_product_id': childProductId,
      'quantity': quantity,
    };
  }
}
