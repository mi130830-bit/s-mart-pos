class PriceRecord {
  final String id;
  final String productId;
  final String productName;
  final String storeId;
  final String storeName;
  final double price;
  final String promoType; // 'normal', 'bogo', 'second_discount', 'bundle', 'member', 'custom'
  final String? promoDetail;
  final double effectiveQuantity; // จำนวนชิ้นที่ได้จากราคานี้ เช่น 1 แถม 1 = 2 ชิ้น
  final double effectivePricePerUnit; // ราคาเฉลี่ยต่อชิ้นจริง = price / effectiveQuantity
  final double? unitSize; // เช่น 1400 ml
  final String? unitType; // เช่น ml, g
  final double? normalizedPrice; // ราคาเทียบต่อ 100ml / 100g / 1 หน่วยย่อย
  final DateTime recordedAt;
  final String? note;

  PriceRecord({
    required this.id,
    required this.productId,
    required this.productName,
    required this.storeId,
    required this.storeName,
    required this.price,
    this.promoType = 'normal',
    this.promoDetail,
    this.effectiveQuantity = 1.0,
    required this.effectivePricePerUnit,
    this.unitSize,
    this.unitType,
    this.normalizedPrice,
    required this.recordedAt,
    this.note,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'product_id': productId,
      'product_name': productName,
      'store_id': storeId,
      'store_name': storeName,
      'price': price,
      'promo_type': promoType,
      'promo_detail': promoDetail,
      'effective_quantity': effectiveQuantity,
      'effective_price_per_unit': effectivePricePerUnit,
      'unit_size': unitSize,
      'unit_type': unitType,
      'normalized_price': normalizedPrice,
      'recorded_at': recordedAt.toIso8601String(),
      'note': note,
    };
  }

  factory PriceRecord.fromMap(Map<String, dynamic> map) {
    return PriceRecord(
      id: map['id'] as String,
      productId: map['product_id'] as String,
      productName: map['product_name'] as String,
      storeId: map['store_id'] as String,
      storeName: map['store_name'] as String,
      price: (map['price'] as num).toDouble(),
      promoType: (map['promo_type'] as String?) ?? 'normal',
      promoDetail: map['promo_detail'] as String?,
      effectiveQuantity: (map['effective_quantity'] as num?)?.toDouble() ?? 1.0,
      effectivePricePerUnit: (map['effective_price_per_unit'] as num).toDouble(),
      unitSize: map['unit_size'] != null ? (map['unit_size'] as num).toDouble() : null,
      unitType: map['unit_type'] as String?,
      normalizedPrice: map['normalized_price'] != null ? (map['normalized_price'] as num).toDouble() : null,
      recordedAt: DateTime.tryParse(map['recorded_at'] as String? ?? '') ?? DateTime.now(),
      note: map['note'] as String?,
    );
  }

  /// คำนวณความเก่าของข้อมูลเป็นข้อความภาษาไทย
  String get timeAgoText {
    final diff = DateTime.now().difference(recordedAt);
    if (diff.inDays == 0) {
      if (diff.inHours == 0) {
        return 'วันนี้ เมื่อสักครู่';
      }
      return 'วันนี้ (${diff.inHours} ชม. ที่แล้ว)';
    } else if (diff.inDays == 1) {
      return 'เมื่อวานนี้';
    } else if (diff.inDays < 30) {
      return '${diff.inDays} วันที่แล้ว';
    } else if (diff.inDays < 365) {
      final months = (diff.inDays / 30).floor();
      return '$months เดือนที่แล้ว';
    } else {
      return 'เกิน 1 ปีที่แล้ว';
    }
  }

  /// แสดงป้ายโปรโมชั่นแบบสั้นกระชับ
  String get promoLabel {
    switch (promoType) {
      case 'bogo':
        return '🎁 1 แถม 1';
      case 'second_discount':
        return '🏷️ ชิ้นที่ 2 ลดพิเศษ';
      case 'bundle':
        return '📦 ซื้อคู่/หลายชิ้น';
      case 'member':
        return '💳 ราคาสมาชิก';
      case 'custom':
        return '⭐ ${promoDetail ?? 'โปรโมชั่น'}';
      default:
        return 'ราคาปกติ';
    }
  }
}
