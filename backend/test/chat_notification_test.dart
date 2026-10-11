import 'dart:convert';
import 'package:test/test.dart';
import 'package:shelf/shelf.dart';
import 'package:backend/controllers/employee_controller.dart';
import 'package:backend/services/chat_push_service.dart';
import 'package:backend/controllers/chat_controller.dart';

class Row {
  Row(this.data);
  final Map<String, String?> data;
  Map<String, String?> assoc() => data;
}

class Rows {
  Rows(List<Map<String, String?>> data) : rows = data.map(Row.new).toList();
  final List<Row> rows;
}

class TokenDb {
  final tokens = <String, String?>{'1': 'old', '2': 'device'};
  final active = {'1', '2'};
  Map<String, String?>? snapshot;
  Future<Rows> execute(String sql, [Map<String, dynamic>? args]) async {
    final uid = args?['uid']?.toString(), token = args?['token']?.toString();
    if (sql == 'START TRANSACTION') snapshot = Map.of(tokens);
    if (sql == 'COMMIT') snapshot = null;
    if (sql == 'ROLLBACK' && snapshot != null) {
      tokens
        ..clear()
        ..addAll(snapshot!);
      snapshot = null;
    }
    if (sql.startsWith('SELECT id')) {
      return Rows(
        active.contains(uid)
            ? [
                {'id': uid},
              ]
            : [],
      );
    }
    if (sql.contains('AND id != :uid')) {
      for (final key in tokens.keys.toList()) {
        if (key != uid && tokens[key] == token) tokens[key] = null;
      }
    } else if (sql.contains('SET fcm_token = :token')) {
      tokens[uid!] = token;
    } else if (sql.contains('SET fcm_token = NULL')) {
      if (token == '' || tokens[uid] == token) tokens[uid!] = null;
    }
    return Rows([]);
  }
}

void main() {
  Future<Response> update(
    TokenDb db,
    Map<String, dynamic> body, {
    String? user = '1',
  }) => EmployeeController(connectionFactory: () async => db).router.call(
    Request(
      'PUT',
      Uri.parse('http://test/fcm-token'),
      body: jsonEncode(body),
      context: {
        if (user != null) 'user': {'id': user},
      },
    ),
  );
  test(
    'same installation moves to current account without duplicate delivery',
    () async {
      final db = TokenDb();
      expect((await update(db, {'fcm_token': 'device'})).statusCode, 200);
      expect(db.tokens, {'1': 'device', '2': null});
    },
  );
  test('logout from old device cannot erase newer registration', () async {
    final db = TokenDb();
    expect(
      (await update(db, {'fcm_token': 'stale', 'remove': true})).statusCode,
      200,
    );
    expect(db.tokens['1'], 'old');
    await update(db, {'fcm_token': 'old', 'remove': true});
    expect(db.tokens['1'], null);
  });
  test('legacy empty-token logout remains compatible', () async {
    final db = TokenDb();
    expect((await update(db, {'fcm_token': ''})).statusCode, 200);
    expect(db.tokens['1'], null);
  });
  test(
    'missing identity, inactive user and malformed token cannot register',
    () async {
      final db = TokenDb();
      expect(
        (await update(db, {'fcm_token': 'new'}, user: null)).statusCode,
        403,
      );
      db.active.remove('1');
      expect((await update(db, {'fcm_token': 'new'})).statusCode, 403);
      expect((await update(db, {})).statusCode, 400);
      expect(db.tokens['1'], 'old');
    },
  );
  test('private room recipients are restricted by role', () {
    expect(ChatPushService.permits('logistics', 'CASHIER'), false);
    expect(ChatPushService.permits('storefront', 'DRIVER'), false);
    expect(ChatPushService.permits('logistics', 'DRIVER'), true);
    expect(ChatPushService.permits('storefront', 'HR'), true);
    expect(ChatPushService.permits('unknown', 'ADMIN'), false);
  });
  test('unauthorized room history rejected before touching DB', () async {
    final r = await ChatController().router.call(
      Request(
        'GET',
        Uri.parse('http://test/messages?channel=logistics'),
        context: {
          'user': {'id': '1', 'role': 'CASHIER'},
        },
      ),
    );
    expect(r.statusCode, 403);
  });
}
