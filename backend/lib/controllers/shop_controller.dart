import 'dart:convert';
import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../db_config.dart';
import '../services/line_service.dart';
import '../middlewares/liff_auth_middleware.dart';
import '../services/line_identity_service.dart';
import '../services/member_tier_service.dart';
import '../services/online_order_service.dart';
import '../services/shop_catalog_service.dart';

class _LoginAttemptTracker {
  int failedAttempts = 0;
  DateTime lockedUntil = DateTime.fromMillisecondsSinceEpoch(0);
}

class ShopController {
  final MemberTierService _memberTierService = MemberTierService();
  final OnlineOrderService _onlineOrderService = OnlineOrderService();
  final ShopCatalogService _catalogService = ShopCatalogService();
  static final Map<String, _LoginAttemptTracker> _failedLogins = {};

  Router get adminRouter {
    final router = Router();
    router.get('/featured', _getAdminFeatured);
    router.put('/featured', _saveAdminFeatured);
    router.get('/orders', _listOrders);
    router.put('/orders/<id>/status', _updateOrderStatus);
    return router;
  }

  Router get publicRouter {
    final router = Router();
    router.get('/info', _getShopInfo);
    router.get('/products', _getProducts);
    router.get('/categories', _getCategories);
    router.get('/featured', _getFeaturedProducts);
    router.get('/paint-lookup', _lookupPaintProduct);
    router.get('/metal-sheet-options', _getMetalSheetOptions);
    router.post('/phone-login', optionalLiffAuthMiddleware()(_phoneLogin));
    router.post('/register', optionalLiffAuthMiddleware()(_registerMember));
    router.post('/change-pin', optionalLiffAuthMiddleware()(_changePin));
    router.post('/orders', optionalLiffAuthMiddleware()(_createOrder));
    router.post('/checkout', optionalLiffAuthMiddleware()(_createOrder));
    return router;
  }

  Router get memberRouter {
    final router = Router();
    router.get('/me', _getCustomerProfile);
    router.get('/orders', _getMemberOrders);
    router.put('/address', _updateMemberAddress);
    router.post('/address', _updateMemberAddress);
    return router;
  }


  bool _isAdmin(Request request) {
    final user = request.context['user'];
    if (user is! Map) return false;
    final role = user['role']?.toString().toLowerCase();
    return role == 'admin' ||
        role == 'manager' ||
        role == 'owner' ||
        role == 'cashier' ||
        role == 'staff' ||
        role == 'supervisor';
  }

  Future<Response> _getAdminFeatured(Request request) async {
    if (!_isAdmin(request)) {
      return Response.forbidden(
        jsonEncode({'status': 'error', 'message': 'Admin access required'}),
      );
    }
    try {
      final config = await _catalogService.getAdminFeaturedData();
      return Response.ok(
        jsonEncode({'status': 'success', 'data': config}),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'status': 'error', 'message': e.toString()}),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  Future<Response> _saveAdminFeatured(Request request) async {
    if (!_isAdmin(request)) {
      return Response.forbidden(
        jsonEncode({'status': 'error', 'message': 'Admin access required'}),
      );
    }
    try {
      final payload = await request.readAsString();
      final body = jsonDecode(payload);
      final savedData = await _catalogService.saveAdminFeaturedData(body);
      return Response.ok(
        jsonEncode({'status': 'success', 'data': savedData}),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (e) {
      stderr.writeln('❌ Error saving admin featured: $e');
      return Response.badRequest(
        body: jsonEncode({'status': 'error', 'message': e.toString()}),
      );
    }
  }

  // GET /api/v1/shop/products?page=1&limit=80&category_id=x&q=keyword&all=1
  Future<Response> _getProducts(Request request) async {
    try {
      final params = request.url.queryParameters;
      final bool isFullCatalog =
          params['all'] == '1' || params['all'] == 'true';
      final int page = (int.tryParse(params['page'] ?? '1') ?? 1)
          .clamp(1, 10000)
          .toInt();
      final int maxLimit = isFullCatalog ? 500 : 100;
      final int limit =
          (int.tryParse(params['limit'] ?? (isFullCatalog ? '500' : '80')) ??
                  (isFullCatalog ? 500 : 80))
              .clamp(1, maxLimit)
              .toInt();
      final int offset = (page - 1) * limit;
      final String? categoryId =
          params['category_id']?.trim() ?? params['category']?.trim();
      final String? query = params['q']?.trim() ??
          params['search']?.trim() ??
          params['keyword']?.trim();
      if ((categoryId?.length ?? 0) > 100 || (query?.length ?? 0) > 100) {
        throw const OnlineOrderException(
          400,
          'INVALID_CATALOG_FILTER',
          'Invalid catalog filter',
        );
      }

      final products = await _catalogService.getProductsData(
        isFullCatalog: isFullCatalog,
        limit: limit,
        offset: offset,
        categoryId: categoryId,
        query: query,
      );

      return Response.ok(
        jsonEncode({'status': 'success', 'page': page, 'data': products}),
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
      stderr.writeln('❌ Error fetching shop products: $error');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': 'Unable to load products',
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  // GET /api/v1/shop/info
  Future<Response> _getShopInfo(Request request) async {
    try {
      final conn = await DbConfig().connection;
      final result = await conn.execute(
        "SELECT setting_key, setting_value FROM system_settings WHERE setting_key LIKE 'shop_%'",
      );
      final Map<String, String> map = {};
      for (final row in result.rows) {
        final d = row.assoc();
        final k = d['setting_key']?.toString();
        final v = d['setting_value']?.toString() ?? '';
        if (k != null) map[k] = v;
      }
      return Response.ok(
        jsonEncode({
          'status': 'success',
          'data': {
            'name': map['shop_name'] ?? 'ร้าน ส.บริการ ท่าข้าม',
            'shortName': map['shop_short_name'] ?? 'ร้าน ส.บริการ',
            'address': map['shop_address'] ?? 'จำหน่ายวัสดุก่อสร้าง อุปกรณ์ไฟฟ้าและประปา',
            'shortAddress': map['shop_short_address'] ?? '',
            'phone': map['shop_phone'] ?? '085-1377402, 086-1991923',
            'taxId': map['shop_tax_id'] ?? '',
            'footer': map['shop_footer'] ?? 'ขอบคุณที่ใช้บริการ',
            'latitude': double.tryParse(map['shop_latitude'] ?? '') ?? 16.160189,
            'longitude': double.tryParse(map['shop_longitude'] ?? '') ?? 100.802307,
          },
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (e) {
      return Response.ok(
        jsonEncode({
          'status': 'success',
          'data': {
            'name': 'ร้าน ส.บริการ ท่าข้าม',
            'shortName': 'ร้าน ส.บริการ',
            'address': 'จำหน่ายวัสดุก่อสร้าง อุปกรณ์ไฟฟ้าและประปา',
            'shortAddress': '',
            'phone': '085-1377402, 086-1991923',
            'taxId': '',
            'footer': 'ขอบคุณที่ใช้บริการ',
          },
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  // GET /api/v1/shop/categories
  Future<Response> _getCategories(Request request) async {
    try {
      final showAll =
          request.url.queryParameters['all'] == 'true' ||
          request.url.queryParameters['all'] == '1';

      final categories =
          await _catalogService.getCategoriesData(showAll: showAll);

      return Response.ok(
        jsonEncode({
          'status': 'success',
          'data': categories,
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (error) {
      stderr.writeln('❌ Error fetching shop categories: $error');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': 'Unable to load categories',
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  // GET /api/v1/shop/featured
  Future<Response> _getFeaturedProducts(Request request) async {
    try {
      final featuredItems = await _catalogService.getFeaturedProductsData();

      return Response.ok(
        jsonEncode({'status': 'success', 'data': featuredItems}),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (error) {
      stderr.writeln('❌ Error fetching featured products: $error');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': 'Unable to load featured products',
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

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
      final customer = await _memberTierService.memberProfile(identity.subject);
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
      final customerId = await _memberTierService.resolveCustomerId(conn, identity.subject);
      if (customerId == null) {
        return Response.ok(
          jsonEncode({'status': 'error', 'message': 'ไม่พบข้อมูลลูกค้าในระบบ'}),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final phone = (data['phone'] ?? '').toString().trim();
      final address = (data['address'] ?? '').toString().trim();
      final shippingAddress = (data['shippingAddress'] ?? '').toString().trim();
      final gpsLocation = (data['gpsLocation'] ?? '').toString().trim();
      final distanceKm = double.tryParse(data['distanceKm']?.toString() ?? '0') ?? 0.0;

      final effectiveShip = shippingAddress.isNotEmpty ? shippingAddress : gpsLocation;
      await conn.execute(
        '''UPDATE customer
           SET phone = COALESCE(NULLIF(:phone, ''), phone),
               address = COALESCE(NULLIF(:address, ''), address),
               shippingAddress = COALESCE(NULLIF(:shippingAddress, ''), shippingAddress),
               distanceKm = CASE WHEN :distanceKm > 0 THEN :distanceKm ELSE distanceKm END
           WHERE id = :customerId''',
        {
          'phone': phone,
          'address': address,
          'shippingAddress': effectiveShip,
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
      final result = await _onlineOrderService.create(
        input: input,
        identity: identity,
      );
      if (identity != null && !result.isReplay) {
        await _sendOrderNotification(identity.subject, result);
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

  // GET /api/v1/shop/paint-lookup?code=141-4&size=2.5gl&brand=beger_cool_2in1
  Future<Response> _lookupPaintProduct(Request req) async {
    final code = (req.url.queryParameters['code'] ?? '').trim();
    final size = (req.url.queryParameters['size'] ?? '1gl').toLowerCase().trim();

    if (code.isEmpty) {
      return Response.ok(
        jsonEncode({'status': 'success', 'found': false, 'product': null}),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }

    try {
      final conn = await DbConfig().connection;

      final cleanCode = code.replaceAll(' ', '');
      final altCodeWithSpace = code.replaceAll('-', ' ');
      final altCodeNoHyphen = code.replaceAll('-', '');

      List<String> sizeKeywords = [];
      List<String> sizeExcludeKeywords = [];
      if (size.contains('0.25') || size.contains('quarter') || size.contains('1/4')) {
        sizeKeywords = ['1/4', '0.9', '0.85', '0.94', 'กระป๋อง'];
      } else if (size.contains('2.5') || size.contains('9')) {
        sizeKeywords = ['2.5', '9l', '9 l', '9ลิตร', '9 ลิตร', '2.5กล', '2.5 กล'];
      } else {
        sizeKeywords = ['1กล', '1 กล', '3.5', '3.785', '1gl'];
        sizeExcludeKeywords = ['2.5', '9l', '9 l', '9ลิตร', '1/4', '0.9'];
      }

      final sql = """
        SELECT id, barcode, name, retailPrice, stockQuantity, unitId
        FROM product
        WHERE isActive = 1 
          AND retailPrice > 0
          AND (name LIKE '%เบเยอร์%' OR name LIKE '%beger%' OR name LIKE '%Beger%')
          AND (name LIKE '%2in1%' OR name LIKE '%2 in 1%' OR name LIKE '%ทูอินวัน%')
          AND (
            LOWER(name) LIKE :code1 
            OR LOWER(name) LIKE :code2 
            OR LOWER(name) LIKE :code3 
            OR barcode = :exactCode
          )
        ORDER BY 
          (LOWER(name) LIKE '%2in1%') DESC,
          (LOWER(name) LIKE '%คูล2in1%' OR LOWER(name) LIKE '%cool 2in1%') DESC,
          stockQuantity DESC,
          id DESC
        LIMIT 20
      """;

      final results = await conn.execute(sql, {
        'code1': '%${cleanCode.toLowerCase()}%',
        'code2': '%${altCodeWithSpace.toLowerCase()}%',
        'code3': '%${altCodeNoHyphen.toLowerCase()}%',
        'exactCode': code,
      });

      Map<String, dynamic>? matchedProduct;

      for (final row in results.rows) {
        final m = row.assoc();
        final nameLower = (m['name'] ?? '').toLowerCase();

        bool matchesSize = false;
        if (sizeKeywords.isNotEmpty) {
          for (final kw in sizeKeywords) {
            if (nameLower.contains(kw.toLowerCase())) {
              matchesSize = true;
              break;
            }
          }
        } else {
          matchesSize = true;
        }

        if (matchesSize && sizeExcludeKeywords.isNotEmpty) {
          for (final ex in sizeExcludeKeywords) {
            if (nameLower.contains(ex.toLowerCase())) {
              matchesSize = false;
              break;
            }
          }
        }

        if (matchesSize) {
          matchedProduct = {
            'id': int.parse(m['id']!),
            'barcode': m['barcode'] ?? '',
            'name': m['name'] ?? '',
            'price': double.tryParse(m['retailPrice']?.toString() ?? '0') ?? 0.0,
            'stock': double.tryParse(m['stockQuantity']?.toString() ?? '0') ?? 0.0,
          };
          break;
        }
      }

      if (matchedProduct != null && matchedProduct['price'] > 0) {
        return Response.ok(
          jsonEncode({
            'status': 'success',
            'found': true,
            'product': matchedProduct,
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      return Response.ok(
        jsonEncode({
          'status': 'success',
          'found': false,
          'product': null,
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (e) {
      stderr.writeln('❌ Paint lookup error: $e');
      return Response.ok(
        jsonEncode({
          'status': 'error',
          'found': false,
          'message': e.toString(),
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  // GET /api/v1/shop/metal-sheet-options
  Future<Response> _getMetalSheetOptions(Request request) async {
    try {
      final conn = await DbConfig().connection;
      final results = await conn.execute(
        "SELECT id, barcode, name, retailPrice, stockQuantity "
        "FROM product "
        "WHERE barcode IN ('MS-760-AZ030', 'MS-760-AZ035', 'MS-760-COL035', 'MS-760-COL040', 'MS-OPT-PE5MM', 'MS-OPT-PU25MM') "
        "  AND isActive = 1 "
        "ORDER BY id ASC"
      );

      final Map<String, dynamic> options = {};
      for (final row in results.rows) {
        final m = row.assoc();
        final barcode = m['barcode'] ?? '';
        final price = double.tryParse(m['retailPrice']?.toString() ?? '0') ?? 0.0;
        options[barcode] = {
          'id': int.parse(m['id']!),
          'barcode': barcode,
          'name': m['name'],
          'price': price,
          'stock': double.tryParse(m['stockQuantity']?.toString() ?? '0') ?? 0.0,
        };
      }

      return Response.ok(
        jsonEncode({
          'status': 'success',
          'data': options,
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (e) {
      stderr.writeln('❌ Metal sheet options error: $e');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': e.toString(),
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  // POST /api/v1/shop/phone-login
  Future<Response> _phoneLogin(Request request) async {
    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final rawPhone = (data['phone'] ?? '').toString().trim();
      final inputPin = (data['pin'] ?? '').toString().trim();
      final cleanPhone = rawPhone.replaceAll(RegExp(r'[^0-9]'), '');

      final now = DateTime.now();
      final tracker = _failedLogins[cleanPhone];
      if (tracker != null && tracker.lockedUntil.isAfter(now)) {
        final remainingMinutes =
            tracker.lockedUntil.difference(now).inMinutes + 1;
        return Response.ok(
          jsonEncode({
            'status': 'error',
            'code': 'ACCOUNT_LOCKED',
            'message':
                'ใส่รหัส PIN ผิดเกิน 5 ครั้ง บัญชีถูกล็อคชั่วคราว กรุณารอ $remainingMinutes นาทีก่อนลองใหม่อีกครั้งครับ',
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      if (cleanPhone.length < 8) {
        return Response.badRequest(
          body: jsonEncode({
            'status': 'error',
            'message': 'กรุณาระบุเบอร์โทรศัพท์ให้ถูกต้อง',
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      if (inputPin.isEmpty) {
        return Response.ok(
          jsonEncode({
            'status': 'error',
            'code': 'PIN_REQUIRED',
            'message': 'กรุณากรอกรหัส PIN (รหัสเริ่มต้นคือเลขท้าย 4 ตัวของเบอร์โทรศัพท์)',
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      final conn = await DbConfig().connection;
      final results = await conn.execute(
        '''SELECT c.id, c.memberCode, c.firstName, c.lastName, c.phone,
                  c.address, c.shippingAddress, c.line_display_name,
                  c.line_picture_url, c.tierId, c.pin_code,
                  COALESCE(c.distanceKm, 0.0) AS distanceKm,
                  COALESCE(t.name, 'ลูกค้าทั่วไป') AS member_tier,
                  COALESCE(t.loyaltySegment, 'CUSTOMER') AS loyalty_segment
           FROM customer c
           LEFT JOIN member_tier t ON c.tierId = t.id
           WHERE (REPLACE(REPLACE(c.phone, '-', ''), ' ', '') LIKE :phone OR c.phone = :rawPhone)
             AND (c.isDeleted = 0 OR c.isDeleted IS NULL)
           ORDER BY c.id DESC LIMIT 1''',
        {
          'phone': '%$cleanPhone%',
          'rawPhone': rawPhone,
        },
      );

      if (results.rows.isEmpty) {
        return Response.ok(
          jsonEncode({
            'status': 'success',
            'exists': false,
            'message': 'ไม่พบข้อมูลสมาชิกร้านจากเบอร์โทรนี้',
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      final row = results.rows.first.assoc();
      final savedPin = (row['pin_code'] ?? '').toString().trim();
      final defaultPin = cleanPhone.length >= 4
          ? cleanPhone.substring(cleanPhone.length - 4)
          : cleanPhone;
      final expectedPin = savedPin.isNotEmpty ? savedPin : defaultPin;

      if (inputPin != expectedPin) {
        final tr = _failedLogins.putIfAbsent(
            cleanPhone, () => _LoginAttemptTracker());
        tr.failedAttempts++;
        if (tr.failedAttempts >= 5) {
          tr.lockedUntil = now.add(const Duration(minutes: 10));
          return Response.ok(
            jsonEncode({
              'status': 'error',
              'code': 'ACCOUNT_LOCKED',
              'message':
                  'ใส่รหัส PIN ผิดเกิน 5 ครั้ง บัญชีถูกล็อคชั่วคราว 10 นาทีเพื่อความปลอดภัยครับ',
            }),
            headers: {'Content-Type': 'application/json; charset=utf-8'},
          );
        }
        final attemptsLeft = 5 - tr.failedAttempts;
        return Response.ok(
          jsonEncode({
            'status': 'error',
            'code': 'INVALID_PIN',
            'message':
                'รหัส PIN ไม่ถูกต้อง (เหลือโอกาสลองอีก $attemptsLeft ครั้งครับ)',
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      // PIN ถูกต้อง ล้างประวัติการใส่ผิด
      _failedLogins.remove(cleanPhone);

      final customerId = int.parse(row['id']!);

      // 🔗 Auto-Link LINE Account with this Customer Record ONLY if cryptographically verified
      final identity = request.context[lineIdentityContextKey];
      final lineSubject = (identity is LineIdentity) ? identity.subject : '';
      final lineDisplayName = (identity is LineIdentity)
          ? (identity.displayName ?? (data['lineDisplayName'] ?? '').toString().trim())
          : '';
      final linePictureUrl = (identity is LineIdentity)
          ? (identity.pictureUrl ?? (data['linePictureUrl'] ?? '').toString().trim())
          : '';

      if (lineSubject.isNotEmpty) {
        try {
          await conn.execute(
            '''INSERT INTO customer_identity_owner (provider, subject, customer_id)
               VALUES ('LINE', :subject, :customerId)
               ON DUPLICATE KEY UPDATE customer_id = :customerId''',
            {'subject': lineSubject, 'customerId': customerId},
          );
          await conn.execute(
            '''UPDATE customer 
               SET line_user_id = :subject,
                   line_display_name = COALESCE(NULLIF(:displayName, ''), line_display_name),
                   line_picture_url = COALESCE(NULLIF(:picUrl, ''), line_picture_url)
               WHERE id = :customerId''',
            {
              'subject': lineSubject,
              'displayName': lineDisplayName,
              'picUrl': linePictureUrl,
              'customerId': customerId,
            },
          );
          stderr.writeln('🔗 [ShopController] Successfully linked LINE ($lineSubject) to Customer #$customerId (${row['firstName']})');
        } catch (linkErr) {
          stderr.writeln('⚠️ [ShopController] Failed to auto-link LINE: $linkErr');
        }
      }

      final customer = await _memberTierService.memberProfileByCustomerId(
        customerId,
        connection: conn,
      );

      if (customer == null) {
        return Response.ok(
          jsonEncode({
            'status': 'success',
            'exists': false,
            'message': 'ไม่พบข้อมูลสมาชิกร้าน',
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      return Response.ok(
        jsonEncode({
          'status': 'success',
          'exists': true,
          'customer': customer,
          'linkedLine': lineSubject.isNotEmpty,
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (e) {
      stderr.writeln('❌ Phone login error: $e');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': e.toString(),
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  // POST /api/v1/shop/register
  Future<Response> _registerMember(Request request) async {
    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final name = (data['name'] ?? '').toString().trim();
      final rawPhone = (data['phone'] ?? '').toString().trim();
      final cleanPhone = rawPhone.replaceAll(RegExp(r'[^0-9]'), '');
      final rawPin = (data['pin'] ?? '').toString().trim();
      final address = (data['address'] ?? '').toString().trim();

      if (name.isEmpty) {
        return Response.ok(
          jsonEncode({
            'status': 'error',
            'code': 'NAME_REQUIRED',
            'message': 'กรุณาระบุชื่อ-นามสกุล',
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      if (cleanPhone.length < 9) {
        return Response.ok(
          jsonEncode({
            'status': 'error',
            'code': 'INVALID_PHONE',
            'message': 'กรุณาระบุเบอร์โทรศัพท์ให้ถูกต้อง (9-10 หลัก)',
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      // บังคับต้องกำหนดรหัส PIN 4-6 หลักตั้งแต่ครั้งแรก
      if (rawPin.isEmpty || !RegExp(r'^[0-9]{4,6}$').hasMatch(rawPin)) {
        return Response.ok(
          jsonEncode({
            'status': 'error',
            'code': 'PIN_REQUIRED',
            'message': 'กรุณากำหนดรหัส PIN ตัวเลข 4 ถึง 6 หลักเพื่อความปลอดภัยของบัญชีครับ',
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      final conn = await DbConfig().connection;

      // 1. Check if phone already exists
      final existing = await conn.execute(
        '''SELECT id, firstName, phone FROM customer
           WHERE (REPLACE(REPLACE(phone, '-', ''), ' ', '') LIKE :phone OR phone = :rawPhone)
             AND (isDeleted = 0 OR isDeleted IS NULL)
           LIMIT 1''',
        {'phone': '%$cleanPhone%', 'rawPhone': rawPhone},
      );

      if (existing.rows.isNotEmpty) {
        final exRow = existing.rows.first.assoc();
        return Response.ok(
          jsonEncode({
            'status': 'error',
            'code': 'PHONE_EXISTS',
            'message': 'เบอร์โทรนี้เคยลงทะเบียนไว้แล้วในชื่อ "${exRow['firstName']}" ครับ กรุณาเลือก "เชื่อมโยงเบอร์เดิม" เพื่อเข้าสู่ระบบได้ทันที',
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      // 2. Generate Member Code
      final lastCust = await conn.execute(
        'SELECT id FROM customer ORDER BY id DESC LIMIT 1',
      );
      int nextId = 1;
      if (lastCust.rows.isNotEmpty) {
        nextId = (int.tryParse(lastCust.rows.first.assoc()['id']?.toString() ?? '') ?? 0) + 1;
      }
      final memberCode = 'MB${nextId.toString().padLeft(5, '0')}';
      final pinToSave = rawPin;

      // 3. Extract LINE info ONLY if cryptographically verified
      final identity = request.context[lineIdentityContextKey];
      final lineSubject = (identity is LineIdentity) ? identity.subject : '';
      final lineDisplayName = (identity is LineIdentity)
          ? (identity.displayName ?? (data['lineDisplayName'] ?? '').toString().trim())
          : '';
      final linePictureUrl = (identity is LineIdentity)
          ? (identity.pictureUrl ?? (data['linePictureUrl'] ?? '').toString().trim())
          : '';

      // 4. Insert Customer Record
      final insertRes = await conn.execute(
        '''INSERT INTO customer (
             memberCode, firstName, lastName, phone, address,
             tierId, pin_code, line_user_id, line_display_name, line_picture_url,
             createdAt, updatedAt, isDeleted
           ) VALUES (
             :code, :name, '', :phone, :address,
             1, :pin, :lineId, :lineName, :linePic,
             NOW(), NOW(), 0
           )''',
        {
          'code': memberCode,
          'name': name,
          'phone': rawPhone,
          'address': address,
          'pin': pinToSave,
          'lineId': lineSubject.isNotEmpty ? lineSubject : null,
          'lineName': lineDisplayName.isNotEmpty ? lineDisplayName : null,
          'linePic': linePictureUrl.isNotEmpty ? linePictureUrl : null,
        },
      );

      final newCustomerId = insertRes.lastInsertID.toInt();

      // 5. Link Identity Owner if LINE ID is present
      if (lineSubject.isNotEmpty && newCustomerId > 0) {
        await conn.execute(
          '''INSERT INTO customer_identity_owner (provider, subject, customer_id)
             VALUES ('LINE', :subject, :customerId)
             ON DUPLICATE KEY UPDATE customer_id = :customerId''',
          {'subject': lineSubject, 'customerId': newCustomerId},
        );
      }

      final customer = await _memberTierService.memberProfileByCustomerId(
        newCustomerId,
        connection: conn,
      );

      return Response.ok(
        jsonEncode({
          'status': 'success',
          'exists': true,
          'message': 'สมัครสมาชิกและเชื่อมโยงบัญชีเรียบร้อยแล้ว',
          'customer': customer,
          'linkedLine': lineSubject.isNotEmpty,
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (e) {
      stderr.writeln('❌ Register member error: $e');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': e.toString(),
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  // POST /api/v1/shop/change-pin
  Future<Response> _changePin(Request request) async {
    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final rawPhone = (data['phone'] ?? '').toString().trim();
      final cleanPhone = rawPhone.replaceAll(RegExp(r'[^0-9]'), '');
      final currentPin = (data['currentPin'] ?? '').toString().trim();
      final newPin = (data['newPin'] ?? '').toString().trim();

      if (cleanPhone.length < 8) {
        return Response.badRequest(
          body: jsonEncode({'status': 'error', 'message': 'กรุณาระบุเบอร์โทรศัพท์ให้ถูกต้อง'}),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      if (!RegExp(r'^[0-9]{4,6}$').hasMatch(newPin)) {
        return Response.ok(
          jsonEncode({
            'status': 'error',
            'code': 'INVALID_NEW_PIN_FORMAT',
            'message': 'รหัส PIN ใหม่ต้องเป็นตัวเลข 4 ถึง 6 หลักครับ',
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      final conn = await DbConfig().connection;
      final results = await conn.execute(
        '''SELECT id, phone, pin_code FROM customer
           WHERE (REPLACE(REPLACE(phone, '-', ''), ' ', '') LIKE :phone OR phone = :rawPhone)
             AND (isDeleted = 0 OR isDeleted IS NULL)
           ORDER BY id DESC LIMIT 1''',
        {'phone': '%$cleanPhone%', 'rawPhone': rawPhone},
      );

      if (results.rows.isEmpty) {
        return Response.ok(
          jsonEncode({'status': 'error', 'message': 'ไม่พบข้อมูลสมาชิกในระบบ'}),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      final row = results.rows.first.assoc();
      final savedPin = (row['pin_code'] ?? '').toString().trim();
      final defaultPin = cleanPhone.length >= 4 ? cleanPhone.substring(cleanPhone.length - 4) : cleanPhone;
      final expectedPin = savedPin.isNotEmpty ? savedPin : defaultPin;

      final customerId = int.parse(row['id']!);

      // ตรวจสอบความถูกต้องของสิทธิ์:
      // อนุญาตให้ข้ามการตรวจสอบ currentPin ได้ก็ต่อเมื่อ LINE Identity นั้น
      // เป็นเจ้าของบัญชีลูกค้านี้จริงในระบบ (ผูกใน customer_identity_owner หรือ customer.line_user_id)
      final identity = request.context[lineIdentityContextKey];
      final isLineVerified = identity is LineIdentity;
      bool isVerifiedAccountOwner = false;

      if (isLineVerified) {
        final lineSub = identity.subject;
        final ownerCheck = await conn.execute(
          '''SELECT 1 FROM customer_identity_owner 
             WHERE provider = 'LINE' AND subject = :sub AND customer_id = :cid
             UNION
             SELECT 1 FROM customer WHERE id = :cid AND line_user_id = :sub
             LIMIT 1''',
          {'sub': lineSub, 'cid': customerId},
        );
        isVerifiedAccountOwner = ownerCheck.rows.isNotEmpty;
      }

      // หากไม่ใช่เจ้าของ LINE ที่ยืนยันตัวตนแล้ว จะต้องตรวจ currentPin ให้ตรงเสมอ
      if (!isVerifiedAccountOwner && currentPin != expectedPin) {
        return Response.ok(
          jsonEncode({
            'status': 'error',
            'code': 'INVALID_CURRENT_PIN',
            'message': 'รหัส PIN เดิมไม่ถูกต้องครับ',
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      await conn.execute(
        'UPDATE customer SET pin_code = :newPin WHERE id = :id',
        {'newPin': newPin, 'id': customerId},
      );

      return Response.ok(
        jsonEncode({
          'status': 'success',
          'message': 'เปลี่ยนรหัส PIN เรียบร้อยแล้วครับ สามารถใช้รหัสใหม่ล็อกอินได้ทันที',
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (e) {
      stderr.writeln('❌ Change PIN error: $e');
      return Response.internalServerError(
        body: jsonEncode({'status': 'error', 'message': e.toString()}),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }
}


