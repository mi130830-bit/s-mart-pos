import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../db_config.dart';
import 'dart:io';
import '../services/customer_location_identity.dart';

class CustomerController {
  CustomerController({Future<dynamic> Function()? connectionFactory})
      : _connectionFactory = connectionFactory ?? (() => DbConfig().connection);
  final Future<dynamic> Function() _connectionFactory;
  Router get router {
    final router = Router();
    router.get('/', _getCustomers);
    router.get('/search', _searchCustomers);
    router.post('/<id>/location', _updateCustomerLocation);
    router.post('/delivery-location', (Request r) => _updateCustomerLocation(r, 'delivery'));
    return router;
  }

  // Helper to standardize Customer JSON
  Map<String, dynamic> _mapCustomer(Map<String, dynamic> data) {
    // Helper to safely get string from multiple possible keys
    String getString(List<String> keys) {
      for (final key in keys) {
        if (data[key] != null) return data[key].toString();
      }
      return '';
    }

    final fname = getString(['firstName', 'first_name', 'firstname']);
    final lname = getString(['lastName', 'last_name', 'lastname']);
    String fullName = '$fname $lname'.trim();

    final lineName = getString([
      'lineDisplayName',
      'line_display_name',
      'linedisplayname',
    ]);

    // Fallback: If no name, use Line Display Name
    if (fullName.isEmpty && lineName.isNotEmpty) {
      fullName = lineName;
    }

    return {
      'id': data['id'],
      'code': getString(['memberCode', 'member_code', 'membercode']),
      'firstName': fname,
      'lastName': lname,
      'name': fullName.isEmpty ? 'Unknown' : fullName,
      'phone': getString(['phone']),
      'address': getString(['address']),
      'lineUserId': getString(['lineUserId', 'line_user_id', 'lineuserid']),
      'lineDisplayName': lineName,
      'linePictureUrl': getString([
        'linePictureUrl',
        'line_picture_url',
        'linepictureurl',
      ]),
      'gpsLocation': getString([
        'gpsLocation',
        'gps_location',
        'gpslocation',
      ]),
      'distanceKm': data['distanceKm'] != null
          ? (double.tryParse(data['distanceKm'].toString()) ?? 0.0)
          : (data['distance_km'] != null
              ? (double.tryParse(data['distance_km'].toString()) ?? 0.0)
              : 0.0),
    };
  }

  static const Set<String> _customerListAllowedRoles = {
    'admin',
    'manager',
    'owner',
    'cashier',
  };

  // GET /api/v1/customers?page=1&limit=20
  Future<Response> _getCustomers(Request request) async {
    try {
      final user = request.context['user'];
      final rawRole = user is Map ? user['role']?.toString().trim().toLowerCase() : null;
      final role = (rawRole == 'requester' || rawRole == 'office') ? 'cashier' : rawRole;
      if (role == null || !_customerListAllowedRoles.contains(role)) {
        return Response.forbidden(
          jsonEncode({'error': 'Insufficient role'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final params = request.url.queryParameters;
      final page = (int.tryParse(params['page'] ?? '1') ?? 1)
          .clamp(1, 10000)
          .toInt();
      final limit = (int.tryParse(params['limit'] ?? '20') ?? 20)
          .clamp(1, 100)
          .toInt();
      final offset = (page - 1) * limit;

      final conn = await DbConfig().connection;

      // Updated SQL to include Line Display Name & Picture & GPS
      final sql = '''
        SELECT id, memberCode, firstName, lastName, phone, address, 
               line_user_id, line_display_name, line_picture_url,
               gpsLocation, distanceKm
        FROM customer 
        WHERE isDeleted = 0
        ORDER BY firstName 
        LIMIT :limit OFFSET :offset
      ''';

      stdout.writeln('🔍 API: Fetching customers (Page $page, Limit $limit)...');
      final result = await conn.execute(sql, {'limit': limit, 'offset': offset});

      final List<Map<String, dynamic>> customers = result.rows
          .map((row) => _mapCustomer(row.assoc()))
          .toList();

      return Response.ok(
        jsonEncode(customers),
        headers: {'content-type': 'application/json'},
      );
    } catch (e, stack) {
      stdout.writeln('❌ API Error (Get Customers): $e');
      stdout.writeln(stack);
      return Response.internalServerError(
        body: jsonEncode({'error': 'Unable to load customers'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  // GET /api/v1/customers/search?q=keyword
  Future<Response> _searchCustomers(Request request) async {
    try {
      final params = request.url.queryParameters;
      final query = (params['q'] ?? '').trim();

      if (query.length < 2) {
        return Response.ok(
          jsonEncode([]),
          headers: {'content-type': 'application/json'},
        );
      }

      final conn = await DbConfig().connection;
      // Search by firstName, lastName, phone, memberCode OR Line Display Name
      final sql = '''
        SELECT id, memberCode, firstName, lastName, phone, address, 
               line_user_id, line_display_name, line_picture_url,
               gpsLocation, distanceKm
        FROM customer 
        WHERE isDeleted = 0 
        AND (
          firstName LIKE :q OR 
          lastName LIKE :q OR 
          phone LIKE :q OR 
          memberCode LIKE :q OR 
          line_display_name LIKE :q
        )
        LIMIT 20
      ''';

      stdout.writeln('🔍 API: Searching customers...');
      final result = await conn.execute(sql, {'q': '%$query%'});

      final List<Map<String, dynamic>> customers = result.rows
          .map((row) => _mapCustomer(row.assoc()))
          .toList();

      return Response.ok(
        jsonEncode(customers),
        headers: {'content-type': 'application/json'},
      );
    } catch (e, stack) {
      stdout.writeln('❌ API Error (Search Customers): $e');
      stdout.writeln(stack);
      return Response.internalServerError(
        body: jsonEncode({'error': 'Unable to search customers'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  // POST /api/v1/customers/<id>/location
  Future<Response> _updateCustomerLocation(Request request, String id) async {
    try {
      final bodyStr = await request.readAsString();
      final data = jsonDecode(bodyStr) as Map<String, dynamic>;
      final conn = await _connectionFactory();
      final int? customerId;
      if (id == 'delivery') {
        final orderId = data['order_id'] == null ? null : int.tryParse('${data['order_id']}');
        if (data['order_id'] != null && (orderId == null || orderId <= 0)) {
          return Response.badRequest(body: 'Invalid order ID');
        }
        customerId = await resolveDeliveryCustomer(conn,
            orderId: orderId, firebaseUid: data['firebase_uid']?.toString());
      } else {
        customerId = int.tryParse(id);
      }
      if (customerId == null || customerId <= 0) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Customer identity is missing or ambiguous'}),
          headers: {'content-type': 'application/json'},
        );
      }

      String? location =
          data['gpsLocation']?.toString() ?? data['location']?.toString();
      final lat = data['lat'] ?? data['latitude'];
      final lng = data['lng'] ?? data['longitude'];
      if ((location == null || location.isEmpty) && lat != null && lng != null) {
        location = '$lat,$lng';
      }

      final distanceKm = data['distanceKm'] != null
          ? double.tryParse(data['distanceKm'].toString())
          : (data['distance_km'] != null
              ? double.tryParse(data['distance_km'].toString())
              : null);

      if (location == null || location.trim().isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Missing location data'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final parts = location.split(',');
      final latitude = parts.length == 2 ? double.tryParse(parts[0].trim()) : null;
      final longitude = parts.length == 2 ? double.tryParse(parts[1].trim()) : null;
      if (latitude == null || longitude == null || !latitude.isFinite || !longitude.isFinite ||
          latitude.abs() > 90 || longitude.abs() > 180 ||
          (distanceKm != null && (!distanceKm.isFinite || distanceKm < 0))) {
        return Response.badRequest(body: 'Invalid location');
      }
      final exists = await conn.execute(
          'SELECT id FROM customer WHERE id = :id AND isDeleted = 0', {'id': customerId});
      if (exists.rows.isEmpty) return Response.notFound('Customer not found');
      await conn.execute(
        '''
        UPDATE customer 
        SET gpsLocation = :loc,
            distanceKm = COALESCE(:distanceKm, distanceKm),
            updatedAt = NOW()
        WHERE id = :id AND isDeleted = 0
        ''',
        {
          'id': customerId,
          'loc': location.trim(),
          'distanceKm': distanceKm,
        },
      );

      stdout.writeln(
          '📍 API: Updated customer $customerId location to $location (distance: $distanceKm km)');

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Location updated successfully',
          'customerId': customerId,
          'gpsLocation': location.trim(),
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e, stack) {
      stdout.writeln('❌ API Error (Update Customer Location): $e');
      stdout.writeln(stack);
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to update customer location'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }
}
