import 'dart:convert';
import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../db_config.dart';
import '../middlewares/role_middleware.dart';

/// VehicleController — จัดการข้อมูลรถยนต์ประจำร้านจาก MySQL (vehicle_settings)
/// เป็น Single Source of Truth แทนการใช้ Firestore 'cars'
class VehicleController {
  Router get router {
    final router = Router();
    router.get('/', _getVehicles);
    final adminOnly = requireRoles({'admin'});
    router.post('/', adminOnly(_addVehicle));
    router.put('/<id>', (Request request, String id) =>
        adminOnly((r) => _updateVehicle(r, id))(request));
    router.delete('/<id>', (Request request, String id) =>
        adminOnly((r) => _deleteVehicle(r, id))(request));
    return router;
  }

  // GET /api/v1/vehicles
  Future<Response> _getVehicles(Request request) async {
    try {
      final conn = await DbConfig().connection;
      final sql = '''
        SELECT id, vehicle_plate, vehicle_type, fuel_efficiency, note
        FROM vehicle_settings
        ORDER BY id ASC
      ''';

      final result = await conn.execute(sql);
      final List<Map<String, dynamic>> vehicles = [];

      for (final row in result.rows) {
        final data = row.assoc();
        final plate = data['vehicle_plate']?.toString() ?? '';
        final type = data['vehicle_type']?.toString() ?? '';
        final name = type.isNotEmpty ? type : 'รถทะเบียน $plate';

        vehicles.add({
          'id': data['id'].toString(),
          'name': name,
          'licensePlate': plate,
          'vehicle_plate': plate,
          'vehicle_type': type,
          'fuel_efficiency': data['fuel_efficiency'] != null
              ? double.tryParse(data['fuel_efficiency'].toString()) ?? 7.0
              : 7.0,
          'note': data['note'] ?? '',
          'isAvailable': true,
        });
      }

      stdout.writeln('🚚 API: Fetched ${vehicles.length} vehicles from MySQL');
      return Response.ok(
        jsonEncode({'vehicles': vehicles, 'cars': vehicles}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e, stack) {
      stdout.writeln('❌ API Error (Get Vehicles): $e\n$stack');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to fetch vehicles: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  // POST /api/v1/vehicles
  Future<Response> _addVehicle(Request request) async {
    try {
      final body = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final plate = (body['licensePlate'] ?? body['vehicle_plate'] ?? '').toString().trim();
      final type = (body['name'] ?? body['vehicle_type'] ?? '').toString().trim();

      if (plate.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'License plate is required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final conn = await DbConfig().connection;
      final result = await conn.execute(
        '''
        INSERT INTO vehicle_settings (vehicle_plate, vehicle_type, fuel_efficiency, note)
        VALUES (:plate, :type, 7.0, :note)
        ON DUPLICATE KEY UPDATE vehicle_type = VALUES(vehicle_type)
        ''',
        {
          'plate': plate,
          'type': type,
          'note': body['note']?.toString(),
        },
      );

      final insertedId = result.lastInsertID.toString();
      stdout.writeln('🚚 API: Added vehicle $type ($plate) with ID $insertedId');

      return Response.ok(
        jsonEncode({
          'success': true,
          'id': insertedId,
          'message': 'Vehicle added successfully',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to add vehicle: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  // PUT /api/v1/vehicles/<id>
  Future<Response> _updateVehicle(Request request, String id) async {
    try {
      final vehicleId = int.tryParse(id);
      if (vehicleId == null || vehicleId <= 0) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Invalid vehicle id'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final body = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final plate = (body['licensePlate'] ?? body['vehicle_plate'] ?? '').toString().trim();
      final type = (body['name'] ?? body['vehicle_type'] ?? '').toString().trim();

      final conn = await DbConfig().connection;
      await conn.execute(
        '''
        UPDATE vehicle_settings
        SET vehicle_plate = COALESCE(NULLIF(:plate, ''), vehicle_plate),
            vehicle_type = COALESCE(NULLIF(:type, ''), vehicle_type),
            updated_at = NOW()
        WHERE id = :id
        ''',
        {
          'id': vehicleId,
          'plate': plate,
          'type': type,
        },
      );

      stdout.writeln('🚚 API: Updated vehicle ID $id ($type, $plate)');
      return Response.ok(
        jsonEncode({'success': true, 'message': 'Vehicle updated successfully'}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to update vehicle: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  // DELETE /api/v1/vehicles/<id>
  Future<Response> _deleteVehicle(Request request, String id) async {
    try {
      final vehicleId = int.tryParse(id);
      if (vehicleId == null || vehicleId <= 0) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Invalid vehicle id'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final conn = await DbConfig().connection;
      await conn.execute('DELETE FROM vehicle_settings WHERE id = :id', {'id': vehicleId});

      stdout.writeln('🚚 API: Deleted vehicle ID $id');
      return Response.ok(
        jsonEncode({'success': true, 'message': 'Vehicle deleted successfully'}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to delete vehicle: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }
}
