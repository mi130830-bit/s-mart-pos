import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:backend/controllers/employee_controller.dart';
import 'package:backend/services/employee_identity.dart';
import 'package:backend/controllers/attendance_controller.dart';

class FakeRow {
  FakeRow(this.data);
  final Map<String, dynamic> data;
  Map<String, dynamic> assoc() => data;
}

class FakeResult {
  FakeResult(this.rows);
  final List<FakeRow> rows;
}

class FakeDb {
  final queries = <String>[];
  Future<FakeResult> execute(String sql, [Map<String, dynamic>? params]) async {
    queries.add(sql);
    if (params != null) {
      return FakeResult(params['id'] == 7 ? [FakeRow({'id': '7'})] : []);
    }
    return FakeResult([FakeRow({'id': '7', 'user_id': null, 'name': 'Staff',
      'position': 'Warehouse', 'role_type': 'STAFF'})]);
  }
}

void main() {
  test('unknown override target is rejected before any transaction or insert', () async {
    final db = FakeDb();
    final response = await AttendanceController(connectionFactory: () async => db).router.call(
      Request('POST', Uri.parse('http://test/sync'),
        context: {'user': {'id': '1', 'employee_id': 1, 'role': 'ADMIN'}},
        body: jsonEncode({'logs': [{'user_id': 'employee:8', 'date': '2026-10-15', 'sync_id': 'test'}]})));
    expect(response.statusCode, 400);
    expect(db.queries, hasLength(1));
    expect(db.queries.single, startsWith('SELECT'));
  });

  test('ordinary employee cannot submit a different explicit employee identity', () async {
    final db = FakeDb();
    final response = await AttendanceController(connectionFactory: () async => db).router.call(
      Request('POST', Uri.parse('http://test/sync'),
        context: {'user': {'id': '1', 'employee_id': 1, 'role': 'DRIVER'}},
        body: jsonEncode({'logs': [{'user_id': 'employee:7', 'date': '2026-10-15', 'sync_id': 'test'}]})));
    expect(response.statusCode, 403);
    expect(db.queries, hasLength(1));
  });

  test('explicit employee identity never falls back to a colliding account', () async {
    final db = FakeDb();
    expect(await resolveExplicitEmployee(db, 'employee:7'), 7);
    expect(await resolveExplicitEmployee(db, 'employee:8'), isNull);
    expect(await resolveExplicitEmployee(db, 'employee:invalid'), isNull);
    expect(await resolveExplicitEmployee(db, '7'), isNull);
    expect(db.queries, hasLength(2));
    expect(db.queries.every((q) => q.contains('is_active = 1')), isTrue);
  });

  test('HR directory includes employees without an account and limits fields', () async {
    final db = FakeDb();
    final response = await EmployeeController(connectionFactory: () async => db).router.call(
      Request('GET', Uri.parse('http://test/hr-directory'), context: {'user': {'role': 'HR'}}));
    expect(response.statusCode, 200);
    final body = jsonDecode(await response.readAsString());
    expect(body['employees'][0]['id'], 'employee:7');
    expect(body['employees'][0]['user_id'], isNull);
    expect(body['employees'][0].containsKey('firebase_uid'), isFalse);
    expect(db.queries.single, contains('WHERE e.is_active = 1'));
  });

  test('non-HR cannot query the HR directory', () async {
    final db = FakeDb();
    final response = await EmployeeController(connectionFactory: () async => db).router.call(
      Request('GET', Uri.parse('http://test/hr-directory'), context: {'user': {'role': 'DRIVER'}}));
    expect(response.statusCode, 403);
    expect(db.queries, isEmpty);
  });
}
