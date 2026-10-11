import 'package:backend/services/member_phone_auth_service.dart';
import 'package:backend/services/membership_service.dart';
import 'package:test/test.dart';

class Row {
  Row(this.data);
  final Map<String, String?> data;
  Map<String, String?> assoc() => data;
}

class Rows {
  Rows(List<Map<String, String?>> data) : rows = data.map(Row.new).toList();
  final List<Row> rows;
}

class PinDb {
  int failures = 0;
  bool locked = false;
  int? before;
  String stored = '739216';
  Future<Rows> execute(String sql, [Map<String, dynamic>? p]) async {
    if (sql == 'START TRANSACTION') before = failures;
    if (sql == 'COMMIT') before = null;
    if (sql == 'ROLLBACK' && before != null) {
      failures = before!;
      before = null;
    }
    if (sql.contains('SELECT id, phone, pin_code')) {
      return Rows([
        {'id': '4', 'phone': '0812345678', 'pin_code': stored},
      ]);
    }
    if (sql.contains('SELECT failures')) {
      return Rows([
        {'failures': '$failures', 'locked': locked ? '1' : '0'},
      ]);
    }
    if (sql.contains('failures = failures + 1')) {
      failures++;
      locked = failures >= 5;
    }
    return Rows([]);
  }
}

void main() {
  test('login and change PIN share persistent five-attempt lockout', () async {
    final db = PinDb();
    for (var i = 0; i < 5; i++) {
      final service = MemberPhoneAuthService(connectionFactory: () async => db);
      final request = i.isEven
          ? service.login({'phone': '+66 81 234 5678', 'pin': '0000'}, null)
          : service.changePin({
              'phone': '081-234-5678',
              'currentPin': '0000',
              'newPin': '321987',
            }, null);
      await expectLater(
        request,
        throwsA(
          isA<MembershipException>().having(
            (e) => e.code,
            'code',
            'INVALID_PIN',
          ),
        ),
      );
      expect(db.failures, i + 1);
    }
    await expectLater(
      MemberPhoneAuthService(
        connectionFactory: () async => db,
      ).login({'phone': '0812345678', 'pin': '739216'}, null),
      throwsA(
        isA<MembershipException>().having(
          (e) => e.code,
          'code',
          'ACCOUNT_LOCKED',
        ),
      ),
    );
  });
  test('default PIN cannot create a session even when it matches', () async {
    final db = PinDb()..stored = '5678';
    await expectLater(
      MemberPhoneAuthService(
        connectionFactory: () async => db,
      ).login({'phone': '0812345678', 'pin': '5678'}, null),
      throwsA(
        isA<MembershipException>().having(
          (e) => e.code,
          'code',
          'PIN_SETUP_REQUIRED',
        ),
      ),
    );
  });
}
