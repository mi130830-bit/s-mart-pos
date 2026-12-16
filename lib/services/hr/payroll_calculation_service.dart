import '../../models/hr/employee_profile.dart';
import '../../models/hr/payroll_record.dart';
import '../../repositories/hr/employee_repository.dart';
import '../../repositories/hr/attendance_repository.dart';
import '../../repositories/hr/advance_repository.dart';
import 'hr_payroll_rules.dart';

class PayrollCalculationService {
  final EmployeeRepository _employeeRepo = EmployeeRepository();
  final AttendanceRepository _attendanceRepo = AttendanceRepository();
  final AdvanceRepository _advanceRepo = AdvanceRepository();

  Future<List<PayrollRecord>> calculateAllForPeriod(
      DateTime start, DateTime end,
      {String? payCycleFilter, bool skipAdvanceDeduction = false}) async {
    final employees = await _employeeRepo.getAll(activeOnly: true);
    final isAllCycle = payCycleFilter == 'ALL';
    final eligible = <EmployeeProfile>[];

    for (final emp in employees) {
      if (payCycleFilter != null &&
          payCycleFilter != 'ALL' &&
          emp.payCycle != payCycleFilter) {
        continue;
      }
      if (isAllCycle && emp.payCycle == 'MONTHLY') {
        continue;
      }
      eligible.add(emp);
    }
    if (eligible.isEmpty) return [];

    // Pre-compute work days in batch per date window to eliminate N+1 queries.
    final dailyFinalDayEmployees = <EmployeeProfile>[];
    final fullPeriodEmployees = <EmployeeProfile>[];
    for (final emp in eligible) {
      if (emp.payCycle == 'DAILY' && isAllCycle) {
        dailyFinalDayEmployees.add(emp);
      } else {
        fullPeriodEmployees.add(emp);
      }
    }

    final Map<int, double> workDaysByEmp = {};
    final Map<int, double> leaveDaysByEmp = {};
    if (fullPeriodEmployees.isNotEmpty) {
      workDaysByEmp.addAll(
        await _attendanceRepo.countWorkDaysMap(fullPeriodEmployees, start, end),
      );
      leaveDaysByEmp.addAll(
        await _attendanceRepo.countApprovedLeaveDaysMap(start, end),
      );
    }
    if (dailyFinalDayEmployees.isNotEmpty) {
      workDaysByEmp.addAll(
        await _attendanceRepo.countWorkDaysMap(
            dailyFinalDayEmployees, end, end),
      );
      final dailyLeaveMap = await _attendanceRepo.countApprovedLeaveDaysMap(
        end,
        end,
      );
      for (final emp in dailyFinalDayEmployees) {
        leaveDaysByEmp[emp.id] = dailyLeaveMap[emp.id] ?? 0.0;
      }
    }

    final List<PayrollRecord> records = [];
    for (final emp in eligible) {
      final record = await calculatePayroll(
        emp.id,
        start,
        end,
        isAllCycle: isAllCycle,
        skipAdvanceDeduction: skipAdvanceDeduction,
        preloadedEmployee: emp,
        preloadedWorkDays: workDaysByEmp[emp.id] ?? 0.0,
        preloadedLeaveDays: leaveDaysByEmp[emp.id] ?? 0.0,
      );
      if (record != null) {
        records.add(record);
      }
    }
    return records;
  }

  Future<PayrollRecord?> calculatePayroll(
      int employeeId, DateTime periodStart, DateTime periodEnd,
      {bool isAllCycle = false,
      bool skipAdvanceDeduction = false,
      EmployeeProfile? preloadedEmployee,
      double? preloadedWorkDays,
      double? preloadedLeaveDays}) async {
    // 1. Get Employee Profile
    final emp = preloadedEmployee ?? await _employeeRepo.getById(employeeId);
    if (emp == null) return null;

    // 2. Adjust Period based on Pay Cycle
    DateTime calcStart = periodStart;
    DateTime calcEnd = periodEnd;

    if (emp.payCycle == 'DAILY' && isAllCycle) {
      // ✅ ถ้ารวมทุกรอบจ่าย พนักงานรายวันให้คิดเฉพาะวันสุดท้ายของรอบ (end date)
      // เพื่อป้องกันการจ่ายซ้ำซ้อนกับวันก่อนหน้าที่จ่ายไปแล้ว และรองรับการคิดย้อนหลัง
      calcStart = periodEnd;
      calcEnd = periodEnd;
    }

    // 3. Count Work Days from Attendance
    final workDays = preloadedWorkDays ??
        await _attendanceRepo.countWorkDays(employeeId, calcStart, calcEnd);

    // We'll skip absent/late calc for now to keep it simple unless needed.
    final int absentDays = 0;
    final int lateCount = 0;

    // 4. Get Leave Days (clipped to [calcStart..calcEnd], excluding Sundays & holidays)
    double leaveDays = preloadedLeaveDays ??
        await _attendanceRepo.countApprovedLeaveDays(
            employeeId, calcStart, calcEnd);

    // ✅ ป้องกันการนับวันทำงาน + วันลาเกินจำนวนวันจริงในรอบ (Auto-cap protection)
    final int maxDaysInPeriod = calcEnd.difference(calcStart).inDays + 1;
    if (workDays + leaveDays > maxDaysInPeriod) {
      leaveDays = (maxDaysInPeriod - workDays).clamp(0.0, leaveDays);
    }

    // 5. Get Trip Count (If Driver) - ยกเลิกตามที่พี่ติสั่ง ไม่คิดรวมในนี้
    int tripCount = 0;
    double tripTotalFee = 0.0;

    // 6. Calculate Gross Pay
    double dailyWageTotal = 0.0;
    double baseSalary = 0.0;

    if (emp.wageType == 'DAILY') {
      // Paid for actual work days only (หยุด/ลา ไม่ได้ค่าแรงสำหรับรายวัน)
      dailyWageTotal = HrPayrollRules.computeBaseOrDailyGross(
        emp,
        workDays: workDays,
        leaveDays: leaveDays,
      );
    } else {
      // MONTHLY
      baseSalary = emp.baseSalary;
    }

    double overtimeHours = 0.0;
    double overtimePay = 0.0;
    double bonus = 0.0;

    double grossPay =
        dailyWageTotal + baseSalary + tripTotalFee + overtimePay + bonus;

    // 6. Get Outstanding Advances
    final outstandingAdvances = await _advanceRepo.getOutstanding(employeeId,
        eligibleThrough: periodEnd);
    // double remainingAdvancesToDeduct = grossPay * 0.8; // Allow max 80% deduction? Or total. Let's say we try to deduct as much as possible but leave some minimum, or just deduct all.
    double actualDeducted = 0.0;

    // For simplicity, let's try to deduct up to grossPay
    if (!skipAdvanceDeduction) {
      for (var adv in outstandingAdvances) {
        if (actualDeducted >= grossPay) break;

        // If installmentAmount is set, we only deduct up to installmentAmount per period
        // Otherwise we try to deduct the full remainingAmount
        double targetDeduction = adv.installmentAmount ?? adv.remainingAmount;
        if (targetDeduction > adv.remainingAmount) {
          targetDeduction = adv.remainingAmount;
        }

        double canDeduct = targetDeduction;
        if (actualDeducted + canDeduct > grossPay) {
          canDeduct =
              grossPay - actualDeducted; // Only deduct what's left of salary
        }

        actualDeducted += canDeduct;
      }
    }

    // Compute SSO for enrolled monthly staff using shared 1,650 - 17,500 rule (83 - 875 THB);
    // daily/weekly cash vouchers remain 0 unless monthly cycle.
    final double socialSecurity =
        HrPayrollRules.computeSocialSecurityContribution(
      grossPay,
      isSocialSecurity: emp.isSocialSecurity && emp.payCycle == 'MONTHLY',
    );
    double otherDeductions = 0.0;

    double totalDeductions = actualDeducted + socialSecurity + otherDeductions;
    double netPay = grossPay - totalDeductions;

    // Create Draft Record
    return PayrollRecord(
      id: 0,
      employeeId: employeeId,
      payCycle: emp.payCycle,
      periodStart:
          periodStart, // ใช้ periodStart เดิมเพื่อให้แสดงใน UI รวมทุกรอบจ่ายได้
      periodEnd: periodEnd,
      workDays: workDays,
      absentDays: absentDays,
      lateCount: lateCount,
      leaveDays: leaveDays,
      dailyWageTotal: dailyWageTotal,
      baseSalary: baseSalary,
      tripCount: tripCount,
      tripTotalFee: tripTotalFee,
      overtimeHours: overtimeHours,
      overtimePay: overtimePay,
      bonus: bonus,
      grossPay: grossPay,
      advanceDeductions:
          actualDeducted, // We will actually apply these deductions to DB when Payroll is 'CONFIRMED' or 'PAID'
      socialSecurity: socialSecurity,
      otherDeductions: otherDeductions,
      totalDeductions: totalDeductions,
      netPay: netPay,
      status: 'DRAFT',
      employeeName: emp.displayName,
    );
  }
}
