import '../../models/hr/attendance_log.dart';
import '../../models/hr/employee_profile.dart';
import '../../models/hr/leave_request.dart';
import '../../models/hr/special_holiday.dart';
import '../mysql_service.dart';
import 'attendance_calculation_service.dart';

DateTime attendanceDate(DateTime value) =>
    DateTime(value.year, value.month, value.day);

// Verified owner employee IDs; do not exempt other ADMIN/HR staff by role.
bool attendanceAbsenceExempt(EmployeeProfile employee) =>
    const {22, 23}.contains(employee.id);

const attendanceLeaveTypes = {
  'SICK': 'ลาป่วย',
  'PERSONAL': 'ลากิจ',
  'VACATION': 'ลาพักร้อน',
  'MATERNITY': 'ลาคลอด',
  'OTHER': 'ลาอื่น ๆ',
};

String attendanceLeaveLabel(LeaveRequest leave) {
  final format = switch (leave.leaveFormat.toUpperCase()) {
    'HALF_MORNING' || 'HALF_DAY_MORNING' => 'ครึ่งวันเช้า',
    'HALF_AFTERNOON' || 'HALF_DAY_AFTERNOON' => 'ครึ่งวันบ่าย',
    'HOURLY' => 'รายชั่วโมง',
    _ => 'เต็มวัน',
  };
  return '${attendanceLeaveTypes[leave.leaveType] ?? leave.leaveType} ($format)';
}

class AttendanceReportDay {
  final DateTime date;
  final AttendanceLog? log;
  final List<LeaveRequest> leaves;
  final Map<String, double> leaveByType;
  final String? holiday;
  final bool isFullDayHoliday;
  final bool eligible;
  final bool future;
  final bool today;
  final double absent;
  final bool absenceExempt;

  AttendanceReportDay(
      {required this.date,
      this.log,
      required this.leaves,
      required this.leaveByType,
      this.holiday,
      this.isFullDayHoliday = true,
      required this.eligible,
      required this.future,
      required this.today,
      required this.absent,
      this.absenceExempt = false});

  bool get present => eligible && !future && log?.clockIn != null;
  double get leaveDays => leaveByType.values.fold(0.0, (a, b) => a + b);
  bool get hasLeave => leaves.any((l) => l.status == 'APPROVED');
  String get status => [
        if (present) 'มาทำงาน',
        if (absent > 0) 'ขาด $absent วัน',
        if (hasLeave) 'ลา',
        if (holiday != null) holiday!,
        if (!eligible) 'นอกช่วงการจ้างงาน',
        if (eligible && future && !hasLeave) 'ยังไม่ถึงวัน',
        if (eligible && absenceExempt && !present && !hasLeave)
          'ยกเว้นลงเวลา (เจ้าของร้าน)',
        if (eligible &&
            !absenceExempt &&
            today &&
            !present &&
            !hasLeave &&
            (holiday == null || !isFullDayHoliday))
          'ยังไม่ลงเวลา',
        if (present && log?.clockOut == null && !today) 'ลงเวลาไม่ครบ',
        if (leaves.any((l) => l.status == 'PENDING')) 'ใบลารออนุมัติ',
      ].join(' / ');
}

class AttendanceReportService {
  Future<List<AttendanceReportDay>> load(
      EmployeeProfile employee, DateTime start, DateTime end,
      {DateTime? now}) async {
    final db = MySQLService();
    Future<List<Map<String, dynamic>>> read(
        String sql, Map<String, dynamic> values) async {
      final rows = await db.query(sql, values);
      if (!db.isConnected()) {
        throw StateError('เชื่อมต่อฐานข้อมูลไม่สำเร็จ ไม่สามารถสรุปวันขาดได้');
      }
      return rows;
    }

    final params = {
      'id': employee.id,
      'start': start.toIso8601String().split('T')[0],
      'end': end.toIso8601String().split('T')[0]
    };
    final logs = await read(
        'SELECT * FROM attendance_log WHERE employee_id = :id AND date >= :start AND date <= :end ORDER BY date, id',
        params);
    final leaves = await read(
        "SELECT * FROM leave_request WHERE employee_id = :id AND start_date < DATE_ADD(:end, INTERVAL 1 DAY) AND end_date >= :start AND status IN ('APPROVED', 'PENDING') ORDER BY id",
        params);
    final holidays = await read(
        'SELECT * FROM special_holiday WHERE date >= :start AND date <= :end',
        {'start': params['start'], 'end': params['end']});
    return calculate(
        employee: employee,
        start: start,
        end: end,
        now: now ?? DateTime.now(),
        logs: logs.map(AttendanceLog.fromJson).toList(),
        leaves: leaves.map(LeaveRequest.fromJson).toList(),
        holidays: holidays.map(SpecialHoliday.fromJson).toList());
  }

  static List<AttendanceReportDay> calculate(
      {required EmployeeProfile employee,
      required DateTime start,
      required DateTime end,
      required DateTime now,
      required List<AttendanceLog> logs,
      required List<LeaveRequest> leaves,
      required List<SpecialHoliday> holidays}) {
    final today = attendanceDate(now);
    final logMap = <DateTime, AttendanceLog>{};
    for (final log in logs.where((l) => l.employeeId == employee.id)) {
      final key = attendanceDate(log.date);
      if (!logMap.containsKey(key) || log.clockIn != null) logMap[key] = log;
    }
    final holidayMap = {
      for (final h in holidays) attendanceDate(h.date): h
    };
    final result = <AttendanceReportDay>[];
    for (var date = attendanceDate(start);
        !date.isAfter(attendanceDate(end));
        date = DateTime(date.year, date.month, date.day + 1)) {
      final eligible = (employee.hireDate == null ||
              !date.isBefore(attendanceDate(employee.hireDate!))) &&
          (employee.resignDate == null ||
              !date.isAfter(attendanceDate(employee.resignDate!)));
      final specialHoliday = holidayMap[date];
      final isSunday = date.weekday == DateTime.sunday;
      final isHalfDaySat =
          AttendanceCalculationService.isRegularHalfDaySaturday(date);
      final isFullDayHoliday = isSunday ||
          (specialHoliday?.isFullDay ?? false) ||
          (specialHoliday == null && isHalfDaySat);
      final double openCapacity = isFullDayHoliday
          ? 0.0
          : (specialHoliday?.openFraction ?? 1.0);
      final String? holiday = isSunday
          ? (specialHoliday != null
              ? '${specialHoliday.name} (วันอาทิตย์)'
              : 'วันหยุดวันอาทิตย์')
          : (specialHoliday != null
              ? (specialHoliday.isFullDay
                  ? specialHoliday.name
                  : '${specialHoliday.name} (${specialHoliday.shortLabel})')
              : (isHalfDaySat ? 'วันเสาร์ (ครึ่งเช้า • ไม่คิดขาด/ลา)' : null));
      final dayLeaves = leaves
          .where((l) =>
              l.employeeId == employee.id &&
              (l.status == 'APPROVED' || l.status == 'PENDING') &&
              !date.isBefore(attendanceDate(l.startDate)) &&
              !date.isAfter(attendanceDate(l.endDate)))
          .toList();
      final byType = <String, double>{};
      // Totals stop at today; future approved leave remains visible on the calendar.
      // On a half-day special holiday, leave only counts up to the open half-day (0.5).
      if (eligible && openCapacity > 0 && !date.isAfter(today)) {
        var remaining = openCapacity;
        for (final leave in dayLeaves.where((l) => l.status == 'APPROVED')) {
          final fraction = switch (leave.leaveFormat.toUpperCase()) {
            'HALF_MORNING' ||
            'HALF_AFTERNOON' ||
            'HALF_DAY_MORNING' ||
            'HALF_DAY_AFTERNOON' =>
              0.5,
            'HOURLY' => leave.totalDays /
                (attendanceDate(leave.endDate)
                        .difference(attendanceDate(leave.startDate))
                        .inDays +
                    1),
            _ => 1.0,
          };
          final days = fraction.clamp(0.0, remaining).toDouble();
          final type = attendanceLeaveTypes.containsKey(leave.leaveType)
              ? leave.leaveType
              : 'OTHER';
          byType[type] = (byType[type] ?? 0) + days;
          remaining -= days;
        }
      }
      final leaveDays = byType.values.fold(0.0, (a, b) => a + b);
      final log = logMap[date];
      final absent = !attendanceAbsenceExempt(employee) &&
              eligible &&
              openCapacity > 0 &&
              date.isBefore(today) &&
              log?.clockIn == null
          ? (openCapacity - leaveDays).clamp(0.0, openCapacity).toDouble()
          : 0.0;
      result.add(AttendanceReportDay(
          date: date,
          log: log,
          leaves: dayLeaves,
          leaveByType: byType,
          holiday: holiday,
          isFullDayHoliday: isFullDayHoliday,
          eligible: eligible,
          future: date.isAfter(today),
          today: date == today,
          absent: absent,
          absenceExempt: attendanceAbsenceExempt(employee)));
    }
    return result;
  }
}
