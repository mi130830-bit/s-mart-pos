class Expense {
  final int id;
  final String title;
  final double amount;
  final String category;
  final DateTime date;
  final String? note; // Can be null
  final String type; // 'EXPENSE' or 'INCOME'
  final String ownerType; // 'PERSONAL_OLD' or 'COMPANY'
  final bool hasTaxInvoice;
  final String? taxInvoiceNo;
  final DateTime? taxInvoiceDate;
  final String? supplierName;
  final String? supplierTaxId;
  final double? vatBaseAmount;
  final double? vatAmount;
  final bool isDisallowedVat;

  Expense({
    required this.id,
    required this.title,
    required this.amount,
    required this.category,
    required this.date,
    this.note,
    this.type = 'EXPENSE',
    this.ownerType = 'PERSONAL_OLD',
    this.hasTaxInvoice = false,
    this.taxInvoiceNo,
    this.taxInvoiceDate,
    this.supplierName,
    this.supplierTaxId,
    this.vatBaseAmount,
    this.vatAmount,
    this.isDisallowedVat = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'title': title,
      'amount': amount,
      'category': category,
      'expenseDate': date.toIso8601String(),
      'note': note,
      'type': type,
      'owner_type': ownerType,
      'has_tax_invoice': hasTaxInvoice ? 1 : 0,
      'tax_invoice_no': taxInvoiceNo,
      'tax_invoice_date': taxInvoiceDate?.toIso8601String().split('T').first,
      'supplier_name': supplierName,
      'supplier_tax_id': supplierTaxId,
      'vat_base_amount': vatBaseAmount,
      'vat_amount': vatAmount,
      'is_disallowed_vat': isDisallowedVat ? 1 : 0,
    };
  }

  factory Expense.fromMap(Map<String, dynamic> map) {
    final hasTax = map['has_tax_invoice'] == 1 || map['has_tax_invoice'] == true;
    final disallowed = map['is_disallowed_vat'] == 1 || map['is_disallowed_vat'] == true;
    return Expense(
      id: int.tryParse(map['id']?.toString() ?? '0') ?? 0,
      title: map['title']?.toString() ?? '',
      amount: double.tryParse(map['amount']?.toString() ?? '0') ?? 0.0,
      category: map['category']?.toString() ?? 'ทั่วไป',
      date: DateTime.tryParse(map['expenseDate']?.toString() ?? '') ?? DateTime.now(),
      note: map['note']?.toString(),
      type: map['type']?.toString() ?? 'EXPENSE',
      ownerType: (map['owner_type']?.toString() ?? 'PERSONAL_OLD').toUpperCase(),
      hasTaxInvoice: hasTax,
      taxInvoiceNo: map['tax_invoice_no']?.toString(),
      taxInvoiceDate: map['tax_invoice_date'] != null
          ? DateTime.tryParse(map['tax_invoice_date'].toString())
          : null,
      supplierName: map['supplier_name']?.toString(),
      supplierTaxId: map['supplier_tax_id']?.toString(),
      vatBaseAmount: double.tryParse(map['vat_base_amount']?.toString() ?? ''),
      vatAmount: double.tryParse(map['vat_amount']?.toString() ?? ''),
      isDisallowedVat: disallowed,
    );
  }
}
