part of 'shop_controller.dart';

extension _ShopMemberOrderHandlers on ShopController {
  // GET /api/v1/shop-member/me (verified LIFF identity only)
  Future<Response> _getCustomerProfile(Request request) async {
    try {
      final identity = request.context[lineIdentityContextKey];
      if (identity is! LineIdentity) {
        return Response.unauthorized(
          jsonEncode({'status': 'error', 'message': 'Authentication required'}),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }
      final customer = await _memberTierService.memberProfile(
        identity.subject,
        authenticatedCustomerId: identity.customerId,
      );
      if (customer == null) {
        return Response.ok(
          jsonEncode({'status': 'success', 'exists': false}),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      return Response.ok(
        jsonEncode({'status': 'success', 'exists': true, 'customer': customer}),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (e) {
      stderr.writeln('❌ Error fetching customer profile: $e');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': 'Unable to load member profile',
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  // GET /api/v1/shop-member/orders (verified LIFF identity only)
  Future<Response> _getMemberOrders(Request request) async {
    try {
      final identity = request.context[lineIdentityContextKey];
      if (identity is! LineIdentity) {
        return Response.unauthorized(
          jsonEncode({'status': 'error', 'message': 'Authentication required'}),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }
      final limit = MemberTierRules.memberOrderLimit(
        request.url.queryParameters['limit'],
      );
      final status = MemberTierRules.memberOrderStatus(
        request.url.queryParameters['status'],
      );
      final orders = await _memberTierService.memberOrders(
        lineSubject: identity.subject,
        authenticatedCustomerId: identity.customerId,
        limit: limit,
        status: status,
      );
      return Response.ok(
        jsonEncode({'status': 'success', 'data': orders}),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } on MemberTierValidationException catch (error) {
      return Response.badRequest(
        body: jsonEncode({
          'status': 'error',
          'code': error.code,
          'message': error.message,
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (error) {
      stderr.writeln('❌ Error fetching member orders: $error');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': 'Unable to load member orders',
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  // PUT / POST /api/v1/shop-member/address (verified LIFF identity only)
  Future<Response> _updateMemberAddress(Request request) async {
    try {
      final identity = request.context[lineIdentityContextKey];
      if (identity is! LineIdentity) {
        return Response.unauthorized(
          jsonEncode({'status': 'error', 'message': 'Authentication required'}),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }
      final conn = await DbConfig().connection;
      final customerId = await _memberTierService.resolveCustomerId(
        conn,
        identity.subject,
        authenticatedCustomerId: identity.customerId,
      );
      if (customerId == null) {
        return Response.ok(
          jsonEncode({'status': 'error', 'message': 'ไม่พบข้อมูลลูกค้าในระบบ'}),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      // Login phone is changed only through staff-verified identity recovery.

      final address = (data['address'] ?? '').toString().trim();
      final shippingAddress = (data['shippingAddress'] ?? '').toString().trim();
      final gpsLocation = (data['gpsLocation'] ?? '').toString().trim();
      final distanceKm =
          double.tryParse(data['distanceKm']?.toString() ?? '0') ?? 0.0;

      final effectiveShip = shippingAddress.isNotEmpty
          ? shippingAddress
          : gpsLocation;
      await conn.execute(
        '''UPDATE customer
           SET address = COALESCE(NULLIF(:address, ''), address),
               shippingAddress = :shippingAddress, gpsLocation = :gpsLocation,
               distanceKm = CASE WHEN :distanceKm > 0 THEN :distanceKm ELSE distanceKm END
           WHERE id = :customerId''',
        {
          'address': address,
          'shippingAddress': effectiveShip,
          'gpsLocation': gpsLocation,
          'distanceKm': distanceKm,
          'customerId': customerId,
        },
      );

      final customer = await _memberTierService.memberProfileByCustomerId(
        customerId,
        connection: conn,
      );

      return Response.ok(
        jsonEncode({
          'status': 'success',
          'message': 'บันทึกข้อมูลจัดส่งเรียบร้อยแล้ว',
          'customer': customer,
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (e) {
      stderr.writeln('❌ Error updating customer address: $e');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': 'Unable to update customer address',
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  // PUT / POST /api/v1/shop-member/profile (verified member identity only)
  Future<Response> _updateMemberProfile(Request request) async {
    try {
      final identity = request.context[lineIdentityContextKey];
      if (identity is! LineIdentity) {
        return Response.unauthorized(
          jsonEncode({'status': 'error', 'message': 'Authentication required'}),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }
      final conn = await DbConfig().connection;
      final customerId = await _memberTierService.resolveCustomerId(
        conn,
        identity.subject,
        authenticatedCustomerId: identity.customerId,
      );
      if (customerId == null) {
        return Response(
          404,
          body: jsonEncode({
            'status': 'error',
            'message': 'ไม่พบข้อมูลลูกค้าในระบบ',
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      final decoded = jsonDecode(await request.readAsString());
      if (decoded is! Map<String, dynamic>) {
        return Response.badRequest(
          body: jsonEncode({
            'status': 'error',
            'message': 'Invalid profile payload',
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      final legalFullName = decoded.containsKey('legalFullName')
          ? MembershipSecurity.cleanOptionalText(
              '${decoded['legalFullName'] ?? ''}',
              255,
            )
          : null;
      final phoneOwnerName = decoded.containsKey('phoneOwnerName')
          ? MembershipSecurity.cleanOptionalText(
              '${decoded['phoneOwnerName'] ?? ''}',
              255,
            )
          : null;
      final address = decoded.containsKey('address')
          ? MembershipSecurity.cleanOptionalText(
              '${decoded['address'] ?? ''}',
              2000,
            )
          : null;
      final shippingAddress = decoded.containsKey('shippingAddress')
          ? MembershipSecurity.cleanOptionalText(
              '${decoded['shippingAddress'] ?? ''}',
              2000,
            )
          : null;

      final rawNationalId = decoded['nationalId']?.toString().trim() ?? '';
      final hasNationalIdInput =
          decoded.containsKey('nationalId') && rawNationalId.isNotEmpty;
      final cleanNationalId = hasNationalIdInput
          ? MembershipSecurity.validateOptionalThaiNationalId(rawNationalId)
          : null;
      final pdpa = MembershipSecurity.parsePdpaConsent(
        decoded['pdpaAccepted'],
        decoded['pdpaVersion'],
      );

      if (cleanNationalId != null) {
        final dupNid = await conn.execute(
          'SELECT id FROM customer WHERE nationalId = :nid AND id != :customerId LIMIT 1',
          {'nid': cleanNationalId, 'customerId': customerId},
        );
        if (dupNid.rows.isNotEmpty) {
          throw const MembershipException(
            409,
            'NATIONAL_ID_EXISTS',
            'เลขบัตรประชาชนนี้ผูกกับบัญชีอื่นแล้ว กรุณาติดต่อร้านตรวจสอบ',
          );
        }
      }

      await conn.execute(
        '''UPDATE customer
           SET firstName = COALESCE(:legalFirstName, firstName),
               legal_full_name = CASE WHEN :hasLegal = 1 THEN :legalFullName ELSE legal_full_name END,
               phone_owner_name = CASE WHEN :hasPhoneOwner = 1 THEN :phoneOwnerName ELSE phone_owner_name END,
               nationalId = CASE WHEN :hasNationalId = 1 THEN :nationalId ELSE nationalId END,
               address = CASE WHEN :hasAddress = 1 THEN COALESCE(:address, '') ELSE address END,
               shippingAddress = CASE WHEN :hasShipping = 1 THEN COALESCE(:shippingAddress, shippingAddress) ELSE shippingAddress END,
               pdpa_accepted_at = IF(:pdpaAccepted = 1, COALESCE(pdpa_accepted_at, NOW()), pdpa_accepted_at),
               pdpa_version = IF(:pdpaAccepted = 1, :pdpaVersion, pdpa_version),
               updatedAt = NOW()
           WHERE id = :customerId''',
        {
          'legalFirstName': legalFullName,
          'hasLegal': decoded.containsKey('legalFullName') ? 1 : 0,
          'legalFullName': legalFullName,
          'hasPhoneOwner': decoded.containsKey('phoneOwnerName') ? 1 : 0,
          'phoneOwnerName': phoneOwnerName,
          'hasNationalId': hasNationalIdInput ? 1 : 0,
          'nationalId': cleanNationalId,
          'hasAddress': decoded.containsKey('address') ? 1 : 0,
          'address': address,
          'hasShipping': decoded.containsKey('shippingAddress') ? 1 : 0,
          'shippingAddress': shippingAddress ?? address,
          'pdpaAccepted': pdpa.accepted ? 1 : 0,
          'pdpaVersion': pdpa.version,
          'customerId': customerId,
        },
      );

      final customer = await _memberTierService.memberProfileByCustomerId(
        customerId,
        connection: conn,
      );

      return Response.ok(
        jsonEncode({
          'status': 'success',
          'message': 'บันทึกข้อมูลสมาชิกและภาษีเรียบร้อยแล้ว',
          'customer': customer,
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } on MembershipException catch (error) {
      return Response(
        error.statusCode,
        body: jsonEncode({
          'status': 'error',
          'code': error.code,
          'message': error.message,
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (e) {
      stderr.writeln('❌ Error updating customer profile: $e');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': 'Unable to update customer profile',
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  // POST /api/v1/shop/orders
  Future<Response> _createOrder(Request request) async {
    try {
      final decoded = jsonDecode(await request.readAsString());
      if (decoded is! Map<String, dynamic>) {
        throw const OnlineOrderException(
          400,
          'INVALID_ORDER_DATA',
          'Invalid order data',
        );
      }
      final input = OnlineOrderRules.parseInput(decoded);
      final contextIdentity = request.context[lineIdentityContextKey];
      final identity = contextIdentity is LineIdentity ? contextIdentity : null;
      final profile = identity == null
          ? null
          : await _memberTierService.memberProfile(
              identity.subject,
              authenticatedCustomerId: identity.customerId,
            );
      if (profile == null || profile['canViewPrice'] != true) {
        return Response.forbidden(
          jsonEncode({
            'status': 'error',
            'code': 'MEMBER_PRICE_ACCESS_REQUIRED',
            'message': 'กรุณาเข้าสู่ระบบสมาชิกที่มีสิทธิ์ดูราคา',
          }),
          headers: {'content-type': 'application/json'},
        );
      }
      final result = await _onlineOrderService.create(
        input: input,
        identity: identity,
      );
      if (identity != null && !result.isReplay) {
        final targetLineUserId = identity.customerId == null
            ? identity.subject
            : await _resolveMemberLineUserId(identity.customerId!);
        if (targetLineUserId != null && targetLineUserId.isNotEmpty) {
          await _sendOrderNotification(targetLineUserId, result);
        }
      }
      return Response.ok(
        jsonEncode({
          'status': 'success',
          'message':
              'บันทึกคำขอแล้ว ยอดทั้งหมดเป็นประมาณการและรอเจ้าหน้าที่ยืนยัน',
          'orderId': result.id,
          'orderNumber': result.orderNumber,
          'clientRequestId': input.clientRequestId,
          'isReplay': result.isReplay,
          'estimate': true,
          'statusCode': 'PENDING_CONFIRMATION',
          'totalAmount': result.totalAmount,
          'couponDiscount': result.couponDiscount,
          'deliveryFee': result.deliveryFee,
          'distanceKm': result.distanceKm,
          'grandTotal': result.grandTotal,
          'couponReservation': result.couponCode == null
              ? null
              : {
                  'status': 'RESERVED',
                  'discount': result.couponDiscount,
                  'reservedUntil': result.couponReservedUntil,
                },
          'itemCount': result.items.length,
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } on OnlineOrderException catch (error) {
      return Response(
        error.statusCode,
        body: jsonEncode({
          'status': 'error',
          'code': error.code,
          'message': error.message,
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } on FormatException {
      return Response.badRequest(
        body: jsonEncode({
          'status': 'error',
          'code': 'INVALID_ORDER_DATA',
          'message': 'Invalid order data',
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (error) {
      stderr.writeln('❌ Error creating shop order: $error');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': 'Unable to create order request',
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  Future<String?> _resolveMemberLineUserId(int customerId) async {
    try {
      final conn = await DbConfig().connection;
      final ownerRes = await conn.execute(
        '''SELECT subject FROM customer_identity_owner
           WHERE provider = 'LINE' AND customer_id = :cid LIMIT 1''',
        {'cid': customerId},
      );
      if (ownerRes.rows.isNotEmpty) {
        final subject = ownerRes.rows.first.assoc()['subject']?.trim();
        if (subject != null && subject.isNotEmpty) return subject;
      }
      final custRes = await conn.execute(
        'SELECT line_user_id FROM customer WHERE id = :cid LIMIT 1',
        {'cid': customerId},
      );
      if (custRes.rows.isNotEmpty) {
        final lineId = custRes.rows.first.assoc()['line_user_id']?.trim();
        if (lineId != null && lineId.isNotEmpty) return lineId;
      }
    } catch (e) {
      stdout.writeln('⚠️ Unable to resolve member LINE user ID: $e');
    }
    return null;
  }

  Future<void> _sendOrderNotification(
    String lineUserId,
    OnlineOrderResult result,
  ) async {
    try {
      final items = result.items
          .map(
            (item) =>
                '• ${item['name']} x ${item['quantity']} (฿${(item['subtotal'] as double).toStringAsFixed(2)})',
          )
          .join('\n');
      final delivery = result.deliveryType == 'delivery'
          ? '🛵 จัดส่งถึงที่'
          : '🏪 รับเองที่ร้าน';
      final coupon = result.couponDiscount > 0
          ? '\n🎟️ ส่วนลดคูปองที่จองไว้: ฿${result.couponDiscount.toStringAsFixed(2)}'
          : '';
      final message =
          '🎉 ทางร้านได้รับคำขอสั่งซื้อของคุณแล้ว\n\n'
          '📋 เลขที่ออเดอร์: ${result.orderNumber}\n'
          '📋 รายละเอียด:\n$items\n\n'
          '💰 ยอดสินค้า: ฿${result.totalAmount.toStringAsFixed(2)}$coupon\n'
          '🛵 รูปแบบ: $delivery\n'
          '🚚 ค่าจัดส่ง (ประมาณการตามระยะทาง): ฿${result.deliveryFee.toStringAsFixed(2)}\n'
          '💵 ยอดรวมประมาณการ: ฿${result.grandTotal.toStringAsFixed(2)}\n\n'
          'ℹ️ *หมายเหตุ: ค่าจัดส่งเป็นการประเมินเบื้องต้นตามระยะทาง GPS อาจมีการปรับลดหรือยืดหยุ่นได้ตามรอบรถจริง เจ้าหน้าที่จะติดต่อยืนยันยอดสุดท้ายอีกครั้งครับ';
      await LineService().pushMessage(lineUserId, message);
    } catch (error) {
      stdout.writeln('⚠️ Line Push warning: $error');
    }
  }

  // GET /api/v1/shop/orders?status=PENDING&limit=50
  Future<Response> _listOrders(Request request) async {
    try {
      final status =
          request.url.queryParameters['status']?.trim().toUpperCase() ?? 'ALL';
      final parsedLimit = int.tryParse(
        request.url.queryParameters['limit'] ?? '50',
      );
      if (parsedLimit == null || parsedLimit < 1) {
        throw const OnlineOrderException(
          400,
          'INVALID_ORDER_FILTER',
          'Invalid order filter',
        );
      }
      if (status != 'ALL' &&
          !OnlineOrderRules.allowedStatuses.contains(status)) {
        throw const OnlineOrderException(
          400,
          'INVALID_ORDER_FILTER',
          'Invalid order filter',
        );
      }
      final limit = parsedLimit.clamp(1, 200).toInt();

      final conn = await DbConfig().connection;

      // Ensure online_orders table exists
      await conn.execute('''
        CREATE TABLE IF NOT EXISTS online_orders (
          id INT AUTO_INCREMENT PRIMARY KEY,
          orderNumber VARCHAR(50) NOT NULL,
          customerId INT NULL,
          customerName VARCHAR(255) NOT NULL,
          customerPhone VARCHAR(50) NOT NULL,
          lineUserId VARCHAR(100) NULL,
          lineDisplayName VARCHAR(255) NULL,
          deliveryType VARCHAR(20) NOT NULL DEFAULT 'pickup',
          deliveryAddress TEXT NULL,
          gpsLocation VARCHAR(255) NULL,
          distanceKm DOUBLE NOT NULL DEFAULT 0,
          deliveryFee DOUBLE NOT NULL DEFAULT 0,
          totalAmount DOUBLE NOT NULL DEFAULT 0,
          grandTotal DOUBLE NOT NULL DEFAULT 0,
          itemsJson LONGTEXT NOT NULL,
          notes TEXT NULL,
          status VARCHAR(30) NOT NULL DEFAULT 'PENDING',
          confirmedBy VARCHAR(100) NULL,
          createdAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
          updatedAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
          INDEX idx_status (status),
          INDEX idx_created (createdAt)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
      ''');

      String sql = 'SELECT * FROM online_orders WHERE 1=1';
      final params = <String, dynamic>{'limit': limit};

      if (status != 'ALL') {
        sql += ' AND status = :status';
        params['status'] = status;
      }
      sql += ' ORDER BY id DESC LIMIT :limit';

      final result = await conn.execute(sql, params);
      final orders = result.rows.map((row) {
        final data = row.assoc();
        dynamic parsedItems = [];
        try {
          parsedItems = jsonDecode(data['itemsJson']?.toString() ?? '[]');
        } catch (_) {}

        return {
          'id': data['id'],
          'orderNumber': data['orderNumber'] ?? '',
          'customerId': data['customerId'],
          'customerName': data['customerName'] ?? '',
          'customerPhone': data['customerPhone'] ?? '',
          'lineUserId': data['lineUserId'] ?? '',
          'lineDisplayName': data['lineDisplayName'] ?? '',
          'deliveryType': data['deliveryType'] ?? 'pickup',
          'deliveryAddress': data['deliveryAddress'] ?? '',
          'gpsLocation': data['gpsLocation'] ?? '',
          'distanceKm':
              double.tryParse(data['distanceKm']?.toString() ?? '0') ?? 0.0,
          'deliveryFee':
              double.tryParse(data['deliveryFee']?.toString() ?? '0') ?? 0.0,
          'totalAmount':
              double.tryParse(data['totalAmount']?.toString() ?? '0') ?? 0.0,
          'grandTotal':
              double.tryParse(data['grandTotal']?.toString() ?? '0') ?? 0.0,
          'items': parsedItems,
          'notes': data['notes'] ?? '',
          'status': data['status'] ?? 'PENDING',
          'confirmedBy': data['confirmedBy'] ?? '',
          'createdAt': data['createdAt']?.toString() ?? '',
          'updatedAt': data['updatedAt']?.toString() ?? '',
        };
      }).toList();

      return Response.ok(
        jsonEncode({'status': 'success', 'data': orders}),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } on OnlineOrderException catch (error) {
      return Response(
        error.statusCode,
        body: jsonEncode({
          'status': 'error',
          'code': error.code,
          'message': error.message,
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (error) {
      stderr.writeln('❌ Error listing online orders: $error');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': 'Unable to load online orders',
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  // PUT /api/v1/shop/orders/<id>/status
  Future<Response> _updateOrderStatus(Request request, String id) async {
    try {
      final orderId = int.tryParse(id);
      final decoded = jsonDecode(await request.readAsString());
      if (orderId == null || orderId <= 0 || decoded is! Map<String, dynamic>) {
        throw const OnlineOrderException(
          400,
          'INVALID_STATUS',
          'Invalid order status',
        );
      }
      final user = request.context['user'];
      final actor = user is Map
          ? (user['employee_name'] ?? user['username'] ?? user['id'])
                ?.toString()
                .trim()
          : null;
      if (actor == null || actor.isEmpty) {
        throw const OnlineOrderException(
          401,
          'AUTH_REQUIRED',
          'Authentication required',
        );
      }
      final result = await _onlineOrderService.updateStatus(
        orderId: orderId,
        targetStatus: decoded['status']?.toString() ?? '',
        actor: actor,
      );

      return Response.ok(
        jsonEncode({
          'status': 'success',
          'message': 'Updated order status',
          'data': result,
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } on OnlineOrderException catch (error) {
      return Response(
        error.statusCode,
        body: jsonEncode({
          'status': 'error',
          'code': error.code,
          'message': error.message,
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } on FormatException {
      return Response.badRequest(
        body: jsonEncode({
          'status': 'error',
          'code': 'INVALID_STATUS',
          'message': 'Invalid order status',
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (error) {
      stderr.writeln('❌ Error updating online order status: $error');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': 'Unable to update order status',
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

}
