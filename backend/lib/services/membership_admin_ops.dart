part of 'membership_service.dart';

extension MembershipAdminOps on MembershipService {
  Future<MembershipResult> quickCreate({
    required String name,
    required String phone,
    required String requestUuid,
    required MembershipActor actor,
    String address = '',
    String shippingAddress = '',
  }) async {
    final memberName = MembershipSecurity.validateMemberName(name);
    final normalizedPhone = MembershipSecurity.normalizeThaiPhone(phone);
    final requestId = MembershipSecurity.validateStrictRequestUuid(requestUuid);
    final cleanAddress = MembershipSecurity.cleanOptionalText(address, 2000);
    final cleanShippingAddress =
        MembershipSecurity.cleanOptionalText(shippingAddress, 2000) ??
        cleanAddress;
    final conn = await DbConfig().connection;
    await conn.execute('START TRANSACTION');
    try {
      final replay = await conn.execute(
        '''SELECT request_type, line_subject, normalized_phone,
                  line_display_name, candidate_customer_id
           FROM customer_line_link_request
           WHERE request_uuid = :uuid LIMIT 1 FOR UPDATE''',
        {'uuid': requestId},
      );
      if (replay.rows.isNotEmpty) {
        final row = replay.rows.first.assoc();
        if (!MembershipSecurity.quickCreateReplayMatches(
          row,
          normalizedPhone: normalizedPhone,
          name: memberName,
        )) {
          throw const MembershipException(
            409,
            'IDEMPOTENCY_CONFLICT',
            'requestUuid was already used',
          );
        }
        await conn.execute('COMMIT');
        return MembershipResult(200, {
          'success': true,
          'outcome': 'CREATED',
          'customerId': int.parse(row['candidate_customer_id']!),
          'requestUuid': requestId,
          'idempotentReplay': true,
        });
      }

      await _lockPhoneCreation(conn, normalizedPhone);
      // A concurrent replay with the same phone may have committed while this
      // transaction waited on the durable phone guard row.
      final committedReplay = await conn.execute(
        '''SELECT request_type, line_subject, normalized_phone,
                  line_display_name, candidate_customer_id
           FROM customer_line_link_request
           WHERE request_uuid = :uuid LIMIT 1 FOR UPDATE''',
        {'uuid': requestId},
      );
      if (committedReplay.rows.isNotEmpty) {
        final row = committedReplay.rows.first.assoc();
        if (!MembershipSecurity.quickCreateReplayMatches(
          row,
          normalizedPhone: normalizedPhone,
          name: memberName,
        )) {
          throw const MembershipException(
            409,
            'IDEMPOTENCY_CONFLICT',
            'requestUuid was already used',
          );
        }
        await conn.execute('COMMIT');
        return MembershipResult(200, {
          'success': true,
          'outcome': 'CREATED',
          'customerId': int.parse(row['candidate_customer_id']!),
          'requestUuid': requestId,
          'idempotentReplay': true,
        });
      }
      final matches = await _phoneMatches(conn, normalizedPhone);
      if (matches.isNotEmpty) {
        await conn.execute('COMMIT');
        return MembershipResult(409, {
          'success': false,
          'code': 'PHONE_MATCHES_EXISTING',
          'error': 'Existing member candidates require staff review',
          'candidates': matches,
        });
      }

      final insert = await conn.execute(
        '''INSERT INTO customer
           (memberCode, firstName, phone, address, shippingAddress,
            currentPoints, isDeleted)
           VALUES (:memberCode, :name, :phone, :address, :shippingAddress,
                   0, 0)''',
        {
          'memberCode': _memberCode(),
          'name': memberName,
          'phone': normalizedPhone,
          'address': cleanAddress,
          'shippingAddress': cleanShippingAddress,
        },
      );
      final customerId = insert.lastInsertID.toInt();
      await conn.execute(
        '''INSERT INTO customer_line_link_request
           (request_uuid, normalized_phone, candidate_customer_id,
            line_subject, line_display_name, request_type, status,
            decided_at, consumed_at, staff_actor_id, staff_actor_role)
           VALUES (:uuid, :phone, :customerId, '', :name, 'SELF_SIGNUP',
                   'CONSUMED', NOW(), NOW(), :actorId, :actorRole)''',
        {
          'uuid': requestId,
          'phone': normalizedPhone,
          'customerId': customerId,
          'name': memberName,
          'actorId': actor.id,
          'actorRole': actor.role,
        },
      );
      await conn.execute('COMMIT');
      return MembershipResult(201, {
        'success': true,
        'outcome': 'CREATED',
        'customerId': customerId,
        'requestUuid': requestId,
        'idempotentReplay': false,
      });
    } catch (error) {
      await conn.execute('ROLLBACK');
      if (error is MySQLServerException && error.errorCode == 1062) {
        final replay = await conn.execute(
          '''SELECT request_type, line_subject, normalized_phone,
                    line_display_name, candidate_customer_id
             FROM customer_line_link_request
             WHERE request_uuid = :uuid LIMIT 1''',
          {'uuid': requestId},
        );
        if (replay.rows.isNotEmpty &&
            MembershipSecurity.quickCreateReplayMatches(
              replay.rows.first.assoc(),
              normalizedPhone: normalizedPhone,
              name: memberName,
            )) {
          return MembershipResult(200, {
            'success': true,
            'outcome': 'CREATED',
            'customerId': int.parse(
              replay.rows.first.assoc()['candidate_customer_id']!,
            ),
            'requestUuid': requestId,
            'idempotentReplay': true,
          });
        }
      }
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> listRequests({
    String status = 'PENDING',
  }) async {
    final conn = await DbConfig().connection;
    await conn.execute(
      "UPDATE customer_line_link_request SET status = 'EXPIRED' WHERE status = 'PENDING' AND expires_at < NOW()",
    );
    final rows = await conn.execute(
      '''SELECT r.request_uuid, r.candidate_customer_id, r.normalized_phone,
                r.line_display_name, r.line_picture_url, r.request_type,
                r.status, r.expires_at, r.created_at,
                c.memberCode AS candidate_member_code,
                c.firstName AS candidate_first_name,
                c.lastName AS candidate_last_name,
                c.phone AS candidate_phone,
                COALESCE(c.currentDebt, 0) AS candidate_debt,
                EXISTS(
                  SELECT 1 FROM customer_identity_owner o
                  WHERE o.provider = 'LINE' AND o.customer_id = c.id
                ) AS candidate_is_linked,
                COALESCE((
                  SELECT SUM(pl.points_earned - pl.points_used)
                  FROM point_ledger pl
                  WHERE pl.customer_id = c.id
                    AND (pl.expires_at IS NULL OR pl.expires_at > NOW())
                ), 0) AS candidate_points
         FROM customer_line_link_request r
         LEFT JOIN customer c ON c.id = r.candidate_customer_id
           AND (c.isDeleted = 0 OR c.isDeleted IS NULL)
         WHERE r.status = :status ORDER BY r.id ASC LIMIT 200''',
      {'status': status},
    );
    return rows.rows.map((row) {
      final data = _dates(row.assoc());
      final candidateName = [
        data.remove('candidate_first_name'),
        data.remove('candidate_last_name'),
      ].whereType<String>().where((part) => part.trim().isNotEmpty).join(' ');
      final candidatePhone = data.remove('candidate_phone')?.toString();
      final requestPhone = data.remove('normalized_phone')?.toString();
      final debt =
          double.tryParse(data.remove('candidate_debt')?.toString() ?? '0') ??
          0;
      data['phoneMasked'] = MembershipSecurity.maskPhone(
        candidatePhone ?? requestPhone,
      );
      data['candidateName'] = candidateName;
      data['candidateMemberCode'] = data.remove('candidate_member_code');
      data['candidatePoints'] =
          int.tryParse(data.remove('candidate_points')?.toString() ?? '0') ?? 0;
      data['candidateHasDebt'] = debt > 0;
      data['candidateLinkedStatus'] =
          data.remove('candidate_is_linked')?.toString() == '1'
          ? 'LINKED'
          : 'UNLINKED';
      return data;
    }).toList();
  }

  Future<MembershipResult> approve({
    required String requestUuid,
    required MembershipActor actor,
  }) async {
    if (!MembershipSecurity.canApproveRole(actor.role)) {
      throw const MembershipException(
        403,
        'ELEVATED_ROLE_REQUIRED',
        'Manager approval required',
      );
    }
    final requestId = MembershipSecurity.validateRequestUuid(requestUuid);
    final conn = await DbConfig().connection;
    await conn.execute('START TRANSACTION');
    try {
      final request = await conn.execute(
        '''SELECT candidate_customer_id, line_subject, line_display_name,
                  line_picture_url, status, request_type, expires_at
           FROM customer_line_link_request WHERE request_uuid = :uuid
           LIMIT 1 FOR UPDATE''',
        {'uuid': requestId},
      );
      if (request.rows.isEmpty) {
        throw const MembershipException(
          404,
          'REQUEST_NOT_FOUND',
          'Request not found',
        );
      }
      final row = request.rows.first.assoc();
      if (!MembershipSecurity.canApproveRequest(
        requestType: row['request_type'],
        lineSubject: row['line_subject'],
      )) {
        throw const MembershipException(
          409,
          'REQUEST_NOT_APPROVABLE',
          'Only verified LINE recovery requests can be approved',
        );
      }
      if (row['status'] == 'APPROVED' || row['status'] == 'CONSUMED') {
        await conn.execute('COMMIT');
        return MembershipResult(200, {
          'success': true,
          'outcome': row['status'],
        });
      }
      final expiresAt = row['expires_at'];
      if (expiresAt != null &&
          MembershipSecurity.isExpired(
            DateTime.parse(expiresAt),
            DateTime.now(),
          )) {
        throw const MembershipException(
          410,
          'REQUEST_EXPIRED',
          'Request expired',
        );
      }
      if (row['status'] != 'PENDING' || row['candidate_customer_id'] == null) {
        throw const MembershipException(
          409,
          'REQUEST_UNAVAILABLE',
          'Request cannot be approved',
        );
      }
      final customerId = int.parse(row['candidate_customer_id']!);
      final subject = row['line_subject']!;
      final owner = await _owner(conn, subject);
      if (owner != null && owner != customerId) {
        throw const MembershipException(
          409,
          'TRANSFER_NOT_ALLOWED',
          'LINE transfer is not allowed',
        );
      }
      final target = await conn.execute(
        'SELECT line_user_id FROM customer WHERE id = :id AND (isDeleted = 0 OR isDeleted IS NULL) LIMIT 1 FOR UPDATE',
        {'id': customerId},
      );
      if (target.rows.isEmpty) {
        throw const MembershipException(
          404,
          'CUSTOMER_NOT_FOUND',
          'Customer not found',
        );
      }
      final current = target.rows.first.assoc()['line_user_id']?.trim() ?? '';
      if (current.isNotEmpty && current != subject) {
        throw const MembershipException(
          409,
          'TRANSFER_NOT_ALLOWED',
          'Existing LINE cannot be overwritten',
        );
      }
      if (owner == null) {
        await _activateOwner(
          conn,
          identity: LineIdentity(
            subject: subject,
            displayName: row['line_display_name'],
            pictureUrl: row['line_picture_url'],
          ),
          customerId: customerId,
          method: 'ADMIN_APPROVAL',
          actorType: 'STAFF',
          actorId: actor.id,
          requestUuid: requestId,
        );
      }
      await conn.execute(
        '''UPDATE customer SET line_user_id = :subject,
             line_display_name = :name, line_picture_url = :picture WHERE id = :id''',
        {
          'subject': subject,
          'name': row['line_display_name'],
          'picture': row['line_picture_url'],
          'id': customerId,
        },
      );
      await conn.execute(
        '''UPDATE customer_line_link_request SET status = 'APPROVED',
             decided_at = NOW(), staff_actor_id = :actor,
             staff_actor_role = :role WHERE request_uuid = :uuid''',
        {'actor': actor.id, 'role': actor.role, 'uuid': requestId},
      );
      await conn.execute('COMMIT');
      return MembershipResult(200, {
        'success': true,
        'outcome': 'APPROVED',
        'customerId': customerId,
        'requestUuid': requestId,
      });
    } catch (_) {
      await conn.execute('ROLLBACK');
      rethrow;
    }
  }

  Future<MembershipResult> reject({
    required String requestUuid,
    required MembershipActor actor,
    String? reason,
  }) async {
    final requestId = MembershipSecurity.validateRequestUuid(requestUuid);
    final conn = await DbConfig().connection;
    await conn.execute('START TRANSACTION');
    try {
      final request = await conn.execute(
        'SELECT status FROM customer_line_link_request WHERE request_uuid = :uuid LIMIT 1 FOR UPDATE',
        {'uuid': requestId},
      );
      if (request.rows.isEmpty ||
          request.rows.first.assoc()['status'] != 'PENDING') {
        throw const MembershipException(
          409,
          'REQUEST_UNAVAILABLE',
          'Request cannot be rejected',
        );
      }
      await conn.execute(
        '''UPDATE customer_line_link_request SET status = 'REJECTED',
             decided_at = NOW(), staff_actor_id = :actor, staff_actor_role = :role,
             decision_reason = :reason WHERE request_uuid = :uuid''',
        {
          'actor': actor.id,
          'role': actor.role,
          'reason': reason?.trim(),
          'uuid': requestId,
        },
      );
      await conn.execute('COMMIT');
    } catch (_) {
      await conn.execute('ROLLBACK');
      rethrow;
    }
    return MembershipResult(200, {
      'success': true,
      'outcome': 'REJECTED',
      'requestUuid': requestId,
    });
  }

  Future<Map<String, dynamic>> resetCustomerPin(
    int customerId, {
    String? newPin,
  }) async {
    final conn = await DbConfig().connection;
    final cust = await conn.execute(
      'SELECT id, phone, firstName FROM customer WHERE id = :id AND (isDeleted = 0 OR isDeleted IS NULL) LIMIT 1',
      {'id': customerId},
    );
    if (cust.rows.isEmpty) {
      throw const MembershipException(
        404,
        'CUSTOMER_NOT_FOUND',
        'ไม่พบข้อมูลสมาชิก',
      );
    }
    final defaultPin = List.generate(
      6,
      (_) => Random.secure().nextInt(10),
    ).join();
    final pinToSet = (newPin != null && newPin.trim().isNotEmpty)
        ? newPin.trim()
        : defaultPin;

    await conn.execute(
      'UPDATE customer SET pin_code = :pin, updatedAt = NOW() WHERE id = :id',
      {'pin': MemberPin.hash(pinToSet), 'id': customerId},
    );

    await MemberSessionService().revokeCustomer(conn, customerId);
    return {
      'success': true,
      'customerId': customerId,
      'resetPin': pinToSet,
      'message': 'รีเซ็ตรหัส PIN เรียบร้อยแล้ว (รหัสใหม่: $pinToSet)',
    };
  }

  Future<Map<String, dynamic>> toggleCustomerPriceAccess(int customerId) async {
    final conn = await DbConfig().connection;
    final cust = await conn.execute(
      'SELECT id, price_access_override FROM customer WHERE id = :id AND (isDeleted = 0 OR isDeleted IS NULL) LIMIT 1',
      {'id': customerId},
    );
    if (cust.rows.isEmpty) {
      throw const MembershipException(
        404,
        'CUSTOMER_NOT_FOUND',
        'ไม่พบข้อมูลสมาชิก',
      );
    }
    final currentOverride =
        int.tryParse(
          cust.rows.first.assoc()['price_access_override']?.toString() ?? '0',
        ) ??
        0;
    final newOverride = currentOverride == 1 ? 0 : 1;

    await conn.execute(
      'UPDATE customer SET price_access_override = :val, updatedAt = NOW() WHERE id = :id',
      {'val': newOverride, 'id': customerId},
    );

    return {
      'success': true,
      'customerId': customerId,
      'priceAccessOverride': newOverride == 1,
      'message': newOverride == 1
          ? 'เปิดสิทธิ์ดูราคาพิเศษให้ลูกค้ารายนี้เรียบร้อยแล้ว'
          : 'ยกเลิกสิทธิ์พิเศษและกลับไปใช้กฎ 3 วันตามปกติแล้ว',
    };
  }
}
