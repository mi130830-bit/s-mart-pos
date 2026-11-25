import '../../services/mysql_service.dart';
import '../../models/hr/attendance_log.dart';
import '../../models/hr/employee_profile.dart';
import '../../models/hr/leave_request.dart';
import '../../services/hr/attendance_calculation_service.dart';
import 'special_holiday_repository.dart';

class AttendanceRepository {
  final MySQLService _db = MySQLService();

  static String _dateStr(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _dateTimeStr(DateTime d) =>
      '${_dateStr(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')}';

  Future<void> initTable() async {
    await _db.execute('''
      CREATE TABLE IF NOT EXISTS attendance_log (
        id INT PRIMARY KEY AUTO_INCREMENT,
        employee_id INT NOT NULL,
        date DATE NOT NULL,
        clock_in DATETIME NULL,
        clock_out DATETIME NULL,
        temp_out DATETIME NULL,
        back_to_work DATETIME NULL,
        temp_out_2 DATETIME NULL,
        back_to_work_2 DATETIME NULL,
        temp_out_3 DATETIME NULL,
        back_to_work_3 DATETIME NULL,
        method VARCHAR(50) DEFAULT 'PIN',
        device_info VARCHAR(255) NULL,
        latitude DOUBLE NULL,
        longitude DOUBLE NULL,
        status VARCHAR(50) DEFAULT 'ON_TIME',
        override_reason TEXT NULL,
        override_by INT NULL,
        note TEXT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (employee_id) REFERENCES employee_profile(id),
        UNIQUE KEY idx_emp_date (employee_id, date)
      )
    ''');
    await _db.ensureColumn('attendance_log', 'temp_out', 'DATETIME NULL');
    await _db.ensureColumn('attendance_log', 'back_to_work', 'DATETIME NULL');
    await _db.ensureColumn('attendance_log', 'temp_out_2', 'DATETIME NULL');
    await _db.ensureColumn('attendance_log', 'back_to_work_2', 'DATETIME NULL');
    await _db.ensureColumn('attendance_log', 'temp_out_3', 'DATETIME NULL');
    await _db.ensureColumn('attendance_log', 'back_to_work_3', 'DATETIME NULL');
    // สร้างตาราง special_holiday ด้วยถ้ายังไม่มี
    await SpecialHolidayRepository().initTable();
  }

  Future<int> clockIn(int employeeId, String method, {
    String? deviceInfo,
    String? overrideReason,
    int? overrideBy,
    DateTime? overrideTime,
    String status = 'ON_TIME', // คำนวณแล้วส่งมาจาก AttendanceService
  }) async {
    final now = overrideTime ?? DateTime.now();
    final targetDateStr = _dateStr(now);
    final timeStr = overrideTime != null ? ':override_time' : 'NOW()';
    final sql = '''
      INSERT INTO attendance_log (employee_id, date, clock_in, method, device_info, status, override_reason, override_by)
      VALUES (:employee_id, :target_date, $timeStr, :method, :device_info, :status, :override_reason, :override_by)
      ON DUPLICATE KEY UPDATE
        clock_in = IF(clock_in IS NULL, VALUES(clock_in), clock_in),
        method = IFNULL(VALUES(method), method),
        device_info = IFNULL(VALUES(device_info), device_info),
        status = IFNULL(VALUES(status), status),
        override_reason = IFNULL(VALUES(override_reason), override_reason),
        override_by = IFNULL(VALUES(override_by), override_by)
    ''';
    final params = {
      'employee_id': employeeId,
      'target_date': targetDateStr,
      'method': method,
      'device_info': deviceInfo,
      'status': status,
      'override_reason': overrideReason,
      'override_by': overrideBy,
    };
    if (overrideTime != null) {
      params['override_time'] = _dateTimeStr(now);
    }
    final result = await _db.execute(sql, params);
    return result.lastInsertID.toInt();
  }

  Future<void> clockOut(int employeeId, {String? method, String? overrideReason, int? overrideBy, DateTime? overrideTime}) async {
    final now = overrideTime ?? DateTime.now();
    final targetDateStr = _dateStr(now);
    await _db.execute('''
      UPDATE attendance_log 
      SET clock_out = :time, method = IFNULL(:method, method), override_reason = IFNULL(:reason, override_reason), override_by = IFNULL(:by, override_by)
      WHERE employee_id = :emp_id 
        AND date = :target_date 
        AND clock_out IS NULL
    ''', {
      'emp_id': employeeId,
      'target_date': targetDateStr,
      'time': _dateTimeStr(now),
      'method': method,
      'reason': overrideReason,
      'by': overrideBy,
    });
  }

  /// ออกพักชั่วคราว: เติมรอบที่ว่างถัดไป (สูงสุด 3 รอบ)
  Future<void> startTempLeave(int employeeId, {String? method, String? overrideReason, int? overrideBy, DateTime? overrideTime}) async {
    final now = overrideTime ?? DateTime.now();
    final timeStr = _dateTimeStr(now);
    final targetDateStr = _dateStr(now);

    // ดึงรอกปัจจุบันออกมาตรวจสอบก่อน
    final log = await getLogByEmployeeAndDate(employeeId, now);
    if (log == null) return;

    if (!log.canStartNewTempLeave) {
      return; // ออกพักครบ 3 รอบแล้ว
    }

    // เลือกคอลัมน์ที่จะเติม
    final String tempOutCol;
    if (log.tempOut == null) {
      tempOutCol = 'temp_out';
    } else if (log.tempOut2 == null) {
      tempOutCol = 'temp_out_2';
    } else {
      tempOutCol = 'temp_out_3';
    }

    await _db.execute('''
      UPDATE attendance_log 
      SET $tempOutCol = :time,
          method = IFNULL(:method, method),
          override_reason = IFNULL(:reason, override_reason),
          override_by = IFNULL(:by, override_by)
      WHERE employee_id = :emp_id 
        AND date = :target_date 
        AND $tempOutCol IS NULL
    ''', {
      'emp_id': employeeId,
      'target_date': targetDateStr,
      'time': timeStr,
      'method': method,
      'reason': overrideReason,
      'by': overrideBy,
    });
  }

  /// กลับเข้างานหลังออกพัก: เติม back_to_work ของรอบที่กำลัง active อยู่
  Future<void> endTempLeave(int employeeId, {String? method, String? overrideReason, int? overrideBy, DateTime? overrideTime}) async {
    final now = overrideTime ?? DateTime.now();
    final timeStr = _dateTimeStr(now);
    final targetDateStr = _dateStr(now);

    final log = await getLogByEmployeeAndDate(employeeId, now);
    if (log == null) return;

    final round = log.activeTempLeaveRound;
    if (round == null) return; // ไม่ได้ออกพักอยู่

    final String backCol = round == 1 ? 'back_to_work' : 'back_to_work_$round';

    await _db.execute('''
      UPDATE attendance_log 
      SET $backCol = :time,
          method = IFNULL(:method, method),
          override_reason = IFNULL(:reason, override_reason),
          override_by = IFNULL(:by, override_by)
      WHERE employee_id = :emp_id 
        AND date = :target_date 
        AND $backCol IS NULL
    ''', {
      'emp_id': employeeId,
      'target_date': targetDateStr,
      'time': timeStr,
      'method': method,
      'reason': overrideReason,
      'by': overrideBy,
    });
  }

  Future<List<AttendanceLog>> getTodayAttendance() =>
      getAttendanceByDate(DateTime.now());

  Future<List<AttendanceLog>> getAttendanceByDate(DateTime date) async {
    final results = await _db.query('''
      SELECT a.*, COALESCE(e.display_name, u.displayName) as employeeName
      FROM attendance_log a
      JOIN employee_profile e ON a.employee_id = e.id
      LEFT JOIN user u ON e.user_id = u.id
      WHERE a.date = :target_date
      ORDER BY a.clock_in DESC
    ''', {'target_date': _dateStr(date)});
    return results.map((row) => AttendanceLog.fromJson(row)).toList();
  }

  Future<List<AttendanceLog>> getByDateRange(DateTime start, DateTime end, {int? employeeId}) async {
    String sql = '''
      SELECT a.*, COALESCE(e.display_name, u.displayName) as employeeName
      FROM attendance_log a
      JOIN employee_profile e ON a.employee_id = e.id
      LEFT JOIN user u ON e.user_id = u.id
      WHERE a.date >= :start AND a.date <= :end
    ''';
    
    Map<String, dynamic> params = {
      'start': start.toIso8601String().split('T')[0],
      'end': end.toIso8601String().split('T')[0],
    };

    if (employeeId != null) {
      sql += ' AND a.employee_id = :emp_id';
      params['emp_id'] = employeeId;
    }

    sql += ' ORDER BY a.date DESC';

    final results = await _db.query(sql, params);
    return results.map((row) => AttendanceLog.fromJson(row)).toList();
  }

  /// สร้างแผนที่ `employeeId -> ('yyyy-MM-dd' -> approvedLeaveDays)` สำหรับช่วงวันที่กำหนด
  Future<Map<int, Map<String, double>>> getApprovedLeaveDaysByDateRange(
    DateTime start,
    DateTime end, {
    int? employeeId,
  }) async {
    final startStr = start.toIso8601String().split('T')[0];
    final endStr = end.toIso8601String().split('T')[0];
    String sql = '''
      SELECT employee_id, leave_format, start_date, end_date, total_days
      FROM leave_request
      WHERE status = 'APPROVED'
        AND DATE(start_date) <= :end
        AND DATE(end_date) >= :start
    ''';
    final params = <String, dynamic>{'start': startStr, 'end': endStr};
    if (employeeId != null) {
      sql += ' AND employee_id = :emp_id';
      params['emp_id'] = employeeId;
    }

    final rows = await _db.query(sql, params);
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
      final totalDays = double.tryParse(row['total_days']?.toString() ?? '') ?? 1.0;

      final spanDays = leaveEnd.difference(leaveStart).inDays + 1;
      final perDayFraction = AttendanceCalculationService.isHalfDayFormat(format)
          ? 0.5
          : (format == 'HOURLY'
              ? (spanDays > 0 ? totalDays / spanDays : totalDays).clamp(0.0, 1.0)
              : 1.0);

      final clippedStart = leaveStart.isBefore(rangeStart) ? rangeStart : leaveStart;
      final clippedEnd = leaveEnd.isAfter(rangeEnd) ? rangeEnd : leaveEnd;
      final empMap = result.putIfAbsent(empId, () => <String, double>{});
      for (var d = clippedStart;
          !d.isAfter(clippedEnd);
          d = DateTime(d.year, d.month, d.day + 1)) {
        final key =
            '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        empMap[key] = ((empMap[key] ?? 0.0) + perDayFraction).clamp(0.0, 1.0);
      }
    }
    return result;
  }

  /// Batch work-days calculation across multiple employees for [start]..[end],
  /// issuing constant queries instead of N+1 queries per employee.
  Future<Map<int, double>> countWorkDaysMap(
    List<EmployeeProfile> employees,
    DateTime start,
    DateTime end,
  ) async {
    if (employees.isEmpty) return {};

    final startStr = _dateStr(start);
    final endStr = _dateStr(end);

    final results = await _db.query('''
      SELECT *
      FROM attendance_log
      WHERE date >= :start
        AND date <= :end
        AND clock_in IS NOT NULL
    ''', {'start': startStr, 'end': endStr});

    final holidays =
        await SpecialHolidayRepository().getHolidaysInRange(start, end);
    final holidayDates =
        holidays.map((h) => h.date.toIso8601String().split('T')[0]).toSet();
    final leaveMapByEmp = await getApprovedLeaveDaysByDateRange(start, end);

    final logsByEmp = <int, List<AttendanceLog>>{};
    for (final row in results) {
      final log = AttendanceLog.fromJson(row);
      logsByEmp.putIfAbsent(log.employeeId, () => []).add(log);
    }

    final Map<int, double> workDaysByEmp = {};
    for (final emp in employees) {
      final empLogs = logsByEmp[emp.id] ?? const <AttendanceLog>[];
      workDaysByEmp[emp.id] = _sumWorkDaysForLogs(
        logs: empLogs,
        end: end,
        roleType: emp.roleType,
        holidayDates: holidayDates,
        approvedLeaveByDate:
            leaveMapByEmp[emp.id] ?? const <String, double>{},
      );
    }
    return workDaysByEmp;
  }

  double _sumWorkDaysForLogs({
    required List<AttendanceLog> logs,
    required DateTime end,
    required String roleType,
    required Set<String> holidayDates,
    required Map<String, double> approvedLeaveByDate,
  }) {
    double totalDays = 0.0;
    for (final log in logs) {
      final logDateStr = log.date.toIso8601String().split('T')[0];
      if (holidayDates.contains(logDateStr)) continue;
      final isFinalDay = log.date.year == end.year &&
          log.date.month == end.month &&
          log.date.day == end.day;
      final rawDays = AttendanceCalculationService.calculateFractionalDays(
        log,
        isFinalDay: isFinalDay,
        roleType: roleType,
      );
      totalDays += AttendanceCalculationService.applyApprovedLeaveCap(
        rawDays,
        hasClockOut: log.clockOut != null,
        approvedLeaveDays: approvedLeaveByDate[logDateStr] ?? 0.0,
      );
    }
    return totalDays;
  }

  Future<double> countWorkDays(int employeeId, DateTime start, DateTime end) async {
    // ดึง roleType ของพนักงาน เพื่อใช้คำนวณเวลากะเข้างานที่ถูกต้อง
    final empResult = await _db.query(
      'SELECT role_type FROM employee_profile WHERE id = :id LIMIT 1',
      {'id': employeeId},
    );
    final roleType = empResult.isNotEmpty
        ? (empResult.first['role_type']?.toString() ?? 'CASHIER')
        : 'CASHIER';

    final results = await _db.query('''
      SELECT *
      FROM attendance_log 
      WHERE employee_id = :emp_id 
        AND date >= :start 
        AND date <= :end
        AND clock_in IS NOT NULL
    ''', {
      'emp_id': employeeId,
      'start': start.toIso8601String().split('T')[0],
      'end': end.toIso8601String().split('T')[0],
    });
    
    if (results.isEmpty) return 0.0;

    // ดึงรายการวันหยุดพิเศษในช่วงเวลานั้น เพื่อข้ามออกจากการนับวันทำงาน
    final holidays = await SpecialHolidayRepository().getHolidaysInRange(start, end);
    final holidayDates = holidays.map((h) => h.date.toIso8601String().split('T')[0]).toSet();

    // ดึงวันลาที่อนุมัติแล้วในช่วงเดียวกันเพื่อกันพลาดกรณี clock_out IS NULL
    final leaveMapByEmp = await getApprovedLeaveDaysByDateRange(
      start,
      end,
      employeeId: employeeId,
    );
    final approvedLeaveByDate = leaveMapByEmp[employeeId] ?? const <String, double>{};
    
    return _sumWorkDaysForLogs(
      logs: results.map((row) => AttendanceLog.fromJson(row)).toList(),
      end: end,
      roleType: roleType,
      holidayDates: holidayDates,
      approvedLeaveByDate: approvedLeaveByDate,
    );
  }

  /// Emergency Close: Clock Out พนักงานทุกคนที่ยังเข้างานอยู่ในวันนี้
  /// ใช้เมื่อปิดร้านฉุกเฉิน หรือไฟดับ
  Future<int> emergencyClockOutAll({String reason = 'EMERGENCY_CLOSE', int? overrideBy}) async {
    final now = DateTime.now();
    final timeStr = now.toIso8601String().replaceAll('T', ' ').substring(0, 19);
    final result = await _db.execute('''
      UPDATE attendance_log
      SET clock_out = :time,
          method = 'EMERGENCY',
          override_reason = :reason,
          override_by = :by
      WHERE date = CURDATE()
        AND clock_in IS NOT NULL
        AND clock_out IS NULL
    ''', {
      'time': timeStr,
      'reason': reason,
      'by': overrideBy,
    });
    return result.affectedRows.toInt();
  }

  Future<bool> hasClockInToday(int employeeId) =>
      hasClockInOnDate(employeeId, DateTime.now());

  Future<bool> hasClockInOnDate(int employeeId, DateTime date) async {
    final results = await _db.query('''
      SELECT 1 FROM attendance_log 
      WHERE employee_id = :emp_id AND date = :target_date AND clock_in IS NOT NULL
      LIMIT 1
    ''', {'emp_id': employeeId, 'target_date': _dateStr(date)});
    return results.isNotEmpty;
  }

  Future<void> syncAttendance(AttendanceLog log) async {
    // Upsert logic for attendance from S-Link
    final sql = '''
      INSERT INTO attendance_log (
        employee_id, date, clock_in, clock_out,
        temp_out, back_to_work, temp_out_2, back_to_work_2, temp_out_3, back_to_work_3,
        method, latitude, longitude, status
      ) VALUES (
        :employee_id, :date, :clock_in, :clock_out,
        :temp_out, :back_to_work, :temp_out_2, :back_to_work_2, :temp_out_3, :back_to_work_3,
        :method, :latitude, :longitude, :status
      )
      ON DUPLICATE KEY UPDATE 
        clock_in = IF(VALUES(clock_in) IS NOT NULL, VALUES(clock_in), clock_in),
        clock_out = IF(VALUES(clock_out) IS NOT NULL, VALUES(clock_out), clock_out),
        temp_out = IF(VALUES(temp_out) IS NOT NULL, VALUES(temp_out), temp_out),
        back_to_work = CASE WHEN VALUES(temp_out) IS NOT NULL AND VALUES(back_to_work) IS NULL THEN NULL ELSE IF(VALUES(back_to_work) IS NOT NULL, VALUES(back_to_work), back_to_work) END,
        temp_out_2 = IF(VALUES(temp_out_2) IS NOT NULL, VALUES(temp_out_2), temp_out_2),
        back_to_work_2 = CASE WHEN VALUES(temp_out_2) IS NOT NULL AND VALUES(back_to_work_2) IS NULL THEN NULL ELSE IF(VALUES(back_to_work_2) IS NOT NULL, VALUES(back_to_work_2), back_to_work_2) END,
        temp_out_3 = IF(VALUES(temp_out_3) IS NOT NULL, VALUES(temp_out_3), temp_out_3),
        back_to_work_3 = CASE WHEN VALUES(temp_out_3) IS NOT NULL AND VALUES(back_to_work_3) IS NULL THEN NULL ELSE IF(VALUES(back_to_work_3) IS NOT NULL, VALUES(back_to_work_3), back_to_work_3) END,
        latitude = IF(VALUES(latitude) IS NOT NULL, VALUES(latitude), latitude),
        longitude = IF(VALUES(longitude) IS NOT NULL, VALUES(longitude), longitude)
    ''';
    
    await _db.execute(sql, {
      'employee_id': log.employeeId,
      'date': log.date.toIso8601String().split('T')[0],
      'clock_in': log.clockIn?.toIso8601String().replaceAll('T', ' ').split('.')[0],
      'clock_out': log.clockOut?.toIso8601String().replaceAll('T', ' ').split('.')[0],
      'temp_out': log.tempOut?.toIso8601String().replaceAll('T', ' ').split('.')[0],
      'back_to_work': log.backToWork?.toIso8601String().replaceAll('T', ' ').split('.')[0],
      'temp_out_2': log.tempOut2?.toIso8601String().replaceAll('T', ' ').split('.')[0],
      'back_to_work_2': log.backToWork2?.toIso8601String().replaceAll('T', ' ').split('.')[0],
      'temp_out_3': log.tempOut3?.toIso8601String().replaceAll('T', ' ').split('.')[0],
      'back_to_work_3': log.backToWork3?.toIso8601String().replaceAll('T', ' ').split('.')[0],
      'method': log.method,
      'latitude': log.latitude,
      'longitude': log.longitude,
      'status': log.status,
    });
  }

  Future<List<Map<String, dynamic>>> getDashboardSummary(String filter) async {
    String dateCondition = '';
    String leaveCondition = '';
    
    if (filter == 'DAY') {
      dateCondition = 'date = CURDATE()';
      leaveCondition = 'DATE(start_date) <= CURDATE() AND DATE(end_date) >= CURDATE()';
    } else if (filter == 'WEEK') {
      dateCondition = 'YEARWEEK(date, 1) = YEARWEEK(CURDATE(), 1)';
      leaveCondition = 'YEARWEEK(start_date, 1) = YEARWEEK(CURDATE(), 1)';
    } else { // MONTH
      dateCondition = 'MONTH(date) = MONTH(CURDATE()) AND YEAR(date) = YEAR(CURDATE())';
      leaveCondition = 'MONTH(start_date) = MONTH(CURDATE()) AND YEAR(start_date) = YEAR(CURDATE())';
    }

    final sql = '''
      SELECT 
        e.id as employee_id,
        e.role_type,
        COALESCE(e.display_name, u.displayName) as employeeName,
        (SELECT clock_in FROM attendance_log WHERE employee_id = e.id AND date = CURDATE() ORDER BY clock_in DESC LIMIT 1) as today_in,
        (SELECT clock_out FROM attendance_log WHERE employee_id = e.id AND date = CURDATE() ORDER BY clock_in DESC LIMIT 1) as today_out,
        (SELECT temp_out FROM attendance_log WHERE employee_id = e.id AND date = CURDATE() ORDER BY clock_in DESC LIMIT 1) as today_temp_out,
        (SELECT back_to_work FROM attendance_log WHERE employee_id = e.id AND date = CURDATE() ORDER BY clock_in DESC LIMIT 1) as today_back_to_work,
        (SELECT temp_out_2 FROM attendance_log WHERE employee_id = e.id AND date = CURDATE() ORDER BY clock_in DESC LIMIT 1) as today_temp_out_2,
        (SELECT back_to_work_2 FROM attendance_log WHERE employee_id = e.id AND date = CURDATE() ORDER BY clock_in DESC LIMIT 1) as today_back_to_work_2,
        (SELECT temp_out_3 FROM attendance_log WHERE employee_id = e.id AND date = CURDATE() ORDER BY clock_in DESC LIMIT 1) as today_temp_out_3,
        (SELECT back_to_work_3 FROM attendance_log WHERE employee_id = e.id AND date = CURDATE() ORDER BY clock_in DESC LIMIT 1) as today_back_to_work_3,
        0.0 as total_present,
        (SELECT COALESCE(SUM(total_days), 0) FROM leave_request WHERE employee_id = e.id AND $leaveCondition AND status = 'APPROVED') as total_leave,
        (SELECT COUNT(*) FROM leave_request WHERE employee_id = e.id AND DATE(start_date) <= CURDATE() AND DATE(end_date) >= CURDATE() AND status = 'APPROVED') as is_leave_today
      FROM employee_profile e
      LEFT JOIN user u ON e.user_id = u.id
      WHERE e.is_active = 1
      ORDER BY e.display_name ASC
    ''';
    
    final employees = await _db.query(sql);
    
    // สร้าง map: employee_id → role_type เพื่อใช้ในการคำนวณ calculateFractionalDays
    final Map<int, String> roleTypeMap = {};
    for (var emp in employees) {
      final id = int.tryParse(emp['employee_id']?.toString() ?? '0') ?? 0;
      roleTypeMap[id] = emp['role_type']?.toString() ?? 'CASHIER';
    }

    final logsSql = 'SELECT * FROM attendance_log WHERE $dateCondition AND clock_in IS NOT NULL';
    final logsResult = await _db.query(logsSql);

    // ดึงช่วงวันที่สำหรับคำนวณ cap วันลาที่อนุมัติแล้ว (กันพลาดกรณีมีใบลาครึ่งวันแต่ clock_out IS NULL)
    final now = DateTime.now();
    final DateTime rangeStart;
    final DateTime rangeEnd;
    if (filter == 'DAY') {
      rangeStart = DateTime(now.year, now.month, now.day);
      rangeEnd = rangeStart;
    } else if (filter == 'WEEK') {
      final today = DateTime(now.year, now.month, now.day);
      rangeStart = today.subtract(Duration(days: today.weekday - 1));
      rangeEnd = rangeStart.add(const Duration(days: 6));
    } else {
      rangeStart = DateTime(now.year, now.month, 1);
      rangeEnd = DateTime(now.year, now.month + 1, 0);
    }
    final approvedLeaveMap = await getApprovedLeaveDaysByDateRange(rangeStart, rangeEnd);
    
    final Map<int, double> presentDaysMap = {};
    for (var row in logsResult) {
      final log = AttendanceLog.fromJson(row);
      final roleType = roleTypeMap[log.employeeId] ?? 'CASHIER';
      final logDateStr = log.date.toIso8601String().split('T')[0];
      final rawDays = AttendanceCalculationService.calculateFractionalDays(log, roleType: roleType);
      final days = AttendanceCalculationService.applyApprovedLeaveCap(
        rawDays,
        hasClockOut: log.clockOut != null,
        approvedLeaveDays: approvedLeaveMap[log.employeeId]?[logDateStr] ?? 0.0,
      );
      presentDaysMap[log.employeeId] = (presentDaysMap[log.employeeId] ?? 0.0) + days;
    }
    
    // คำนวณ temp_leave_minutes รวมสำหรับแต่ละพนักงาน (ทุกรอบ)
    final Map<int, int> tempLeaveMinutesMap = {};
    for (var row in logsResult) {
      final log = AttendanceLog.fromJson(row);
      final mins = log.totalTempLeaveMinutes;
      if (mins > 0) {
        tempLeaveMinutesMap[log.employeeId] = (tempLeaveMinutesMap[log.employeeId] ?? 0) + mins;
      }
    }

    return employees.map((emp) {
      final empMap = Map<String, dynamic>.from(emp);
      final int eId = int.tryParse(empMap['employee_id']?.toString() ?? '0') ?? 0;
      empMap['total_present'] = presentDaysMap[eId] ?? 0.0;
      empMap['temp_leave_minutes'] = tempLeaveMinutesMap[eId] ?? 0;
      return empMap;
    }).toList();
  }

  Future<int> clearAll() async {
    final result = await _db.execute('DELETE FROM attendance_log');
    return result.affectedRows.toInt();
  }

  Future<int> deleteTodayLog(int employeeId) =>
      deleteLogByDate(employeeId, DateTime.now());

  Future<int> deleteLogByDate(int employeeId, DateTime date) async {
    final result = await _db.execute('''
      DELETE FROM attendance_log 
      WHERE employee_id = :emp_id AND date = :target_date
    ''', {'emp_id': employeeId, 'target_date': _dateStr(date)});
    return result.affectedRows.toInt();
  }

  Future<AttendanceLog?> getTodayLogByEmployee(int employeeId) =>
      getLogByEmployeeAndDate(employeeId, DateTime.now());

  Future<AttendanceLog?> getLogByEmployeeAndDate(int employeeId, DateTime date) async {
    final results = await _db.query('''
      SELECT * FROM attendance_log 
      WHERE employee_id = :emp_id AND date = :target_date
      LIMIT 1
    ''', {'emp_id': employeeId, 'target_date': _dateStr(date)});
    if (results.isEmpty) return null;
    return AttendanceLog.fromJson(results.first);
  }

  /// บันทึกการแก้ไขเวลาเข้า-ออกย้อนหลัง และ/หรือ ปรับใบลาในวันเดียวกันแบบ Atomic Transaction
  Future<void> saveRetroactiveAttendanceAndLeave({
    required int employeeId,
    required DateTime targetDate,
    DateTime? clockIn,
    DateTime? clockOut,
    required String roleType,
    int? overrideBy,
    String? overrideReason,
    LeaveRequest? leaveToAdjust,
    String? leaveAdjustment, // null, 'HALF_AFTERNOON', 'HALF_MORNING', 'CANCEL_LEAVE'
  }) async {
    if (clockIn != null && clockOut != null && clockOut.isBefore(clockIn)) {
      throw ArgumentError('เวลาออกงานต้องไม่ก่อนเวลาเข้างาน');
    }
    final dateKey = _dateStr(targetDate);
    final clockInStr = clockIn != null ? _dateTimeStr(clockIn) : null;
    final clockOutStr = clockOut != null ? _dateTimeStr(clockOut) : null;
    final status = clockIn == null
        ? 'ABSENT'
        : (AttendanceCalculationService.isLate(clockIn, roleType)
            ? 'LATE'
            : 'ON_TIME');

    await _db.execute('START TRANSACTION');
    try {
      if (clockIn != null) {
        await _db.execute('''
          INSERT INTO attendance_log (
            employee_id, date, clock_in, clock_out,
            method, status, override_reason, override_by, note
          ) VALUES (
            :emp_id, :target_date, :clock_in, :clock_out,
            'HR_OVERRIDE', :status, :reason, :by, :note
          )
          ON DUPLICATE KEY UPDATE
            clock_in = VALUES(clock_in),
            clock_out = VALUES(clock_out),
            method = 'HR_OVERRIDE',
            status = VALUES(status),
            override_reason = VALUES(override_reason),
            override_by = VALUES(override_by),
            note = COALESCE(NULLIF(VALUES(note), ''), note)
        ''', {
          'emp_id': employeeId,
          'target_date': dateKey,
          'clock_in': clockInStr,
          'clock_out': clockOutStr,
          'status': status,
          'reason': overrideReason,
          'by': overrideBy,
          'note': overrideReason,
        });
      }

      if (leaveToAdjust != null && leaveAdjustment != null) {
        final rows = await _db.query(
          'SELECT * FROM leave_request WHERE id = :id FOR UPDATE',
          {'id': leaveToAdjust.id},
        );
        if (rows.isNotEmpty) {
          final row = rows.first;
          final rawStart = DateTime.tryParse(row['start_date']?.toString() ?? '') ??
              leaveToAdjust.startDate;
          final rawEnd = DateTime.tryParse(row['end_date']?.toString() ?? '') ??
              leaveToAdjust.endDate;
          final s = DateTime(rawStart.year, rawStart.month, rawStart.day);
          final e = DateTime(rawEnd.year, rawEnd.month, rawEnd.day);
          final t = DateTime(targetDate.year, targetDate.month, targetDate.day);
          final oldReason = row['reason']?.toString() ?? '';
          final leaveType = row['leave_type']?.toString() ?? leaveToAdjust.leaveType;
          final approvedBy = int.tryParse(row['approved_by']?.toString() ?? '');
          final approvedAt = row['approved_at']?.toString();
          final thaiDate = '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${t.year + 543}';

          final suffix = switch (leaveAdjustment) {
            'HALF_AFTERNOON' => ' [ปรับ $thaiDate มาครึ่งเช้า/ลาบ่าย 0.5 วัน]',
            'HALF_MORNING' => ' [ปรับ $thaiDate มาครึ่งบ่าย/ลาเช้า 0.5 วัน]',
            _ => ' [ยกเลิกวันลา $thaiDate (มาทำงาน)]',
          };

          if (s == t && e == t) {
            if (leaveAdjustment == 'CANCEL_LEAVE') {
              await _db.execute('''
                UPDATE leave_request
                SET status = 'CANCELLED',
                    reason = CONCAT(IFNULL(reason, ''), :suffix)
                WHERE id = :id
              ''', {'id': leaveToAdjust.id, 'suffix': suffix});
            } else {
              await _db.execute('''
                UPDATE leave_request
                SET leave_format = :fmt,
                    total_days = 0.5,
                    reason = CONCAT(IFNULL(reason, ''), :suffix)
                WHERE id = :id
              ''', {'id': leaveToAdjust.id, 'fmt': leaveAdjustment, 'suffix': suffix});
            }
          } else if (!t.isBefore(s) && !t.isAfter(e)) {
            if (t == s) {
              final nextDay = DateTime(t.year, t.month, t.day + 1);
              final remDays = (e.difference(nextDay).inDays + 1).toDouble();
              await _db.execute('''
                UPDATE leave_request
                SET start_date = :nextStart, total_days = :days
                WHERE id = :id
              ''', {'id': leaveToAdjust.id, 'nextStart': _dateStr(nextDay), 'days': remDays});
            } else if (t == e) {
              final prevDay = DateTime(t.year, t.month, t.day - 1);
              final remDays = (prevDay.difference(s).inDays + 1).toDouble();
              await _db.execute('''
                UPDATE leave_request
                SET end_date = :prevEnd, total_days = :days
                WHERE id = :id
              ''', {'id': leaveToAdjust.id, 'prevEnd': _dateStr(prevDay), 'days': remDays});
            } else {
              final prevDay = DateTime(t.year, t.month, t.day - 1);
              final nextDay = DateTime(t.year, t.month, t.day + 1);
              final leftDays = (prevDay.difference(s).inDays + 1).toDouble();
              final rightDays = (e.difference(nextDay).inDays + 1).toDouble();
              await _db.execute('''
                UPDATE leave_request
                SET end_date = :prevEnd, total_days = :days
                WHERE id = :id
              ''', {'id': leaveToAdjust.id, 'prevEnd': _dateStr(prevDay), 'days': leftDays});
              await _db.execute('''
                INSERT INTO leave_request (
                  employee_id, leave_type, leave_format, start_date, end_date,
                  total_days, reason, status, approved_by, approved_at
                ) VALUES (
                  :emp_id, :type, 'FULL_DAY', :start, :end,
                  :days, :reason, 'APPROVED', :by, :at
                )
              ''', {
                'emp_id': employeeId,
                'type': leaveType,
                'start': _dateStr(nextDay),
                'end': _dateStr(e),
                'days': rightDays,
                'reason': oldReason,
                'by': approvedBy,
                'at': approvedAt,
              });
            }

            if (leaveAdjustment != 'CANCEL_LEAVE') {
              await _db.execute('''
                INSERT INTO leave_request (
                  employee_id, leave_type, leave_format, start_date, end_date,
                  total_days, reason, status, approved_by, approved_at
                ) VALUES (
                  :emp_id, :type, :fmt, :d, :d,
                  0.5, :reason, 'APPROVED', :by, :at
                )
              ''', {
                'emp_id': employeeId,
                'type': leaveType,
                'fmt': leaveAdjustment,
                'd': dateKey,
                'reason': '$oldReason$suffix',
                'by': approvedBy,
                'at': approvedAt,
              });
            }
          }
        }
      }
      await _db.execute('COMMIT');
    } catch (e) {
      await _db.execute('ROLLBACK');
      rethrow;
    }
  }
}
