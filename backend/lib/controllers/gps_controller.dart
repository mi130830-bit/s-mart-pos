import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:developer' as developer;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:http/http.dart' as http;
import '../db_config.dart';
import '../env_config.dart';
import '../middlewares/internal_service_auth_middleware.dart';
import '../middlewares/lan_or_staff_auth_middleware.dart';
import 'line_controller.dart';

class GpsController {
  // ── SSE Broadcast ──────────────────────────────────────────────────
  static final StreamController<String> _sseController =
      StreamController<String>.broadcast();

  // ── Multi-Vehicle State ────────────────────────────────────────────
  // Key = ชื่อรถ (vehicle name จาก ESP32 payload)
  // Value = ข้อมูลล่าสุดของรถคันนั้น
  static final Map<String, Map<String, dynamic>> _vehicles = {};

  // เวลาที่ ping ล่าสุดแยกตามรถ (เพื่อตรวจจับ offline รายคัน)
  static final Map<String, int> _lastPingTimes = {};

  /// Returns only the latest point for one canonical vehicle key. Customer
  /// tracking uses this narrow accessor instead of the all-vehicles endpoint.
  static Map<String, dynamic>? latestVehicle(String vehicleKey) {
    final location = _vehicles[vehicleKey];
    return location == null ? null : Map<String, dynamic>.from(location);
  }

  // สถานะงานรถแต่ละคัน
  static final Map<String, String> _vehicleJobs = {};

  // ข้อมูลการจัดส่งของรถแต่ละคัน (ผูกตอนกดปล่อยรถ)
  static final Map<String, Map<String, dynamic>> _activeDeliveries = {};

  static void clearActiveDelivery(String vehicle) {
    final v = normalizeVehicleKey(vehicle);
    _activeDeliveries.remove(v);
    _activeDeliveries.remove(vehicle);
    final targetKey = _vehicles.containsKey(v) ? v : (_vehicles.containsKey(vehicle) ? vehicle : null);
    if (targetKey != null) {
      _vehicles[targetKey]!.remove('delivery');
      _sseController.add(jsonEncode(_vehicles[targetKey]));
    }
  }

  // Purge Timer (ลบรถที่ offline เกิน 5 นาที ออกจาก Memory)
  // ignore: unused_field
  static Timer? _purgeTimer;

  static String get telegramToken => EnvConfig().telegramGpsToken;
  static String get telegramChatId => EnvConfig().telegramGpsChatId;

  GpsController() {
    _startPurgeTimer();
  }

  /// ตรวจสอบรถแต่ละคันทุก 10 วินาที:
  /// - ถ้าขาดสัญญาณเกิน 120 วินาที (2 นาที) → เปลี่ยนเป็น OFFLINE + แจ้ง Telegram
  /// - ถ้า offline เกิน 600 วินาที (10 นาที) → ลบออกจาก Memory (Purge)
  ///   (เพิ่มเป็น 10 นาทีเพื่อให้รถยังแสดงบนแผนที่ระหว่างขับกลับร้านได้)
  void _startPurgeTimer() {
    if (_purgeTimer != null) return;
    _purgeTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final toRemove = <String>[];

      _vehicles.forEach((vehicleName, loc) {
        final lastPing = _lastPingTimes[vehicleName] ?? 0;
        final secondsAgo = (now - lastPing) / 1000;

        // ขาดสัญญาณเกิน 120 วินาที (2 นาที) → แจ้งเตือน OFFLINE ดับเครื่อง
        if (secondsAgo > 120 && loc['status'] == 'ONLINE') {
          loc['status'] = 'OFFLINE';
          _sendTelegramAlert(
            '🛑 $vehicleName ดับเครื่อง! สัญญาณ GPS ขาดหาย',
            vehicle: vehicleName,
            status: 'offline',
          );
          _sseController.add(jsonEncode(loc));
          developer.log(
            '[GPS] $vehicleName → OFFLINE (no ping for ${secondsAgo.toStringAsFixed(0)}s)',
          );

          // 📍 ตรวจจับการถึงจุดส่งของ (เมื่อรถดับเครื่อง และมีงานจัดส่งค้างอยู่)
          final delivery = _activeDeliveries[vehicleName];
          if (delivery != null && delivery['arrivedAlertSent'] != true) {
            delivery['arrivedAlertSent'] = true;
            _notifyDeliveryArrived(vehicleName, loc, delivery);
          }
        }

        // ขาดสัญญาณเกิน 10 นาที (600 วินาที) → Purge ออกจาก Memory
        if (secondsAgo > 600) {
          toRemove.add(vehicleName);
        }
      });

      for (final name in toRemove) {
        _vehicles.remove(name);
        _lastPingTimes.remove(name);
        _vehicleJobs.remove(name);
        developer.log('[GPS] Purged offline vehicle: $name');
      }
    });
  }

  Future<void> _sendTelegramAlert(
    String message, {
    String? vehicle,
    String? status,
  }) async {
    // 1. Dispatch via n8n Automation Hub (LXC 105)
    try {
      final n8nUri = Uri.parse('http://192.168.1.205:5678/webhook/pos-notify');
      final res = await http
          .post(
            n8nUri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'event': 'gps_engine',
              'vehicle': vehicle ?? 'รถส่งของ',
              'status': status ?? (message.contains('สตาร์ท') ? 'online' : 'offline'),
              'message': message,
              'source': 'GPS_CONTROLLER',
            }),
          )
          .timeout(const Duration(seconds: 3));

      if (res.statusCode == 200) {
        developer.log('[GPS -> n8n] Dispatched successfully: $message');
        return;
      }
    } catch (e) {
      developer.log('[GPS -> n8n] Error dispatching to n8n Hub: $e');
    }
  }

  void _notifyDeliveryArrived(
    String vehicle,
    Map<String, dynamic> loc,
    Map<String, dynamic> delivery,
  ) {
    try {
      final uri = Uri.parse('http://192.168.1.205:5678/webhook/pos-notify');
      final lat = loc['lat'];
      final lng = loc['lng'];
      final locUrl = 'https://maps.google.com/?q=$lat,$lng';
      http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'event': 'delivery_arrived',
              'vehicle': vehicle,
              'orderId': delivery['orderId'] ?? 0,
              'customerName': delivery['customerName'] ?? '-',
              'customerPhone': delivery['customerPhone'] ?? '',
              'customerAddress': delivery['customerAddress'] ?? '',
              'driver': delivery['driverNames'] ?? '-',
              'price': delivery['price'] ?? 0.0,
              'isCod': delivery['isCod'] ?? false,
              'paymentMethod': delivery['paymentMethod'] ?? '',
              'locationUrl': locUrl,
            }),
          )
          .timeout(const Duration(seconds: 3))
          .catchError((e) {
            developer.log('⚠️ [GpsController] n8n delivery_arrived error: $e');
            return http.Response('', 500);
          });
    } catch (e) {
      developer.log('⚠️ [GpsController] Failed to dispatch delivery_arrived: $e');
    }
  }

  void _notifyDeliveryDeparture(
    String vehicle,
    Map<String, dynamic> delivery,
  ) {
    try {
      final uri = Uri.parse('http://192.168.1.205:5678/webhook/pos-notify');
      final double destLat = (delivery['destinationLat'] ?? 0.0).toDouble();
      final double destLng = (delivery['destinationLng'] ?? 0.0).toDouble();
      final String destUrl = (destLat != 0.0 && destLng != 0.0)
          ? 'https://maps.google.com/?q=$destLat,$destLng'
          : '';
      http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'event': 'delivery_departure',
              'vehicle': vehicle,
              'orderId': delivery['orderId'] ?? 0,
              'customerName': delivery['customerName'] ?? '-',
              'customerPhone': delivery['customerPhone'] ?? '',
              'customerAddress': delivery['customerAddress'] ?? '',
              'driver': delivery['driverNames'] ?? '-',
              'price': delivery['price'] ?? 0.0,
              'isCod': delivery['isCod'] ?? false,
              'paymentMethod': delivery['paymentMethod'] ?? '',
              'destinationUrl': destUrl,
            }),
          )
          .timeout(const Duration(seconds: 3))
          .catchError((e) {
            developer.log('⚠️ [GpsController] n8n delivery_departure error: $e');
            return http.Response('', 500);
          });
    } catch (e) {
      developer.log('⚠️ [GpsController] Failed to dispatch delivery_departure: $e');
    }
  }

  double _haversineDistance(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const double R = 6371.0;
    final double dLat = (lat2 - lat1) * (3.1415926535897932 / 180.0);
    final double dLon = (lon2 - lon1) * (3.1415926535897932 / 180.0);
    final double a =
        sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * (3.1415926535897932 / 180.0)) *
            cos(lat2 * (3.1415926535897932 / 180.0)) *
            sin(dLon / 2) *
            sin(dLon / 2);
    final double c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return R * c;
  }

  bool _hasValidDeviceKey(Request req) {
    final configuredKey = EnvConfig()['GPS_DEVICE_KEY']?.trim() ?? '';
    final suppliedKey = req.headers['x-gps-device-key']?.trim() ?? '';
    return configuredKey.isNotEmpty &&
        InternalServiceAuth.constantTimeEquals(suppliedKey, configuredKey);
  }

  static String normalizeVehicleKey(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return trimmed;
    if (trimmed.contains('เครน') || trimmed.contains('82-0686')) return 'รถเครน';
    if (trimmed.contains('ดั้มเล็ก') || trimmed.contains('81-2812')) return 'ดั้มเล็ก';
    if (trimmed.contains('ดั้มใหญ่') || trimmed.contains('81-3250')) return 'ดั้มใหญ่';
    return trimmed;
  }

  Router get publicRouter {
    final router = Router();

    // 1. รับข้อมูลจาก ESP32 (POST /api/v1/gps)
    router.post('/', (Request req) async {
      if (!_hasValidDeviceKey(req)) {
        return Response.unauthorized(
          jsonEncode({'error': 'Invalid GPS device key'}),
          headers: {'Content-Type': 'application/json'},
        );
      }
      try {
        final payload = await req.readAsString();
        final data = jsonDecode(payload) as Map<String, dynamic>;

        // ── Validate ──
        final String rawVehicleName = (data['vehicle']?.toString() ?? '').trim();
        if (rawVehicleName.isEmpty) {
          return Response.badRequest(body: 'Missing vehicle name');
        }
        final String vehicleName = normalizeVehicleKey(rawVehicleName);
        final double lat = (data['lat'] ?? 0).toDouble();
        final double lng = (data['lng'] ?? 0).toDouble();
        if (lat == 0 && lng == 0) {
          return Response.badRequest(body: 'Invalid coordinates');
        }

        final now = DateTime.now().millisecondsSinceEpoch;
        final bool wasOffline = _vehicles[vehicleName]?['status'] != 'ONLINE';

        // แจ้ง Telegram เฉพาะเมื่อรถเพิ่งออนไลน์
        if (wasOffline) {
          _sendTelegramAlert(
            '🟢 $vehicleName สตาร์ทรถแล้ว! ระบบ GPS ออนไลน์',
            vehicle: vehicleName,
            status: 'online',
          );
        }

        _lastPingTimes[vehicleName] = now;

        // ── จัดการสถานะงาน ──
        String currentJob = _vehicleJobs[vehicleName] ??
            _vehicleJobs[rawVehicleName] ??
            'กำลังเตรียมของ';
        if (currentJob == 'กำลังกลับร้าน') {
          final distKm = _haversineDistance(lat, lng, 16.160136, 100.802407);
          if (distKm <= 0.100) {
            _vehicleJobs.remove(vehicleName);
            _vehicleJobs.remove(rawVehicleName);
            currentJob = 'กำลังเตรียมของ';
          }
        }

        // ── บันทึกและ Broadcast (Delta Event) ──
        final locationData = <String, dynamic>{
          'lat': lat,
          'lng': lng,
          'speed': (data['speed'] ?? 0).toDouble(),
          'time': DateTime.now().toIso8601String(),
          'status': 'ONLINE',
          'vehicle': vehicleName,
          'job': currentJob,
        };

        final activeDel = _activeDeliveries[vehicleName] ?? _activeDeliveries[rawVehicleName];
        if (activeDel != null) {
          locationData['delivery'] = activeDel;
        }

        _vehicles[vehicleName] = locationData;
        developer.log(
          '[GPS] $vehicleName → lat:$lat lng:$lng speed:${locationData['speed']}',
        );

        // ส่ง delta event เฉพาะรถคันที่อัปเดต (ไม่ส่ง array ทั้งหมด)
        _sseController.add(jsonEncode(locationData));

        return Response.ok(
          '{"status":"success"}',
          headers: {'Content-Type': 'application/json'},
        );
      } catch (e) {
        developer.log('[GPS] POST error: $e');
        return Response.badRequest(body: 'Invalid JSON');
      }
    });

    final readGuard = lanOrStaffAuthMiddleware();

    // 2. ดึงข้อมูลรถทุกคัน (GET /api/v1/gps — จำกัดเฉพาะ Staff/LAN เพื่อป้องกันข้อมูลลูกค้าในบิลรั่วไหล)
    router.get('/', readGuard((Request req) {
      if (_vehicles.isEmpty) return Response(204);
      return Response.ok(
        jsonEncode(_vehicles.values.toList()),
        headers: {'Content-Type': 'application/json'},
      );
    }));

    // 3. ดึงข้อมูลรถคันเดียว (GET /api/v1/gps/vehicle/:name — จำกัดเฉพาะ Staff/LAN)
    router.get('/vehicle/<name>', (Request req, String name) {
      return readGuard((Request _) {
        final v = _vehicles[Uri.decodeComponent(name)];
        if (v == null) return Response(204);
        return Response.ok(
          jsonEncode(v),
          headers: {'Content-Type': 'application/json'},
        );
      })(req);
    });

    // 4. SSE Stream สำหรับหน้าเว็บ (GET /api/v1/gps/stream — จำกัดเฉพาะ Staff/LAN)
    router.get('/stream', readGuard((Request req) async {
      req.hijack((streamChannel) {
        final sink = streamChannel.sink;
        sink.add(
          utf8.encode(
            "HTTP/1.1 200 OK\r\n"
            "Content-Type: text/event-stream\r\n"
            "Cache-Control: no-cache\r\n"
            "Connection: keep-alive\r\n"
            "Access-Control-Allow-Origin: https://api.namecheap.work\r\n"
            "X-Accel-Buffering: no\r\n\r\n",
          ),
        );
        void sendEvent(String data) => sink.add(utf8.encode('data: $data\n\n'));
        if (_vehicles.isNotEmpty) {
          for (final loc in _vehicles.values) {
            sendEvent(jsonEncode(loc));
          }
        } else {
          sendEvent(jsonEncode({'status': 'OFFLINE'}));
        }
        final pingTimer = Timer.periodic(const Duration(seconds: 5), (_) {
          sink.add(utf8.encode(': ping\n\n'));
        });
        final subscription = _sseController.stream.listen(sendEvent);
        streamChannel.stream.listen(
          (_) {},
          onDone: () {
            pingTimer.cancel();
            subscription.cancel();
            sink.close();
          },
        );
      });
    }));

    return router;
  }

  Router get jobRouter {
    final router = Router();
    router.post('/', (Request req) async {
      try {
        final payload = await req.readAsString();
        final data = jsonDecode(payload) as Map<String, dynamic>;

        final String rawVehicle = (data['vehicle']?.toString() ?? '').trim();
        final String vehicle = normalizeVehicleKey(rawVehicle);
        final String jobStatus = (data['jobStatus']?.toString() ?? '').trim();

        if (vehicle.isEmpty) {
          return Response.badRequest(body: 'Missing vehicle name');
        }

        if (jobStatus.isEmpty || jobStatus == 'ไม่มีงาน') {
          _vehicleJobs.remove(vehicle);
          _vehicleJobs.remove(rawVehicle);
          _activeDeliveries.remove(vehicle);
          _activeDeliveries.remove(rawVehicle);
        } else if (jobStatus.contains('กลับร้าน')) {
          // รถกำลังกลับร้าน: เคลียร์งานส่งของเดิมออก และห้ามยิงแจ้งเตือนปล่อยรถเด็ดขาด
          _vehicleJobs[vehicle] = jobStatus;
          if (rawVehicle != vehicle) _vehicleJobs[rawVehicle] = jobStatus;
          _activeDeliveries.remove(vehicle);
          _activeDeliveries.remove(rawVehicle);
        } else if (jobStatus.contains('กำลังส่งของ') || jobStatus.contains('ส่งของ')) {
          _vehicleJobs[vehicle] = jobStatus;
          if (rawVehicle != vehicle) _vehicleJobs[rawVehicle] = jobStatus;

          int? orderId = int.tryParse(data['orderId']?.toString() ?? '0');
          String customerName = data['customerName']?.toString() ?? '';
          String customerPhone = data['customerPhone']?.toString() ?? '';
          String customerAddress = data['customerAddress']?.toString() ?? '';
          String driverNames = data['driverNames']?.toString() ?? '';
          double price = double.tryParse(data['price']?.toString() ?? '0') ?? 0.0;
          bool isCod = data['isCod'] == true;
          String paymentMethod = data['paymentMethod']?.toString() ?? '';
          double? destLat = data['destinationLat'] != null
              ? double.tryParse(data['destinationLat'].toString())
              : null;
          double? destLng = data['destinationLng'] != null
              ? double.tryParse(data['destinationLng'].toString())
              : null;

          // 💡 Smart Fallback: เฉพาะกรณีชื่อลูกค้าและคนขับส่งมาใน jobStatus
          if (orderId == null || orderId == 0) {
            final statusClean = jobStatus.replaceFirst('กำลังส่งของ:', '').trim();
            final parenMatch = RegExp(r'^([^(]+)(?:\(([^)]+)\))?').firstMatch(statusClean);
            if (parenMatch != null) {
              if (customerName.isEmpty || customerName == '-') {
                customerName = parenMatch.group(1)?.trim() ?? '';
              }
              if (driverNames.isEmpty || driverNames == '-') {
                driverNames = parenMatch.group(2)?.trim() ?? '';
              }
            }

            if (customerName.isNotEmpty && customerName != 'ไม่ระบุชื่อ') {
              try {
                final conn = await DbConfig().connection;
                var res = await conn.execute('''
                  SELECT dj.orderId, o.grandTotal, o.received, o.paymentMethod,
                         CONCAT(c.firstName, ' ', c.lastName) as cName,
                         c.phone, c.address
                  FROM delivery_jobs dj
                  JOIN `order` o ON o.id = dj.orderId
                  JOIN customer c ON c.id = o.customerId
                  WHERE dj.status = 'PENDING' AND (c.firstName LIKE :cname OR CONCAT(c.firstName, ' ', c.lastName) LIKE :cname)
                  ORDER BY dj.createdAt DESC LIMIT 1
                ''', {'cname': '%$customerName%'});

                if (res.numOfRows > 0) {
                  final row = res.rows.first;
                  orderId = int.tryParse(row.colAt(0)?.toString() ?? '0');
                  final double gTotal = double.tryParse(row.colAt(1)?.toString() ?? '0') ?? 0.0;
                  final double rec = double.tryParse(row.colAt(2)?.toString() ?? '0') ?? 0.0;
                  final pMethod = row.colAt(3)?.toString() ?? '';
                  final dbCName = row.colAt(4)?.toString() ?? '';
                  final phone = row.colAt(5)?.toString() ?? '';
                  final addr = row.colAt(6)?.toString() ?? '';

                  if (customerName.isEmpty || customerName == '-' || customerName == 'ไม่ระบุชื่อ') {
                    customerName = dbCName;
                  }
                  if (customerPhone.isEmpty) customerPhone = phone;
                  if (customerAddress.isEmpty) customerAddress = addr;
                  if (price == 0.0) price = gTotal;
                  if (paymentMethod.isEmpty) paymentMethod = pMethod;
                  isCod = (gTotal - rec) > 0.01 &&
                      (pMethod.toUpperCase().contains('COD') || pMethod.contains('เงินสด'));
                }
              } catch (e) {
                stdout.writeln('⚠️ [GpsController] Fallback job lookup error: $e');
              }
            }
          }

          // บันทึก active delivery metadata สำหรับตรวจจับการถึงจุดหมาย
          _activeDeliveries[vehicle] = {
            'orderId': orderId ?? 0,
            'customerName': customerName.isEmpty ? '-' : customerName,
            'customerPhone': customerPhone,
            'customerAddress': customerAddress,
            'destinationLat': destLat,
            'destinationLng': destLng,
            'price': price,
            'isCod': isCod,
            'paymentMethod': paymentMethod,
            'driverNames': driverNames.isEmpty ? '-' : driverNames,
            'arrivedAlertSent': false,
            'time': DateTime.now().toIso8601String(),
          };
          if (rawVehicle != vehicle) {
            _activeDeliveries[rawVehicle] = _activeDeliveries[vehicle]!;
          }

          // 🚀 แจ้งเตือน Telegram & LINE OA Stage 2 เมื่อมีการกดปล่อยรถจริงและมีเลขที่บิลถูกต้องเท่านั้น
          if (orderId != null && orderId > 0) {
            _notifyDeliveryDeparture(vehicle, _activeDeliveries[vehicle]!);
            unawaited(
              LineController()
                  .sendStage2Notification(
                    orderId: orderId,
                    vehicleKey: vehicle,
                    notifyN8n: false,
                  )
                  .catchError((e) {
                    developer.log('⚠️ [GpsController] Stage 2 LINE notify error: $e');
                    return (ok: false, statusCode: 500, message: '$e');
                  }),
            );
          }
        } else {
          // สถานะอื่นๆ (เช่น พักรถ, ตรวจเช็ค): อัปเดตเฉพาะสถานะงาน ไม่ส่งแจ้งเตือนออกส่งของ
          _vehicleJobs[vehicle] = jobStatus;
          if (rawVehicle != vehicle) _vehicleJobs[rawVehicle] = jobStatus;
        }

        // อัปเดต SSE ให้หน้าเว็บเห็นสถานะงานใหม่ทันที
        final targetKey = _vehicles.containsKey(vehicle)
            ? vehicle
            : (_vehicles.containsKey(rawVehicle) ? rawVehicle : null);
        if (targetKey != null) {
          _vehicles[targetKey]!['job'] =
              jobStatus.isEmpty ? 'ไม่มีงาน' : jobStatus;
          final activeDel = _activeDeliveries[targetKey] ?? _activeDeliveries[vehicle] ?? _activeDeliveries[rawVehicle];
          if (activeDel != null) {
            _vehicles[targetKey]!['delivery'] = activeDel;
          } else {
            _vehicles[targetKey]!.remove('delivery');
          }
          _sseController.add(jsonEncode(_vehicles[targetKey]));
        }

        return Response.ok(
          jsonEncode({'success': true}),
          headers: {'Content-Type': 'application/json'},
        );
      } catch (e) {
        return Response.badRequest(body: 'Invalid JSON');
      }
    });

    return router;
  }
}
