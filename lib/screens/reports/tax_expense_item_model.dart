/// ║  TaxExpenseItem — โมเดลรายการค่าใช้จ่ายจัดสรรภาษี 3 หมวด                 ║
/// ║  หมวด 1: ค่าเช่า (ม.40(5)) | หมวด 2: ที่ปรึกษา (ม.40(2)) | หมวด 3: เงินเดือน ║
/// ╚══════════════════════════════════════════════════════════════════════════╝
class TaxExpenseItem {
  String id;
  String category; // 'RENT', 'CONSULTING', 'SALARY'
  String payeeName;
  String payeeRole;
  String payeeIdCard;
  String payeeAddress;
  String bankName;
  String bankAccountNo;
  String description;
  double grossAmount;
  double whtRate; // 0.05, 0.03, 0.0
  double? fixedWhtAmount; // ใช้สำหรับ ภ.ง.ด.1 ที่คำนวณภาษีขั้นบันไดรายเดือน
  bool whtPending;
  String note;

  TaxExpenseItem({
    required this.id,
    required this.category,
    required this.payeeName,
    this.payeeRole = '',
    this.payeeIdCard = '',
    this.payeeAddress = '',
    this.bankName = '',
    this.bankAccountNo = '',
    required this.description,
    required this.grossAmount,
    required this.whtRate,
    this.fixedWhtAmount,
    this.whtPending = false,
    this.note = '',
  });

  double get whtAmount => fixedWhtAmount ?? (grossAmount * whtRate);
  double get netAmount => grossAmount - whtAmount;

  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category,
        'payeeName': payeeName,
        'payeeRole': payeeRole,
        'payeeIdCard': payeeIdCard,
        'payeeAddress': payeeAddress,
        'bankName': bankName,
        'bankAccountNo': bankAccountNo,
        'description': description,
        'grossAmount': grossAmount,
        'whtRate': whtRate,
        if (fixedWhtAmount != null) 'fixedWhtAmount': fixedWhtAmount,
        'whtPending': whtPending,
        'note': note,
      };

  factory TaxExpenseItem.fromJson(Map<String, dynamic> json) => TaxExpenseItem(
        id: json['id'] ?? '',
        category: json['category'] ?? 'RENT',
        payeeName: json['payeeName'] ?? '',
        payeeRole: json['payeeRole'] ?? '',
        payeeIdCard: json['payeeIdCard'] ?? '',
        payeeAddress: json['payeeAddress'] ?? '',
        bankName: json['bankName'] ?? '',
        bankAccountNo: json['bankAccountNo'] ?? '',
        description: json['description'] ?? '',
        grossAmount: (json['grossAmount'] as num?)?.toDouble() ?? 0.0,
        whtRate: (json['whtRate'] as num?)?.toDouble() ?? 0.0,
        fixedWhtAmount: (json['fixedWhtAmount'] as num?)?.toDouble(),
        whtPending: json['whtPending'] == true,
        note: json['note'] ?? '',
      );
}
