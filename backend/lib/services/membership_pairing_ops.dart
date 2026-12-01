part of 'membership_service.dart';

extension MembershipPairingOps on MembershipService {
  Future<MembershipResult> selfSignup({
    required LineIdentity identity,
    required String phone,
    required String name,
    required String requestUuid,
    String address = '',
    String shippingAddress = '',
    String? nationalId,
    String? phoneOwnerName,
    String? legalFullName,
    bool? pdpaAccepted,
    String? pdpaVersion,
  }) async {
    final normalizedPhone = MembershipSecurity.normalizeThaiPhone(phone);
    final requestId = MembershipSecurity.validateRequestUuid(requestUuid);
    final cleanAddress = MembershipSecurity.cleanOptionalText(address, 2000);
    final cleanShippingAddress =
        MembershipSecurity.cleanOptionalText(shippingAddress, 2000) ??
        cleanAddress;
    final cleanNationalId = MembershipSecurity.validateOptionalThaiNationalId(
      nationalId,
    );
    final cleanPhoneOwner = MembershipSecurity.cleanOptionalText(
      phoneOwnerName ?? '',
      255,
    );
    final cleanLegalName = MembershipSecurity.cleanOptionalText(
      legalFullName ?? '',
      255,
    );
    final pdpa = MembershipSecurity.parsePdpaConsent(pdpaAccepted, pdpaVersion);
    final conn = await DbConfig().connection;
    await conn.execute('START TRANSACTION');
    try {
      final prior = await conn.execute(
        'SELECT status, line_subject, normalized_phone, candidate_customer_id FROM customer_line_link_request WHERE request_uuid = :uuid LIMIT 1 FOR UPDATE',
        {'uuid': requestId},
      );
      if (prior.rows.isNotEmpty) {
        final row = prior.rows.first.assoc();
        if (row['line_subject'] != identity.subject ||
            row['normalized_phone'] != normalizedPhone) {
          throw const MembershipException(
            409,
            'IDEMPOTENCY_CONFLICT',
            'Request id was reused',
          );
        }
        await conn.execute('COMMIT');
        return _requestReplay(row, requestId);
      }

      final owner = await _owner(conn, identity.subject);
      if (owner != null) {
        final ownedCustomer = await conn.execute(
          'SELECT phone FROM customer WHERE id = :id LIMIT 1 FOR UPDATE',
          {'id': owner},
        );
        final ownedPhone = ownedCustomer.rows.isEmpty
            ? ''
            : _normalizeStoredPhone(ownedCustomer.rows.first.assoc()['phone']);
        if (ownedPhone != normalizedPhone) {
          throw const MembershipException(
            409,
            'LINE_CONFLICT',
            'LINE identity is already linked to another member',
          );
        }
        await conn.execute('COMMIT');
        return MembershipResult(200, {
          'success': true,
          'outcome': 'LINKED',
          'customerId': owner,
          'requestUuid': requestId,
          'existing': true,
        });
      }

      final legacy = await conn.execute(
        'SELECT id, phone FROM customer WHERE TRIM(line_user_id) = :subject AND (isDeleted = 0 OR isDeleted IS NULL) LIMIT 2 FOR UPDATE',
        {'subject': identity.subject},
      );
      if (legacy.rows.length > 1) {
        throw const MembershipException(
          409,
          'LINE_CONFLICT',
          'LINE identity needs admin resolution',
        );
      }
      if (legacy.rows.length == 1) {
        if (_normalizeStoredPhone(legacy.rows.first.assoc()['phone']) !=
            normalizedPhone) {
          throw const MembershipException(
            409,
            'LINE_CONFLICT',
            'LINE identity is already linked to another member',
          );
        }
        final customerId = int.parse(
          legacy.rows.first.assoc()['id'].toString(),
        );
        await _activateOwner(
          conn,
          identity: identity,
          customerId: customerId,
          method: 'SELF_SIGNUP',
          actorType: 'CUSTOMER',
          actorId: identity.subject,
          requestUuid: requestId,
        );
        await conn.execute('COMMIT');
        return MembershipResult(200, {
          'success': true,
          'outcome': 'LINKED',
          'customerId': customerId,
          'requestUuid': requestId,
          'existing': true,
        });
      }

      await _lockPhoneCreation(conn, normalizedPhone);
      // Recheck the idempotency record after waiting on the phone guard. A
      // concurrent self-signup may have completed while this request waited.
      final committedPrior = await conn.execute(
        '''SELECT status, line_subject, normalized_phone,
                  candidate_customer_id
           FROM customer_line_link_request
           WHERE request_uuid = :uuid LIMIT 1 FOR UPDATE''',
        {'uuid': requestId},
      );
      if (committedPrior.rows.isNotEmpty) {
        final row = committedPrior.rows.first.assoc();
        if (row['line_subject'] != identity.subject ||
            row['normalized_phone'] != normalizedPhone) {
          throw const MembershipException(
            409,
            'IDEMPOTENCY_CONFLICT',
            'Request id was reused',
          );
        }
        await conn.execute('COMMIT');
        return _requestReplay(row, requestId);
      }
      final phoneMatches = await conn.execute(
        '''SELECT id FROM customer
           WHERE (
             REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(phone, '-', ''), ' ', ''), '(', ''), ')', ''), '.', '') = :phone
             OR CONCAT('0', SUBSTRING(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(phone, '-', ''), ' ', ''), '(', ''), ')', ''), '.', ''), 4)) = :phone
             OR CONCAT('0', SUBSTRING(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(phone, '-', ''), ' ', ''), '(', ''), ')', ''), '.', ''), 3)) = :phone
           ) AND (isDeleted = 0 OR isDeleted IS NULL)
           LIMIT 2 FOR UPDATE''',
        {'phone': normalizedPhone},
      );
      if (phoneMatches.rows.isNotEmpty) {
        final candidate = phoneMatches.rows.length == 1
            ? int.parse(phoneMatches.rows.first.assoc()['id'].toString())
            : null;
        if (candidate != null) {
          final candidateOwner = await conn.execute(
            '''SELECT subject FROM customer_identity_owner
               WHERE provider = 'LINE' AND customer_id = :customer
               LIMIT 1 FOR UPDATE''',
            {'customer': candidate},
          );
          final candidateLegacy = await conn.execute(
            '''SELECT line_user_id FROM customer
               WHERE id = :customer LIMIT 1 FOR UPDATE''',
            {'customer': candidate},
          );
          final legacySubject = candidateLegacy.rows.isEmpty
              ? ''
              : (candidateLegacy.rows.first.assoc()['line_user_id']?.trim() ??
                    '');
          if (candidateOwner.rows.isEmpty && legacySubject.isEmpty) {
            await _activateOwner(
              conn,
              identity: identity,
              customerId: candidate,
              method: 'SELF_SIGNUP_PHONE_MATCH',
              actorType: 'CUSTOMER',
              actorId: identity.subject,
              requestUuid: requestId,
            );
            if (cleanNationalId != null) {
              final dupNid = await conn.execute(
                'SELECT id FROM customer WHERE nationalId = :nid AND id != :customer LIMIT 1 FOR UPDATE',
                {'nid': cleanNationalId, 'customer': candidate},
              );
              if (dupNid.rows.isNotEmpty) {
                throw const MembershipException(
                  409,
                  'NATIONAL_ID_EXISTS',
                  'เลขบัตรประชาชนนี้ผูกกับสมาชิกอื่นแล้ว กรุณาติดต่อร้าน',
                );
              }
            }
            await conn.execute(
              '''UPDATE customer
                 SET line_user_id = :subject,
                     line_display_name = :lineName,
                     line_picture_url = :picture,
                     address = COALESCE(:address, address),
                     shippingAddress = COALESCE(:shippingAddress, shippingAddress),
                     phone_owner_name = COALESCE(:phoneOwnerName, phone_owner_name),
                     legal_full_name = COALESCE(:legalFullName, legal_full_name),
                     nationalId = COALESCE(NULLIF(nationalId, ''), :nationalId),
                     pdpa_accepted_at = IF(:pdpaAccepted = 1, NOW(), pdpa_accepted_at),
                     pdpa_version = IF(:pdpaAccepted = 1, :pdpaVersion, pdpa_version)
                 WHERE id = :customer''',
              {
                'subject': identity.subject,
                'lineName': identity.displayName,
                'picture': identity.pictureUrl,
                'address': cleanAddress,
                'shippingAddress': cleanShippingAddress,
                'phoneOwnerName': cleanPhoneOwner,
                'legalFullName': cleanLegalName,
                'nationalId': cleanNationalId,
                'pdpaAccepted': pdpa.accepted ? 1 : 0,
                'pdpaVersion': pdpa.version,
                'customer': candidate,
              },
            );
            await conn.execute(
              '''INSERT INTO customer_line_link_request
                 (request_uuid, normalized_phone, candidate_customer_id,
                  line_subject, line_display_name, line_picture_url,
                  request_type, status, decided_at, consumed_at)
                 VALUES (:uuid, :phone, :customer, :subject, :name, :picture,
                         'SELF_SIGNUP_PHONE_MATCH', 'CONSUMED', NOW(), NOW())''',
              {
                'uuid': requestId,
                'phone': normalizedPhone,
                'customer': candidate,
                'subject': identity.subject,
                'name': identity.displayName,
                'picture': identity.pictureUrl,
              },
            );
            await conn.execute('COMMIT');
            return MembershipResult(200, {
              'success': true,
              'outcome': 'LINKED',
              'customerId': candidate,
              'requestUuid': requestId,
              'existing': true,
            });
          }
        }
        await conn.execute(
          '''INSERT INTO customer_line_link_request
             (request_uuid, normalized_phone, candidate_customer_id, line_subject,
              line_display_name, line_picture_url, request_type, status, expires_at)
             VALUES (:uuid, :phone, :candidate, :subject, :name, :picture,
                     'RECOVERY', 'PENDING', DATE_ADD(NOW(), INTERVAL 7 DAY))''',
          {
            'uuid': requestId,
            'phone': normalizedPhone,
            'candidate': candidate,
            'subject': identity.subject,
            'name': identity.displayName,
            'picture': identity.pictureUrl,
          },
        );
        await conn.execute('COMMIT');
        return MembershipResult(202, {
          'success': true,
          'outcome': 'PENDING',
          'requestUuid': requestId,
          'message': 'คำขอถูกส่งให้พนักงานตรวจสอบแล้ว',
        });
      }

      if (cleanNationalId != null) {
        final dupNid = await conn.execute(
          'SELECT id FROM customer WHERE nationalId = :nid LIMIT 1 FOR UPDATE',
          {'nid': cleanNationalId},
        );
        if (dupNid.rows.isNotEmpty) {
          throw const MembershipException(
            409,
            'NATIONAL_ID_EXISTS',
            'เลขบัตรประชาชนนี้ลงทะเบียนในระบบแล้ว กรุณาติดต่อร้าน',
          );
        }
      }

      final memberCode = _memberCode();
      final effectiveDisplayName =
          cleanLegalName ??
          (name.trim().isNotEmpty
              ? name.trim()
              : (cleanPhoneOwner ?? 'ลูกค้าใหม่'));
      final insert = await conn.execute(
        '''INSERT INTO customer
           (memberCode, firstName, phone, phone_owner_name, legal_full_name,
            nationalId, line_user_id, line_display_name, line_picture_url,
            address, shippingAddress, pdpa_accepted_at, pdpa_version,
            currentPoints, isDeleted)
           VALUES (:code, :name, :phone, :phoneOwnerName, :legalFullName,
                   :nationalId, :subject, :lineName, :picture,
                   :address, :shippingAddress,
                   IF(:pdpaAccepted = 1, NOW(), NULL), :pdpaVersion,
                   0, 0)''',
        {
          'code': memberCode,
          'name': effectiveDisplayName,
          'phone': normalizedPhone,
          'phoneOwnerName': cleanPhoneOwner,
          'legalFullName': cleanLegalName,
          'nationalId': cleanNationalId,
          'subject': identity.subject,
          'lineName': identity.displayName,
          'picture': identity.pictureUrl,
          'address': cleanAddress,
          'shippingAddress': cleanShippingAddress,
          'pdpaAccepted': pdpa.accepted ? 1 : 0,
          'pdpaVersion': pdpa.version,
        },
      );
      final customerId = insert.lastInsertID.toInt();
      await _activateOwner(
        conn,
        identity: identity,
        customerId: customerId,
        method: 'SELF_SIGNUP',
        actorType: 'CUSTOMER',
        actorId: identity.subject,
        requestUuid: requestId,
      );
      await conn.execute(
        '''INSERT INTO customer_line_link_request
           (request_uuid, normalized_phone, candidate_customer_id, line_subject,
            line_display_name, line_picture_url, request_type, status,
            decided_at, consumed_at)
           VALUES (:uuid, :phone, :customer, :subject, :name, :picture,
                   'SELF_SIGNUP', 'CONSUMED', NOW(), NOW())''',
        {
          'uuid': requestId,
          'phone': normalizedPhone,
          'customer': customerId,
          'subject': identity.subject,
          'name': identity.displayName,
          'picture': identity.pictureUrl,
        },
      );
      await conn.execute('COMMIT');
      return MembershipResult(200, {
        'success': true,
        'outcome': 'CREATED',
        'customerId': customerId,
        'requestUuid': requestId,
        'existing': false,
      });
    } on MySQLServerException catch (e) {
      await conn.execute('ROLLBACK');
      if (e.errorCode == 1062 && e.message.contains('nationalId')) {
        throw const MembershipException(
          409,
          'NATIONAL_ID_EXISTS',
          'เลขบัตรประชาชนนี้ลงทะเบียนในระบบแล้ว กรุณาติดต่อร้าน',
        );
      }
      rethrow;
    } catch (_) {
      await conn.execute('ROLLBACK');
      rethrow;
    }
  }

  Future<MembershipResult> createPairing({
    required int customerId,
    required String requestUuid,
    required MembershipActor actor,
  }) async {
    final requestId = MembershipSecurity.validateRequestUuid(requestUuid);
    final secret = MembershipSecurity.createPairingSecret();
    final conn = await DbConfig().connection;
    await conn.execute('START TRANSACTION');
    try {
      final replay = await conn.execute(
        'SELECT status, candidate_customer_id, expires_at FROM customer_line_link_request WHERE request_uuid = :uuid LIMIT 1 FOR UPDATE',
        {'uuid': requestId},
      );
      if (replay.rows.isNotEmpty) {
        final row = replay.rows.first.assoc();
        if (row['candidate_customer_id']?.toString() != customerId.toString()) {
          throw const MembershipException(
            409,
            'IDEMPOTENCY_CONFLICT',
            'Request id was reused',
          );
        }
        await conn.execute('COMMIT');
        return MembershipResult(200, {
          'success': true,
          'outcome': row['status'],
          'requestUuid': requestId,
          'tokenAvailable': false,
        });
      }
      final customer = await conn.execute(
        'SELECT id, line_user_id FROM customer WHERE id = :id AND (isDeleted = 0 OR isDeleted IS NULL) LIMIT 1 FOR UPDATE',
        {'id': customerId},
      );
      if (customer.rows.isEmpty) {
        throw const MembershipException(
          404,
          'CUSTOMER_NOT_FOUND',
          'Customer not found',
        );
      }
      if ((customer.rows.first.assoc()['line_user_id']?.trim() ?? '')
          .isNotEmpty) {
        throw const MembershipException(
          409,
          'CUSTOMER_ALREADY_LINKED',
          'Customer already has LINE',
        );
      }
      final existing = await conn.execute(
        "SELECT subject FROM customer_identity_owner WHERE provider = 'LINE' AND customer_id = :id LIMIT 1 FOR UPDATE",
        {'id': customerId},
      );
      if (existing.rows.isNotEmpty) {
        throw const MembershipException(
          409,
          'CUSTOMER_ALREADY_LINKED',
          'Customer already has LINE',
        );
      }
      await conn.execute(
        '''INSERT INTO customer_line_link_request
           (request_uuid, candidate_customer_id, line_subject, request_type,
            token_hash, status, expires_at, staff_actor_id, staff_actor_role)
           VALUES (:uuid, :customer, '', 'PAIRING', :hash, 'PENDING',
                   DATE_ADD(NOW(), INTERVAL 5 MINUTE), :actor, :role)''',
        {
          'uuid': requestId,
          'customer': customerId,
          'hash': secret.hash,
          'actor': actor.id,
          'role': actor.role,
        },
      );
      await conn.execute('COMMIT');
      return MembershipResult(201, {
        'success': true,
        'outcome': 'PENDING',
        'requestUuid': requestId,
        'pairingToken': secret.token,
        'expiresInSeconds': 300,
      });
    } on MySQLServerException catch (e) {
      await conn.execute('ROLLBACK');
      if (e.errorCode == 1062 && e.message.contains('nationalId')) {
        throw const MembershipException(
          409,
          'NATIONAL_ID_EXISTS',
          'เลขบัตรประชาชนนี้ลงทะเบียนในระบบแล้ว กรุณาติดต่อร้าน',
        );
      }
      rethrow;
    } catch (_) {
      await conn.execute('ROLLBACK');
      rethrow;
    }
  }

  Future<MembershipResult> consumePairing({
    required LineIdentity identity,
    required String token,
  }) async {
    if (token.trim().isEmpty || token.length > 256) {
      throw const MembershipException(
        400,
        'INVALID_PAIRING',
        'Invalid pairing token',
      );
    }
    final hash = MembershipSecurity.hashToken(token.trim());
    final conn = await DbConfig().connection;
    await conn.execute('START TRANSACTION');
    try {
      final request = await conn.execute(
        '''SELECT request_uuid, candidate_customer_id, status, expires_at,
                  staff_actor_id
           FROM customer_line_link_request
           WHERE token_hash = :hash AND request_type = 'PAIRING'
           LIMIT 1 FOR UPDATE''',
        {'hash': hash},
      );
      if (request.rows.isEmpty) {
        throw const MembershipException(
          404,
          'PAIRING_NOT_FOUND',
          'Pairing token not found',
        );
      }
      final row = request.rows.first.assoc();
      final requestId = row['request_uuid']!;
      final customerId = int.parse(row['candidate_customer_id']!);
      if (row['status'] == 'CONSUMED') {
        final owner = await _owner(conn, identity.subject);
        if (owner == customerId) {
          await conn.execute('COMMIT');
          return MembershipResult(200, {
            'success': true,
            'outcome': 'LINKED',
            'customerId': customerId,
            'requestUuid': requestId,
            'existing': true,
          });
        }
        throw const MembershipException(
          409,
          'PAIRING_CONSUMED',
          'Pairing token was already used',
        );
      }
      if (row['status'] != 'PENDING') {
        throw const MembershipException(
          409,
          'PAIRING_UNAVAILABLE',
          'Pairing token is unavailable',
        );
      }
      final expiresAt = DateTime.parse(row['expires_at']!);
      if (MembershipSecurity.isExpired(expiresAt, DateTime.now())) {
        await conn.execute(
          "UPDATE customer_line_link_request SET status = 'EXPIRED', decided_at = NOW() WHERE request_uuid = :uuid",
          {'uuid': requestId},
        );
        await conn.execute('COMMIT');
        return const MembershipResult(410, {
          'success': false,
          'code': 'PAIRING_EXPIRED',
          'error': 'Pairing token expired',
        });
      }
      final owner = await _owner(conn, identity.subject);
      if (owner != null && owner != customerId) {
        throw const MembershipException(
          409,
          'LINE_CONFLICT',
          'LINE is linked to another customer',
        );
      }
      final targetOwner = await conn.execute(
        "SELECT subject FROM customer_identity_owner WHERE provider = 'LINE' AND customer_id = :id LIMIT 1 FOR UPDATE",
        {'id': customerId},
      );
      if (targetOwner.rows.isNotEmpty &&
          targetOwner.rows.first.assoc()['subject'] != identity.subject) {
        throw const MembershipException(
          409,
          'CUSTOMER_ALREADY_LINKED',
          'Customer already has another LINE',
        );
      }
      final legacy = await conn.execute(
        'SELECT line_user_id FROM customer WHERE id = :id LIMIT 1 FOR UPDATE',
        {'id': customerId},
      );
      if (legacy.rows.isEmpty) {
        throw const MembershipException(
          404,
          'CUSTOMER_NOT_FOUND',
          'Customer not found',
        );
      }
      final legacySubject =
          legacy.rows.first.assoc()['line_user_id']?.trim() ?? '';
      if (legacySubject.isNotEmpty && legacySubject != identity.subject) {
        throw const MembershipException(
          409,
          'CUSTOMER_ALREADY_LINKED',
          'Customer has another LINE identity',
        );
      }
      if (owner == null) {
        await _activateOwner(
          conn,
          identity: identity,
          customerId: customerId,
          method: 'STAFF_QR',
          actorType: 'STAFF',
          actorId: row['staff_actor_id'] ?? 'unknown',
          requestUuid: requestId,
        );
      }
      await conn.execute(
        '''UPDATE customer SET line_user_id = :subject,
             line_display_name = :name, line_picture_url = :picture
           WHERE id = :id''',
        {
          'subject': identity.subject,
          'name': identity.displayName,
          'picture': identity.pictureUrl,
          'id': customerId,
        },
      );
      await conn.execute(
        '''UPDATE customer_line_link_request SET status = 'CONSUMED',
             consumed_at = NOW(), decided_at = COALESCE(decided_at, NOW()),
             line_subject = :subject, line_display_name = :name,
             line_picture_url = :picture WHERE request_uuid = :uuid''',
        {
          'subject': identity.subject,
          'name': identity.displayName,
          'picture': identity.pictureUrl,
          'uuid': requestId,
        },
      );
      await conn.execute('COMMIT');
      return MembershipResult(200, {
        'success': true,
        'outcome': 'LINKED',
        'customerId': customerId,
        'requestUuid': requestId,
      });
    } on MySQLServerException catch (e) {
      await conn.execute('ROLLBACK');
      if (e.errorCode == 1062 && e.message.contains('nationalId')) {
        throw const MembershipException(
          409,
          'NATIONAL_ID_EXISTS',
          'เลขบัตรประชาชนนี้ลงทะเบียนในระบบแล้ว กรุณาติดต่อร้าน',
        );
      }
      rethrow;
    } catch (_) {
      await conn.execute('ROLLBACK');
      rethrow;
    }
  }

  Future<MembershipResult> previewPairing({required String token}) async {
    if (token.trim().isEmpty || token.length > 256) {
      throw const MembershipException(
        400,
        'INVALID_PAIRING',
        'Invalid pairing token',
      );
    }
    final conn = await DbConfig().connection;
    final result = await conn.execute(
      '''SELECT r.status, r.expires_at,
                c.memberCode, c.firstName, c.lastName, c.phone
         FROM customer_line_link_request r
         JOIN customer c ON c.id = r.candidate_customer_id
         WHERE r.token_hash = :hash AND r.request_type = 'PAIRING'
           AND (c.isDeleted = 0 OR c.isDeleted IS NULL)
         LIMIT 1''',
      {'hash': MembershipSecurity.hashToken(token.trim())},
    );
    if (result.rows.isEmpty) {
      throw const MembershipException(
        404,
        'PAIRING_NOT_FOUND',
        'Pairing token not found',
      );
    }
    final row = result.rows.first.assoc();
    final expiresAt = DateTime.tryParse(row['expires_at'] ?? '');
    if (!MembershipSecurity.pairingPreviewAvailable(
      status: row['status'] ?? '',
      expiresAt: expiresAt,
      now: DateTime.now(),
    )) {
      throw const MembershipException(
        410,
        'PAIRING_UNAVAILABLE',
        'Pairing token is expired or unavailable',
      );
    }
    final name = '${row['firstName'] ?? ''} ${row['lastName'] ?? ''}'.trim();
    return MembershipResult(200, {
      'success': true,
      'outcome': 'PREVIEW',
      'customer': {
        'memberCode': MembershipSecurity.maskMemberCode(row['memberCode']),
        'name': MembershipSecurity.maskName(name.isEmpty ? null : name),
        'phoneMasked': MembershipSecurity.maskPhone(row['phone']),
      },
      'expiresAt': expiresAt!.toIso8601String(),
      'explicitConsumeRequired': true,
    });
  }

  Future<List<Map<String, dynamic>>> myRequests(String subject) async {
    final conn = await DbConfig().connection;
    await conn.execute(
      "UPDATE customer_line_link_request SET status = 'EXPIRED' WHERE line_subject = :subject AND status = 'PENDING' AND expires_at < NOW()",
      {'subject': subject},
    );
    final rows = await conn.execute(
      '''SELECT request_uuid, request_type, status, expires_at, created_at,
                decided_at, consumed_at
         FROM customer_line_link_request WHERE line_subject = :subject
         ORDER BY id DESC LIMIT 20''',
      {'subject': subject},
    );
    return rows.rows.map((row) => _dates(row.assoc())).toList();
  }

  Future<List<Map<String, dynamic>>> searchCustomers(String query) async {
    final value = query.trim();
    if (value.length < 2 || value.length > 100) {
      throw const MembershipException(
        400,
        'INVALID_SEARCH',
        'Search requires 2 to 100 characters',
      );
    }
    String? normalizedPhone;
    try {
      normalizedPhone = MembershipSecurity.normalizeThaiPhone(value);
    } on MembershipException {
      normalizedPhone = null;
    }
    final conn = await DbConfig().connection;
    final rows = await conn.execute(
      '''SELECT c.id, c.memberCode, c.firstName, c.lastName, c.phone,
                c.pin_code, c.createdAt,
                COALESCE(c.price_access_override, 0) AS price_access_override,
                COALESCE(c.currentDebt, 0) AS current_debt,
                EXISTS(
                  SELECT 1 FROM customer_identity_owner o
                  WHERE o.provider = 'LINE' AND o.customer_id = c.id
                ) AS is_linked,
                EXISTS(
                  SELECT 1 FROM `order` ord
                  WHERE ord.customerId = c.id
                    AND (ord.status != 'VOID' AND ord.status != 'CANCELLED' OR ord.status IS NULL)
                ) AS has_purchased,
                COALESCE((
                  SELECT SUM(pl.points_earned - pl.points_used)
                  FROM point_ledger pl
                  WHERE pl.customer_id = c.id
                    AND (pl.expires_at IS NULL OR pl.expires_at > NOW())
                ), 0) AS ledger_points
         FROM customer c
         WHERE (c.isDeleted = 0 OR c.isDeleted IS NULL)
           AND (
             LOCATE(:query, COALESCE(c.firstName, '')) > 0
             OR LOCATE(:query, COALESCE(c.lastName, '')) > 0
             OR LOCATE(:query, COALESCE(c.memberCode, '')) > 0
             OR LOCATE(:query, COALESCE(c.phone, '')) > 0
             OR (:phone IS NOT NULL AND (
               REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(c.phone, '-', ''), ' ', ''), '(', ''), ')', ''), '.', '') = :phone
               OR CONCAT('0', SUBSTRING(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(c.phone, '-', ''), ' ', ''), '(', ''), ')', ''), '.', ''), 4)) = :phone
               OR CONCAT('0', SUBSTRING(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(c.phone, '-', ''), ' ', ''), '(', ''), ')', ''), '.', ''), 3)) = :phone
             ))
           )
         ORDER BY c.id DESC LIMIT 20''',
      {'query': value, 'phone': normalizedPhone},
    );
    return rows.rows.map((row) => _staffCustomer(row.assoc())).toList();
  }
}
