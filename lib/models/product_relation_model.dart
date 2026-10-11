import 'package:flutter/foundation.dart';

/// ประเภทความสัมพันธ์ของสินค้า
enum RelationType {
  accessory('ACCESSORY', 'อุปกรณ์เสริม/ใช้คู่กัน'),
  upSell('UP_SELL', 'สินค้าอัปเกรด'),
  crossSell('CROSS_SELL', 'สินค้าขายพ่วง');

  final String code;
  final String label;

  const RelationType(this.code, this.label);

  static RelationType fromCode(String? code) {
    if (code == null) return RelationType.accessory;
    return RelationType.values.firstWhere(
      (e) => e.code.toUpperCase() == code.toUpperCase(),
      orElse: () => RelationType.accessory,
    );
  }
}

/// การจับคู่สินค้าแนะนำคู่กัน (Smart Upsell / Co-purchased item)
@immutable
class ProductRelation {
  final int id;
  final int? primaryProductId;
  final int? primaryCategoryId;
  final int relatedProductId;
  final String relationType;
  final int priority;
  final bool isActive;
  final DateTime createdAt;

  // Enriched fields from Product join (Optional)
  final String? relatedProductName;
  final double? relatedProductPrice;
  final String? relatedProductUnit;
  final double? relatedProductStock;

  const ProductRelation({
    required this.id,
    this.primaryProductId,
    this.primaryCategoryId,
    required this.relatedProductId,
    this.relationType = 'ACCESSORY',
    this.priority = 0,
    this.isActive = true,
    required this.createdAt,
    this.relatedProductName,
    this.relatedProductPrice,
    this.relatedProductUnit,
    this.relatedProductStock,
  });

  RelationType get typeEnum => RelationType.fromCode(relationType);

  factory ProductRelation.fromJson(Map<String, dynamic> json) {
    return ProductRelation(
      id: int.tryParse(json['id']?.toString() ?? '0') ?? 0,
      primaryProductId: int.tryParse(json['primary_product_id']?.toString() ?? ''),
      primaryCategoryId: int.tryParse(json['primary_category_id']?.toString() ?? ''),
      relatedProductId: int.tryParse(json['related_product_id']?.toString() ?? '0') ?? 0,
      relationType: json['relation_type']?.toString() ?? 'ACCESSORY',
      priority: int.tryParse(json['priority']?.toString() ?? '0') ?? 0,
      isActive: json['is_active'] == 1 || json['is_active'] == true || json['is_active'] == '1',
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      relatedProductName: json['related_product_name']?.toString(),
      relatedProductPrice: double.tryParse(json['related_product_price']?.toString() ?? ''),
      relatedProductUnit: json['related_product_unit']?.toString(),
      relatedProductStock: double.tryParse(json['related_product_stock']?.toString() ?? ''),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'primary_product_id': primaryProductId,
      'primary_category_id': primaryCategoryId,
      'related_product_id': relatedProductId,
      'relation_type': relationType,
      'priority': priority,
      'is_active': isActive ? 1 : 0,
      'created_at': createdAt.toIso8601String(),
    };
  }
}
