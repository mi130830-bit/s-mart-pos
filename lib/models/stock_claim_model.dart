import 'package:flutter/material.dart';

enum SpecialStockType {
  useInternal('USE_INTERNAL', 'เบิกใช้เองในร้าน', Icons.storefront_rounded, Color(0xFF00897B)),
  damageLoss('DAMAGE_LOSS', 'ของชำรุดเสียหาย', Icons.broken_image_rounded, Color(0xFFE65100)),
  claimPending('CLAIM_PENDING', 'ของรอเคลมโรงงาน', Icons.assignment_return_rounded, Color(0xFF3F51B5));

  final String code;
  final String label;
  final IconData icon;
  final Color color;

  const SpecialStockType(this.code, this.label, this.icon, this.color);

  static SpecialStockType fromCode(String code) {
    switch (code) {
      case 'USE_INTERNAL':
        return SpecialStockType.useInternal;
      case 'DAMAGE_LOSS':
        return SpecialStockType.damageLoss;
      case 'CLAIM_PENDING':
      default:
        return SpecialStockType.claimPending;
    }
  }
}

enum StockClaimStatus {
  pending('PENDING', 'รอส่งโรงงาน', Icons.hourglass_top_rounded, Color(0xFFFFA000)),
  sentSupplier('SENT_SUPPLIER', 'ส่งโรงงานแล้ว', Icons.local_shipping_rounded, Color(0xFF1976D2)),
  resolvedReplaced('RESOLVED_REPLACED', 'เคลมสำเร็จ (ได้ของใหม่)', Icons.check_circle_rounded, Color(0xFF2E7D32)),
  resolvedRefunded('RESOLVED_REFUNDED', 'เคลมสำเร็จ (ได้เงินคืน)', Icons.monetization_on_rounded, Color(0xFF00796B)),
  rejected('REJECTED', 'เคลมไม่ได้/ตีกลับ', Icons.cancel_rounded, Color(0xFFC62828)),
  cancelled('CANCELLED', 'ยกเลิกรายการ', Icons.block_rounded, Color(0xFF757575));

  final String code;
  final String label;
  final IconData icon;
  final Color color;

  const StockClaimStatus(this.code, this.label, this.icon, this.color);

  static StockClaimStatus fromCode(String code) {
    switch (code) {
      case 'SENT_SUPPLIER':
        return StockClaimStatus.sentSupplier;
      case 'RESOLVED_REPLACED':
        return StockClaimStatus.resolvedReplaced;
      case 'RESOLVED_REFUNDED':
        return StockClaimStatus.resolvedRefunded;
      case 'REJECTED':
        return StockClaimStatus.rejected;
      case 'CANCELLED':
        return StockClaimStatus.cancelled;
      case 'PENDING':
      default:
        return StockClaimStatus.pending;
    }
  }
}

class StockClaim {
  final int id;
  final String claimNo;
  final int branchId;
  final int productId;
  final String productName;
  final double quantity;
  final String unit;
  final int? supplierId;
  final String? supplierName;
  final String? serialNumber;
  final String reason;
  final StockClaimStatus status;
  final String? imageUrl;
  final int? createdBy;
  final String? createdByName;
  final int? resolvedBy;
  final String? resolvedByName;
  final DateTime? resolvedAt;
  final String? resolvedNote;
  final DateTime createdAt;
  final DateTime? updatedAt;

  StockClaim({
    required this.id,
    required this.claimNo,
    this.branchId = 1,
    required this.productId,
    required this.productName,
    required this.quantity,
    this.unit = '',
    this.supplierId,
    this.supplierName,
    this.serialNumber,
    required this.reason,
    required this.status,
    this.imageUrl,
    this.createdBy,
    this.createdByName,
    this.resolvedBy,
    this.resolvedByName,
    this.resolvedAt,
    this.resolvedNote,
    required this.createdAt,
    this.updatedAt,
  });

  int get daysWaiting {
    final endDate = resolvedAt ?? DateTime.now();
    return endDate.difference(createdAt).inDays;
  }

  /// SLA Badge: ปกติ (<= 7 วัน), เตือน (8-14 วัน), วิกฤต/ตามด่วน (> 14 วัน)
  Color get slaColor {
    if (status == StockClaimStatus.resolvedReplaced ||
        status == StockClaimStatus.resolvedRefunded ||
        status == StockClaimStatus.cancelled) {
      return Colors.grey.shade600;
    }
    final days = daysWaiting;
    if (days > 14) return Colors.red.shade700;
    if (days >= 8) return Colors.orange.shade800;
    return Colors.blueGrey.shade700;
  }

  String get slaLabel {
    final days = daysWaiting;
    if (days == 0) return 'วันนี้';
    return '$days วัน';
  }

  bool get isOverdue => daysWaiting > 14 && (status == StockClaimStatus.pending || status == StockClaimStatus.sentSupplier);

  factory StockClaim.fromMap(Map<String, dynamic> map) {
    return StockClaim(
      id: int.tryParse(map['id'].toString()) ?? 0,
      claimNo: map['claim_no']?.toString() ?? '',
      branchId: int.tryParse(map['branch_id']?.toString() ?? '1') ?? 1,
      productId: int.tryParse(map['product_id'].toString()) ?? 0,
      productName: map['product_name']?.toString() ?? '',
      quantity: double.tryParse(map['quantity']?.toString() ?? '1.0') ?? 1.0,
      unit: map['unit']?.toString() ?? '',
      supplierId: map['supplier_id'] != null ? int.tryParse(map['supplier_id'].toString()) : null,
      supplierName: map['supplier_name']?.toString(),
      serialNumber: map['serial_number']?.toString(),
      reason: map['reason']?.toString() ?? '',
      status: StockClaimStatus.fromCode(map['status']?.toString() ?? 'PENDING'),
      imageUrl: map['image_url']?.toString(),
      createdBy: map['created_by'] != null ? int.tryParse(map['created_by'].toString()) : null,
      createdByName: map['created_by_name']?.toString(),
      resolvedBy: map['resolved_by'] != null ? int.tryParse(map['resolved_by'].toString()) : null,
      resolvedByName: map['resolved_by_name']?.toString(),
      resolvedAt: map['resolved_at'] != null ? DateTime.tryParse(map['resolved_at'].toString()) : null,
      resolvedNote: map['resolved_note']?.toString(),
      createdAt: map['created_at'] != null ? (DateTime.tryParse(map['created_at'].toString()) ?? DateTime.now()) : DateTime.now(),
      updatedAt: map['updated_at'] != null ? DateTime.tryParse(map['updated_at'].toString()) : null,
    );
  }
}
