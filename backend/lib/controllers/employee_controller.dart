import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../db_config.dart';

class EmployeeController {
  EmployeeController({Future<dynamic> Function()? connectionFactory})
    : _connectionFactory = connectionFactory ?? (() => DbConfig().connection);
  final Future<dynamic> Function() _connectionFactory;
  Router get router {
    final router = Router();
    router.get('/drivers', _getDrivers);
    router.put('/fcm-token', _updateFcmToken);
    return router;
  }

  // ── PUT /employees/fcm-token — บันทึก FCM token หลัง login ────────────────
  Future<Response> _updateFcmToken(Request request) async {
    try {
      final bodyStr = await request.readAsString();
      final data = jsonDecode(bodyStr) as Map<String, dynamic>;
      if (!data.containsKey('fcm_token') ||
          data['fcm_token'] is! String ||
          (data['fcm_token'] as String).length > 255) {
        return Response.badRequest(
          body: jsonEncode({
            'success': false,
            'message': 'Invalid device token',
          }),
        );
      }
      final fcmToken = (data['fcm_token'] as String).trim();
      final remove = data['remove'] == true || fcmToken.isEmpty;

      // ดึง user_id จาก JWT payload ที่ jwtMiddleware inject ไว้ใน context ด้วย key 'user'
      final jwtPayload = request.context['user'] as Map<String, dynamic>?;
      final userId =
          jwtPayload?['id']?.toString() ?? jwtPayload?['sub']?.toString() ?? '';

      if (userId.isEmpty) {
        return Response.forbidden(
          jsonEncode({
            'success': false,
            'message': 'Cannot identify user from token',
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      final conn = await _connectionFactory();
      await conn.execute('START TRANSACTION');
      try {
        final user = await conn.execute(
          'SELECT id FROM user WHERE id = :uid AND isActive = 1 FOR UPDATE',
          {'uid': userId},
        );
        if (user.rows.isEmpty) {
          await conn.execute('ROLLBACK');
          return Response.forbidden('Inactive user');
        }
        if (remove) {
          await conn.execute(
            "UPDATE user SET fcm_token = NULL WHERE id = :uid AND (:token = '' OR fcm_token = :token)",
            {'uid': userId, 'token': fcmToken},
          );
        } else {
          await conn.execute(
            'UPDATE user SET fcm_token = NULL WHERE fcm_token = :token AND id != :uid',
            {'uid': userId, 'token': fcmToken},
          );
          await conn.execute(
            'UPDATE user SET fcm_token = :token WHERE id = :uid',
            {'uid': userId, 'token': fcmToken},
          );
        }
        await conn.execute('COMMIT');
      } catch (_) {
        await conn.execute('ROLLBACK');
        rethrow;
      }

      return Response.ok(
        jsonEncode({'success': true, 'message': 'FCM token updated'}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({
          'success': false,
          'error': 'Failed to update FCM token: $e',
        }),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  Future<Response> _getDrivers(Request request) async {
    try {
      final conn = await DbConfig().connection;

      // ค้นหาพนักงานที่มี role_type = 'DRIVER' หรือที่มีคำว่า driver ใน position
      final result = await conn.execute('''
        SELECT id, user_id, display_name, phone, role_type
        FROM employee_profile
        WHERE is_active = 1 AND (role_type = 'DRIVER' OR LOWER(position) LIKE '%driver%' OR LOWER(position) LIKE '%คนขับ%')
        ORDER BY display_name ASC
        ''');

      final List<Map<String, dynamic>> drivers = [];
      for (final row in result.rows) {
        final employeeId = row.colAt(0);
        final userId = row.colAt(1);
        drivers.add({
          // Account id is canonical for new S-Link assignments. Keep the
          // employee id so existing assignments and HR records remain valid.
          'id': userId ?? employeeId,
          'employee_id': employeeId,
          'name': row.colAt(2),
          'phone': row.colAt(3),
          'role': row.colAt(4),
        });
      }

      return Response.ok(
        jsonEncode({'drivers': drivers}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to fetch drivers: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }
}
