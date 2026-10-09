import 'dart:async';
import 'package:backend/db_config.dart';
import 'package:mysql_client_plus/mysql_client_plus.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

class FakeConnection implements MySQLConnection {
  bool closed = false;
  @override
  Future<void> close() async {
    closed = true;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test(
    'push task retains its own connection after chat response closes',
    () async {
      final requestConn = FakeConnection(), pushConn = FakeConnection();
      final release = Completer<void>();
      late Future<void> pending;
      final handler = DbConfig.requestScope(connect: () async => requestConn)((
        request,
      ) async {
        expect(await DbConfig().connection, same(requestConn));
        pending = DbConfig.backgroundTask(() async {
          expect(await DbConfig().connection, same(pushConn));
          await release.future;
          expect(pushConn.closed, false);
          expect(await DbConfig().connection, same(pushConn));
        }, connect: () async => pushConn);
        return Response.ok('saved');
      });
      await handler(Request('POST', Uri.parse('http://test/chat')));
      expect(requestConn.closed, true);
      expect(pushConn.closed, false);
      release.complete();
      await pending;
      expect(pushConn.closed, true);
    },
  );
  test(
    'failed push releases its connection without changing saved chat result',
    () async {
      final conn = FakeConnection();
      await DbConfig.backgroundTask(() async {
        await DbConfig().connection;
        throw StateError('simulated failure');
      }, connect: () async => conn);
      expect(conn.closed, true);
    },
  );
}
