import 'package:decimal/decimal.dart';

class DebtPaymentReceipt {
  final int id;
  final String receiptNo;
  final int customerId;
  final Decimal amountDue;
  final Decimal cashAmount;
  final Decimal transferAmount;
  final Decimal changeAmount;
  final Decimal netCash;
  final Decimal totalPaid;
  final String paymentMethod; // 'CASH', 'TRANSFER', 'MIXED'
  final int? shiftId;
  final int receivedBy;
  final String status; // 'COMPLETED', 'VOID'
  final String? idempotencyKey;
  final String? note;
  final DateTime createdAt;

  DebtPaymentReceipt({
    required this.id,
    required this.receiptNo,
    required this.customerId,
    required this.amountDue,
    required this.cashAmount,
    required this.transferAmount,
    required this.changeAmount,
    required this.netCash,
    required this.totalPaid,
    required this.paymentMethod,
    this.shiftId,
    required this.receivedBy,
    required this.status,
    this.idempotencyKey,
    this.note,
    required this.createdAt,
  });

  factory DebtPaymentReceipt.fromJson(Map<String, dynamic> json) {
    return DebtPaymentReceipt(
      id: int.parse(json['id'].toString()),
      receiptNo: json['receiptNo']?.toString() ?? '',
      customerId: int.parse(json['customerId'].toString()),
      amountDue: Decimal.parse(json['amountDue']?.toString() ?? '0'),
      cashAmount: Decimal.parse(json['cashAmount']?.toString() ?? '0'),
      transferAmount: Decimal.parse(json['transferAmount']?.toString() ?? '0'),
      changeAmount: Decimal.parse(json['changeAmount']?.toString() ?? '0'),
      netCash: Decimal.parse(json['netCash']?.toString() ?? '0'),
      totalPaid: Decimal.parse(json['totalPaid']?.toString() ?? '0'),
      paymentMethod: json['paymentMethod']?.toString() ?? 'CASH',
      shiftId: json['shiftId'] != null ? int.tryParse(json['shiftId'].toString()) : null,
      receivedBy: int.tryParse(json['receivedBy']?.toString() ?? '1') ?? 1,
      status: json['status']?.toString() ?? 'COMPLETED',
      idempotencyKey: json['idempotencyKey']?.toString(),
      note: json['note']?.toString(),
      createdAt: DateTime.parse(json['createdAt'].toString()),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'receiptNo': receiptNo,
      'customerId': customerId,
      'amountDue': amountDue.toDouble(),
      'cashAmount': cashAmount.toDouble(),
      'transferAmount': transferAmount.toDouble(),
      'changeAmount': changeAmount.toDouble(),
      'netCash': netCash.toDouble(),
      'totalPaid': totalPaid.toDouble(),
      'paymentMethod': paymentMethod,
      'shiftId': shiftId,
      'receivedBy': receivedBy,
      'status': status,
      'idempotencyKey': idempotencyKey,
      'note': note,
      'createdAt': createdAt.toIso8601String(),
    };
  }
}
