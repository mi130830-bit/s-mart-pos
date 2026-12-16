import '../../models/hr/employee_profile.dart';

/// Shared HR payroll and Thailand Social Security (SSO) calculation rules.
class HrPayrollRules {
  HrPayrollRules._();

  static const double ssoMinWageBase = 1650.0;
  static const double ssoMaxWageBase = 17500.0;
  static const double ssoRate = 0.05;

  /// Computes employee Social Security contribution using the statutory
  /// 1,650 - 17,500 THB wage base band (5%, rounded to nearest THB: 83 - 875 THB,
  /// Ministerial Regulation B.E. 2569-2571).
  static double computeSocialSecurityContribution(
    double grossWage, {
    required bool isSocialSecurity,
  }) {
    if (!isSocialSecurity || grossWage <= 0) return 0.0;
    final clampedWage = grossWage.clamp(ssoMinWageBase, ssoMaxWageBase);
    return (clampedWage * ssoRate).roundToDouble();
  }

  /// Computes base/daily gross wage consistently across payroll calculators.
  /// Daily-paid staff are paid strictly for actual worked days by default
  /// (approved leave days are unpaid for DAILY wageType).
  static double computeBaseOrDailyGross(
    EmployeeProfile emp, {
    required double workDays,
    required double leaveDays,
    bool includeApprovedLeaveForDaily = false,
  }) {
    if (emp.wageType == 'DAILY') {
      final paidDays =
          includeApprovedLeaveForDaily ? (workDays + leaveDays) : workDays;
      return paidDays * emp.dailyWage;
    }
    return emp.baseSalary;
  }
}
