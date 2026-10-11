import 'dart:math';
import '../db_config.dart';
import 'membership_service.dart';
import 'member_session_service.dart';
import 'member_tier_service.dart';
import 'line_identity_service.dart';

class MemberPhoneAuthService {
  MemberPhoneAuthService({Future<dynamic> Function()? connectionFactory})
    : _connectionFactory = connectionFactory ?? (() => DbConfig().connection);
  final Future<dynamic> Function() _connectionFactory;
  static String phoneSql(String column) {
    final digits = "REGEXP_REPLACE(COALESCE($column, ''), '[^0-9]', '')";
    return "CASE WHEN $digits LIKE '66%' THEN CONCAT('0', SUBSTRING($digits, 3)) ELSE $digits END";
  }

  Future<Map<String, String?>> _customer(dynamic conn, String phone) async {
    final rows = await conn.execute(
      '''SELECT id, phone, pin_code FROM customer
      WHERE ${phoneSql('phone')} = :phone AND (isDeleted = 0 OR isDeleted IS NULL)
      ORDER BY id LIMIT 2 FOR UPDATE''',
      {'phone': phone},
    );
    if (rows.rows.length != 1) {
      throw MembershipException(
        rows.rows.isEmpty ? 404 : 409,
        rows.rows.isEmpty ? 'MEMBER_NOT_FOUND' : 'PHONE_CONFLICT',
        rows.rows.isEmpty
            ? 'ไม่พบสมาชิก กรุณาสมัครใหม่หรือติดต่อร้าน'
            : 'เบอร์นี้มีหลายบัญชี กรุณาติดต่อร้านตรวจสอบ',
      );
    }
    return Map<String, String?>.from(rows.rows.first.assoc());
  }

  Future<void> _checkPin(
    dynamic conn,
    String phone,
    String pin,
    Map<String, String?> customer,
  ) async {
    await conn.execute(
      'INSERT IGNORE INTO member_pin_attempt (phone) VALUES (:phone)',
      {'phone': phone},
    );
    final attempts = await conn.execute(
      'SELECT failures, locked_until > NOW() AS locked FROM member_pin_attempt WHERE phone = :phone FOR UPDATE',
      {'phone': phone},
    );
    if (attempts.rows.first.assoc()['locked'] == '1') {
      throw const MembershipException(
        429,
        'ACCOUNT_LOCKED',
        'บัญชีถูกล็อกชั่วคราว กรุณารอ 10 นาที',
      );
    }
    await conn.execute(
      'UPDATE member_pin_attempt SET failures = 0, locked_until = NULL WHERE phone = :phone AND locked_until <= NOW()',
      {'phone': phone},
    );
    final stored = customer['pin_code'] ?? '';
    if (MemberPin.requiresReset(stored, phone)) {
      throw const MembershipException(
        403,
        'PIN_SETUP_REQUIRED',
        'กรุณาเข้า LINE ที่ผูกกับสมาชิก หรือให้พนักงานตั้ง PIN ใหม่',
      );
    }
    if (!MemberPin.verify(pin, stored, phone)) {
      await conn.execute(
        '''UPDATE member_pin_attempt SET failures = failures + 1,
        locked_until = IF(failures >= 5, DATE_ADD(NOW(), INTERVAL 10 MINUTE), NULL)
        WHERE phone = :phone''',
        {'phone': phone},
      );
      await conn.execute('COMMIT'); // Preserve failed-attempt counters.
      throw const MembershipException(
        401,
        'INVALID_PIN',
        'PIN ไม่ถูกต้อง หากผิดครบ 5 ครั้งจะล็อก 10 นาที',
      );
    }
    await conn.execute('DELETE FROM member_pin_attempt WHERE phone = :phone', {
      'phone': phone,
    });
    if (!MemberPin.isHash(stored)) {
      await conn.execute('UPDATE customer SET pin_code = :pin WHERE id = :id', {
        'pin': MemberPin.hash(pin),
        'id': customer['id'],
      });
    }
  }

  Future<Map<String, dynamic>> _result(
    dynamic conn,
    int id, {
    bool linked = false,
  }) async {
    final customer = await MemberTierService().memberProfileByCustomerId(
      id,
      connection: conn,
    );
    final token = await MemberSessionService().issue(conn, id);
    return {
      'status': 'success',
      'exists': true,
      'customer': customer,
      'memberToken': token,
      'linkedLine': linked,
    };
  }

  Future<Map<String, dynamic>> login(
    Map<String, dynamic> data,
    LineIdentity? identity,
  ) async {
    final phone = MembershipSecurity.normalizeThaiPhone(
      '${data['phone'] ?? ''}',
    );
    final conn = await _connectionFactory();
    await conn.execute('START TRANSACTION');
    try {
      final row = await _customer(conn, phone);
      await _checkPin(conn, phone, '${data['pin'] ?? ''}', row);
      final id = int.parse(row['id']!);
      final linked = identity != null && identity.customerId == null;
      if (linked) {
        await MembershipService().linkVerifiedWithinTransaction(
          conn,
          identity: identity,
          customerId: id,
        );
      }
      final result = await _result(conn, id, linked: linked);
      await conn.execute('COMMIT');
      return result;
    } catch (_) {
      await conn.execute('ROLLBACK');
      rethrow;
    }
  }

  Future<Map<String, dynamic>> register(
    Map<String, dynamic> data,
    LineIdentity? identity,
  ) async {
    final phone = MembershipSecurity.normalizeThaiPhone(
      '${data['phone'] ?? ''}',
    );
    final name = MembershipSecurity.validateMemberName('${data['name'] ?? ''}');
    final uuid = MembershipSecurity.validateStrictRequestUuid(
      '${data['requestUuid'] ?? ''}',
    );
    final pin = '${data['pin'] ?? ''}';
    final hashed = MemberPin.hash(pin);
    final conn = await _connectionFactory();
    await conn.execute('START TRANSACTION');
    try {
      await conn.execute(
        'INSERT IGNORE INTO customer_phone_creation_guard(normalized_phone) VALUES (:phone)',
        {'phone': phone},
      );
      await conn.execute(
        'SELECT normalized_phone FROM customer_phone_creation_guard WHERE normalized_phone = :phone FOR UPDATE',
        {'phone': phone},
      );
      final replay = await conn.execute(
        'SELECT customer_id, phone, name FROM member_registration_request WHERE request_uuid = :uuid FOR UPDATE',
        {'uuid': uuid},
      );
      if (replay.rows.isNotEmpty) {
        final row = replay.rows.first.assoc();
        if (row['phone'] != phone || row['name'] != name) {
          throw const MembershipException(
            409,
            'IDEMPOTENCY_CONFLICT',
            'ข้อมูลคำขอไม่ตรงกับครั้งก่อน',
          );
        }
        final customer = await _customer(conn, phone);
        if (customer['id'] != row['customer_id']) {
          throw const MembershipException(
            409,
            'PHONE_CONFLICT',
            'กรุณาติดต่อร้าน',
          );
        }
        await _checkPin(conn, phone, pin, customer);
        final result = await _result(conn, int.parse(row['customer_id']!));
        await conn.execute('COMMIT');
        return result;
      }
      final existing = await conn.execute(
        '''SELECT id FROM customer WHERE ${phoneSql('phone')} = :phone
        AND (isDeleted = 0 OR isDeleted IS NULL) LIMIT 1 FOR UPDATE''',
        {'phone': phone},
      );
      if (existing.rows.isNotEmpty) {
        throw const MembershipException(
          409,
          'PHONE_EXISTS',
          'เบอร์นี้ลงทะเบียนแล้ว กรุณาเข้าสู่ระบบ',
        );
      }
      final random = Random.secure();
      final code =
          'SM-${List.generate(
            16,
            (_) => random.nextInt(16).toRadixString(16),
          ).join().toUpperCase()}';
      final inserted = await conn.execute(
        '''INSERT INTO customer
        (memberCode, firstName, lastName, phone, address, tierId, pin_code, createdAt, updatedAt, isDeleted)
        VALUES (:code, :name, '', :phone, :address, 1, :pin, NOW(), NOW(), 0)''',
        {
          'code': code,
          'name': name,
          'phone': phone,
          'address':
              MembershipSecurity.cleanOptionalText(
                '${data['address'] ?? ''}',
                2000,
              ) ??
              '',
          'pin': hashed,
        },
      );
      final id = inserted.lastInsertID.toInt();
      final linked = identity != null && identity.customerId == null;
      if (linked) {
        await MembershipService().linkVerifiedWithinTransaction(
          conn,
          identity: identity,
          customerId: id,
        );
      }
      await conn.execute(
        'INSERT INTO member_registration_request(request_uuid, customer_id, phone, name) VALUES (:uuid, :id, :phone, :name)',
        {'uuid': uuid, 'id': id, 'phone': phone, 'name': name},
      );
      final result = await _result(conn, id, linked: linked);
      await conn.execute('COMMIT');
      return result;
    } catch (_) {
      await conn.execute('ROLLBACK');
      rethrow;
    }
  }

  Future<Map<String, dynamic>> changePin(
    Map<String, dynamic> data,
    LineIdentity? identity,
  ) async {
    final phone = MembershipSecurity.normalizeThaiPhone(
      '${data['phone'] ?? ''}',
    );
    final hashed = MemberPin.hash('${data['newPin'] ?? ''}');
    final conn = await _connectionFactory();
    await conn.execute('START TRANSACTION');
    try {
      final row = await _customer(conn, phone);
      final id = int.parse(row['id']!);
      final lineOwner = identity != null && identity.customerId == null
          ? await MemberTierService().resolveCustomerId(conn, identity.subject)
          : null;
      if (lineOwner != id) {
        await _checkPin(conn, phone, '${data['currentPin'] ?? ''}', row);
      }
      await conn.execute(
        'UPDATE customer SET pin_code = :pin, updatedAt = NOW() WHERE id = :id',
        {'pin': hashed, 'id': id},
      );
      await MemberSessionService().revokeCustomer(conn, id);
      final result = await _result(conn, id);
      await conn.execute('COMMIT');
      return {...result, 'message': 'เปลี่ยน PIN เรียบร้อยแล้ว'};
    } catch (_) {
      await conn.execute('ROLLBACK');
      rethrow;
    }
  }
}
