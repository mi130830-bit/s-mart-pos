import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:mysql_client_plus/exception.dart';

import '../db_config.dart';
import 'line_identity_service.dart';
import 'member_session_service.dart';


part 'membership_security.dart';
part 'membership_pairing_ops.dart';
part 'membership_admin_ops.dart';

class MembershipService {
  Future<void> linkVerifiedWithinTransaction(
    dynamic conn, {
    required LineIdentity identity,
    required int customerId,
  }) async {
    if (identity.customerId != null) {
      throw const MembershipException(403, 'LINE_REQUIRED', 'กรุณายืนยัน LINE');
    }
    final legacy = await conn.execute(
      'SELECT line_user_id FROM customer WHERE id = :id FOR UPDATE',
      {'id': customerId},
    );
    final oldLine = legacy.rows.isEmpty
        ? ''
        : (legacy.rows.first.assoc()['line_user_id'] ?? '').trim();
    if (oldLine.isNotEmpty && oldLine != identity.subject) {
      throw const MembershipException(
        409,
        'CUSTOMER_ALREADY_LINKED',
        'สมาชิกนี้มี LINE อื่นผูกอยู่ กรุณาติดต่อร้าน',
      );
    }
    final owner = await _owner(conn, identity.subject);
    if (owner != null && owner != customerId) {
      throw const MembershipException(
        409,
        'LINE_CONFLICT',
        'LINE นี้ผูกกับสมาชิกอื่นแล้ว กรุณาติดต่อร้าน',
      );
    }
    if (owner == null) {
      await _activateOwner(
        conn,
        identity: identity,
        customerId: customerId,
        method: 'PIN_VERIFIED',
        actorType: 'CUSTOMER',
        actorId: identity.subject,
        requestUuid: MembershipSecurity.newRequestUuid(),
      );
    }
    await conn.execute(
      'UPDATE customer SET line_user_id = :subject WHERE id = :id',
      {'subject': identity.subject, 'id': customerId},
    );
  }


  Future<int?> _owner(dynamic conn, String subject) async {
    final result = await conn.execute(
      "SELECT customer_id FROM customer_identity_owner WHERE provider = 'LINE' AND subject = :subject LIMIT 1 FOR UPDATE",
      {'subject': subject},
    );
    if (result.rows.isEmpty) return null;
    return int.parse(result.rows.first.assoc()['customer_id'].toString());
  }

  Future<void> _lockPhoneCreation(dynamic conn, String normalizedPhone) async {
    // This durable row is the lock target. It serializes all application-level
    // creates for the same phone without changing legacy customer.phone rules.
    await conn.execute(
      '''INSERT IGNORE INTO customer_phone_creation_guard
         (normalized_phone) VALUES (:phone)''',
      {'phone': normalizedPhone},
    );
    await conn.execute(
      '''SELECT normalized_phone FROM customer_phone_creation_guard
         WHERE normalized_phone = :phone LIMIT 1 FOR UPDATE''',
      {'phone': normalizedPhone},
    );
  }

  Future<List<Map<String, dynamic>>> _phoneMatches(
    dynamic conn,
    String normalizedPhone,
  ) async {
    final rows = await conn.execute(
      '''SELECT c.id, c.memberCode, c.firstName, c.lastName, c.phone,
                COALESCE(c.currentDebt, 0) AS current_debt,
                EXISTS(
                  SELECT 1 FROM customer_identity_owner o
                  WHERE o.provider = 'LINE' AND o.customer_id = c.id
                ) AS is_linked,
                COALESCE((
                  SELECT SUM(pl.points_earned - pl.points_used)
                  FROM point_ledger pl
                  WHERE pl.customer_id = c.id
                    AND (pl.expires_at IS NULL OR pl.expires_at > NOW())
                ), 0) AS ledger_points
         FROM customer c
         WHERE (
           REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(c.phone, '-', ''), ' ', ''), '(', ''), ')', ''), '.', '') = :phone
           OR CONCAT('0', SUBSTRING(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(c.phone, '-', ''), ' ', ''), '(', ''), ')', ''), '.', ''), 4)) = :phone
           OR CONCAT('0', SUBSTRING(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(c.phone, '-', ''), ' ', ''), '(', ''), ')', ''), '.', ''), 3)) = :phone
         ) AND (c.isDeleted = 0 OR c.isDeleted IS NULL)
         ORDER BY c.id ASC LIMIT 20 FOR UPDATE''',
      {'phone': normalizedPhone},
    );
    return rows.rows.map((row) => _staffCustomer(row.assoc())).toList();
  }

  Map<String, dynamic> _staffCustomer(Map<String, String?> row) {
    final name = [
      row['firstName'],
      row['lastName'],
    ].whereType<String>().where((part) => part.trim().isNotEmpty).join(' ');
    final normalizedPhone = _normalizeStoredPhone(row['phone']);
    final debt = double.tryParse(row['current_debt'] ?? '0') ?? 0;
    final hasPurchased = row['has_purchased'] == '1';
    final priceOverride =
        int.tryParse(row['price_access_override'] ?? '0') == 1;
    final pinCode = (row['pin_code'] ?? '').toString().trim();
    final isPinConfigured = !MemberPin.requiresReset(pinCode, normalizedPhone);

    // คำนวณสิทธิ์ดูราคาตามกฎ 3 วัน
    bool canViewPrice = true;
    if (!hasPurchased && !priceOverride) {
      final rawCreated = row['createdAt'];
      if (rawCreated != null && rawCreated.isNotEmpty) {
        final created = DateTime.tryParse(rawCreated);
        if (created != null &&
            DateTime.now().difference(created).inHours >= 72) {
          canViewPrice = false;
        }
      }
    }

    return {
      'id': int.parse(row['id']!),
      'memberCode': row['memberCode'] ?? '',
      'name': name,
      'normalizedPhone': normalizedPhone,
      'phoneMasked': MembershipSecurity.maskPhone(normalizedPhone),
      'linkedStatus': row['is_linked'] == '1' ? 'LINKED' : 'UNLINKED',
      'currentPoints': int.tryParse(row['ledger_points'] ?? '0') ?? 0,
      'hasDebt': debt > 0,
      'hasPurchased': hasPurchased,
      'priceAccessOverride': priceOverride,
      'canViewPrice': canViewPrice,
      'isPinConfigured': isPinConfigured,
      'currentPin':
          null, // PINs and password hashes are never returned to staff lists.
    };
  }

  Future<void> _activateOwner(
    dynamic conn, {
    required LineIdentity identity,
    required int customerId,
    required String method,
    required String actorType,
    required String actorId,
    required String requestUuid,
  }) async {
    final legacyOwners = await conn.execute(
      '''SELECT id FROM customer
         WHERE TRIM(line_user_id) = :subject
           AND (isDeleted = 0 OR isDeleted IS NULL)
         LIMIT 2 FOR UPDATE''',
      {'subject': identity.subject},
    );
    if (legacyOwners.rows.any(
      (row) => row.assoc()['id']?.toString() != customerId.toString(),
    )) {
      throw const MembershipException(
        409,
        'LINE_CONFLICT',
        'LINE identity needs admin resolution',
      );
    }
    final targetOwner = await conn.execute(
      "SELECT subject FROM customer_identity_owner WHERE provider = 'LINE' AND customer_id = :customer LIMIT 1 FOR UPDATE",
      {'customer': customerId},
    );
    if (targetOwner.rows.isNotEmpty &&
        targetOwner.rows.first.assoc()['subject'] != identity.subject) {
      throw const MembershipException(
        409,
        'CUSTOMER_ALREADY_LINKED',
        'Customer already has another LINE',
      );
    }
    await conn.execute(
      "INSERT INTO customer_identity_owner (provider, subject, customer_id) VALUES ('LINE', :subject, :customer)",
      {'subject': identity.subject, 'customer': customerId},
    );
    await conn.execute(
      '''INSERT INTO customer_identity_link
         (provider, subject, customer_id, status, method, actor_type, actor_id,
          request_uuid)
         VALUES ('LINE', :subject, :customer, 'ACTIVE', :method, :actorType,
                 :actorId, :uuid)''',
      {
        'subject': identity.subject,
        'customer': customerId,
        'method': method,
        'actorType': actorType,
        'actorId': actorId,
        'uuid': requestUuid,
      },
    );
  }

  MembershipResult _requestReplay(Map<String, dynamic> row, String requestId) {
    final status = row['status'] ?? 'PENDING';
    return MembershipResult(status == 'PENDING' ? 202 : 200, {
      'success': true,
      'outcome': status,
      'requestUuid': requestId,
      if (row['candidate_customer_id'] != null && status != 'PENDING')
        'customerId': row['candidate_customer_id'],
      'idempotentReplay': true,
    });
  }

  Map<String, dynamic> _dates(Map<String, dynamic> data) {
    data.forEach((key, value) {
      if (value is DateTime) data[key] = value.toIso8601String();
    });
    return data;
  }

  String _normalizeStoredPhone(String? phone) {
    if (phone == null) return '';
    try {
      return MembershipSecurity.normalizeThaiPhone(phone);
    } on MembershipException {
      return '';
    }
  }

  String _memberCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random.secure();
    return 'SM-${List.generate(10, (_) => chars[random.nextInt(chars.length)]).join()}';
  }
}
