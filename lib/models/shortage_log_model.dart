class ShortageLogModel {
  final int id;
  final int? productId;
  final String itemName;
  final String status; // 'open', 'ordered', 'done'
  final String? reportedBy;
  final DateTime createdAt;
  final DateTime? orderedAt;

  ShortageLogModel({
    required this.id,
    this.productId,
    required this.itemName,
    required this.status,
    this.reportedBy,
    required this.createdAt,
    this.orderedAt,
  });

  factory ShortageLogModel.fromMap(Map<String, dynamic> map) {
    return ShortageLogModel(
      id: int.parse(map['id'].toString()),
      productId: map['product_id'] != null
          ? int.tryParse(map['product_id'].toString())
          : null,
      itemName: map['item_name'] ?? '',
      status: map['status'] ?? 'open',
      reportedBy: map['reported_by'],
      createdAt:
          DateTime.tryParse(map['created_at'].toString()) ?? DateTime.now(),
      orderedAt: map['ordered_at'] != null
          ? DateTime.tryParse(map['ordered_at'].toString())
          : null,
    );
  }
}

class ProductSearchResult {
  final int? id;
  final String name;
  final String? barcode;
  final double? stockQuantity;

  ProductSearchResult({
    this.id,
    required this.name,
    this.barcode,
    this.stockQuantity,
  });

  factory ProductSearchResult.fromMap(Map<String, dynamic> map) {
    return ProductSearchResult(
      id: map['id'] != null ? int.tryParse(map['id'].toString()) : null,
      name: map['name'].toString(),
      barcode: map['barcode']?.toString(),
      stockQuantity: double.tryParse(map['stockQuantity']?.toString() ?? ''),
    );
  }

  @override
  String toString() {
    if (stockQuantity != null) {
      final sq = stockQuantity! % 1 == 0
          ? stockQuantity!.toInt().toString()
          : stockQuantity!.toStringAsFixed(2);
      return '$name (คงเหลือ: $sq)';
    }
    return name;
  }
}

class ShortageSimilarMatch {
  final ShortageLogModel alert;
  final String matchedPoItemName;
  final int? matchedProductId;

  const ShortageSimilarMatch({
    required this.alert,
    required this.matchedPoItemName,
    this.matchedProductId,
  });
}

class ShortageRestockedCandidate {
  final ShortageLogModel alert;
  final int productId;
  final String productName;
  final double currentStock;
  final double? reportedStock;

  const ShortageRestockedCandidate({
    required this.alert,
    required this.productId,
    required this.productName,
    required this.currentStock,
    this.reportedStock,
  });
}
