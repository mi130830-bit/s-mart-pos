import '../../models/hr/attendance_log.dart';

class AttendanceCalculationService {
  /// เวลาเลิกงานตัดรอบปัดเป็นเต็มวัน (16:40 น. ตรงกับเครื่องสแกนนิ้วและ S-Link)
  static const int endOfDayHour = 16;
  static const int endOfDayMinute = 40;
  static const int endOfDayMinutes = endOfDayHour * 60 + endOfDayMinute; // 1000

  /// ช่วงยืดหยุ่นครึ่งวันบ่าย (11:45–13:15 น. นับเป็นครึ่งวัน 0.5 วัน)
  static const int halfDayFlexStartMinutes = 11 * 60 + 45; // 705
  static const int halfDayFlexEndMinutes = 13 * 60 + 15; // 795

  static bool isHalfDayFormat(String? format) {
    final upper = format?.toUpperCase() ?? '';
    return upper == 'HALF_MORNING' ||
        upper == 'HALF_AFTERNOON' ||
        upper == 'HALF_DAY_MORNING' ||
        upper == 'HALF_DAY_AFTERNOON';
  }

  /// คำนวณรูปแบบและจำนวนวันลาจากการขอออกงานก่อนเวลา (ก่อน 16:40 น.)
  static ({String leaveFormat, double totalDays}) calculateEarlyLeaveMeta(
    DateTime requestTime,
  ) {
    final minutes = requestTime.hour * 60 + requestTime.minute;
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
  static bool isLate(DateTime clockInTime, String roleType) {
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

    // 3. ออกชั่วคราว (บวกทุกรอบ)
    int tempOutMinutes = 0;
    // รอบที่ 1
    if (log.tempOut != null) {
      DateTime outTime  = log.tempOut!;
      DateTime backTime = log.backToWork ?? actualOut;
      if (backTime.isAfter(actualOut)) backTime = actualOut;
      if (outTime.isBefore(actualIn)) outTime = actualIn;
      if (outTime.isBefore(backTime)) tempOutMinutes += backTime.difference(outTime).inMinutes;
    }
    // รอบที่ 2
    if (log.tempOut2 != null) {
      DateTime outTime  = log.tempOut2!;
      DateTime backTime = log.backToWork2 ?? actualOut;
      if (backTime.isAfter(actualOut)) backTime = actualOut;
      if (outTime.isBefore(actualIn)) outTime = actualIn;
      if (outTime.isBefore(backTime)) tempOutMinutes += backTime.difference(outTime).inMinutes;
    }
    // รอบที่ 3
    if (log.tempOut3 != null) {
      DateTime outTime  = log.tempOut3!;
      DateTime backTime = log.backToWork3 ?? actualOut;
      if (backTime.isAfter(actualOut)) backTime = actualOut;
      if (outTime.isBefore(actualIn)) outTime = actualIn;
      if (outTime.isBefore(backTime)) tempOutMinutes += backTime.difference(outTime).inMinutes;
    }

    // รวมเวลาที่ขาดหายไป
    final int totalShortfall = lateMinutes + earlyMinutes + tempOutMinutes;

    // กฎปัดเศษ: ≤ 10 นาที → ปัดทิ้ง, > 10 นาที → ปัดขึ้น 1 ชั่วโมง
    int deductionHours = totalShortfall ~/ 60;
    final int remainder = totalShortfall % 60;
    if (remainder > 10) deductionHours += 1;

    int workHours = (10 - deductionHours).clamp(0, 10);
    return normalizeDailyWorkDays(workHours / 10.0);
  }
}
