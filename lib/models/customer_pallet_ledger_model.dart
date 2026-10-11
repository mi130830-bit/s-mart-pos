import 'package:flutter/foundation.dart';

/// ประเภทของพาเลทหรือภาชนะมัดจำ
enum PalletType {
  wooden('WOODEN_PALLET', 'พาเลทไม้ทั่วไป', 150.0),
  scg('SCG_PALLET', 'พาเลทปูน SCG/ตราช้าง', 200.0),
  drum200L('DRUM_200L', 'ถังมัดจำ 200 ลิตร', 500.0),
  gasCylinder('GAS_CYLINDER', 'ถังแก๊ส/ถังเคมี', 1000.0),
  other('OTHER', 'ภาชนะมัดจำอื่นๆ', 0.0);

  final String code;
  final String label;
  final double defaultDeposit;

  const PalletType(this.code, this.label, this.defaultDeposit);

  static PalletType fromCode(String? code) {
    if (code == null) return PalletType.wooden;
    return PalletType.values.firstWhere(
      (e) => e.code.toUpperCase() == code.toUpperCase(),
      orElse: () => PalletType.wooden,
    );
  }
}

/// รายการเคลื่อนไหวในสมุดบัญชีคุมพาเลท/ถังมัดจำ
@immutable
class CustomerPalletLedgerEntry {
  final int id;
  final int branchId;
  final int customerId;
  final String palletType;
  final int? orderId;
  final String? jobId;
  final int? driverId;
  final String? driverName;
  final int qtyOut; // จำนวนที่ส่งไปให้ลูกค้า
  final int qtyIn;  // จำนวนที่รับคืนกลับมา
  final double depositPerUnit;
  final String? note;
  final String? idempotencyKey;
  final int? createdBy;
  final DateTime createdAt;

  const CustomerPalletLedgerEntry({
    required this.id,
    this.branchId = 1,
    required this.customerId,
    this.palletType = 'WOODEN_PALLET',
    this.orderId,
    this.jobId,
    this.driverId,
    this.driverName,
    this.qtyOut = 0,
    this.qtyIn = 0,
    this.depositPerUnit = 0.0,
    this.note,
    this.idempotencyKey,
    this.createdBy,
    required this.createdAt,
  });

  bool get isOut => qtyOut > 0;
  bool get isIn => qtyIn > 0;
  int get netChange => qtyOut - qtyIn;

  PalletType get typeEnum => PalletType.fromCode(palletType);

  factory CustomerPalletLedgerEntry.fromJson(Map<String, dynamic> json) {
    return CustomerPalletLedgerEntry(
      id: int.tryParse(json['id']?.toString() ?? '0') ?? 0,
      branchId: int.tryParse(json['branch_id']?.toString() ?? '1') ?? 1,
      customerId: int.tryParse(json['customer_id']?.toString() ?? '0') ?? 0,
      palletType: json['pallet_type']?.toString() ?? 'WOODEN_PALLET',
      orderId: int.tryParse(json['order_id']?.toString() ?? ''),
      jobId: json['job_id']?.toString(),
      driverId: int.tryParse(json['driver_id']?.toString() ?? ''),
      driverName: json['driver_name']?.toString(),
      qtyOut: int.tryParse(json['qty_out']?.toString() ?? '0') ?? 0,
      qtyIn: int.tryParse(json['qty_in']?.toString() ?? '0') ?? 0,
      depositPerUnit: double.tryParse(json['deposit_per_unit']?.toString() ?? '0.0') ?? 0.0,
      note: json['note']?.toString(),
      idempotencyKey: json['idempotency_key']?.toString(),
      createdBy: int.tryParse(json['created_by']?.toString() ?? ''),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'branch_id': branchId,
      'customer_id': customerId,
      'pallet_type': palletType,
      'order_id': orderId,
      'job_id': jobId,
      'driver_id': driverId,
      'driver_name': driverName,
      'qty_out': qtyOut,
      'qty_in': qtyIn,
      'deposit_per_unit': depositPerUnit,
      'note': note,
      'idempotency_key': idempotencyKey,
      'created_by': createdBy,
      'created_at': createdAt.toIso8601String(),
    };
  }
}

/// สรุปยอดพาเลทคงค้างของลูกค้า (Pallet Balance)
@immutable
class CustomerPalletBalance {
  final int customerId;
  final String palletType;
  final int balance; // ยอดค้าง (ส่งออก - รับคืน)
  final double estimatedDepositValue;

  const CustomerPalletBalance({
    required this.customerId,
    required this.palletType,
    required this.balance,
    this.estimatedDepositValue = 0.0,
  });

  PalletType get typeEnum => PalletType.fromCode(palletType);
  bool get hasPending => balance > 0;
}
