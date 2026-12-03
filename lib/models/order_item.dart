import 'package:decimal/decimal.dart';
import 'package:uuid/uuid.dart';
import 'product.dart';

class OrderItem {
  final int? id; // For DB retrieval
  final int productId;
  final String productName;
  final Decimal quantity;
  final Decimal price;
  final Decimal discount;
  final Decimal total;
  final Decimal costPrice; // [Added] Cost Price

  final String comment;
  final double conversionFactor;

  // ✅ Flag: true = ราคาถูก override โดย user (ห้าม recalc อัตโนมัติ)
  final bool isPriceOverridden;

  // Store original Product
  final Product? product;

  // ✅ Unique ID สำหรับผูกกับ UI Key (ป้องกันปัญหาเวลามีสินค้าเดียวกันแยกหลายบรรทัด)
  final String uiKey;

  // 🔄 Return tracking fields (Phase 2 Safe Linked Returns)
  final int? originalOrderItemId;
  final int? originalOrderId;
  final String? originalOrderNumber;
  final String? returnReason;
  final int? returnApprovedBy;
  final Decimal? maxReturnableQty;
  final Decimal? allocatedBillDiscount;
  final Decimal? originalPurchasedQty;
  final Decimal? previouslyReturnedQty;
  final Decimal? previouslyRefundedTotal;
  final Decimal? netItemTotal;

  // ⏳ Pre-Order / Backorder tracking fields
  final bool isPreOrder;
  final DateTime? promisedDate;

  OrderItem({
    this.id,
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.price,
    Decimal? discount,
    required this.total,
    Decimal? costPrice,
    this.comment = '',
    this.conversionFactor = 1.0,
    this.isPriceOverridden = false,
    this.product,
    String? uiKey,
    this.originalOrderItemId,
    this.originalOrderId,
    this.originalOrderNumber,
    this.returnReason,
    this.returnApprovedBy,
    this.maxReturnableQty,
    this.allocatedBillDiscount,
    this.originalPurchasedQty,
    this.previouslyReturnedQty,
    this.previouslyRefundedTotal,
    this.netItemTotal,
    this.isPreOrder = false,
    this.promisedDate,
  })  : uiKey = uiKey ?? const Uuid().v4(),
        discount = discount ?? Decimal.zero,
        costPrice = costPrice ?? Decimal.zero;

  /// คำนวณยอดเงินคืนสะสมตามจำนวนคืน เพื่อป้องกันเศษสตางค์ลอยจากการปัดเศษแยกชิ้น
  /// สูตร: เงินคืนครั้งนี้ = มูลค่าที่ควรคืนตามจำนวนคืนสะสม - เงินที่คืนไปแล้วก่อนหน้า
  static Decimal calculateCumulativeRefund({
    required Decimal originalPurchasedQty,
    required Decimal netItemTotal,
    required Decimal previouslyReturnedQty,
    required Decimal previouslyRefundedTotal,
    required Decimal returnQtyThisTime,
  }) {
    if (originalPurchasedQty <= Decimal.zero || returnQtyThisTime <= Decimal.zero) {
      return Decimal.zero;
    }

    final cumulativeQty = previouslyReturnedQty + returnQtyThisTime;

    Decimal targetCumulative;
    if (cumulativeQty >= originalPurchasedQty) {
      // คืนครบโควตาทั้งหมด: คืนยอดสุทธิคงเหลือจริงในบัญชีทั้งหมดเป๊ะ ป้องกันเศษสตางค์ลอย
      targetCumulative = netItemTotal;
    } else {
      // คืนบางส่วน: คำนวณยอดสะสมแล้วปัดทศนิยม 2 ตำแหน่งแบบ Half-Up
      final cents = ((netItemTotal * cumulativeQty * Decimal.fromInt(100)) /
              originalPurchasedQty)
          .toDouble()
          .round();
      targetCumulative = Decimal.parse((cents / 100.0).toStringAsFixed(2));
    }

    final thisRefund = targetCumulative - previouslyRefundedTotal;
    return thisRefund > Decimal.zero ? thisRefund : Decimal.zero;
  }

  // ✅ Getter ตรวจสอบรายการคืนสินค้า (quantity ติดลบ)
  bool get isReturn => quantity < Decimal.zero;
  Decimal get absQuantity => quantity.abs();

  // [Method] copyWith method
  OrderItem copyWith({
    int? id,
    int? productId,
    String? productName,
    Decimal? quantity,
    Decimal? price,
    Decimal? discount,
    Decimal? total,
    Decimal? costPrice,
    String? comment,
    double? conversionFactor,
    bool? isPriceOverridden,
    Product? product,
    String? uiKey,
    int? originalOrderItemId,
    int? originalOrderId,
    String? originalOrderNumber,
    String? returnReason,
    int? returnApprovedBy,
    Decimal? maxReturnableQty,
    Decimal? allocatedBillDiscount,
    Decimal? originalPurchasedQty,
    Decimal? previouslyReturnedQty,
    Decimal? previouslyRefundedTotal,
    Decimal? netItemTotal,
    bool? isPreOrder,
    DateTime? promisedDate,
    bool clearPromisedDate = false,
  }) {
    return OrderItem(
      id: id ?? this.id,
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      quantity: quantity ?? this.quantity,
      price: price ?? this.price,
      discount: discount ?? this.discount,
      total: total ?? this.total,
      costPrice: costPrice ?? this.costPrice,
      comment: comment ?? this.comment,
      conversionFactor: conversionFactor ?? this.conversionFactor,
      isPriceOverridden: isPriceOverridden ?? this.isPriceOverridden,
      product: product ?? this.product,
      uiKey: uiKey ?? this.uiKey,
      originalOrderItemId: originalOrderItemId ?? this.originalOrderItemId,
      originalOrderId: originalOrderId ?? this.originalOrderId,
      originalOrderNumber: originalOrderNumber ?? this.originalOrderNumber,
      returnReason: returnReason ?? this.returnReason,
      returnApprovedBy: returnApprovedBy ?? this.returnApprovedBy,
      maxReturnableQty: maxReturnableQty ?? this.maxReturnableQty,
      allocatedBillDiscount: allocatedBillDiscount ?? this.allocatedBillDiscount,
      originalPurchasedQty: originalPurchasedQty ?? this.originalPurchasedQty,
      previouslyReturnedQty: previouslyReturnedQty ?? this.previouslyReturnedQty,
      previouslyRefundedTotal: previouslyRefundedTotal ?? this.previouslyRefundedTotal,
      netItemTotal: netItemTotal ?? this.netItemTotal,
      isPreOrder: isPreOrder ?? this.isPreOrder,
      promisedDate: clearPromisedDate ? null : (promisedDate ?? this.promisedDate),
    );
  }

  // Convert from JSON (Database) to Object
  factory OrderItem.fromJson(Map<String, dynamic> json) {
    // Helper function to parse numbers
    Decimal parseDecimal(dynamic value) {
      if (value == null) return Decimal.zero;
      if (value is Decimal) return value;
      if (value is String) {
        final sanitized = value.replaceAll(',', '').trim();
        return Decimal.tryParse(sanitized) ?? Decimal.zero;
      }
      if (value is int) return Decimal.fromInt(value);
      if (value is double) return Decimal.parse(value.toString());
      return Decimal.zero;
    }

    double parseDouble(dynamic value) {
      if (value == null) return 0.0;
      if (value is num) return value.toDouble();
      if (value is String) {
        final sanitized = value.replaceAll(',', '').trim();
        return double.tryParse(sanitized) ?? 0.0;
      }
      return 0.0;
    }

    return OrderItem(
      id: int.tryParse(json['id'].toString()),
      productId: int.tryParse(json['productId'].toString()) ?? 0,
      productName: json['productName']?.toString() ?? '',
      quantity: parseDecimal(json['quantity']),
      price: parseDecimal(json['price']),
      discount: parseDecimal(json['discount']),
      total: parseDecimal(json['total']),
      costPrice: parseDecimal(json['costPrice']),
      comment: json['comment']?.toString() ?? '',
      conversionFactor: parseDouble(json['conversionFactor']) == 0.0
          ? 1.0
          : parseDouble(json['conversionFactor']),
      isPriceOverridden: json['isPriceOverridden'] == true,
      product: json['product'] != null
          ? Product.fromJson(json['product'] as Map<String, dynamic>)
          : null,
      uiKey: json['uiKey']?.toString(),
      originalOrderItemId: int.tryParse((json['originalOrderItemId'] ?? json['original_order_item_id'])?.toString() ?? ''),
      originalOrderId: int.tryParse((json['originalOrderId'] ?? json['original_order_id'])?.toString() ?? ''),
      originalOrderNumber: (json['originalOrderNumber'] ?? json['original_order_number'])?.toString(),
      returnReason: (json['returnReason'] ?? json['return_reason'])?.toString(),
      returnApprovedBy: int.tryParse((json['returnApprovedBy'] ?? json['return_approved_by'])?.toString() ?? ''),
      maxReturnableQty: json['maxReturnableQty'] != null ? parseDecimal(json['maxReturnableQty']) : null,
      allocatedBillDiscount: (json['allocatedBillDiscount'] ?? json['allocated_bill_discount']) != null
          ? parseDecimal(json['allocatedBillDiscount'] ?? json['allocated_bill_discount']) : null,
      originalPurchasedQty: json['originalPurchasedQty'] != null ? parseDecimal(json['originalPurchasedQty']) : null,
      previouslyReturnedQty: json['previouslyReturnedQty'] != null ? parseDecimal(json['previouslyReturnedQty']) : null,
      previouslyRefundedTotal: json['previouslyRefundedTotal'] != null ? parseDecimal(json['previouslyRefundedTotal']) : null,
      netItemTotal: json['netItemTotal'] != null ? parseDecimal(json['netItemTotal']) : null,
      isPreOrder: json['isPreOrder'] == true,
      promisedDate: json['promisedDate'] != null ? DateTime.tryParse(json['promisedDate'].toString()) : null,
    );
  }

  // Convert Object to Map (for saving)
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'productId': productId,
      'productName': productName,
      'quantity': quantity.toDouble(),
      'price': price.toDouble(),
      'discount': discount.toDouble(),
      'total': total.toDouble(),
      'costPrice': costPrice.toDouble(),
      'comment': comment,
      'conversionFactor': conversionFactor,
      'isPriceOverridden': isPriceOverridden,
      'product': product?.toJson(),
      'uiKey': uiKey,
      'originalOrderItemId': originalOrderItemId,
      'originalOrderId': originalOrderId,
      'originalOrderNumber': originalOrderNumber,
      'returnReason': returnReason,
      'returnApprovedBy': returnApprovedBy,
      'maxReturnableQty': maxReturnableQty?.toDouble(),
      'allocatedBillDiscount': allocatedBillDiscount?.toDouble(),
      'originalPurchasedQty': originalPurchasedQty?.toDouble(),
      'previouslyReturnedQty': previouslyReturnedQty?.toDouble(),
      'previouslyRefundedTotal': previouslyRefundedTotal?.toDouble(),
      'netItemTotal': netItemTotal?.toDouble(),
      'isPreOrder': isPreOrder,
      'promisedDate': promisedDate?.toIso8601String(),
    };
  }
}
