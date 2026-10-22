import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:backend/controllers/hr_controller.dart';
import 'package:backend/controllers/attendance_controller.dart';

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
}
