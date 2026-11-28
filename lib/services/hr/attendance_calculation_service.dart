import '../../models/hr/attendance_log.dart';
import '../../models/hr/special_holiday.dart';

class AttendanceCalculationService {
  /// เวลาเลิกงานตัดรอบปัดเป็นเต็มวัน (16:40 น. ตรงกับเครื่องสแกนนิ้วและ S-Link)
  static const int endOfDayHour = 16;
  static const int endOfDayMinute = 40;
  static const int endOfDayMinutes = endOfDayHour * 60 + endOfDayMinute; // 1000

  /// ช่วงยืดหยุ่นครึ่งวันบ่าย (11:45–13:15 น. นับเป็นครึ่งวัน 0.5 วัน)
  static const int halfDayFlexStartMinutes = 11 * 60 + 45; // 705
  static const int halfDayFlexEndMinutes = 13 * 60 + 15; // 795

  /// วันเสาร์ที่เริ่มใช้นโยบายวันเสาร์ทำงานครึ่งวันเช้า (07:00/07:30–12:00 น.)
  static final DateTime saturdayHalfDayEffectiveDate = DateTime(2026, 12, 5);

  /// ตรวจสอบว่าเป็นวันเสาร์ทำงานครึ่งวันเช้าตามนโยบายใหม่หรือไม่ (ตั้งแต่ 5 ธ.ค. 2569)
  static bool isRegularHalfDaySaturday(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    return !d.isBefore(saturdayHalfDayEffectiveDate) &&
        d.weekday == DateTime.saturday;
  }

  static bool isHalfDayFormat(String? format) {
    final upper = format?.toUpperCase() ?? '';
    return upper == 'HALF_MORNING' ||
        upper == 'HALF_AFTERNOON' ||
        upper == 'HALF_DAY_MORNING' ||
        upper == 'HALF_DAY_AFTERNOON';
  }

  /// คำนวณรูปแบบและจำนวนวันลาจากการขอออกงานก่อนเวลา
  static ({String leaveFormat, double totalDays}) calculateEarlyLeaveMeta(
    DateTime requestTime,
  ) {
    final minutes = requestTime.hour * 60 + requestTime.minute;
    if (isRegularHalfDaySaturday(requestTime)) {
      final earlyMinutes = ((12 * 60) - minutes).clamp(0, 5 * 60);
      int deductionHours = earlyMinutes ~/ 60;
      if (earlyMinutes % 60 > 10) deductionHours += 1;
      deductionHours = deductionHours.clamp(1, 5);
      return (leaveFormat: 'HOURLY', totalDays: deductionHours / 10.0);
    }
    if (minutes >= halfDayFlexStartMinutes && minutes <= halfDayFlexEndMinutes) {
      return (leaveFormat: 'HALF_DAY_AFTERNOON', totalDays: 0.5);
    }
    final earlyMinutes = ((17 * 60) - minutes).clamp(0, 10 * 60);
    int deductionHours = earlyMinutes ~/ 60;
    if (earlyMinutes % 60 > 10) deductionHours += 1;
    deductionHours = deductionHours.clamp(1, 10);
    return (leaveFormat: 'HOURLY', totalDays: deductionHours / 10.0);
  }

  /// กันพลาด: หากวันนั้นมีใบลาอนุมัติแล้วแต่ไม่มี clock_out (เช่น ลาล่วงหน้าแล้วลืมกดออก)
  /// ให้จำกัดวันทำงานไม่เกิน (1.0 - วันลา) เพื่อไม่ให้ทับซ้อนกับวันลา
  static double applyApprovedLeaveCap(
    double workDays, {
    required bool hasClockOut,
    required double approvedLeaveDays,
  }) {
    if (hasClockOut || approvedLeaveDays <= 0) return workDays;
    final maxAllowed = (1.0 - approvedLeaveDays).clamp(0.0, 1.0);
    return workDays > maxAllowed ? maxAllowed : workDays;
  }

  /// แมป roleType → เวลาเข้างาน (กะเริ่มงาน)
  ///   - DRIVER (หลังบ้าน) → 07:30
  ///   - CASHIER, REQUESTER, GAS_STATION, ADMIN, อื่นๆ (หน้าบ้าน/ปั้ม) → 07:00
  static ({int hour, int minute}) getShiftStart(String roleType) {
    switch (roleType.toUpperCase()) {
      case 'DRIVER':
        return (hour: 7, minute: 30);
      default:
        return (hour: 7, minute: 0);
    }
  }

  /// ปัดเศษวันทำงานรายวันให้ยืดหยุ่นตามเงื่อนไขร้าน:
  /// - มาแล้วออกไว (0.0 - 0.2) -> 0.0 วัน
  /// - ช่วงครึ่งวันยืดหยุ่น (0.3 - 0.6) -> 0.5 วัน
  /// - มาเกือบเต็มวัน/ออกช้าเล็กน้อย (0.9 - 1.0) -> 1.0 วัน
  /// - ช่วง 0.7 - 0.8 (เช่น ลาออกก่อน 2-3 ชม.) -> คงเศษไว้ตามจริง
  static double normalizeDailyWorkDays(double raw) {
    if (raw <= 0.25) return 0.0;
    if (raw >= 0.29 && raw <= 0.65) return 0.5;
    if (raw >= 0.89) return 1.0;
    return double.parse(raw.toStringAsFixed(1));
  }

  /// ตรวจสอบว่าเข้างานสายหรือไม่ โดยเทียบกับเวลาเริ่มกะของ role นั้น
  /// (วันเสาร์ครึ่งวันเช้าตั้งแต่ 5 ธ.ค. 2569 ไม่คิดมาสาย)
  static bool isLate(DateTime clockInTime, String roleType) {
    if (isRegularHalfDaySaturday(clockInTime)) return false;
    final shift = getShiftStart(roleType);
    final shiftStart = DateTime(
      clockInTime.year, clockInTime.month, clockInTime.day,
      shift.hour, shift.minute,
    );
    return clockInTime.isAfter(shiftStart);
  }

  /// คำนวณวันทำงานของ 1 บันทึก (1 วัน) เป็นสัดส่วน (0.0 – 1.0)
  /// ฐาน: 1 วัน = 10 ชั่วโมง (07:00–17:00 หรือ 07:30–17:00 ตาม role)
  ///
  /// [roleType] ใช้กำหนดเวลาเริ่มกะ ค่า default คือ 'CASHIER' (07:00)
  static double calculateFractionalDays(
    AttendanceLog log, {
    bool isFinalDay = false,
    String roleType = 'CASHIER',
  }) {
    if (log.clockIn == null) return 0.0;
    if (log.status == 'ABSENT') return 0.0;

    // พี่ติสั่ง: วันสุดท้ายของรอบบิลให้ตีเป็น 1.0 เต็มวันเสมอ
    if (isFinalDay) return 1.0;

    final shift = getShiftStart(roleType);

    DateTime actualIn = log.clockIn!;

    // ถ้าเข้างานก่อนเวลากะ → normalize เป็นเวลาเริ่มกะ (ไม่ให้ได้เปรียบ OT)
    final shiftStart = DateTime(
      actualIn.year, actualIn.month, actualIn.day,
      shift.hour, shift.minute,
    );
    if (!actualIn.isAfter(shiftStart)) {
      actualIn = shiftStart;
    }

    // เวลาออก: ถ้าลืมกดออก → ถือว่าออก 17:00
    DateTime actualOut;
    if (log.clockOut == null) {
      actualOut = DateTime(actualIn.year, actualIn.month, actualIn.day, 17, 0);
    } else {
      actualOut = log.clockOut!;
      final outMinutes = actualOut.hour * 60 + actualOut.minute;
      // ออก 16:40–17:00 หรือหลัง 17:00 → ปัดเป็น 17:00 (ไม่มี OT)
      if (outMinutes >= endOfDayMinutes) {
        actualOut = DateTime(
          actualOut.year, actualOut.month, actualOut.day, 17, 0,
        );
      } else if (outMinutes >= halfDayFlexStartMinutes &&
          outMinutes <= halfDayFlexEndMinutes) {
        // ช่วงยืดหยุ่นครึ่งวัน 11:45–13:15 → ปัดเป็น 12:00 (หัก 5 ชม. = 0.5 วัน)
        actualOut = DateTime(
          actualOut.year, actualOut.month, actualOut.day, 12, 0,
        );
      }
    }

    final standardIn  = shiftStart;
    final standardOut = DateTime(actualIn.year, actualIn.month, actualIn.day, 17, 0);

    // 1. สาย (มาหลังเวลากะ)
    int lateMinutes = 0;
    if (actualIn.isAfter(standardIn)) {
      lateMinutes = actualIn.difference(standardIn).inMinutes;
    }

    // 2. ออกก่อน
    int earlyMinutes = 0;
    if (actualOut.isBefore(standardOut)) {
      earlyMinutes = standardOut.difference(actualOut).inMinutes;
    }

    final int totalShortfall = lateMinutes +
        earlyMinutes +
        _calculateTempOutOverlapMinutes(log, actualIn, actualOut);

    // กฎปัดเศษ: ≤ 10 นาที → ปัดทิ้ง, > 10 นาที → ปัดขึ้น 1 ชั่วโมง
    int deductionHours = totalShortfall ~/ 60;
    final int remainder = totalShortfall % 60;
    if (remainder > 10) deductionHours += 1;

    int workHours = (10 - deductionHours).clamp(0, 10);
    return normalizeDailyWorkDays(workHours / 10.0);
  }

  /// คำนวณวันทำงานสุทธิของ 1 บันทึก โดยรองรับทั้งวันปกติ, วันหยุดพิเศษเต็มวัน (0.0),
  /// วันหยุดพิเศษครึ่งวัน / วันเสาร์ครึ่งวันเช้าตั้งแต่ 5 ธ.ค. 2569 (0.5 สูงสุด),
  /// และเพดานวันลาอนุมัติ
  static double computeWorkDaysForLog(
    AttendanceLog log, {
    required bool isFinalDay,
    required String roleType,
    SpecialHoliday? specialHoliday,
    double approvedLeaveDays = 0.0,
  }) {
    if (log.clockIn == null || log.status == 'ABSENT') return 0.0;
    if (specialHoliday != null) {
      if (specialHoliday.isFullDay) return 0.0;
      return _calculateHalfDayWorkDays(
        log,
        isHalfMorningWindow: specialHoliday.isHalfMorning,
        isHalfAfternoonWindow: specialHoliday.isHalfAfternoon,
        maxFraction: specialHoliday.openFraction,
        isFinalDay: isFinalDay,
        roleType: roleType,
        approvedLeaveDays: approvedLeaveDays,
      );
    }

    if (isRegularHalfDaySaturday(log.date)) {
      return _calculateHalfDayWorkDays(
        log,
        isHalfMorningWindow: false,
        isHalfAfternoonWindow: true,
        maxFraction: 0.5,
        isFinalDay: isFinalDay,
        roleType: roleType,
        approvedLeaveDays: 0.0,
        ignoreLate: true,
      );
    }

    final rawDays = calculateFractionalDays(
      log,
      isFinalDay: isFinalDay,
      roleType: roleType,
    );
    return applyApprovedLeaveCap(
      rawDays,
      hasClockOut: log.clockOut != null,
      approvedLeaveDays: approvedLeaveDays,
    );
  }

  static double _calculateHalfDayWorkDays(
    AttendanceLog log, {
    required bool isHalfMorningWindow,
    required bool isHalfAfternoonWindow,
    required double maxFraction,
    required bool isFinalDay,
    required String roleType,
    required double approvedLeaveDays,
    bool ignoreLate = false,
  }) {
    final baseIn = log.clockIn!;
    final day = DateTime(baseIn.year, baseIn.month, baseIn.day);
    final shift = getShiftStart(roleType);

    final DateTime standardIn;
    final DateTime standardOut;
    if (isHalfMorningWindow) {
      // ปิดครึ่งเช้า -> เปิดทำงานครึ่งบ่าย 12:00 - 17:00 (5 ชม. = 0.5 วัน)
      standardIn = DateTime(day.year, day.month, day.day, 12, 0);
      standardOut = DateTime(day.year, day.month, day.day, 17, 0);
    } else {
      // เปิดทำงานครึ่งเช้า 07:00/07:30 - 12:00 (5 ชม. = 0.5 วัน)
      standardIn = DateTime(day.year, day.month, day.day, shift.hour, shift.minute);
      standardOut = DateTime(day.year, day.month, day.day, 12, 0);
    }

    if (ignoreLate && !baseIn.isBefore(standardOut)) {
      return 0.0;
    }

    final actualIn = !baseIn.isAfter(standardIn) ? standardIn : baseIn;
    DateTime actualOut;
    if (isFinalDay || log.clockOut == null) {
      actualOut = standardOut;
    } else {
      final rawOut = log.clockOut!;
      final outMinutes = rawOut.hour * 60 + rawOut.minute;
      if (isHalfAfternoonWindow && outMinutes >= halfDayFlexStartMinutes) {
        actualOut = standardOut;
      } else if (isHalfMorningWindow && outMinutes >= endOfDayMinutes) {
        actualOut = standardOut;
      } else {
        actualOut = rawOut.isAfter(standardOut) ? standardOut : rawOut;
      }
    }

    int shortfallMinutes = 0;
    if (!ignoreLate && actualIn.isAfter(standardIn)) {
      shortfallMinutes += actualIn.difference(standardIn).inMinutes;
    }
    if (actualOut.isBefore(standardOut)) {
      shortfallMinutes += standardOut.difference(actualOut).inMinutes;
    }
    shortfallMinutes += _calculateTempOutOverlapMinutes(log, actualIn, actualOut);

    int deductionHours = shortfallMinutes ~/ 60;
    if (shortfallMinutes % 60 > 10) deductionHours += 1;

    final int workHours = (5 - deductionHours).clamp(0, 5);
    double workDays =
        normalizeDailyWorkDays(workHours / 10.0).clamp(0.0, maxFraction);

    if (log.clockOut == null && approvedLeaveDays > 0) {
      final maxAllowed =
          (maxFraction - approvedLeaveDays).clamp(0.0, maxFraction);
      if (workDays > maxAllowed) workDays = maxAllowed;
    }
    return workDays;
  }

  /// สรุปวันลาอนุมัติแยกตาม (employeeId -> {yyyy-MM-dd: วันลา}) โดยตัดแบ่งเฉพาะช่วง [start]..[end]
  /// และข้ามวันอาทิตย์ / วันหยุดพิเศษเต็มวัน รวมถึงจำกัดไม่เกิน 0.5 วันในวันหยุดพิเศษครึ่งวันเมื่อ [skipClosedDays] = true
  static Map<int, Map<String, double>> accumulateLeaveDaysFromRows(
    List<Map<String, dynamic>> rows, {
    required DateTime start,
    required DateTime end,
    Map<String, SpecialHoliday>? holidayByDate,
    bool skipClosedDays = false,
  }) {
    final result = <int, Map<String, double>>{};
    final rangeStart = DateTime(start.year, start.month, start.day);
    final rangeEnd = DateTime(end.year, end.month, end.day);

    for (final row in rows) {
      final empId = int.tryParse(row['employee_id']?.toString() ?? '');
      final sRaw = DateTime.tryParse(row['start_date']?.toString() ?? '');
      final eRaw = DateTime.tryParse(row['end_date']?.toString() ?? '');
      if (empId == null || sRaw == null || eRaw == null) continue;

      final leaveStart = DateTime(sRaw.year, sRaw.month, sRaw.day);
      final leaveEnd = DateTime(eRaw.year, eRaw.month, eRaw.day);
      final format = row['leave_format']?.toString().toUpperCase() ?? 'FULL_DAY';
      final totalDays =
          double.tryParse(row['total_days']?.toString() ?? '') ?? 1.0;

      final spanDays = leaveEnd.difference(leaveStart).inDays + 1;
      final perDayFraction = isHalfDayFormat(format)
          ? 0.5
          : (format == 'HOURLY'
              ? (spanDays > 0 ? totalDays / spanDays : totalDays)
                  .clamp(0.0, 1.0)
              : 1.0);

      final clippedStart =
          leaveStart.isBefore(rangeStart) ? rangeStart : leaveStart;
      final clippedEnd = leaveEnd.isAfter(rangeEnd) ? rangeEnd : leaveEnd;
      final empMap = result.putIfAbsent(empId, () => <String, double>{});
      for (var d = clippedStart;
          !d.isAfter(clippedEnd);
          d = DateTime(d.year, d.month, d.day + 1)) {
        final key =
            '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        double cap = 1.0;
        if (skipClosedDays) {
          if (d.weekday == DateTime.sunday) continue;
          final holiday = holidayByDate?[key];
          if (holiday != null) {
            if (holiday.isFullDay) continue;
            cap = holiday.openFraction;
          } else if (isRegularHalfDaySaturday(d)) {
            // วันเสาร์ครึ่งวันเช้า (ตั้งแต่ 5 ธ.ค. 2569) ไม่นับเป็นวันลา/ขาด
            continue;
          }
        }
        empMap[key] = ((empMap[key] ?? 0.0) + perDayFraction).clamp(0.0, cap);
      }
    }
    return result;
  }

  static int _calculateTempOutOverlapMinutes(
    AttendanceLog log,
    DateTime actualIn,
    DateTime actualOut,
  ) {
    int tempOutMinutes = 0;
    final rounds = <(DateTime?, DateTime?)>[
      (log.tempOut, log.backToWork),
      (log.tempOut2, log.backToWork2),
      (log.tempOut3, log.backToWork3),
    ];
    for (final (rawOut, rawBack) in rounds) {
      if (rawOut == null) continue;
      DateTime outTime = rawOut;
      DateTime backTime = rawBack ?? actualOut;
      if (backTime.isAfter(actualOut)) backTime = actualOut;
      if (outTime.isBefore(actualIn)) outTime = actualIn;
      if (outTime.isBefore(backTime)) {
        tempOutMinutes += backTime.difference(outTime).inMinutes;
      }
    }
    return tempOutMinutes;
  }
}
