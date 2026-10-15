import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../db_config.dart';
import 'dart:io';

class CustomerController {
  Router get router {
    final router = Router();
    router.get('/', _getCustomers);
    router.get('/search', _searchCustomers);
    router.post('/<id>/location', _updateCustomerLocation);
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

  // GET /api/v1/customers?page=1&limit=20
  Future<Response> _getCustomers(Request request) async {
    try {
      final params = request.url.queryParameters;
      final page = int.tryParse(params['page'] ?? '1') ?? 1;
      final limit = int.tryParse(params['limit'] ?? '20') ?? 20;
      final offset = (page - 1) * limit;

      final conn = await DbConfig().connection;

      // Updated SQL to include Line Display Name & Picture & GPS
      final sql =
          '''
        SELECT id, memberCode, firstName, lastName, phone, address, 
               line_user_id, line_display_name, line_picture_url,
               gpsLocation, distanceKm
        FROM customer 
        WHERE isDeleted = 0
        ORDER BY firstName 
        LIMIT $limit OFFSET $offset
      ''';

      stdout.writeln('🔍 API: Fetching customers (Page $page)...');
      final result = await conn.execute(sql);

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
        body: jsonEncode({'error': 'Failed to fetch customers: $e'}),
      );
    }
  }

  // GET /api/v1/customers/search?q=keyword
  Future<Response> _searchCustomers(Request request) async {
    try {
      final params = request.url.queryParameters;
      final query = params['q'] ?? '';

      if (query.isEmpty) {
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

      stdout.writeln('🔍 API: Searching customers for "$query"...');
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
        body: jsonEncode({'error': 'Search failed: $e'}),
      );
    }
  }

  // POST /api/v1/customers/<id>/location
  Future<Response> _updateCustomerLocation(Request request, String id) async {
    try {
      final customerId = int.tryParse(id);
      if (customerId == null || customerId <= 0) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Invalid customer id'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final bodyStr = await request.readAsString();
      final data = jsonDecode(bodyStr) as Map<String, dynamic>;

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

      final conn = await DbConfig().connection;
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
        body: jsonEncode({'error': 'Failed to update customer location: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }
}
