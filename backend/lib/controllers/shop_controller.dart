import 'dart:convert';
import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../db_config.dart';
import '../services/line_service.dart';
import '../middlewares/liff_auth_middleware.dart';
import '../middlewares/ip_rate_limiter.dart';
import '../services/line_identity_service.dart';
import '../services/member_tier_service.dart';
import '../services/online_order_service.dart';
import '../services/shop_catalog_service.dart';
import '../services/member_phone_auth_service.dart';
import '../services/member_session_service.dart';
import '../services/membership_service.dart';

part 'shop_member_order_handlers.dart';
part 'shop_paint_auth_handlers.dart';

class ShopController {
  final MemberTierService _memberTierService = MemberTierService();
  final OnlineOrderService _onlineOrderService = OnlineOrderService();
  final ShopCatalogService _catalogService = ShopCatalogService();

  Router get adminRouter {
    final router = Router();
    router.get('/featured', _getAdminFeatured);
    router.put('/featured', _saveAdminFeatured);
    router.get('/orders', (Request r) => _listOrders(r));
    router.put('/orders/<id>/status', (Request r, String id) => _updateOrderStatus(r, id));
    return router;
  }

  Router get publicRouter {
    final router = Router();
    router.get('/info', _getShopInfo);
    router.get(
      '/products',
      optionalLiffAuthMiddleware()(_catalogResponse(_getProducts)),
    );
    router.get('/categories', _getCategories);
    router.get(
      '/featured',
      optionalLiffAuthMiddleware()(_catalogResponse(_getFeaturedProducts)),
    );
    router.get(
      '/paint-lookup',
      optionalLiffAuthMiddleware()(_catalogResponse((r) => _lookupPaintProduct(r))),
    );
    router.get(
      '/metal-sheet-options',
      optionalLiffAuthMiddleware()(_catalogResponse((r) => _getMetalSheetOptions(r))),
    );
    final loginLimiter = ipRateLimitMiddleware(
      maxRequests: 20,
      window: const Duration(minutes: 5),
    );
    final registerLimiter = ipRateLimitMiddleware(
      maxRequests: 10,
      window: const Duration(minutes: 15),
    );
    final changePinLimiter = ipRateLimitMiddleware(
      maxRequests: 10,
      window: const Duration(minutes: 15),
    );
    router.post(
      '/phone-login',
      loginLimiter(optionalLiffAuthMiddleware()((r) => _phoneLogin(r))),
    );
    router.post(
      '/register',
      registerLimiter(optionalLiffAuthMiddleware()((r) => _registerMember(r))),
    );
    router.post(
      '/change-pin',
      changePinLimiter(optionalLiffAuthMiddleware()((r) => _changePin(r))),
    );
    router.post('/orders', optionalLiffAuthMiddleware()((r) => _createOrder(r)));
    router.post('/checkout', optionalLiffAuthMiddleware()((r) => _createOrder(r)));
    return router;
  }

  Router get memberRouter {
    final router = Router();
    router.get('/me', (Request r) => _getCustomerProfile(r));
    router.post('/logout', (Request r) => _logout(r));
    router.get('/orders', (Request r) => _getMemberOrders(r));
    router.put('/address', (Request r) => _updateMemberAddress(r));
    router.post('/address', (Request r) => _updateMemberAddress(r));
    router.put('/profile', (Request r) => _updateMemberProfile(r));
    router.post('/profile', (Request r) => _updateMemberProfile(r));
    return router;
  }

  Handler _catalogResponse(Handler handler) => (request) async {
    final identity = request.context[lineIdentityContextKey];
    final profile = identity is LineIdentity
        ? await _memberTierService.memberProfile(
            identity.subject,
            authenticatedCustomerId: identity.customerId,
          )
        : null;
    final response = await handler(request);
    if (profile != null && profile['canViewPrice'] == true) {
      return response.change(headers: {'cache-control': 'private, no-store'});
    }
    if (response.statusCode != 200) return response;
    dynamic redact(dynamic value) {
      if (value is List) return value.map(redact).toList();
      if (value is Map) {
        return {
          for (final entry in value.entries)
            if (!RegExp(
              'price|cost|total|discount',
              caseSensitive: false,
            ).hasMatch(entry.key.toString()))
              entry.key: redact(entry.value),
        };
      }
      return value;
    }

    return Response.ok(
      jsonEncode(redact(jsonDecode(await response.readAsString()))),
      headers: {
        'content-type': 'application/json',
        'cache-control': 'private, no-store',
      },
    );
  };

  bool _isAdmin(Request request) {
    final user = request.context['user'];
    if (user is! Map) return false;
    final rawRole = user['role']?.toString().trim().toLowerCase();
    final role = rawRole == 'requester' ? 'cashier' : rawRole;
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
      stderr.writeln('❌ Error fetching admin featured: $e');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': 'Unable to load featured config',
        }),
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
        body: jsonEncode({
          'status': 'error',
          'message': 'Invalid featured config payload',
        }),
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
      final String? query =
          params['q']?.trim() ??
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
            'address':
                map['shop_address'] ??
                'จำหน่ายวัสดุก่อสร้าง อุปกรณ์ไฟฟ้าและประปา',
            'shortAddress': map['shop_short_address'] ?? '',
            'phone': map['shop_phone'] ?? '085-1377402, 086-1991923',
            'taxId': map['shop_tax_id'] ?? '',
            'footer': map['shop_footer'] ?? 'ขอบคุณที่ใช้บริการ',
            'latitude':
                double.tryParse(map['shop_latitude'] ?? '') ?? 16.160189,
            'longitude':
                double.tryParse(map['shop_longitude'] ?? '') ?? 100.802307,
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

      final categories = await _catalogService.getCategoriesData(
        showAll: showAll,
      );

      return Response.ok(
        jsonEncode({'status': 'success', 'data': categories}),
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
}
