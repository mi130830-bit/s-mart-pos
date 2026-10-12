import 'package:decimal/decimal.dart';

class DebtorTransaction {
  final int id;
  final int customerId;
  final int? orderId;
  final int? receiptId;
  final String type; // 'CREDIT_SALE', 'PAYMENT', 'DEBT_PAYMENT', 'RETURN_CREDIT'
  final String? paymentMethod; // 'CASH', 'TRANSFER', 'MIXED', or null for legacy
  final Decimal amount;
  final Decimal balanceBefore;
  final Decimal balanceAfter;
  final String note;
  final bool isDeleted;
  final DateTime createdAt;

  DebtorTransaction({
    required this.id,
    required this.customerId,
    this.orderId,
    this.receiptId,
    required this.type,
    this.paymentMethod,
    required this.amount,
    required this.balanceBefore,
    required this.balanceAfter,
    required this.note,
    this.isDeleted = false,
    required this.createdAt,
  });

  /// แสดงข้อความช่องทางการชำระ (ถ้าข้อมูลเก่าไม่มี ให้ระบุว่า "ไม่ระบุช่องทาง")
  String get paymentMethodDisplay {
    if (type != 'DEBT_PAYMENT' && type != 'PAYMENT') return '-';
    if (paymentMethod == null || paymentMethod!.trim().isEmpty) {
      return 'ไม่ระบุช่องทาง';
    }
    switch (paymentMethod!.toUpperCase()) {
      case 'CASH':
        return 'เงินสด';
      case 'TRANSFER':
      case 'QR':
        return 'เงินโอน';
      case 'MIXED':
        return 'จ่ายผสม (สด+โอน)';
      default:
        return paymentMethod!;
    }
  }

  factory DebtorTransaction.fromJson(Map<String, dynamic> json) {
    return DebtorTransaction(
      id: int.parse(json['id'].toString()),
      customerId: int.parse(json['customerId'].toString()),
      orderId: json['orderId'] != null
          ? int.tryParse(json['orderId'].toString())
          : null,
      receiptId: json['receiptId'] != null
          ? int.tryParse(json['receiptId'].toString())
          : null,
      type: json['transactionType']?.toString() ?? 'PAYMENT',
      paymentMethod: json['paymentMethod']?.toString(),
      amount: Decimal.parse(json['amount']?.toString() ?? '0'),
      balanceBefore: json['balanceBefore'] != null
          ? Decimal.parse(json['balanceBefore'].toString())
          : Decimal.zero,
      balanceAfter: json['balanceAfter'] != null
          ? Decimal.parse(json['balanceAfter'].toString())
          : Decimal.zero,
      note: json['note']?.toString() ?? '',
      isDeleted: json['isDeleted'] == 1 || json['isDeleted'] == true,
      createdAt: DateTime.parse(json['createdAt'].toString()),
    );
  }
}
