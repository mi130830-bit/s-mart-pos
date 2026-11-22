import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:dbcrypt/dbcrypt.dart';
import '../db_config.dart';
import 'line_identity_service.dart';
import 'membership_service.dart';

class MemberPin {
  static bool isHash(String value) => value.startsWith(r'$2');
  static String hash(String pin) {
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      throw const MembershipException(
        400,
        'INVALID_PIN',
        'PIN ต้องเป็นตัวเลข 4-6 หลัก',
      );
    }
    return DBCrypt().hashpw(pin, DBCrypt().gensalt());
  }

  static bool requiresReset(String stored, String phone) {
    if (stored.isEmpty) return true;
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    return !isHash(stored) &&
        digits.length >= 4 &&
        stored == digits.substring(digits.length - 4);
  }

  static bool verify(String pin, String stored, String phone) {
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin) || requiresReset(stored, phone)) {
      return false;
    }
    if (isHash(stored)) {
      try {
        return DBCrypt().checkpw(pin, stored);
      } catch (_) {
        return false;
      }
    }
    return pin ==
        stored; // Upgrade a non-default legacy PIN after successful verification.
  }
}

class MemberSessionService {
  MemberSessionService({Future<dynamic> Function()? connectionFactory})
    : _connectionFactory = connectionFactory ?? (() => DbConfig().connection);
  final Future<dynamic> Function() _connectionFactory;
  static String digest(String token) =>
      sha256.convert(utf8.encode(token)).toString();
  Future<String> issue(dynamic conn, int customerId) async {
    final random = Random.secure();
    final token =
        'sm_${base64UrlEncode(
          List.generate(32, (_) => random.nextInt(256)),
        ).replaceAll('=', '')}';
    await conn.execute(
      '''INSERT INTO member_session (token_hash, customer_id, expires_at)
      VALUES (:hash, :cid, DATE_ADD(NOW(), INTERVAL 30 DAY))''',
      {'hash': digest(token), 'cid': customerId},
    );
    return token;
  }

  Future<LineIdentity> verify(String token) async {
    if (!RegExp(r'^sm_[A-Za-z0-9_-]{43}$').hasMatch(token)) {
      throw const LineIdentityVerificationException('Invalid member session');
    }
    final conn = await _connectionFactory();
    final result = await conn.execute(
      '''SELECT s.customer_id FROM member_session s
      JOIN customer c ON c.id = s.customer_id
      WHERE s.token_hash = :hash AND s.expires_at > NOW()
      AND (c.isDeleted = 0 OR c.isDeleted IS NULL) LIMIT 1''',
      {'hash': digest(token)},
    );
    if (result.rows.isEmpty) {
      throw const LineIdentityVerificationException('Expired member session');
    }
    try {
      await conn.execute(
        '''UPDATE member_session SET expires_at = DATE_ADD(NOW(), INTERVAL 30 DAY)
        WHERE token_hash = :hash''',
        {'hash': digest(token)},
      );
    } catch (_) {}
    final id = int.parse(result.rows.first.assoc()['customer_id']!);
    return LineIdentity(subject: 'member:$id', customerId: id);
  }

  Future<void> revoke(String token) async {
    final conn = await _connectionFactory();
    await conn.execute('DELETE FROM member_session WHERE token_hash = :hash', {
      'hash': digest(token),
    });
  }

  Future<void> revokeCustomer(dynamic conn, int id) => conn
      .execute('DELETE FROM member_session WHERE customer_id = :id', {'id': id})
      .then<void>((_) {});
}
