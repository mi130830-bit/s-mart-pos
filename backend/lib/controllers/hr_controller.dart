import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../db_config.dart';
import '../services/employee_identity.dart';
import '../services/leave_clockout_helper.dart';

/// HR APIs used by S-Link.  MySQL is the source of truth for the POS and the
/// mobile app; Firebase must not be used as a second HR database.
class HrController {
  HrController({Future<dynamic> Function()? connectionFactory})
      : _connectionFactory = connectionFactory ?? (() => DbConfig().connection);
  final Future<dynamic> Function() _connectionFactory;
  Router get router {
    final router = Router();
    router.get('/leaves', _listLeaves);
    router.post('/leaves', _createLeave);
    router.post('/leaves/<id>/status', _updateLeaveStatus);
    router.get('/advances', _listAdvances);
    router.post('/advances', _createAdvance);
    router.post('/advances/<id>/status', _updateAdvanceStatus);
    return router;
  }

  Future<Response> _listLeaves(Request request) async {
    try {
      final conn = await _connectionFactory();
      final isHr = _isHr(request);
      final user = request.context['user'];
      final authEmpId =
          user is Map ? int.tryParse(user['employee_id']?.toString() ?? '') : null;
      final authUserId = user is Map ? user['id']?.toString() ?? '' : '';
      if (!isHr && (authEmpId == null || authEmpId <= 0) && authUserId.isEmpty) {
        return _ok([]);
      }
      final whereClause = isHr
          ? ''
          : (authEmpId != null && authEmpId > 0
              ? 'WHERE l.employee_id = :authEmpId'
              : 'WHERE CAST(e.user_id AS CHAR) = :authUserId');
      final params = <String, dynamic>{
        if (!isHr && authEmpId != null && authEmpId > 0) 'authEmpId': authEmpId,
        if (!isHr && (authEmpId == null || authEmpId <= 0) && authUserId.isNotEmpty)
          'authUserId': authUserId,
      };
      final rows = await conn.execute('''
        SELECT l.*, COALESCE(NULLIF(e.firebase_uid, ''), CAST(e.user_id AS CHAR)) AS user_id,
               COALESCE(e.display_name, u.displayName) AS employee_name
        FROM leave_request l
        JOIN employee_profile e ON e.id = l.employee_id
        LEFT JOIN user u ON u.id = e.user_id
        $whereClause
        ORDER BY l.created_at DESC
      ''', params);
      return _ok(
        rows.rows
            .map(
              (row) => {
                'id': row.colByName('id')?.toString(),
                'user_id': row.colByName('user_id')?.toString(),
                'employee_id': row.colByName('employee_id')?.toString(),
                'employee_name':
                    row.colByName('employee_name')?.toString() ?? '',
                'leave_type':
                    row.colByName('leave_type')?.toString() ?? 'PERSONAL',
                'leave_format':
                    row.colByName('leave_format')?.toString() ?? 'FULL_DAY',
                'start_date': row.colByName('start_date')?.toString(),
                'end_date': row.colByName('end_date')?.toString(),
                'total_days': row.colByName('total_days')?.toString(),
                'reason': row.colByName('reason')?.toString() ?? '',
                'status': row.colByName('status')?.toString() ?? 'PENDING',
                'requested_clock_out':
                    row.colByName('requested_clock_out')?.toString(),
                'created_at': row.colByName('created_at')?.toString(),
              },
            )
            .toList(),
      );
    } catch (e) {
      return _error(e);
    }
  }

  Future<Response> _createLeave(Request request) async {
    try {
      final data = await _body(request);
      final conn = await _connectionFactory();
      final employeeId = await _employeeId(conn, data['user_id']);
      if (employeeId == null) {
        return Response.badRequest(body: 'Unknown employee');
      }
      if (!_canManageEmployee(request, employeeId)) {
        return Response.forbidden('Cannot create leave for another employee');
      }
      final format = data['leave_format']?.toString().toUpperCase() ?? 'FULL_DAY';
      final startStr = data['start_date']?.toString();
      final endStr = data['end_date']?.toString();
      double days = (data['total_days'] as num?)?.toDouble() ?? 1.0;
      final start = DateTime.tryParse(startStr ?? '');
      final end = DateTime.tryParse(endStr ?? '');
      if (start == null || end == null || end.isBefore(start) ||
          !days.isFinite || days <= 0 ||
          !{'FULL_DAY', 'HALF_DAY_MORNING', 'HALF_DAY_AFTERNOON',
            'HALF_MORNING', 'HALF_AFTERNOON', 'HOURLY'}.contains(format)) {
        return Response.badRequest(body: 'Invalid leave dates, format, or duration');
      }

      if (format == 'HALF_DAY_MORNING' || format == 'HALF_DAY_AFTERNOON' || format == 'HALF_MORNING' || format == 'HALF_AFTERNOON') {
        days = 0.5;
      } else if (format == 'FULL_DAY' && startStr != null && endStr != null) {
        try {
          final s = DateTime.parse(startStr);
          final e = DateTime.parse(endStr);
          final sDate = DateTime(s.year, s.month, s.day);
          final eDate = DateTime(e.year, e.month, e.day);
          final diff = eDate.difference(sDate).inDays;
          days = (diff >= 0 ? diff + 1 : 1).toDouble();
        } catch (_) {}
      }

      final requestedClockOut = await LeaveClockOutHelper.resolveRequestedClockOut(
        conn,
        employeeId: employeeId,
        leaveFormat: format,
        startDate: start,
        endDate: end,
        rawRequestedClockOut: data['requested_clock_out'],
      );

      await conn.execute(
        '''
        INSERT INTO leave_request
          (employee_id, leave_type, leave_format, start_date, end_date, total_days, reason, status, requested_clock_out)
        VALUES (:employeeId, :type, :format, :start, :end, :days, :reason, 'PENDING', :requestedClockOut)
      ''',
        {
          'employeeId': employeeId,
          'type': data['leave_type'] ?? 'PERSONAL',
          'format': format,
          'start': data['start_date'],
          'end': data['end_date'],
          'days': days,
          'reason': data['reason'] ?? '',
          'requestedClockOut': requestedClockOut,
        },
      );
      return _ok({
        'status': 'success',
        if (requestedClockOut != null) 'requested_clock_out': requestedClockOut,
      });
    } catch (e) {
      return _error(e);
    }
  }

  Future<Response> _updateLeaveStatus(Request request, String id) async {
    if (!_isHr(request)) return Response.forbidden('HR access required');
    try {
      final data = await _body(request);
      final status = data['status']?.toString().toUpperCase();
      if (status != 'APPROVED' && status != 'REJECTED') {
        return Response.badRequest(body: 'Invalid leave status');
      }
      final conn = await _connectionFactory();
      final result = await conn.execute(
        '''
        UPDATE leave_request
        SET status = :status, approved_at = IF(:status = 'APPROVED', NOW(), approved_at)
        WHERE id = :id AND status = 'PENDING'
      ''',
        {'id': id, 'status': status},
      );
      if (result.affectedRows > BigInt.zero && status == 'APPROVED') {
        await LeaveClockOutHelper.applyApprovedLeaveClockOut(conn, id);
      }
      return await _statusResult(conn, 'leave_request', id, status!, result);
    } catch (e) {
      return _error(e);
    }
  }

  Future<Response> _listAdvances(Request request) async {
    try {
      final conn = await _connectionFactory();
      final isHr = _isHr(request);
      final user = request.context['user'];
      final authEmpId =
          user is Map ? int.tryParse(user['employee_id']?.toString() ?? '') : null;
      final authUserId = user is Map ? user['id']?.toString() ?? '' : '';
      if (!isHr && (authEmpId == null || authEmpId <= 0) && authUserId.isEmpty) {
        return _ok([]);
      }
      final whereClause = isHr
          ? ''
          : (authEmpId != null && authEmpId > 0
              ? 'WHERE a.employee_id = :authEmpId'
              : 'WHERE CAST(e.user_id AS CHAR) = :authUserId');
      final params = <String, dynamic>{
        if (!isHr && authEmpId != null && authEmpId > 0) 'authEmpId': authEmpId,
        if (!isHr && (authEmpId == null || authEmpId <= 0) && authUserId.isNotEmpty)
          'authUserId': authUserId,
      };
      final rows = await conn.execute('''
        SELECT a.*, COALESCE(NULLIF(e.firebase_uid, ''), CAST(e.user_id AS CHAR)) AS user_id,
               COALESCE(e.display_name, u.displayName) AS employee_name
        FROM advance_payment a
        JOIN employee_profile e ON e.id = a.employee_id
        LEFT JOIN user u ON u.id = e.user_id
        $whereClause
        ORDER BY a.created_at DESC
      ''', params);
      return _ok(
        rows.rows
            .map(
              (row) => {
                'id': row.colByName('id')?.toString(),
                'user_id': row.colByName('user_id')?.toString(),
                'employee_id': row.colByName('employee_id')?.toString(),
                'employee_name':
                    row.colByName('employee_name')?.toString() ?? '',
                'amount': row.colByName('amount')?.toString(),
                'reason': row.colByName('reason')?.toString() ?? '',
                'installment_amount': row
                    .colByName('installment_amount')
                    ?.toString(),
                'status': row.colByName('status')?.toString() ?? 'PENDING',
                'created_at': row.colByName('created_at')?.toString(),
              },
            )
            .toList(),
      );
    } catch (e) {
      return _error(e);
    }
  }

  Future<Response> _createAdvance(Request request) async {
    try {
      final data = await _body(request);
      final conn = await _connectionFactory();
      final employeeId = await _employeeId(conn, data['user_id']);
      if (employeeId == null) {
        return Response.badRequest(body: 'Unknown employee');
      }
      if (!_canManageEmployee(request, employeeId)) {
        return Response.forbidden('Cannot create advance for another employee');
      }
      final amount = num.tryParse('${data['amount']}');
      final installment = data['installment_amount'] == null
          ? null : num.tryParse('${data['installment_amount']}');
      if (amount == null || !amount.isFinite || amount <= 0 ||
          (data['installment_amount'] != null &&
           (installment == null || !installment.isFinite || installment <= 0 || installment > amount))) {
        return Response.badRequest(body: 'Invalid advance amount or installment');
      }
      await conn.execute(
        '''
        INSERT INTO advance_payment
          (employee_id, amount, request_date, reason, installment_amount, status)
        VALUES (:employeeId, :amount, CURDATE(), :reason, :installment, 'PENDING')
      ''',
        {
          'employeeId': employeeId,
          'amount': data['amount'],
          'reason': data['reason'] ?? '',
          'installment': data['installment_amount'],
        },
      );
      return _ok({'status': 'success'});
    } catch (e) {
      return _error(e);
    }
  }

  Future<Response> _updateAdvanceStatus(Request request, String id) async {
    if (!_isHr(request)) return Response.forbidden('HR access required');
    try {
      final data = await _body(request);
      final status = data['status']?.toString().toUpperCase();
      if (status != 'APPROVED' && status != 'REJECTED') {
        return Response.badRequest(body: 'Invalid advance status');
      }
      final conn = await _connectionFactory();
      final result = await conn.execute(
        '''
        UPDATE advance_payment
        SET status = :status,
            approved_at = IF(:status = 'APPROVED', NOW(), approved_at),
            remaining_amount = IF(:status = 'APPROVED', amount, remaining_amount)
        WHERE id = :id AND status = 'PENDING'
      ''',
        {'id': id, 'status': status},
      );
      return await _statusResult(conn, 'advance_payment', id, status!, result);
    } catch (e) {
      return _error(e);
    }
  }

  Future<Map<String, dynamic>> _body(Request request) async =>
      Map<String, dynamic>.from(
        jsonDecode(await request.readAsString()) as Map,
      );

  // A single conditional UPDATE owns the transition, including concurrent retries.
  Future<Response> _statusResult(dynamic conn, String table, String id,
      String status, dynamic result) async {
    if (result.affectedRows > BigInt.zero) return _ok({'status': 'success'});
    final rows = await conn.execute('SELECT status FROM $table WHERE id = :id', {'id': id});
    if (rows.rows.isEmpty) return Response.notFound('Request not found');
    if (rows.rows.first.colByName('status') == status) {
      return _ok({'status': 'success', 'unchanged': true});
    }
    return Response(409, body: 'Request already processed; refresh before continuing');
  }

  bool _isHr(Request request) {
    final user = request.context['user'];
    final role = user is Map ? user['role']?.toString().toUpperCase() : '';
    return role == 'ADMIN' || role == 'HR';
  }

  bool _canManageEmployee(Request request, int employeeId) {
    final user = request.context['user'];
    if (user is! Map) return false;
    final role = user['role']?.toString().toUpperCase();
    return role == 'ADMIN' || role == 'HR' ||
        int.tryParse('${user['employee_id']}') == employeeId;
  }

  Future<int?> _employeeId(dynamic conn, dynamic userId) async {
    final reference = userId?.toString() ?? '';
    if (reference.startsWith('employee:')) {
      return resolveExplicitEmployee(conn, reference);
    }
    final result = await conn.execute(
      '''
      SELECT id FROM employee_profile
      WHERE (CAST(user_id AS CHAR) = :userId OR firebase_uid = :userId) AND is_active = 1
      LIMIT 1
    ''',
      {'userId': userId?.toString() ?? ''},
    );
    return result.rows.isEmpty
        ? null
        : int.tryParse(result.rows.first.colByName('id')?.toString() ?? '');
  }

  Response _ok(dynamic data) => Response.ok(
    jsonEncode(data),
    headers: {'content-type': 'application/json'},
  );
  Response _error(Object error) => Response.internalServerError(
    body: jsonEncode({'error': error.toString()}),
  );
}
