class ReceiptParsedItem {
  String name;
  double price;
  int quantity;
  String? unit;
  double? originalPrice;
  String? promoNote;
  bool isSelected;

  ReceiptParsedItem({
    required this.name,
    required this.price,
    this.quantity = 1,
    this.unit,
    this.originalPrice,
    this.promoNote,
    this.isSelected = true,
  });

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'price': price,
      'quantity': quantity,
      'unit': unit,
      'original_price': originalPrice,
      'promo_note': promoNote,
      'is_selected': isSelected,
    };
  }

  factory ReceiptParsedItem.fromMap(Map<String, dynamic> map) {
    return ReceiptParsedItem(
      name: map['name']?.toString() ?? '',
      price: (map['price'] as num?)?.toDouble() ?? 0.0,
      quantity: (map['quantity'] as num?)?.toInt() ?? 1,
      unit: map['unit']?.toString(),
      originalPrice: (map['original_price'] as num?)?.toDouble(),
      promoNote: map['promo_note']?.toString(),
      isSelected: map['is_selected'] as bool? ?? true,
    );
  }
}

class ReceiptPromoBottom {
  final String title;
  final String? description;
  final String? expiryDate;
  final String? couponCode;

  ReceiptPromoBottom({
    required this.title,
    this.description,
    this.expiryDate,
    this.couponCode,
  });

  Map<String, dynamic> toMap() {
    return {
      'title': title,
      'description': description,
      'expiry_date': expiryDate,
      'coupon_code': couponCode,
    };
  }

  factory ReceiptPromoBottom.fromMap(Map<String, dynamic> map) {
    return ReceiptPromoBottom(
      title: map['title']?.toString() ?? '',
      description: map['description']?.toString(),
      expiryDate: map['expiry_date']?.toString(),
      couponCode: map['coupon_code']?.toString(),
    );
  }
}

class ReceiptData {
  String storeName;
  String? storeBranch;
  DateTime? receiptDate;
  double? totalAmount;
  List<ReceiptParsedItem> items;
  List<ReceiptPromoBottom> bottomPromotions;
  String? rawText;

  ReceiptData({
    required this.storeName,
    this.storeBranch,
    this.receiptDate,
    this.totalAmount,
    required this.items,
    required this.bottomPromotions,
    this.rawText,
  });
}
