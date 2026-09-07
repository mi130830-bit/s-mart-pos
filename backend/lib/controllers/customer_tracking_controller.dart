import 'dart:convert';
import 'dart:math';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../db_config.dart';
import 'gps_controller.dart';

/// Capability-link API for a customer to view one active delivery only.
/// Supports 3 Live Stages:
/// 1. QUEUED    - In queue waiting for delivery, real-time pending countdown.
/// 2. EN_ROUTE  - Vehicle departed, real-time vehicle GPS tracking.
/// 3. COMPLETED - Delivered, shows POD for 30 minutes before expiring (GPS immediately cut).
class CustomerTrackingController {
  // Add canonical vehicle keys matching GPS tracker identities
  static const Set<String> _customerTrackableVehicleKeys = {
    'รถเครน',
    'ดั้มเล็ก',
    'ดั้มใหญ่',
    'รถดั้มเล็ก',
    'รถดั้มใหญ่',
    'กระบะ',
    'รถกระบะ',
    '4469',
    '2339',
    '0881',
    '5071',
    '8796',
    '8235',
  };

  static final Random _random = Random.secure();
  static Future<void>? _schemaReady;

  Router get router {
    final router = Router();
    router.get('/<token>', _getTracking);
    return router;
  }

  static Future<void> _ensureSchema() {
    return _schemaReady ??= () async {
      final conn = await DbConfig().connection;
      await conn.execute('''
        CREATE TABLE IF NOT EXISTS delivery_tracking_links (
          orderId BIGINT NOT NULL PRIMARY KEY,
          token VARCHAR(96) NOT NULL UNIQUE,
          vehicleKey VARCHAR(128) NOT NULL DEFAULT '',
          active TINYINT(1) NOT NULL DEFAULT 1,
          createdAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
          revokedAt DATETIME NULL
        )
      ''');
    }();
  }

  static String _newToken() {
    const alphabet =
        'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
    return List.generate(48, (_) => alphabet[_random.nextInt(alphabet.length)])
        .join();
  }

  /// Issue a tracking token for an order.
  /// If vehicleKey is empty, token is issued in QUEUED state.
  /// If vehicleKey is supplied later (at departure), vehicleKey is updated.
  static Future<String?> issue({
    required int orderId,
    String vehicleKey = '',
  }) async {
    if (orderId <= 0) return null;
    await _ensureSchema();
    final conn = await DbConfig().connection;
    final existing = await conn.execute(
      'SELECT token, vehicleKey FROM delivery_tracking_links WHERE orderId = :orderId AND active = 1 LIMIT 1',
      {'orderId': orderId},
    );

    final cleanVehicle = vehicleKey.trim();

    if (existing.numOfRows > 0) {
      final curToken = existing.rows.first.colAt(0)?.toString();
      final curVehicle = existing.rows.first.colAt(1)?.toString() ?? '';
      if (cleanVehicle.isNotEmpty && curVehicle != cleanVehicle) {
        await conn.execute(
          'UPDATE delivery_tracking_links SET vehicleKey = :vehicleKey WHERE orderId = :orderId',
          {'vehicleKey': cleanVehicle, 'orderId': orderId},
        );
      }
      return curToken;
    }

    final token = _newToken();
    await conn.execute('''
      INSERT INTO delivery_tracking_links (orderId, token, vehicleKey, active, revokedAt)
      VALUES (:orderId, :token, :vehicleKey, 1, NULL)
      ON DUPLICATE KEY UPDATE token = VALUES(token), vehicleKey = VALUES(vehicleKey),
        active = 1, revokedAt = NULL, createdAt = CURRENT_TIMESTAMP
    ''', {
      'orderId': orderId,
      'token': token,
      'vehicleKey': cleanVehicle,
    });
    return token;
  }

  static bool canTrackVehicle(String vehicleKey) {
    final v = vehicleKey.trim();
    if (v.isEmpty) return false;
    for (final key in _customerTrackableVehicleKeys) {
      if (v == key || v.contains(key) || key.contains(v)) return true;
    }
    return false;
  }

  /// Calculates queue position and count of pending jobs ahead of this order.
  static Future<Map<String, dynamic>> getQueueInfo(int orderId) async {
    try {
      final conn = await DbConfig().connection;
      final orderJob = await conn.execute(
        'SELECT createdAt FROM delivery_jobs WHERE orderId = :orderId LIMIT 1',
        {'orderId': orderId},
      );
      if (orderJob.numOfRows == 0) {
        return {'queueNumber': 1, 'pendingAhead': 0};
      }
      final myCreatedAt = orderJob.rows.first.colAt(0)?.toString() ?? '';

      final aheadRes = await conn.execute(
        "SELECT COUNT(*) FROM delivery_jobs WHERE status = 'PENDING' AND DATE(createdAt) = DATE(:created) AND createdAt < :created",
        {'created': myCreatedAt},
      );
      final pendingAhead =
          int.tryParse(aheadRes.rows.first.colAt(0)?.toString() ?? '0') ?? 0;

      final qNumRes = await conn.execute(
        "SELECT COUNT(*) FROM delivery_jobs WHERE DATE(createdAt) = DATE(:created) AND createdAt <= :created",
        {'created': myCreatedAt},
      );
      final queueNumber =
          int.tryParse(qNumRes.rows.first.colAt(0)?.toString() ?? '1') ?? 1;

      return {
        'queueNumber': queueNumber,
        'pendingAhead': pendingAhead,
      };
    } catch (e) {
      return {'queueNumber': 1, 'pendingAhead': 0};
    }
  }

  static Future<void> revoke(int orderId) async {
    if (orderId <= 0) return;
    await _ensureSchema();
    final conn = await DbConfig().connection;
    await conn.execute(
      'UPDATE delivery_tracking_links SET active = 0, revokedAt = CURRENT_TIMESTAMP WHERE orderId = :orderId AND active = 1',
      {'orderId': orderId},
    );
  }

  Future<Response> _getTracking(Request request, String token) async {
    await _ensureSchema();
    final conn = await DbConfig().connection;
    final result = await conn.execute(
      '''SELECT orderId, vehicleKey, active, createdAt, revokedAt 
         FROM delivery_tracking_links 
         WHERE token = :token LIMIT 1''',
      {'token': token},
    );

    if (result.numOfRows == 0) {
      return Response.notFound(
        jsonEncode({'active': false, 'status': 'NOT_FOUND'}),
        headers: {
          'content-type': 'application/json',
          'cache-control': 'no-store'
        },
      );
    }

    final row = result.rows.first;
    final orderId = int.tryParse(row.colAt(0)?.toString() ?? '0') ?? 0;
    String vehicleKey = row.colAt(1)?.toString() ?? '';
    final int active = int.tryParse(row.colAt(2)?.toString() ?? '1') ?? 1;
    final String? revokedAtStr = row.colAt(4)?.toString();

    // ── 1. Check if delivery is COMPLETED (or revoked) ───────────
    final histRes = await conn.execute(
      '''SELECT driverName, vehiclePlate, completedAt, billImageUrl, locationUrl 
         FROM delivery_history 
         WHERE orderId = :oid 
         ORDER BY id DESC LIMIT 1''',
      {'oid': orderId},
    );

    if (histRes.numOfRows > 0 || active == 0) {
      // Completed!
      DateTime? completedAt;
      String? proofImage;
      String? driverName;
      String? vehiclePlate;

      if (histRes.numOfRows > 0) {
        final h = histRes.rows.first;
        driverName = h.colAt(0)?.toString();
        vehiclePlate = h.colAt(1)?.toString();
        final cAt = h.colAt(2)?.toString();
        if (cAt != null) completedAt = DateTime.tryParse(cAt);
        proofImage = h.colAt(3)?.toString();
      }

      if (completedAt == null && revokedAtStr != null) {
        completedAt = DateTime.tryParse(revokedAtStr);
      }

      // Check 30-minute expiry window
      if (completedAt != null) {
        final elapsed = DateTime.now().difference(completedAt);
        if (elapsed.inMinutes > 30) {
          return Response.ok(
            jsonEncode({
              'active': false,
              'status': 'EXPIRED',
              'orderId': orderId,
              'message': 'การจัดส่งเสร็จสมบูรณ์แล้ว ลิงก์นี้หมดอายุการเข้าถึงแล้วครับ',
            }),
            headers: {
              'content-type': 'application/json',
              'cache-control': 'no-store'
            },
          );
        }
      }

      // Return completed summary within 30 min (GPS location is strictly NOT returned!)
      return Response.ok(
        jsonEncode({
          'active': false,
          'status': 'COMPLETED',
          'orderId': orderId,
          'completedAt': completedAt?.toIso8601String(),
          'proofImageUrl': proofImage,
          'driverName': driverName,
          'vehiclePlate': vehiclePlate,
        }),
        headers: {
          'content-type': 'application/json',
          'cache-control': 'no-store'
        },
      );
    }


    // If vehicle assigned and can be tracked, show live GPS (EN_ROUTE)
    if (vehicleKey.isNotEmpty && canTrackVehicle(vehicleKey)) {
      final location = GpsController.latestVehicle(vehicleKey);
      return Response.ok(
        jsonEncode({
          'active': true,
          'status': 'EN_ROUTE',
          'orderId': orderId,
          'vehicle': vehicleKey,
          'location': location == null
              ? null
              : {
                  'lat': location['lat'],
                  'lng': location['lng'],
                  'speed': location['speed'],
                  'time': location['time'],
                  'status': location['status'],
                },
        }),
        headers: {
          'content-type': 'application/json',
          'cache-control': 'no-store'
        },
      );
    }

    // ── 3. QUEUED State: Calculate Real-time Queue position ──────
    final queueInfo = await getQueueInfo(orderId);

    return Response.ok(
      jsonEncode({
        'active': true,
        'status': 'QUEUED',
        'orderId': orderId,
        'queueNumber': queueInfo['queueNumber'],
        'pendingAhead': queueInfo['pendingAhead'],
      }),
      headers: {
        'content-type': 'application/json',
        'cache-control': 'no-store'
      },
    );
  }
}
