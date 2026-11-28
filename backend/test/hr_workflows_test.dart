import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:backend/controllers/hr_controller.dart';
import 'package:backend/controllers/attendance_controller.dart';
import 'package:backend/services/chat_push_service.dart';
import 'package:backend/services/leave_clockout_helper.dart';

class Row {
  Row(this.values);
  final Map<String, dynamic> values;
  dynamic colByName(String name) => values[name];
}
class Result {
  Result([this.rows = const [], int affected = 0]) : affectedRows = BigInt.from(affected);
  final List<Row> rows;
  final BigInt affectedRows;
}
class Db {
  final calls = <String>[];
  final inserts = <Map<String, dynamic>>[];
  String status = 'PENDING';
  num remaining = 40;
  Future<Result> execute(String sql, [Map<String, dynamic>? params]) async {
    calls.add(sql);
    if (sql.contains('SELECT id FROM employee_profile')) {
      return Result(params?['id'] == 7 || params?['userId'] == '70' ? [Row({'id':'7'})] : []);
    }
    if (sql.contains('UPDATE advance_payment') || sql.contains('UPDATE leave_request')) {
      expect(sql, contains("AND status = 'PENDING'"));
      if (status != 'PENDING') return Result();
      status = params!['status'];
      if (status == 'APPROVED') remaining = 100;
      return Result([], 1);
    }
    if (sql.startsWith('SELECT status')) return Result([Row({'status':status})]);
    if (sql.contains('INSERT INTO')) inserts.add(Map.from(params!));
    return Result();
  }
}
Request req(String path, Map<String,dynamic> body, [String role='ADMIN']) => Request(
  'POST', Uri.parse('http://test$path'), body:jsonEncode(body),
  context:{'user':{'id':'1','employee_id':1,'role':role}});

void main() {
  for (final path in ['/leaves','/advances']) {
    test('$path accepts explicit HR target and legacy account', () async {
      final db=Db();final router=HrController(connectionFactory:() async=>db).router;
      for (final id in ['employee:7','70']) {
        final res=await router.call(req(path,{'user_id':id,'amount':100,
          'start_date':'2026-10-22T00:00:00','end_date':'2026-10-22T23:59:00'}));
        expect(res.statusCode,200);
        expect(db.inserts.last['employeeId'],7);
      }
    });
    test('$path blocks ordinary staff acting for another employee', () async {
      final db=Db();
      final res=await HrController(connectionFactory:() async=>db).router.call(
        req(path,{'user_id':'employee:7','amount':100},'DRIVER'));
      expect(res.statusCode,403);expect(db.inserts,isEmpty);
    });
    test('$path approval requires HR and cannot reverse a processed request', () async {
      final db=Db();final router=HrController(connectionFactory:() async=>db).router;
      expect((await router.call(req('$path/1/status',{'status':'APPROVED'},'DRIVER'))).statusCode,403);
      expect(db.calls,isEmpty);
      expect((await router.call(req('$path/1/status',{'status':'APPROVED'}))).statusCode,200);
      db.remaining=40;
      expect((await router.call(req('$path/1/status',{'status':'APPROVED'}))).statusCode,200);
      expect(db.remaining,40);
      expect((await router.call(req('$path/1/status',{'status':'REJECTED'}))).statusCode,409);
      expect(db.remaining,40);
    });
  }
  test('invalid advance does not insert', () async {
    final db=Db();final router=HrController(connectionFactory:() async=>db).router;
    for (final value in [-1,0,'NaN']) {
      expect((await router.call(req('/advances',{'user_id':'employee:7','amount':value}))).statusCode,400);
    }
    expect(db.inserts,isEmpty);
  });
  test('HR attendance writes selected employee, not signed-in employee', () async {
    final db=Db();
    final res=await AttendanceController(connectionFactory:() async=>db).router.call(
      req('/sync',{'logs':[{'user_id':'employee:7','date':'2026-10-22',
        'sync_id':'offline-test','check_in_time':'2026-10-22T08:00:00','status':'PRESENT'}]}));
    expect(res.statusCode,200);
    expect(db.inserts.single['empId'],7);
  });

  test('Approving early leave stamps attendance_log.clock_out from requested_clock_out', () async {
    final updates = <Map<String, dynamic>>[];
    final mockDb = _EarlyLeaveMockDb(updates);
    final applied = await LeaveClockOutHelper.applyApprovedLeaveClockOut(mockDb, 123);
    expect(applied, '2026-11-18 13:15:20');
    expect(updates.length, 1);
    expect(updates.first['empId'], 1);
    expect(updates.first['targetDate'], '2026-11-18');
    expect(updates.first['clockOut'], '2026-11-18 13:15:20');
    expect(updates.first['noteTag'], 'ออกก่อนเวลา (ลากิจ - ใบลา #123)');
  });

  test('Non-HR staff only list their own leaves, advances, and attendance', () async {
    final db = Db();
    final hrRouter = HrController(connectionFactory: () async => db).router;
    final attRouter = AttendanceController(connectionFactory: () async => db).router;

    await hrRouter.call(
      Request(
        'GET',
        Uri.parse('http://test/leaves'),
        context: {'user': {'id': '9', 'employee_id': 12, 'role': 'GAS_STATION'}},
      ),
    );
    expect(db.calls.last, contains('WHERE l.employee_id = :authEmpId'));

    await hrRouter.call(
      Request(
        'GET',
        Uri.parse('http://test/advances'),
        context: {'user': {'id': '9', 'employee_id': 12, 'role': 'DRIVER'}},
      ),
    );
    expect(db.calls.last, contains('WHERE a.employee_id = :authEmpId'));

    await attRouter.call(
      Request(
        'GET',
        Uri.parse('http://test/list?date=2026-11-23'),
        context: {'user': {'id': '9', 'employee_id': 12, 'role': 'CASHIER'}},
      ),
    );
    expect(db.calls.last, contains('AND a.employee_id = :authEmpId'));

    await hrRouter.call(
      Request(
        'GET',
        Uri.parse('http://test/leaves'),
        context: {'user': {'id': '1', 'employee_id': 1, 'role': 'HR'}},
      ),
    );
    expect(db.calls.last, isNot(contains('authEmpId')));
  });

  test('GET /today returns today_holiday with or without attendance row', () async {
    final withLogDb = _TodayHolidayMockDb(hasAttendanceRow: true);
    final withLogRes = await AttendanceController(
      connectionFactory: () async => withLogDb,
    ).router.call(Request(
      'GET',
      Uri.parse('http://test/today?date=2026-11-28'),
      context: {
        'user': {'id': '70', 'employee_id': 7, 'role': 'DRIVER'}
      },
    ));
    expect(withLogRes.statusCode, 200);
    final withLogJson = jsonDecode(await withLogRes.readAsString()) as Map;
    expect(withLogJson['id'], '99');
    expect(withLogJson['today_holiday']['name'], 'ปิดร้าน');
    expect(withLogJson['today_holiday']['holiday_type'], 'HALF_AFTERNOON');

    final noLogDb = _TodayHolidayMockDb(hasAttendanceRow: false);
    final noLogRes = await AttendanceController(
      connectionFactory: () async => noLogDb,
    ).router.call(Request(
      'GET',
      Uri.parse('http://test/today?date=2026-11-28'),
      context: {
        'user': {'id': '70', 'employee_id': 7, 'role': 'DRIVER'}
      },
    ));
    expect(noLogRes.statusCode, 200);
    final noLogJson = jsonDecode(await noLogRes.readAsString()) as Map;
    expect(noLogJson['id'], isNull);
    expect(noLogJson['today_holiday']['holiday_type'], 'HALF_AFTERNOON');
  });

  test('Regular half-day Saturdays (>= 2026-12-05) return virtual HALF_AFTERNOON holiday & 11:45 cutoff', () async {
    expect(
      LeaveClockOutHelper.isRegularHalfDaySaturday(DateTime(2026, 11, 28)),
      isFalse,
    );
    expect(
      LeaveClockOutHelper.effectiveEndOfDayMinutesForDate(DateTime(2026, 11, 28)),
      16 * 60 + 40,
    );
    expect(
      LeaveClockOutHelper.isRegularHalfDaySaturday(DateTime(2026, 12, 5)),
      isTrue,
    );
    expect(
      LeaveClockOutHelper.effectiveEndOfDayMinutesForDate(DateTime(2026, 12, 5)),
      11 * 60 + 45,
    );

    final db = _RegularSaturdayMockDb();
    final res = await AttendanceController(
      connectionFactory: () async => db,
    ).router.call(Request(
      'GET',
      Uri.parse('http://test/today?date=2026-12-05'),
      context: {
        'user': {'id': '70', 'employee_id': 7, 'role': 'DRIVER'}
      },
    ));
    expect(res.statusCode, 200);
    final json = jsonDecode(await res.readAsString()) as Map;
    expect(json['today_holiday']['holiday_type'], 'HALF_AFTERNOON');
    expect(json['today_holiday']['is_regular_half_day_saturday'], isTrue);

    expect(
      ChatPushService.buildRecipientQuery(onlyClockedInToday: false),
      isNot(contains('JOIN attendance_log')),
    );
    expect(
      ChatPushService.buildRecipientQuery(onlyClockedInToday: true),
      contains('JOIN attendance_log'),
    );
  });
}

class _RegularSaturdayMockDb {
  Future<Result> execute(String sql, [Map<String, dynamic>? params]) async {
    if (sql.contains('FROM employee_profile') &&
        !sql.contains('attendance_log')) {
      return Result([Row({'id': '7'})]);
    }
    return Result();
  }
}

class _TodayHolidayMockDb {
  _TodayHolidayMockDb({required this.hasAttendanceRow});
  final bool hasAttendanceRow;

  Future<Result> execute(String sql, [Map<String, dynamic>? params]) async {
    if (sql.contains('FROM employee_profile') &&
        !sql.contains('attendance_log')) {
      return Result([Row({'id': '7'})]);
    }
    if (sql.contains('FROM special_holiday')) {
      return Result([
        Row({'name': 'ปิดร้าน', 'holiday_type': 'HALF_AFTERNOON'}),
      ]);
    }
    if (sql.contains('FROM attendance_log') && hasAttendanceRow) {
      return Result([
        Row({
          'id': '99',
          'employee_user_id': '70',
          'clock_in': '2026-11-28 07:10:00',
          'clock_out': null,
          'status': 'PRESENT',
          'method': 'MOBILE_GPS',
        }),
      ]);
    }
    return Result();
  }
}

class _EarlyLeaveMockDb {
  _EarlyLeaveMockDb(this.updates);
  final List<Map<String, dynamic>> updates;

  Future<Result> execute(String sql, [Map<String, dynamic>? params]) async {
    if (sql.contains('FROM leave_request')) {
      return Result([
        Row({
          'id': '123',
          'employee_id': '1',
          'leave_type': 'PERSONAL',
          'leave_format': 'HALF_DAY_AFTERNOON',
          'start_date': '2026-11-18',
          'end_date': '2026-11-18',
          'requested_clock_out': '2026-11-18 13:15:20',
          'created_at': '2026-11-18 13:15:20',
        }),
      ]);
    }
    if (sql.contains('UPDATE attendance_log')) {
      updates.add(Map<String, dynamic>.from(params!));
      return Result([], 1);
    }
    return Result();
  }
}
