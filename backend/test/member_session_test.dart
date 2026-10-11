import 'package:backend/services/member_session_service.dart';
import 'package:backend/services/line_identity_service.dart';
import 'package:test/test.dart';

class Row {
  Row(this.data);
  final Map<String, String> data;
  Map<String, String> assoc() => data;
}

class Rows {
  Rows(List<Map<String, String>> data) : rows = data.map(Row.new).toList();
  final List<Row> rows;
}

class SessionDb {
  final tokens = <String, String>{};
  bool expired = false;
  Future<Rows> execute(String sql, [Map<String, dynamic>? p]) async {
    if (sql.startsWith('INSERT INTO member_session')) {
      tokens[p!['hash']] = p['cid'].toString();
    }
    if (sql.startsWith('SELECT s.customer_id')) {
      final id = tokens[p!['hash']];
      return Rows(
        id == null || expired
            ? []
            : [
                {'customer_id': id},
              ],
      );
    }
    if (sql.startsWith('DELETE FROM member_session WHERE token_hash')) {
      tokens.remove(p!['hash']);
    }
    if (sql.startsWith('DELETE FROM member_session WHERE customer_id')) {
      tokens.removeWhere((_, id) => id == p!['id'].toString());
    }
    return Rows([]);
  }
}

void main() {
  test(
    'issued token resolves only to server-side customer ID and is revocable',
    () async {
      final db = SessionDb();
      final service = MemberSessionService(connectionFactory: () async => db);
      final token = await service.issue(db, 42);
      expect(token, matches(RegExp(r'^sm_[A-Za-z0-9_-]{43}$')));
      expect(db.tokens.keys, isNot(contains(token)));
      final identity = await service.verify(token);
      expect(identity.customerId, 42);
      await service.revoke(token);
      await expectLater(
        service.verify(token),
        throwsA(isA<LineIdentityVerificationException>()),
      );
    },
  );
  test('expiry and PIN reset revoke all customer sessions', () async {
    final db = SessionDb();
    final service = MemberSessionService(connectionFactory: () async => db);
    final first = await service.issue(db, 42),
        second = await service.issue(db, 42),
        other = await service.issue(db, 7);
    db.expired = true;
    await expectLater(
      service.verify(first),
      throwsA(isA<LineIdentityVerificationException>()),
    );
    db.expired = false;
    await service.revokeCustomer(db, 42);
    for (final token in [first, second]) {
      await expectLater(
        service.verify(token),
        throwsA(isA<LineIdentityVerificationException>()),
      );
    }
    expect((await service.verify(other)).customerId, 7);
  });
}
