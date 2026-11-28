import '../../services/mysql_service.dart';
//import 'package:flutter/foundation.dart';
import '../../models/hr/leave_request.dart';

class LeaveRepository {
  final MySQLService _db = MySQLService();

  Future<void> initTable() async {
    await _db.execute('''
      CREATE TABLE IF NOT EXISTS leave_request (
        id INT PRIMARY KEY AUTO_INCREMENT,
        employee_id INT NOT NULL,
        leave_type VARCHAR(50) NOT NULL,
        leave_format VARCHAR(50) DEFAULT 'FULL_DAY',
        start_date DATETIME NOT NULL,
        end_date DATETIME NOT NULL,
        total_days DECIMAL(5,2) NOT NULL,
        reason TEXT NULL,
        status VARCHAR(50) DEFAULT 'PENDING',
        approved_by INT NULL,
        approved_at DATETIME NULL,
        reject_reason TEXT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (employee_id) REFERENCES employee_profile(id)
      )
    ''');
    
    // Auto-migrate: Add leave_format & requested_clock_out columns if they don't exist
    await _db.ensureColumn('leave_request', 'leave_format', "VARCHAR(50) DEFAULT 'FULL_DAY' AFTER leave_type");
    await _db.ensureColumn('leave_request', 'requested_clock_out', 'DATETIME NULL AFTER approved_at');
  }

  Future<int> create(LeaveRequest req) async {
    double days = req.totalDays;
    if (req.leaveFormat == 'FULL_DAY') {
      final s = DateTime(req.startDate.year, req.startDate.month, req.startDate.day);
      final e = DateTime(req.endDate.year, req.endDate.month, req.endDate.day);
      final diff = e.difference(s).inDays;
      days = (diff >= 0 ? diff + 1 : 1).toDouble();
    }

    final result = await _db.execute('''
      INSERT INTO leave_request (
        employee_id, leave_type, leave_format, start_date, end_date, total_days, reason, status, requested_clock_out
      ) VALUES (
        :emp_id, :type, :format, :start, :end, :days, :reason, :status, :req_out
      )
    ''', {
      'emp_id': req.employeeId,
      'type': req.leaveType,
      'format': req.leaveFormat,
      'start': req.startDate.toIso8601String().replaceAll('T', ' ').substring(0, 19),
      'end': req.endDate.toIso8601String().replaceAll('T', ' ').substring(0, 19),
      'days': days,
      'reason': req.reason,
      'status': req.status,
      'req_out': req.requestedClockOut?.toIso8601String().replaceAll('T', ' ').substring(0, 19),
    });
    return result.lastInsertID.toInt();
  }

  Future<void> approve(int id, int approvedBy) async {
    await _db.execute('''
      UPDATE leave_request 
      SET status = 'APPROVED', approved_by = :by, approved_at = NOW() 
      WHERE id = :id
    ''', {'id': id, 'by': approvedBy});

    // ลงเวลาออกให้อัตโนมัติตามเวลาที่กดขอ (requested_clock_out หรือ created_at สำหรับลาออกก่อนเวลาในวันนั้น)
    await _applyApprovedLeaveClockOut(id);
  }

  Future<void> _applyApprovedLeaveClockOut(int leaveId) async {
    final rows = await _db.query('''
      SELECT id, employee_id, leave_type, leave_format, start_date, end_date,
             requested_clock_out, created_at
      FROM leave_request
      WHERE id = :id AND status = 'APPROVED'
      LIMIT 1
    ''', {'id': leaveId});
    if (rows.isEmpty) return;

    final row = rows.first;
    final empId = int.tryParse(row['employee_id']?.toString() ?? '');
    if (empId == null) return;

    final leaveType = row['leave_type']?.toString().toUpperCase() ?? 'PERSONAL';
    final leaveFormat = row['leave_format']?.toString().toUpperCase() ?? 'FULL_DAY';
    final startDate = DateTime.tryParse(row['start_date']?.toString() ?? '');
    final endDate = DateTime.tryParse(row['end_date']?.toString() ?? '');
    final reqClockOut = DateTime.tryParse(row['requested_clock_out']?.toString() ?? '');
    final createdAt = DateTime.tryParse(row['created_at']?.toString() ?? '');

    DateTime? effectiveClockOut = reqClockOut;
    if (effectiveClockOut == null &&
        startDate != null &&
        endDate != null &&
        createdAt != null) {
      final sameDay = startDate.year == endDate.year &&
          startDate.month == endDate.month &&
          startDate.day == endDate.day &&
          startDate.year == createdAt.year &&
          startDate.month == createdAt.month &&
          startDate.day == createdAt.day;
      final createdMins = createdAt.hour * 60 + createdAt.minute;
      final isEarlyOrAfternoon = leaveFormat == 'HOURLY' ||
          ((leaveFormat == 'HALF_DAY_AFTERNOON' || leaveFormat == 'HALF_AFTERNOON') &&
              createdMins >= 11 * 60 + 45);
      if (sameDay && isEarlyOrAfternoon && createdMins < 16 * 60 + 40) {
        effectiveClockOut = createdAt;
      }
    }
    if (effectiveClockOut == null) return;

    final targetDateStr =
        '${effectiveClockOut.year.toString().padLeft(4, '0')}-${effectiveClockOut.month.toString().padLeft(2, '0')}-${effectiveClockOut.day.toString().padLeft(2, '0')}';
    final clockOutStr = effectiveClockOut.toIso8601String().replaceAll('T', ' ').substring(0, 19);
    final leaveLabel = switch (leaveType) {
      'SICK' => 'ลาป่วย',
      'PERSONAL' => 'ลากิจ',
      'VACATION' => 'ลาพักร้อน',
      _ => 'ลางาน',
    };
    final noteTag = 'ออกก่อนเวลา ($leaveLabel - ใบลา #$leaveId)';

    await _db.execute('''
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
    ''', {
      'clockOut': clockOutStr,
      'noteTag': noteTag,
      'notePattern': '%ใบลา #$leaveId%',
      'empId': empId,
      'targetDate': targetDateStr,
    });
  }

  Future<void> reject(int id, String reason) async {
    await _db.execute('''
      UPDATE leave_request 
      SET status = 'REJECTED', reject_reason = :reason 
      WHERE id = :id
    ''', {'id': id, 'reason': reason});
  }

  Future<void> cancel(int id) async {
    await _db.execute(
      "UPDATE leave_request SET status = 'CANCELLED' WHERE id = :id",
      {'id': id}
    );
  }

  Future<void> updateLeaveFormat(int id, String leaveFormat, double totalDays, {String? reason}) async {
    String sql = '''
      UPDATE leave_request 
      SET leave_format = :format, total_days = :days
    ''';
    final params = <String, dynamic>{
      'id': id,
      'format': leaveFormat,
      'days': totalDays,
    };
    if (reason != null && reason.isNotEmpty) {
      sql += ', reason = CONCAT(IFNULL(reason, ""), :reason_suffix)';
      params['reason_suffix'] = ' [$reason]';
    }
    sql += ' WHERE id = :id';
    await _db.execute(sql, params);
  }

  Future<void> updateLeaveDetails(
    int id, {
    required String leaveType,
    required String leaveFormat,
    required DateTime startDate,
    required DateTime endDate,
    required double totalDays,
    String? reason,
  }) async {
    await _db.execute('''
      UPDATE leave_request 
      SET leave_type = :type,
          leave_format = :format,
          start_date = :start,
          end_date = :end,
          total_days = :days,
          reason = :reason
      WHERE id = :id
    ''', {
      'id': id,
      'type': leaveType,
      'format': leaveFormat,
      'start': startDate.toIso8601String().replaceAll('T', ' ').substring(0, 19),
      'end': endDate.toIso8601String().replaceAll('T', ' ').substring(0, 19),
      'days': totalDays,
      'reason': reason,
    });
  }

  Future<List<LeaveRequest>> getPending() async {
    final results = await _db.query('''
      SELECT l.*, COALESCE(e.display_name, u.displayName) as employeeName
      FROM leave_request l
      JOIN employee_profile e ON l.employee_id = e.id
      LEFT JOIN user u ON e.user_id = u.id
      WHERE l.status = 'PENDING'
      ORDER BY l.created_at DESC
    ''');
    return results.map((row) => LeaveRequest.fromJson(row)).toList();
  }

  Future<List<LeaveRequest>> getAllHistory({int limit = 100, int offset = 0}) async {
    final results = await _db.query('''
      SELECT l.*, COALESCE(e.display_name, u.displayName) as employeeName
      FROM leave_request l
      JOIN employee_profile e ON l.employee_id = e.id
      LEFT JOIN user u ON e.user_id = u.id
      WHERE l.status != 'PENDING'
      ORDER BY l.start_date DESC
      LIMIT :limit OFFSET :offset
    ''', {'limit': limit, 'offset': offset});
    return results.map((row) => LeaveRequest.fromJson(row)).toList();
  }

  Future<List<LeaveRequest>> getByEmployee(int employeeId, {int? year}) async {
    String sql = '''
      SELECT l.*, COALESCE(e.display_name, u.displayName) as employeeName
      FROM leave_request l
      JOIN employee_profile e ON l.employee_id = e.id
      LEFT JOIN user u ON e.user_id = u.id
      WHERE l.employee_id = :emp_id
    ''';
    
    Map<String, dynamic> params = {'emp_id': employeeId};

    if (year != null) {
      sql += ' AND YEAR(l.start_date) = :yr';
      params['yr'] = year;
    }

    sql += ' ORDER BY l.start_date DESC';

    final results = await _db.query(sql, params);
    return results.map((row) => LeaveRequest.fromJson(row)).toList();
  }

  Future<List<LeaveRequest>> getApprovedInRange(int employeeId, DateTime start, DateTime end) async {
    final results = await _db.query('''
      SELECT * FROM leave_request 
      WHERE employee_id = :emp_id 
        AND status = 'APPROVED'
        AND start_date <= :end 
        AND end_date >= :start
    ''', {
      'emp_id': employeeId,
      'start': start.toIso8601String().replaceAll('T', ' ').substring(0, 19),
      'end': end.toIso8601String().replaceAll('T', ' ').substring(0, 19),
    });
    return results.map((row) => LeaveRequest.fromJson(row)).toList();
  }

  Future<List<LeaveRequest>> getApprovedLeavesForDate(DateTime date) async {
    final dateStr = date.toIso8601String().split('T')[0];
    final results = await _db.query('''
      SELECT l.*, COALESCE(e.display_name, u.displayName) as employeeName
      FROM leave_request l
      JOIN employee_profile e ON l.employee_id = e.id
      LEFT JOIN user u ON e.user_id = u.id
      WHERE l.status = 'APPROVED'
        AND DATE(l.start_date) <= :date
        AND DATE(l.end_date) >= :date
    ''', {
      'date': dateStr,
    });
    return results.map((row) => LeaveRequest.fromJson(row)).toList();
  }

  Future<double> getUsedLeaveDays(int employeeId, String leaveType, int year) async {
    final results = await _db.query('''
      SELECT SUM(total_days) as used
      FROM leave_request 
      WHERE employee_id = :emp_id 
        AND leave_type = :type
        AND YEAR(start_date) = :yr
        AND status = 'APPROVED'
    ''', {
      'emp_id': employeeId,
      'type': leaveType,
      'yr': year,
    });
    
    if (results.isEmpty || results.first['used'] == null) return 0.0;
    return double.tryParse(results.first['used'].toString()) ?? 0.0;
  }

  // --- Temporary Leave (Real-time HOURLY leave) ---
  Future<void> startTempLeave(int employeeId) async {
    // Create an hourly leave that starts and ends at the same time (placeholder)
    // with total_days = 0. It will be updated when they return.
    await _db.execute('''
      INSERT INTO leave_request (
        employee_id, leave_type, leave_format, start_date, end_date, total_days, reason, status
      ) VALUES (
        :emp_id, 'PERSONAL', 'HOURLY', NOW(), NOW(), 0, 'ออกชั่วคราวระหว่างวัน', 'APPROVED'
      )
    ''', {
      'emp_id': employeeId,
    });
  }

  Future<void> endTempLeave(int employeeId) async {
    // Update the most recent open hourly leave for today
    await _db.execute('''
      UPDATE leave_request
      SET end_date = NOW(),
          total_days = ROUND(TIMESTAMPDIFF(MINUTE, start_date, NOW()) / 60.0 / 10.0, 2)
      WHERE employee_id = :emp_id
        AND leave_format = 'HOURLY'
        AND total_days = 0
        AND DATE(start_date) = CURDATE()
      ORDER BY id DESC
      LIMIT 1
    ''', {
      'emp_id': employeeId,
    });
  }

  Future<bool> isCurrentlyOnTempLeave(int employeeId) async {
    final results = await _db.query('''
      SELECT 1 FROM leave_request
      WHERE employee_id = :emp_id
        AND leave_format = 'HOURLY'
        AND total_days = 0
        AND DATE(start_date) = CURDATE()
      LIMIT 1
    ''', {
      'emp_id': employeeId,
    });
    return results.isNotEmpty;
  }

  Future<List<LeaveRequest>> getTodayOpenTempLeaves() async {
    final results = await _db.query('''
      SELECT l.*, COALESCE(e.display_name, u.displayName) as employeeName
      FROM leave_request l
      JOIN employee_profile e ON l.employee_id = e.id
      LEFT JOIN user u ON e.user_id = u.id
      WHERE l.leave_format = 'HOURLY'
        AND l.total_days = 0
        AND DATE(l.start_date) = CURDATE()
    ''');
    return results.map((row) => LeaveRequest.fromJson(row)).toList();
  }
}
