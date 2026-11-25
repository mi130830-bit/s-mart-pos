class BillingNote {
  final int? id;
  final int customerId;
  final String? customerName; // Joined from DB or passed for display
  final String documentNo;
  final DateTime issueDate;
  final DateTime dueDate;
  final double totalAmount;
  final double paidAmount;
  final double remainingAmount;
  final String? note;
  final String status; // 'PENDING', 'PAID', 'CANCELLED'
  final DateTime? createdAt;
  final int itemCount; // ✅ Added for display
  final DateTime? paymentDate; // ✅ Added for display

  BillingNote({
    this.id,
    required this.customerId,
    this.customerName,
    required this.documentNo,
    required this.issueDate,
    required this.dueDate,
    required this.totalAmount,
    this.paidAmount = 0.0,
    double? remainingAmount,
    this.note,
    this.status = 'PENDING',
    this.createdAt,
    this.itemCount = 0,
    this.paymentDate,
  }) : remainingAmount = remainingAmount ??
            (status == 'PAID'
                ? 0.0
                : (totalAmount - paidAmount)
                    .clamp(0.0, totalAmount < 0 ? 0.0 : totalAmount)
                    .toDouble());

  double get effectiveRemaining {
    if (status == 'PAID') return 0.0;
    final safeTotal = totalAmount < 0 ? 0.0 : totalAmount;
    return remainingAmount.clamp(0.0, safeTotal).toDouble();
  }

  double get effectivePaid {
    if (status == 'PAID') return totalAmount;
    final safeTotal = totalAmount < 0 ? 0.0 : totalAmount;
    return (totalAmount - effectiveRemaining).clamp(0.0, safeTotal).toDouble();
  }

  bool get isPartiallyPaid =>
      status != 'PAID' && effectivePaid > 0.01 && effectiveRemaining > 0.01;

  factory BillingNote.fromJson(Map<String, dynamic> json) {
    final status = json['status']?.toString() ?? 'PENDING';
    final totalAmount =
        double.tryParse(json['totalAmount']?.toString() ?? '') ?? 0.0;
    final safeTotal = totalAmount < 0 ? 0.0 : totalAmount;
    final paidAmount = double.tryParse(json['paidAmount']?.toString() ?? '') ??
        (status == 'PAID' ? totalAmount : 0.0);
    final remainingAmount =
        double.tryParse(json['remainingAmount']?.toString() ?? '') ??
            (status == 'PAID'
                ? 0.0
                : (totalAmount - paidAmount).clamp(0.0, safeTotal).toDouble());

    return BillingNote(
      id: int.tryParse(json['id']?.toString() ?? ''),
      customerId: int.tryParse(json['customerId']?.toString() ?? '') ?? 0,
      customerName: json['customerName'] as String?,
      documentNo: json['documentNo']?.toString() ?? '',
      issueDate:
          DateTime.tryParse(json['issueDate']?.toString() ?? '') ?? DateTime.now(),
      dueDate:
          DateTime.tryParse(json['dueDate']?.toString() ?? '') ?? DateTime.now(),
      totalAmount: totalAmount,
      paidAmount: paidAmount,
      remainingAmount: remainingAmount,
      note: json['note'] as String?,
      status: status,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
      itemCount: int.tryParse(json['itemCount']?.toString() ?? '') ?? 0,
      paymentDate: DateTime.tryParse(json['paymentDate']?.toString() ?? ''),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'customerId': customerId,
      'documentNo': documentNo,
      'issueDate': issueDate.toIso8601String(),
      'dueDate': dueDate.toIso8601String(),
      'totalAmount': totalAmount,
      'paidAmount': paidAmount,
      'remainingAmount': remainingAmount,
      'note': note,
      'status': status,
      'createdAt': createdAt?.toIso8601String(),
      'itemCount': itemCount,
      'paymentDate': paymentDate?.toIso8601String(),
    };
  }
}
