import 'shop_info.dart';

/// Standard Thai Revenue Department WHT record for PND 1 / 3 / 53 & 50 Tawi.
class WhtRecord {
  final int id;
  final String docNo;
  final String formType; // 'PND1', 'PND3', 'PND53'
  final DateTime paymentDate;
  final String payeeName;
  final String payeeTaxId;
  final String payeeAddress;
  final String incomeTypeCode;
  final String incomeDescription;
  final double grossAmount;
  final double whtRate; // e.g. 0.01, 0.03, 0.05
  final double whtAmount;
  final String payerCondition; // 'WITHHOLD', 'PAY_ALWAYS', 'PAY_ONCE', 'OTHER'
  final String? note;
  final String? sourceType; // 'MANUAL', 'SUPPLIER', 'EMPLOYEE', 'TAX_PLAN'
  final int? sourceId;

  const WhtRecord({
    this.id = 0,
    required this.docNo,
    required this.formType,
    required this.paymentDate,
    required this.payeeName,
    required this.payeeTaxId,
    required this.payeeAddress,
    required this.incomeTypeCode,
    required this.incomeDescription,
    required this.grossAmount,
    required this.whtRate,
    required this.whtAmount,
    this.payerCondition = 'WITHHOLD',
    this.note,
    this.sourceType = 'MANUAL',
    this.sourceId,
  });

  double get netAmount =>
      payerCondition == 'WITHHOLD' ? (grossAmount - whtAmount) : grossAmount;

  String get cleanPayeeTaxId => payeeTaxId.replaceAll(RegExp(r'\D'), '');

  String get formLabel {
    switch (formType) {
      case 'PND1':
        return 'ภ.ง.ด.1';
      case 'PND3':
        return 'ภ.ง.ด.3';
      case 'PND53':
      default:
        return 'ภ.ง.ด.53';
    }
  }

  String get conditionLabel {
    switch (payerCondition) {
      case 'PAY_ALWAYS':
        return 'ออกให้ตลอดไป';
      case 'PAY_ONCE':
        return 'ออกให้ครั้งเดียว';
      case 'OTHER':
        return 'อื่นๆ';
      case 'WITHHOLD':
      default:
        return 'หัก ณ ที่จ่าย';
    }
  }

  /// Calculates WHT amount cleanly for both standard withholding and gross-up.
  static double computeWhtAmount({
    required double grossAmount,
    required double whtRate,
    required String payerCondition,
  }) {
    if (grossAmount <= 0 || whtRate <= 0) return 0.0;
    if (payerCondition == 'PAY_ALWAYS' && whtRate < 1.0) {
      // ออกให้ตลอดไป: ภาษี = (เงินได้ * อัตรา) / (1 - อัตรา)
      return double.parse(
          ((grossAmount * whtRate) / (1.0 - whtRate)).toStringAsFixed(2));
    }
    return double.parse((grossAmount * whtRate).toStringAsFixed(2));
  }

  /// Validates required fields before generating a standard 50 Tawi PDF.
  List<String> validateForCertificate(ShopInfo shopInfo) {
    final missing = <String>[];

    if (shopInfo.name.trim().isEmpty) {
      missing.add('ชื่อผู้มีหน้าที่หักภาษี ณ ที่จ่าย (ตั้งค่าข้อมูลร้าน/บริษัท)');
    }
    final cleanShopTax = shopInfo.taxId.replaceAll(RegExp(r'\D'), '');
    if (cleanShopTax.length != 13) {
      missing.add(
          'เลขประจำตัวผู้เสียภาษี 13 หลักของบริษัท/ร้าน (ปัจจุบันมี ${cleanShopTax.length} หลัก)');
    }
    if (shopInfo.address.trim().isEmpty) {
      missing.add('ที่อยู่บริษัท/ร้าน (ตั้งค่าข้อมูลร้าน/บริษัท)');
    }

    if (payeeName.trim().isEmpty) {
      missing.add('ชื่อผู้ถูกหักภาษี ณ ที่จ่าย');
    }
    if (cleanPayeeTaxId.length != 13) {
      missing.add(
          'เลขประจำตัวผู้เสียภาษี / บัตรประชาชน 13 หลักของผู้ถูกหัก (ปัจจุบันมี ${cleanPayeeTaxId.length} หลัก)');
    }
    if (payeeAddress.trim().isEmpty) {
      missing.add('ที่อยู่ของผู้ถูกหักภาษี ณ ที่จ่าย');
    }
    if (incomeDescription.trim().isEmpty) {
      missing.add('รายละเอียดประเภทเงินได้');
    }
    if (grossAmount <= 0) {
      missing.add('จำนวนเงินที่จ่าย (ต้องมากกว่า 0)');
    }

    return missing;
  }

  factory WhtRecord.fromJson(Map<String, dynamic> json) {
    double toDouble(dynamic v) =>
        v is num ? v.toDouble() : (double.tryParse(v?.toString() ?? '') ?? 0.0);
    int toInt(dynamic v) =>
        v is int ? v : (int.tryParse(v?.toString() ?? '') ?? 0);

    return WhtRecord(
      id: toInt(json['id']),
      docNo: json['doc_no']?.toString() ?? json['docNo']?.toString() ?? '',
      formType:
          json['form_type']?.toString() ?? json['formType']?.toString() ?? 'PND53',
      paymentDate: DateTime.tryParse(
              json['payment_date']?.toString() ??
                  json['paymentDate']?.toString() ??
                  '') ??
          DateTime.now(),
      payeeName:
          json['payee_name']?.toString() ?? json['payeeName']?.toString() ?? '',
      payeeTaxId: json['payee_tax_id']?.toString() ??
          json['payeeTaxId']?.toString() ??
          '',
      payeeAddress: json['payee_address']?.toString() ??
          json['payeeAddress']?.toString() ??
          '',
      incomeTypeCode: json['income_type_code']?.toString() ??
          json['incomeTypeCode']?.toString() ??
          'SERVICE_3',
      incomeDescription: json['income_description']?.toString() ??
          json['incomeDescription']?.toString() ??
          '',
      grossAmount: toDouble(json['gross_amount'] ?? json['grossAmount']),
      whtRate: toDouble(json['wht_rate'] ?? json['whtRate']),
      whtAmount: toDouble(json['wht_amount'] ?? json['whtAmount']),
      payerCondition: json['payer_condition']?.toString() ??
          json['payerCondition']?.toString() ??
          'WITHHOLD',
      note: json['note']?.toString(),
      sourceType:
          json['source_type']?.toString() ?? json['sourceType']?.toString(),
      sourceId: json['source_id'] != null
          ? toInt(json['source_id'])
          : (json['sourceId'] != null ? toInt(json['sourceId']) : null),
    );
  }

  WhtRecord copyWith({
    int? id,
    String? docNo,
    String? formType,
    DateTime? paymentDate,
    String? payeeName,
    String? payeeTaxId,
    String? payeeAddress,
    String? incomeTypeCode,
    String? incomeDescription,
    double? grossAmount,
    double? whtRate,
    double? whtAmount,
    String? payerCondition,
    String? note,
    String? sourceType,
    int? sourceId,
  }) {
    return WhtRecord(
      id: id ?? this.id,
      docNo: docNo ?? this.docNo,
      formType: formType ?? this.formType,
      paymentDate: paymentDate ?? this.paymentDate,
      payeeName: payeeName ?? this.payeeName,
      payeeTaxId: payeeTaxId ?? this.payeeTaxId,
      payeeAddress: payeeAddress ?? this.payeeAddress,
      incomeTypeCode: incomeTypeCode ?? this.incomeTypeCode,
      incomeDescription: incomeDescription ?? this.incomeDescription,
      grossAmount: grossAmount ?? this.grossAmount,
      whtRate: whtRate ?? this.whtRate,
      whtAmount: whtAmount ?? this.whtAmount,
      payerCondition: payerCondition ?? this.payerCondition,
      note: note ?? this.note,
      sourceType: sourceType ?? this.sourceType,
      sourceId: sourceId ?? this.sourceId,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'doc_no': docNo,
        'form_type': formType,
        'payment_date': paymentDate.toIso8601String(),
        'payee_name': payeeName,
        'payee_tax_id': payeeTaxId,
        'payee_address': payeeAddress,
        'income_type_code': incomeTypeCode,
        'income_description': incomeDescription,
        'gross_amount': grossAmount,
        'wht_rate': whtRate,
        'wht_amount': whtAmount,
        'payer_condition': payerCondition,
        'note': note,
        'source_type': sourceType,
        'source_id': sourceId,
      };
}

/// Standard income category options for WHT registration.
class WhtIncomeOption {
  final String code;
  final String label;
  final double defaultRate;
  final String sectionNo; // Maps to 50 Tawi row 1..6

  const WhtIncomeOption({
    required this.code,
    required this.label,
    required this.defaultRate,
    required this.sectionNo,
  });

  static const List<WhtIncomeOption> options = [
    WhtIncomeOption(
      code: '40_1',
      label: 'เงินเดือน ค่าจ้าง โบนัส (ม.40(1))',
      defaultRate: 0.0,
      sectionNo: '1',
    ),
    WhtIncomeOption(
      code: '40_2',
      label: 'ค่าธรรมเนียม ค่านายหน้า ที่ปรึกษา (ม.40(2))',
      defaultRate: 0.03,
      sectionNo: '2',
    ),
    WhtIncomeOption(
      code: '40_5_RENT',
      label: 'ค่าเช่าทรัพย์สิน / อาคาร / ที่ดิน (5%)',
      defaultRate: 0.05,
      sectionNo: '5',
    ),
    WhtIncomeOption(
      code: 'SERVICE_3',
      label: 'ค่าจ้างทำของ / ค่าบริการ (3%)',
      defaultRate: 0.03,
      sectionNo: '5',
    ),
    WhtIncomeOption(
      code: 'TRANSPORT_1',
      label: 'ค่าขนส่ง (1%)',
      defaultRate: 0.01,
      sectionNo: '5',
    ),
    WhtIncomeOption(
      code: 'ADVERTISING_2',
      label: 'ค่าโฆษณา (2%)',
      defaultRate: 0.02,
      sectionNo: '5',
    ),
    WhtIncomeOption(
      code: 'OTHER',
      label: 'อื่นๆ (ระบุอัตราเอง)',
      defaultRate: 0.03,
      sectionNo: '6',
    ),
  ];

  static WhtIncomeOption byCode(String code) {
    return options.firstWhere(
      (e) => e.code == code,
      orElse: () => options.last,
    );
  }
}
