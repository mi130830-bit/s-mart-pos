import 'dart:convert';
import 'package:test/test.dart';
import 'package:shelf/shelf.dart';
import 'package:backend/controllers/vehicle_controller.dart';
import 'package:backend/controllers/customer_controller.dart';
import 'package:backend/services/customer_location_identity.dart';
import 'package:backend/services/print_command_lifetime.dart';

class Row {
  Row(this.id);
  final int id;
  String colByName(String _) => '$id';
}
class Result {
  Result(this.rows);
  final List<Row> rows;
}
class Db {
  Db(this.ids);
  final List<int> ids;
  final queries = <String>[];
  Map<String, dynamic>? parameters;
  Future<Result> execute(String sql, [Map<String, dynamic>? params]) async {
    queries.add(sql);
    parameters = params;
    return Result(ids.map(Row.new).toList());
  }
}

void main() {
  for (final role in ['DRIVER', 'STAFF', 'HR', '']) {
    for (final method in ['POST', 'PUT', 'DELETE']) {
      test('$role cannot $method vehicles', () async {
        final response = await VehicleController().router.call(Request(method,
          Uri.parse('http://test/${method == 'POST' ? '' : '1'}'),
          context: {'user': {'role': role}}, body: '{}'));
        expect(response.statusCode, 403);
      });
    }
  }
  test('order identity takes precedence over stale Firebase identity', () async {
    final db = Db([7]);
    expect(await resolveDeliveryCustomer(db, orderId: 12, firebaseUid: 'wrong'), 7);
    expect(db.parameters, {'orderId': 12});
    expect(db.queries.single, contains('JOIN customer'));
  });
  test('missing order never falls back to another customer', () async {
    final db = Db([]);
    expect(await resolveDeliveryCustomer(db, orderId: 12, firebaseUid: '7'), isNull);
    expect(db.queries, hasLength(1));
  });
  test('numeric Firebase UID remains a Firebase key', () async {
    final db = Db([91]);
    expect(await resolveDeliveryCustomer(db, firebaseUid: '7'), 91);
    expect(db.parameters, {'firebaseUid': '7'});
  });
  test('ambiguous and absent Firebase mappings are rejected', () async {
    for (final ids in [<int>[], [1, 2]]) {
      expect(await resolveDeliveryCustomer(Db(ids), firebaseUid: 'old'), isNull);
    }
  });
  test('invalid GPS cannot update customer', () async {
    final db = Db([7]);
    final response = await CustomerController(connectionFactory: () async => db)
      .router.call(Request('POST', Uri.parse('http://test/7/location'),
        body: jsonEncode({'lat': 91, 'lng': 100})));
    expect(response.statusCode, 400);
    expect(db.queries, isEmpty);
  });
  test('unknown customer does not report location success', () async {
    final db = Db([]);
    final response = await CustomerController(connectionFactory: () async => db)
      .router.call(Request('POST', Uri.parse('http://test/7/location'),
        body: jsonEncode({'lat': 13, 'lng': 100})));
    expect(response.statusCode, 404);
    expect(db.queries, hasLength(1));
  });
  test('print age expires at exactly one hour and rejects invalid times', () {
    final now = DateTime.utc(2026, 10, 16, 12);
    expect(executablePrintCommandAge(now.subtract(const Duration(seconds: 3599)), now), 3599);
    for (final value in [null, 'bad', now.add(const Duration(seconds: 1)),
      now.subtract(const Duration(hours: 1)), now.subtract(const Duration(days: 1))]) {
      expect(executablePrintCommandAge(value, now), isNull);
    }
    expect(executablePrintCommandAge('2026-10-16T18:30:00+07:00', now), 1800);
  });
}
