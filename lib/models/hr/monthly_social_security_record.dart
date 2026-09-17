class MonthlySocialSecurityRecord {
  final int employeeId;
  final String displayName;
  final String? idCard;
  final String roleType;
  final String wageType; // 'DAILY', 'MONTHLY'
  final double dailyWage;
  final double baseSalary;
  final double workDays;
  final double leaveDays;
  final double grossWage;
  final double employeeSocialSecurity;
  final double employerSocialSecurity;
  final double totalSocialSecurity;
  final bool isSocialSecurity;

  MonthlySocialSecurityRecord({
    required this.employeeId,
    required this.displayName,
    this.idCard,
    required this.roleType,
    required this.wageType,
    this.dailyWage = 0.0,
    this.baseSalary = 0.0,
    this.workDays = 0.0,
    this.leaveDays = 0.0,
    required this.grossWage,
    required this.employeeSocialSecurity,
    required this.employerSocialSecurity,
    required this.totalSocialSecurity,
    this.isSocialSecurity = true,
  });

  /// จัดรูปแบบเลขประจำตัวประชาชน 13 หลัก เป็น x-xxxx-xxxxx-xx-x
  String get formattedIdCard {
    final clean = (idCard ?? '').replaceAll(RegExp(r'\D'), '');
    if (clean.length == 13) {
      return '${clean.substring(0, 1)}-${clean.substring(1, 5)}-${clean.substring(5, 10)}-${clean.substring(10, 12)}-${clean.substring(12, 13)}';
    }
    return idCard ?? '-';
  }

  /// แสดงข้อความประเภทค่าจ้างและอัตรา
  String get wageRateText {
    if (wageType == 'DAILY') {
      return '฿${dailyWage.toStringAsFixed(0)}/วัน';
    } else {
      return '฿${baseSalary.toStringAsFixed(0)}/เดือน';
    }
  }

  MonthlySocialSecurityRecord copyWith({
    int? employeeId,
    String? displayName,
    String? idCard,
    String? roleType,
    String? wageType,
    double? dailyWage,
    double? baseSalary,
    double? workDays,
    double? leaveDays,
    double? grossWage,
    double? employeeSocialSecurity,
    double? employerSocialSecurity,
    double? totalSocialSecurity,
    bool? isSocialSecurity,
  }) {
    return MonthlySocialSecurityRecord(
      employeeId: employeeId ?? this.employeeId,
      displayName: displayName ?? this.displayName,
      idCard: idCard ?? this.idCard,
      roleType: roleType ?? this.roleType,
      wageType: wageType ?? this.wageType,
      dailyWage: dailyWage ?? this.dailyWage,
      baseSalary: baseSalary ?? this.baseSalary,
      workDays: workDays ?? this.workDays,
      leaveDays: leaveDays ?? this.leaveDays,
      grossWage: grossWage ?? this.grossWage,
      employeeSocialSecurity:
          employeeSocialSecurity ?? this.employeeSocialSecurity,
      employerSocialSecurity:
          employerSocialSecurity ?? this.employerSocialSecurity,
      totalSocialSecurity: totalSocialSecurity ?? this.totalSocialSecurity,
      isSocialSecurity: isSocialSecurity ?? this.isSocialSecurity,
    );
  }
}
