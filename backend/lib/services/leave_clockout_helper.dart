/// Shared early-leave / automatic clock-out logic for HR and Team Chat flows.
class LeaveClockOutHelper {
  /// Cut-off time for regular end-of-day clock-out (16:40).
  static const int endOfDayMinutes = 16 * 60 + 40; // 1000

  /// Flexible midday window (11:45 - 13:15 inclusive) treated as 0.5 day afternoon leave.
  static const int halfDayFlexStartMinutes = 11 * 60 + 45; // 705
  static const int halfDayFlexEndMinutes = 13 * 60 + 15; // 795

  /// Regular Saturday half-day morning shift policy effective date (Dec 5, 2026).
  static final DateTime saturdayHalfDayEffectiveDate = DateTime(2026, 12, 5);

  static bool isRegularHalfDaySaturday(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    return !d.isBefore(saturdayHalfDayEffectiveDate) &&
        d.weekday == DateTime.saturday;
  }

  /// End-of-day cutoff minutes: 11:45 on regular half-day Saturdays (>= 2026-12-05),
  /// otherwise 16:40.
  static int effectiveEndOfDayMinutesForDate(DateTime date) =>
      isRegularHalfDaySaturday(date)
          ? halfDayFlexStartMinutes
          : endOfDayMinutes;

  static String formatSqlDateTime(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm:$ss';
  }

  static String formatSqlDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static bool isSameCalendarDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Resolves the requested clock-out timestamp when a leave request is created.
  ///
  /// 1. If the caller explicitly supplied `requested_clock_out`, normalize and keep it.
  /// 2. Otherwise, if the leave is for today and the employee has already clocked in
  ///    today without clocking out yet, attach `now` when the leave represents leaving
  ///    mid-day (HOURLY, or HALF_DAY_AFTERNOON/HALF_AFTERNOON submitted at >= 11:45
  ///    and before 16:40).
  static Future<String?> resolveRequestedClockOut(
    dynamic conn, {
    required int employeeId,
    required String leaveFormat,
    required DateTime startDate,
    required DateTime endDate,
    dynamic rawRequestedClockOut,
    DateTime? now,
  }) async {
    final explicitStr = rawRequestedClockOut?.toString().trim() ?? '';
    if (explicitStr.isNotEmpty) {
      final parsed = DateTime.tryParse(explicitStr);
      if (parsed != null) {
        return formatSqlDateTime(parsed);
      }
    }

    final current = now ?? DateTime.now();
    if (!isSameCalendarDay(startDate, current) ||
        !isSameCalendarDay(endDate, current)) {
      return null;
    }

    final currentMinutes = current.hour * 60 + current.minute;
    if (currentMinutes >= effectiveEndOfDayMinutesForDate(current)) return null;

    final upperFormat = leaveFormat.toUpperCase();
    final isMidDayLeave = upperFormat == 'HOURLY' ||
        ((upperFormat == 'HALF_DAY_AFTERNOON' ||
                upperFormat == 'HALF_AFTERNOON') &&
            currentMinutes >= halfDayFlexStartMinutes);
    if (!isMidDayLeave) return null;

    final todayStr = formatSqlDate(current);
    final logRes = await conn.execute(
      '''
      SELECT clock_in, clock_out
      FROM attendance_log
      WHERE employee_id = :empId AND DATE(date) = :today
      ORDER BY clock_in DESC
      LIMIT 1
      ''',
      {'empId': employeeId, 'today': todayStr},
    );
    if (logRes.rows.isEmpty) return null;
    final row = logRes.rows.first;
    final clockInStr = row.colByName('clock_in')?.toString();
    final clockOutStr = row.colByName('clock_out')?.toString();
    if (clockInStr == null || clockInStr.isEmpty) return null;
    if (clockOutStr != null && clockOutStr.isNotEmpty) return null;

    final clockIn = DateTime.tryParse(clockInStr);
    if (clockIn != null && current.isBefore(clockIn)) return null;

    return formatSqlDateTime(current);
  }

  /// Applies `clock_out` to `attendance_log` when an early/mid-day leave request
  /// is approved, using the timestamp when the employee submitted the request.
  ///
  /// Returns the applied SQL datetime string if updated, or null otherwise.
  static Future<String?> applyApprovedLeaveClockOut(
    dynamic conn,
    dynamic leaveId,
  ) async {
    final rows = await conn.execute(
      '''
      SELECT id, employee_id, leave_type, leave_format, start_date, end_date,
             requested_clock_out, created_at
      FROM leave_request
      WHERE id = :id AND status = 'APPROVED'
      LIMIT 1
      ''',
      {'id': leaveId},
    );
    if (rows.rows.isEmpty) return null;

    final row = rows.rows.first;
    final empId = int.tryParse(row.colByName('employee_id')?.toString() ?? '');
    if (empId == null) return null;

    final leaveType =
        row.colByName('leave_type')?.toString().toUpperCase() ?? 'PERSONAL';
    final leaveFormat =
        row.colByName('leave_format')?.toString().toUpperCase() ?? 'FULL_DAY';
    final startDate =
        DateTime.tryParse(row.colByName('start_date')?.toString() ?? '');
    final endDate =
        DateTime.tryParse(row.colByName('end_date')?.toString() ?? '');
    final reqClockOut = DateTime.tryParse(
      row.colByName('requested_clock_out')?.toString() ?? '',
    );
    final createdAt =
        DateTime.tryParse(row.colByName('created_at')?.toString() ?? '');

    DateTime? effectiveClockOut = reqClockOut;
    if (effectiveClockOut == null &&
        startDate != null &&
        endDate != null &&
        createdAt != null) {
      final sameDay = isSameCalendarDay(startDate, endDate) &&
          isSameCalendarDay(startDate, createdAt);
      final createdMins = createdAt.hour * 60 + createdAt.minute;
      final isEarlyOrAfternoon = leaveFormat == 'HOURLY' ||
          ((leaveFormat == 'HALF_DAY_AFTERNOON' ||
                  leaveFormat == 'HALF_AFTERNOON') &&
              createdMins >= halfDayFlexStartMinutes);
      if (sameDay &&
          isEarlyOrAfternoon &&
          createdMins < effectiveEndOfDayMinutesForDate(createdAt)) {
        effectiveClockOut = createdAt;
      }
    }
    if (effectiveClockOut == null) return null;

    final targetDateStr = formatSqlDate(effectiveClockOut);
    final clockOutStr = formatSqlDateTime(effectiveClockOut);
    final leaveLabel = switch (leaveType) {
      'SICK' => 'ลาป่วย',
      'PERSONAL' => 'ลากิจ',
      'VACATION' => 'ลาพักร้อน',
      _ => 'ลางาน',
    };
    final noteTag = 'ออกก่อนเวลา ($leaveLabel - ใบลา #$leaveId)';

    final updateRes = await conn.execute(
      '''
      UPDATE attendance_log
      SET clock_out = :clockOut,
          note = CASE
            WHEN note IS NULL OR note = '' THEN :noteTag
            WHEN note LIKE :notePattern THEN note
            ELSE CONCAT(note, ' | ', :noteTag)
          END
      WHERE employee_id = :empId
        AND DATE(date) = :targetDate
        AND clock_in IS NOT NULL
        AND clock_out IS NULL
        AND :clockOut >= clock_in
      ''',
      {
        'clockOut': clockOutStr,
        'noteTag': noteTag,
        'notePattern': '%ใบลา #$leaveId%',
        'empId': empId,
        'targetDate': targetDateStr,
      },
    );

    if (updateRes.affectedRows > BigInt.zero) {
      return clockOutStr;
    }
    return null;
  }
}
