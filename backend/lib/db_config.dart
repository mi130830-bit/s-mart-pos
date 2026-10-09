import 'dart:io';
import 'dart:async';
import 'package:shelf/shelf.dart';
import 'package:mysql_client_plus/mysql_client_plus.dart';
import 'package:dotenv/dotenv.dart';

class DbConfig {
  static final DbConfig _instance = DbConfig._internal();
  factory DbConfig() => _instance;
  DbConfig._internal();

  MySQLConnection? _conn;

  static final _scopeKey = Object();
  static Middleware requestScope({
    Future<MySQLConnection> Function()? connect,
  }) =>
      (inner) => (request) async {
        final scope = _RequestConnection(connect);
        return runZoned(() async {
          try {
            return await inner(request);
          } finally {
            scope.closed = true;
            final pending = scope.pending;
            if (pending != null) {
              try {
                await (await pending).close();
              } catch (_) {}
            }
          }
        }, zoneValues: {_scopeKey: scope});
      };

  /// Background work gets its own connection lifetime, never the HTTP request's.
  static Future<void> backgroundTask(
    Future<void> Function() task, {
    Future<MySQLConnection> Function()? connect,
  }) {
    final scope = _RequestConnection(connect);
    return runZoned(() async {
      try {
        await task();
      } catch (error) {
        stderr.writeln(
          'Background database task failed (${error.runtimeType})',
        );
      } finally {
        scope.closed = true;
        if (scope.pending != null) {
          try {
            await (await scope.pending!).close();
          } catch (_) {}
        }
      }
    }, zoneValues: {_scopeKey: scope});
  }

  Future<MySQLConnection> get connection async {
    final scope = Zone.current[_scopeKey] as _RequestConnection?;
    if (scope != null) {
      if (scope.closed) throw StateError('Database request scope has ended');
      return scope.pending ??= (scope.connect ?? _connect)();
    }
    if (_conn != null && _conn!.connected) return _conn!;
    return _conn = await _connect();
  }

  Future<MySQLConnection> _connect() async {
    // Load env if not loaded (though main should load it)
    var env = DotEnv(includePlatformEnvironment: true)..load();

    final host = env['DB_HOST'] ?? '127.0.0.1';
    final port = int.tryParse(env['DB_PORT'] ?? '3306') ?? 3306;
    final user = env['DB_USER'] ?? 'root';
    final pass = env['DB_PASS'] ?? '';
    final db = env['DB_NAME'] ?? '';

    stdout.writeln('🔌 Connecting to DB: $host:$port ($db)...');

    final conn = await MySQLConnection.createConnection(
      host: host,
      port: port,
      userName: user,
      password: pass,
      databaseName: db.isEmpty ? null : db,
      secure: false,
    );

    await conn.connect();
    stdout.writeln('✅ Connected to MySQL');
    return conn;
  }
}

class _RequestConnection {
  _RequestConnection(this.connect);
  final Future<MySQLConnection> Function()? connect;
  Future<MySQLConnection>? pending;
  bool closed = false;
}
