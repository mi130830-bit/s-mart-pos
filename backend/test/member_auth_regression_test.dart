import 'dart:async';
import 'package:backend/db_config.dart';
import 'package:backend/services/member_session_service.dart';
import 'package:backend/services/membership_service.dart';
import 'package:mysql_client_plus/mysql_client_plus.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

class FakeConnection implements MySQLConnection {
  bool wasClosed = false;
  @override
  Future<void> close() async {
    wasClosed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('blank and phone-derived legacy PINs cannot authenticate', () {
    expect(MemberPin.verify('5678', '', '0812345678'), isFalse);
    expect(MemberPin.verify('5678', '5678', '0812345678'), isFalse);
    expect(MemberPin.requiresReset('5678', '081-234-5678'), isTrue);
  });
  test('salted PIN hashes verify only the correct PIN', () {
    final first = MemberPin.hash('739216'), second = MemberPin.hash('739216');
    expect(first, isNot('739216'));
    expect(first, isNot(second));
    expect(MemberPin.verify('739216', first, '0812345678'), isTrue);
    expect(MemberPin.verify('739217', first, '0812345678'), isFalse);
    expect(MemberPin.verify('1234', r'$2invalid', '0812345678'), isFalse);
  });
  test('non-default legacy PINs remain verifiable for upgrade', () {
    expect(MemberPin.verify('739216', '739216', '0812345678'), isTrue);
    expect(MemberPin.verify('739217', '739216', '0812345678'), isFalse);
    expect(() => MemberPin.hash('123'), throwsA(isA<MembershipException>()));
    expect(() => MemberPin.hash('1234x'), throwsA(isA<MembershipException>()));
  });
  test('phone variants use the same account and rate-limit key', () {
    expect(
      [
        '0812345678',
        '081-234-5678',
        '+66 81 234 5678',
        '66812345678',
      ].map(MembershipSecurity.normalizeThaiPhone).toSet(),
      {'0812345678'},
    );
    expect(
      () => MembershipSecurity.normalizeThaiPhone('81234567'),
      throwsA(isA<MembershipException>()),
    );
  });
  test('session digests never store the bearer token', () {
    expect(MemberSessionService.digest('sm_test'), hasLength(64));
    expect(
      MemberSessionService.digest('sm_test'),
      isNot(MemberSessionService.digest('sm_other')),
    );
  });
  test(
    'parallel HTTP requests keep distinct connections and close both',
    () async {
      final connections = <FakeConnection>[];
      final firstEntered = Completer<void>(), secondEntered = Completer<void>();
      final handler =
          DbConfig.requestScope(
            connect: () async {
              final connection = FakeConnection();
              connections.add(connection);
              return connection;
            },
          )((request) async {
            final first = await DbConfig().connection;
            if (request.url.path == 'first') {
              firstEntered.complete();
              await secondEntered.future;
            } else {
              await firstEntered.future;
              secondEntered.complete();
            }
            expect(await DbConfig().connection, same(first));
            return Response.ok('ok');
          });
      await Future.wait([
        Future.sync(
          () => handler(Request('GET', Uri.parse('http://local/first'))),
        ),
        Future.sync(
          () => handler(Request('GET', Uri.parse('http://local/second'))),
        ),
      ]);
      expect(connections, hasLength(2));
      expect(connections.first, isNot(same(connections.last)));
      expect(connections.every((c) => c.wasClosed), isTrue);
    },
  );
  test(
    'errors close the connection and static handlers never connect',
    () async {
      var calls = 0;
      final connection = FakeConnection();
      final middleware = DbConfig.requestScope(
        connect: () async {
          calls++;
          return connection;
        },
      );
      await middleware((_) => Response.ok('static'))(
        Request('GET', Uri.parse('http://local/')),
      );
      expect(calls, 0);
      await expectLater(
        middleware((_) async {
          await DbConfig().connection;
          throw StateError('fail');
        })(Request('GET', Uri.parse('http://local/'))),
        throwsStateError,
      );
      expect(connection.wasClosed, isTrue);
    },
  );
}
