import 'package:flutter_test/flutter_test.dart';
import 'package:excel/excel.dart';
import 'package:pos_desktop/models/hr/attendance_log.dart';
import 'package:pos_desktop/models/hr/employee_profile.dart';
import 'package:pos_desktop/models/hr/leave_request.dart';
import 'package:pos_desktop/models/hr/special_holiday.dart';
import 'package:pos_desktop/services/hr/attendance_report_service.dart';
import 'package:pos_desktop/services/hr/attendance_report_export.dart';

void main() {
  test('Only verified owners are absence exempt; leave and presence remain',
      () {
    for (final id in [22, 23, 24]) {
      final person = EmployeeProfile(
          id: id,
          displayName: 'Renamed owner',
          roleType: 'ADMIN',
          wageType: 'MONTHLY');
      final days = AttendanceReportService.calculate(
          employee: person,
          start: DateTime(2026, 10, 1),
          end: DateTime(2026, 10, 3),
          now: DateTime(2026, 10, 5),
          holidays: [],
          logs: [
            AttendanceLog(
                id: 1,
                employeeId: id,
                date: DateTime(2026, 10, 3),
                clockIn: DateTime(2026, 10, 3, 8),
                method: 'PIN',
                status: 'ON_TIME')
          ],
          leaves: [
            LeaveRequest(
                id: 1,
                employeeId: id,
                leaveType: 'PERSONAL',
                leaveFormat: 'HALF_MORNING',
                startDate: DateTime(2026, 10, 2),
                endDate: DateTime(2026, 10, 2),
                totalDays: .5,
                status: 'APPROVED')
          ]);
      expect(days[0].absent, id == 24 ? 1 : 0);
      expect(days[1].absent, id == 24 ? .5 : 0);
      expect(days[1].leaveDays, .5);
      expect(days[2].present, isTrue);
      if (id != 24) {
        expect(days[0].status, contains('เจ้าของร้าน'));
        final book = AttendanceReportExport.workbook(
            {person: days},
            DateTime(2026, 10, 1),
            DateTime(2026, 10, 3),
            DateTime(2026, 10, 5));
        expect(book['สรุป'].rows[3][4]!.value, DoubleCellValue(0));
        expect(book['สรุป'].rows[3].last!.value.toString(),
            contains('เจ้าของร้าน'));
      }
    }
  });
  final employee = EmployeeProfile(
      id: 1,
      displayName: 'Test',
      roleType: 'DRIVER',
      wageType: 'DAILY',
      hireDate: DateTime(2026, 10, 2),
      resignDate: DateTime(2026, 10, 9));
  LeaveRequest leave(int day,
          {String format = 'FULL_DAY',
          String status = 'APPROVED',
          double days = 1}) =>
      LeaveRequest(
          id: day,
          employeeId: 1,
          leaveType: 'SICK',
          leaveFormat: format,
          startDate: DateTime(2026, 10, day),
          endDate: DateTime(2026, 10, day, 23),
          totalDays: days,
          status: status);
  List<AttendanceReportDay> calculate(
          {List<AttendanceLog> logs = const [],
          List<LeaveRequest> leaves = const [],
          List<SpecialHoliday> holidays = const []}) =>
      AttendanceReportService.calculate(
          employee: employee,
          start: DateTime(2026, 10),
          end: DateTime(2026, 10, 12),
          now: DateTime(2026, 10, 8),
          logs: logs,
          leaves: leaves,
          holidays: holidays);

  test('Excludes Sundays, holidays, today, future and employment boundaries',
      () {
    final result = calculate(holidays: [
      SpecialHoliday(
          id: 1,
          date: DateTime(2026, 10, 5),
          name: 'Holiday',
          createdAt: DateTime(2026))
    ]);
    expect(
        result.where((d) => d.absent > 0).map((d) => d.date.day), [2, 3, 6, 7]);
    expect(result[9].eligible, isFalse);
  });
  test('Approved full leave, partial leave and pending leave are separate', () {
    final result = calculate(leaves: [
      leave(2),
      leave(3, format: 'HALF_MORNING', days: .5),
      leave(6, status: 'PENDING')
    ]);
    expect(result[1].absent, 0);
    expect(result[1].leaveDays, 1);
    expect(result[2].absent, .5);
    expect(result[2].leaveDays, .5);
    expect(result[5].absent, 1);
    expect(result[5].leaveDays, 0);
  });
  test('All clock-in methods count present; leave can coexist with presence',
      () {
    for (final method in [
      'FINGERPRINT',
      'PIN',
      'MOBILE_GPS',
      'ADMIN_OVERRIDE'
    ]) {
      final result = calculate(logs: [
        AttendanceLog(
            id: 1,
            employeeId: 1,
            date: DateTime(2026, 10, 3),
            clockIn: DateTime(2026, 10, 3, 12),
            method: method,
            status: 'ON_TIME')
      ], leaves: [
        leave(3, format: 'HALF_MORNING', days: .5)
      ]);
      expect(result[2].present, isTrue);
      expect(result[2].absent, 0);
      expect(result[2].leaveDays, .5);
      expect(result[2].status, contains('ลงเวลาไม่ครบ'));
    }
  });
  test('Cross-month leave clips to period and ignores Sundays', () {
    final result = calculate(leaves: [
      LeaveRequest(
          id: 1,
          employeeId: 1,
          leaveType: 'PERSONAL',
          startDate: DateTime(2026, 9, 30),
          endDate: DateTime(2026, 10, 5),
          totalDays: 6,
          status: 'APPROVED')
    ]);
    expect(result.fold(0.0, (a, d) => a + d.leaveDays), 3);
  });
  test('Hourly fractions and overlapping leave are capped at one day', () {
    final result = calculate(
        leaves: [leave(2, format: 'HOURLY', days: .25), leave(3), leave(3)]);
    expect(result[1].leaveDays, .25);
    expect(result[1].absent, .75);
    expect(result[2].leaveDays, 1);
  });
  test('Future approved leave is visible but excluded from totals', () {
    final result = calculate(leaves: [leave(9)]);
    expect(result[8].hasLeave, isTrue);
    expect(result[8].leaveDays, 0);
    expect(result[8].absent, 0);
  });
  test('Annual workbook round trips with monthly totals and numeric cells', () {
    final days = calculate(leaves: [leave(2)]);
    final encoded = AttendanceReportExport.workbook({employee: days},
            DateTime(2026), DateTime(2026, 12, 31), DateTime(2026, 10, 8))
        .encode()!;
    final book = Excel.decodeBytes(encoded);
    expect(book.tables.keys, containsAll(['สรุป', 'รายละเอียดรายวัน']));
    final summary = book['สรุป'];
    expect(summary.rows[2].skip(3).take(3).map((cell) => cell!.value.toString()),
        ['จำนวนวันที่มาทำงาน', 'จำนวนวันที่ขาดงาน', 'จำนวนวันลา']);
    expect(summary.rows[2][6]!.value.toString(), 'ลาป่วย (วัน)');
    expect(summary.rows[1][0]!.value.toString(), contains('0.5 วัน = ครึ่งวัน'));
    expect(book['รายละเอียดรายวัน'].rows[2][7]!.value.toString(),
        'จำนวนวันที่ขาดงาน');
    expect(summary.maxRows, 16);
    final total = summary.rows.last[5]!.value;
    expect(total is IntCellValue || total is DoubleCellValue, isTrue);
    expect(total.toString(), anyOf('1', '1.0'));
    expect(book['รายละเอียดรายวัน'].maxRows, days.length + 3);
  });

  test('Half-day special holiday charges 0.5 leave/absent for open half', () {
    final result = calculate(
      holidays: [
        SpecialHoliday(
          id: 2,
          date: DateTime(2026, 10, 2),
          name: 'ปิดครึ่งบ่าย',
          holidayType: SpecialHoliday.halfAfternoon,
          createdAt: DateTime(2026),
        ),
        SpecialHoliday(
          id: 3,
          date: DateTime(2026, 10, 3),
          name: 'ปิดครึ่งเช้า',
          holidayType: SpecialHoliday.halfMorning,
          createdAt: DateTime(2026),
        ),
        SpecialHoliday(
          id: 4,
          date: DateTime(2026, 10, 8),
          name: 'ปิดครึ่งบ่ายวันนี้',
          holidayType: SpecialHoliday.halfAfternoon,
          createdAt: DateTime(2026),
        ),
      ],
      logs: [
        // 2026-10-03 worked afternoon shift -> not absent
        AttendanceLog(
          id: 10,
          employeeId: 1,
          date: DateTime(2026, 10, 3),
          clockIn: DateTime(2026, 10, 3, 12, 0),
          clockOut: DateTime(2026, 10, 3, 17, 0),
          method: 'FINGERPRINT',
          status: 'ON_TIME',
        ),
      ],
      leaves: [
        // Day 2: employee had FULL_DAY approved leave -> capped at 0.5 (open half)
        leave(2),
      ],
    );

    // Day 2 (index 1): half-day holiday + approved leave -> 0.5 leave, 0 absent
    expect(result[1].isFullDayHoliday, isFalse);
    expect(result[1].holiday, contains('ปิดครึ่งบ่าย'));
    expect(result[1].leaveDays, 0.5);
    expect(result[1].absent, 0.0);

    // Day 3 (index 2): worked afternoon -> present, 0 absent
    expect(result[2].present, isTrue);
    expect(result[2].absent, 0.0);

    // Day 6 (index 5): half-day holiday with NO clock-in and NO leave -> 0.5 absent
    final noLeaveHalf = calculate(holidays: [
      SpecialHoliday(
        id: 5,
        date: DateTime(2026, 10, 6),
        name: 'ประชุมภายใน',
        holidayType: SpecialHoliday.halfMorning,
        createdAt: DateTime(2026),
      ),
    ]);
    expect(noLeaveHalf[5].absent, 0.5);
    expect(noLeaveHalf[5].leaveDays, 0.0);

    // Day 8 (index 7, today = 2026-10-08): half-day holiday still expects check-in
    expect(result[7].today, isTrue);
    expect(result[7].isFullDayHoliday, isFalse);
    expect(result[7].status, contains('ยังไม่ลงเวลา'));
  });

  test('Regular half-day Saturdays (>= 2026-12-05) do not count absent/leave or expect check-in', () {
    final activeEmployee = EmployeeProfile(
      id: 1,
      displayName: 'Active Test',
      roleType: 'DRIVER',
      wageType: 'DAILY',
      hireDate: DateTime(2026, 10, 2),
    );
    final days = AttendanceReportService.calculate(
      employee: activeEmployee,
      start: DateTime(2026, 11, 28),
      end: DateTime(2026, 12, 5),
      now: DateTime(2026, 12, 5),
      holidays: [],
      logs: [
        AttendanceLog(
          id: 21,
          employeeId: 1,
          date: DateTime(2026, 12, 5),
          clockIn: DateTime(2026, 12, 5, 8, 15),
          clockOut: DateTime(2026, 12, 5, 11, 50),
          method: 'MOBILE_GPS',
          status: 'ON_TIME',
        ),
      ],
      leaves: [
        LeaveRequest(
          id: 99,
          employeeId: 1,
          leaveType: 'PERSONAL',
          leaveFormat: 'FULL_DAY',
          startDate: DateTime(2026, 12, 5),
          endDate: DateTime(2026, 12, 5),
          totalDays: 1,
          status: 'APPROVED',
        ),
      ],
    );

    // 2026-11-28 (before Dec 5): regular working day if no special_holiday
    expect(days.first.isFullDayHoliday, isFalse);

    // 2026-12-05 (worked Sat): present, 0 leave charged, 0 absent
    final decSatWorked = days.last;
    expect(decSatWorked.present, isTrue);
    expect(decSatWorked.leaveDays, 0.0);
    expect(decSatWorked.absent, 0.0);
    expect(decSatWorked.holiday, contains('ครึ่งเช้า'));

    // 2026-12-05 when employee did NOT clock in: not absent, no 'ยังไม่ลงเวลา'
    final decSatOff = AttendanceReportService.calculate(
      employee: activeEmployee,
      start: DateTime(2026, 12, 5),
      end: DateTime(2026, 12, 5),
      now: DateTime(2026, 12, 5),
      holidays: [],
      logs: [],
      leaves: [],
    ).single;
    expect(decSatOff.present, isFalse);
    expect(decSatOff.absent, 0.0);
    expect(decSatOff.leaveDays, 0.0);
    expect(decSatOff.status, isNot(contains('ยังไม่ลงเวลา')));
  });
}
