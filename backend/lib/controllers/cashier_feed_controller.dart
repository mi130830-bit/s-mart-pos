import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../db_config.dart';

/// CashierFeedController
/// จัดการสตรีมสถานะเครื่องคิดเงินหน้าร้าน (เครื่อง 1 และ เครื่อง 2)
/// พร้อมระบบ Smart Auto-Slotting (เครื่องไหนคิดเงินก่อนได้ M1 ซ้อนพร้อมกันได้ M2)
/// และ SSE Broadcast สำหรับจอ ESP32 2.8" และหน้าจอดูยอดของผู้บริหาร
class CashierFeedController {
  // SSE Broadcast Controller
  static final StreamController<String> _sseController =
      StreamController<String>.broadcast();

  /// บรอดแคสต์สัญญาณเงินเข้า (เช่น จากกรุงศรีมั่งมี, แม่มณี, K SHOP) ไปยัง POS Desktop ทุกเครื่อง
  static void broadcastPaymentEvent(Map<String, dynamic> eventData) {
    _sseController.add(jsonEncode(eventData));
  }


  // สถานะล่าสุดของเครื่องคิดเงินแต่ละเครื่อง (In-memory)
  static final Map<int, Map<String, dynamic>> _machines = {
    1: {
      'machineId': 1,
      'deviceKey': '',
      'status': 'IDLE', // IDLE, SCANNING, PAYMENT_PROMPTPAY, PAYMENT_CREDIT, PAYMENT_CASH, COMPLETED
      'total': 0.0,
      'received': 0.0,
      'change': 0.0,
      'itemCount': 0,
      'paymentType': 'NONE', // CASH, PROMPTPAY, CREDIT
      'customerName': '-',
      'qrPayload': '',
      'signatureRequired': false,
      'signatureBase64': '',
      'updatedAt': DateTime.now().toIso8601String(),
    },
    2: {
      'machineId': 2,
      'deviceKey': '',
      'status': 'IDLE',
      'total': 0.0,
      'received': 0.0,
      'change': 0.0,
      'itemCount': 0,
      'paymentType': 'NONE',
      'customerName': '-',
      'qrPayload': '',
      'signatureRequired': false,
      'signatureBase64': '',
      'updatedAt': DateTime.now().toIso8601String(),
    },
  };

  // ติดตามการครองสล็อตของแต่ละเครื่อง (deviceKey -> Slot 1 หรือ 2)
  static final Map<int, String> _slotOwners = {1: '', 2: ''};
  static final Map<int, DateTime> _slotLastActive = {
    1: DateTime.fromMillisecondsSinceEpoch(0),
    2: DateTime.fromMillisecondsSinceEpoch(0),
  };

  // ─── Ticker Cache (XAU/USD + Weather + AI Quota) ──────────────────────────
  static Map<String, dynamic> _tickerCache = {};
  static DateTime _tickerCacheTime = DateTime.fromMillisecondsSinceEpoch(0);
  static const int _tickerTtlSeconds = 10; // อัปเดตทุก 10 วิ

  // ─── Payment Approval Flags (พี่ติกดยืนยันเงินเข้าผ่าน ESP32) ───────────
  static final Map<int, bool> _paymentApproved = {1: false, 2: false};
  static final Map<int, double> _paymentApprovedAmount = {1: 0.0, 2: 0.0};

  // ─── ดึงราคาทอง XAU/USD จาก gold-api.com ──────────────────────────────────
  static Future<Map<String, dynamic>> _fetchGoldPrice() async {
    try {
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 4);
      final req = await client.getUrl(Uri.parse('https://api.gold-api.com/price/XAU'));
      req.headers.set('User-Agent', 'SmartPOS-Backend/1.0');
      final resp = await req.close();
      final body = await resp.transform(utf8.decoder).join();
      client.close();
      final json = jsonDecode(body) as Map<String, dynamic>;
      return {
        'price': (json['price'] as num?)?.toDouble() ?? 0.0,
        'symbol': 'XAU/USD',
        'updatedAt': json['updatedAt'] ?? '',
      };
    } catch (_) {
      return {'price': 0.0, 'symbol': 'XAU/USD', 'updatedAt': ''};
    }
  }

  // ─── ดึงสภาพอากาศท่าข้าม/พุนพิน จาก Open-Meteo ──────────────────────────
  static Future<Map<String, dynamic>> _fetchWeather() async {
    try {
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 4);
      final req = await client.getUrl(Uri.parse(
        'https://api.open-meteo.com/v1/forecast?latitude=9.106&longitude=99.233'
        '&current=temperature_2m,weather_code,relative_humidity_2m,precipitation_probability&timezone=Asia%2FBangkok',
      ));
      final resp = await req.close();
      final body = await resp.transform(utf8.decoder).join();
      client.close();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final current = json['current'] as Map<String, dynamic>? ?? {};
      return {
        'temp': (current['temperature_2m'] as num?)?.toDouble() ?? 0.0,
        'humidity': (current['relative_humidity_2m'] as num?)?.toInt() ?? 0,
        'weatherCode': (current['weather_code'] as num?)?.toInt() ?? 0,
        'rainProb': (current['precipitation_probability'] as num?)?.toInt() ?? 0,
      };
    } catch (_) {
      return {'temp': 0.0, 'humidity': 0, 'weatherCode': 0, 'rainProb': 0};
    }
  }

  // ─── แปลง WMO Weather Code → emoji น่ารักๆ ────────────────────────────────
  static String _weatherEmoji(int code) {
    if (code == 0) return '☀️';
    if (code <= 2) return '⛅';
    if (code == 3) return '☁️';
    if (code <= 49) return '🌫️'; // fog/mist
    if (code <= 67) return '🌧️'; // rain
    if (code <= 77) return '❄️'; // snow
    if (code <= 82) return '🌦️'; // showers
    if (code <= 99) return '⛈️'; // thunderstorm
    return '🌤️';
  }


  Router get router {
    final router = Router();

    // ─── NEW: GET /api/v1/cashier-feed/ticker ─────────────────────────────────
    // รวมราคาทอง XAU/USD + สภาพอากาศท่าข้าม + payment status แคชทุก 10 วิ
    router.get('/ticker', (Request req) async {
      final now = DateTime.now();
      if (now.difference(_tickerCacheTime).inSeconds >= _tickerTtlSeconds) {
        // ดึงพร้อมกัน (parallel)
        final results = await Future.wait([
          _fetchGoldPrice(),
          _fetchWeather(),
        ]);
        final gold = results[0];
        final weather = results[1];
        final weatherCode = (weather['weatherCode'] as num?)?.toInt() ?? 0;
        _tickerCache = {
          'gold': gold,
          'weather': {
            ...weather,
            'emoji': _weatherEmoji(weatherCode),
            'location': 'ท่าข้าม',
          },
          'generatedAt': now.toIso8601String(),
        };
        _tickerCacheTime = now;
      }
      return Response.ok(
        jsonEncode(_tickerCache),
        headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
      );
    });

    // ─── NEW: GET /api/v1/cashier-feed/payment-status/<machineId> ─────────────
    // ESP32 โพลทุก 2 วิ ตรวจสอบว่าพี่ติอนุมัติเงินเข้าแล้วหรือยัง
    router.get('/payment-status/<id>', (Request req, String id) {
      final mId = int.tryParse(id) ?? 1;
      final approved = _paymentApproved[mId] ?? false;
      final amount = _paymentApprovedAmount[mId] ?? 0.0;
      if (approved) {
        // Auto-clear หลังอ่าน (one-shot)
        _paymentApproved[mId] = false;
        _paymentApprovedAmount[mId] = 0.0;
      }
      return Response.ok(
        jsonEncode({'machineId': mId, 'approved': approved, 'amount': amount}),
        headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
      );
    });

    // ─── NEW: POST /api/v1/cashier-feed/confirm-payment ──────────────────────
    // พี่ติแตะปุ่มเขียวบน ESP32 → ยืนยันว่าเงินเข้าจริง → POS Desktop จบบิลทันที
    router.post('/confirm-payment', (Request req) async {
      try {
        final bodyStr = await req.readAsString();
        final data = jsonDecode(bodyStr) as Map<String, dynamic>;
        final int machineId = int.tryParse(data['machineId']?.toString() ?? '1') ?? 1;
        final double amount = (data['amount'] as num?)?.toDouble() ?? 0.0;

        _paymentApproved[machineId] = true;
        _paymentApprovedAmount[machineId] = amount;

        // Broadcast ผ่าน SSE ให้ POS Desktop รับทันที
        _sseController.add(jsonEncode({
          'machineId': machineId,
          'event': 'PAYMENT_APPROVED',
          'amount': amount,
          'approvedAt': DateTime.now().toIso8601String(),
        }));

        // ─── บันทึกลง MySQL Database (Audit Log) ───
        try {
          final conn = await DbConfig().connection;
          String clientIp = '';
          final connInfo =
              req.context['shelf.io.connection_info'] as HttpConnectionInfo?;
          if (connInfo != null) {
            clientIp = connInfo.remoteAddress.address;
          }
          if (clientIp.isEmpty) {
            clientIp = req.headers['x-forwarded-for'] ??
                req.headers['x-real-ip'] ??
                '';
          }

          await conn.execute(
            "INSERT INTO cashier_payment_confirm_logs (machineId, amount, deviceIp, source, status, createdAt) "
            "VALUES (:machineId, :amount, :deviceIp, 'ESP32', 'CONFIRMED', NOW())",
            {
              'machineId': machineId,
              'amount': amount,
              'deviceIp': clientIp.isNotEmpty ? clientIp : null,
            },
          );
        } catch (dbErr) {
          stderr.writeln('⚠️ [CashierFeed] Failed to save confirm log to DB: $dbErr');
        }

        return Response.ok(
          jsonEncode({'status': 'ok', 'message': 'Payment confirmed', 'machineId': machineId}),
          headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
        );
      } catch (e) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Invalid request: $e'}),
          headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
        );
      }
    });

    // ─── NEW: GET /api/v1/cashier-feed/confirm-logs ───────────────────────────
    // ดึงประวัติการกดยืนยันเงินเข้าผ่าน ESP32 สำหรับตรวจสอบย้อนหลังและให้คุณแอริคสรุปยอด
    router.get('/confirm-logs', (Request req) async {
      try {
        final conn = await DbConfig().connection;
        final res = await conn.execute(
          'SELECT id, machineId, amount, deviceIp, source, status, createdAt '
          'FROM cashier_payment_confirm_logs ORDER BY id DESC LIMIT 50',
        );
        final logs = res.rows.map((row) => row.assoc()).toList();
        return Response.ok(
          jsonEncode({'status': 'ok', 'logs': logs}),
          headers: {
            'Content-Type': 'application/json',
            'Access-Control-Allow-Origin': '*'
          },
        );
      } catch (e) {
        return Response.internalServerError(
          body: jsonEncode({'error': 'Failed to fetch logs: $e'}),
          headers: {
            'Content-Type': 'application/json',
            'Access-Control-Allow-Origin': '*'
          },
        );
      }
    });

    // ─── NEW: GET /api/v1/cashier-feed/tts ────────────────────────────────────
    // บริการดึงไฟล์เสียง MP3 ภาษาไทยธรรมชาติผ่าน HTTP (แคชบน Server LXC 101)
    router.get('/tts', (Request req) async {
      try {
        final text = req.url.queryParameters['text'] ?? 'ได้รับยอดเงินแล้วค่ะ';
        final client = HttpClient();
        client.connectionTimeout = const Duration(seconds: 5);
        final encodedText = Uri.encodeQueryComponent(text);
        final uri = Uri.parse('http://192.168.1.204:8000/api/v1/tts?text=$encodedText');
        final forwardReq = await client.getUrl(uri);
        final forwardResp = await forwardReq.close();
        if (forwardResp.statusCode == 200) {
          final bytes = await forwardResp.fold<List<int>>([], (prev, elem) => prev..addAll(elem));
          client.close();
          return Response.ok(
            bytes,
            headers: {
              'Content-Type': 'audio/mpeg',
              'Access-Control-Allow-Origin': '*',
              'Cache-Control': 'public, max-age=86400',
            },
          );
        }
        client.close();
        return Response.internalServerError(body: 'TTS generation failed');
      } catch (e) {
        return Response.internalServerError(body: 'TTS error: $e');
      }
    });

    // 1. GET /api/v1/cashier-feed/status (Snapshot ทุกเครื่อง)
    router.get('/status', (Request req) {
      return Response.ok(
        jsonEncode({'machines': _machines.values.toList()}),
        headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
      );
    });

    // 2. GET /api/v1/cashier-feed/status/<machineId>
    router.get('/status/<id>', (Request req, String id) {
      final mId = int.tryParse(id) ?? 1;
      final state = _machines[mId];
      if (state == null) {
        return Response.notFound(
          jsonEncode({'error': 'Machine not found'}),
          headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
        );
      }
      return Response.ok(
        jsonEncode(state),
        headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
      );
    });

    // 3. GET /api/v1/cashier-feed/config (ดึงข้อมูลค่าคอนฟิก เช่น PromptPay ID สำหรับจอ ESP32)
    router.get('/config', (Request req) async {
      try {
        final conn = await DbConfig().connection;
        final results = await conn.execute(
          "SELECT setting_key, setting_value FROM system_settings WHERE setting_key = 'promptpay_id' LIMIT 1",
        );
        String promptPayId = '0622388730';
        if (results.rows.isNotEmpty) {
          final val = results.rows.first.colByName('setting_value')?.toString() ?? '';
          if (val.trim().isNotEmpty) {
            promptPayId = val.trim();
          }
        }
        return Response.ok(
          jsonEncode({'promptpay_id': promptPayId}),
          headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
        );
      } catch (e) {
        return Response.ok(
          jsonEncode({'promptpay_id': '0622388730', 'fallback': true}),
          headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
        );
      }
    });

    // 4. POST /api/v1/cashier-feed/update (แคชเชียร์ส่งยอดเข้ามา พร้อม Smart Auto-Slotting)
    router.post('/update', (Request req) async {
      try {
        final bodyStr = await req.readAsString();
        final data = jsonDecode(bodyStr) as Map<String, dynamic>;

        final String deviceKey = (data['deviceKey'] ?? data['computerName'] ?? '').toString().trim();
        int machineId = int.tryParse(data['machineId']?.toString() ?? '0') ?? 0;

        final now = DateTime.now();

        // Smart Auto-Slotting ถ้าไม่ได้ระบุ machineId มาชัดเจน (หรือระบุ 0/auto)
        if (machineId <= 0 && deviceKey.isNotEmpty) {
          // ถ้าเครื่องนี้ครองสล็อต 1 หรือ 2 อยู่แล้ว ให้ใช้สล็อตเดิม
          if (_slotOwners[1] == deviceKey) {
            machineId = 1;
          } else if (_slotOwners[2] == deviceKey) {
            machineId = 2;
          } else {
            // เป็นเครื่องใหม่: เช็คว่า Slot 1 ว่างหรือพร้อมสลับไหม
            final slot1Status = _machines[1]?['status'] ?? 'IDLE';
            final slot1IdleTime = now.difference(_slotLastActive[1] ?? now).inSeconds;
            final isSlot1Free = _slotOwners[1]!.isEmpty ||
                slot1Status == 'IDLE' ||
                slot1Status == 'COMPLETED' ||
                slot1IdleTime > 40;

            if (isSlot1Free) {
              machineId = 1;
              _slotOwners[1] = deviceKey;
            } else {
              // Slot 1 กำลังมีคนใช้อยู่ -> โยนไป Slot 2 ทันที!
              machineId = 2;
              _slotOwners[2] = deviceKey;
            }
          }
        }

        // Fallback default เป็น 1
        if (machineId <= 0) machineId = 1;
        _slotOwners[machineId] = deviceKey.isNotEmpty ? deviceKey : _slotOwners[machineId] ?? '';
        _slotLastActive[machineId] = now;

        if (!_machines.containsKey(machineId)) {
          _machines[machineId] = {
            'machineId': machineId,
            'deviceKey': deviceKey,
            'status': 'IDLE',
            'total': 0.0,
            'received': 0.0,
            'change': 0.0,
            'itemCount': 0,
            'paymentType': 'NONE',
            'customerName': '-',
            'qrPayload': '',
            'signatureRequired': false,
            'signatureBase64': '',
          };
        }

        final machine = _machines[machineId]!;
        if (deviceKey.isNotEmpty) machine['deviceKey'] = deviceKey;
        if (data.containsKey('status')) machine['status'] = data['status'];
        if (data.containsKey('total')) machine['total'] = (data['total'] as num).toDouble();
        if (data.containsKey('received')) machine['received'] = (data['received'] as num).toDouble();
        if (data.containsKey('change')) machine['change'] = (data['change'] as num).toDouble();
        if (data.containsKey('itemCount')) machine['itemCount'] = data['itemCount'];
        if (data.containsKey('paymentType')) machine['paymentType'] = data['paymentType'];
        if (data.containsKey('customerName')) machine['customerName'] = data['customerName'];
        if (data.containsKey('qrPayload')) machine['qrPayload'] = data['qrPayload'];
        if (data.containsKey('signatureRequired')) machine['signatureRequired'] = data['signatureRequired'];
        machine['updatedAt'] = now.toIso8601String();

        // Broadcast to all SSE listeners (ESP32 and Supervisor screens)
        _sseController.add(jsonEncode(machine));

        return Response.ok(
          jsonEncode({
            'status': 'ok',
            'machineId': machineId,
            'deviceKey': deviceKey,
          }),
          headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
        );
      } catch (e) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Invalid request: $e'}),
          headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
        );
      }
    });

    // 5. POST /api/v1/cashier-feed/signature (ส่งลายเซ็นที่ลูกค้าเซ็นบนจอ ESP32 เข้ามา)
    router.post('/signature', (Request req) async {
      try {
        final bodyStr = await req.readAsString();
        final data = jsonDecode(bodyStr) as Map<String, dynamic>;
        final int machineId = int.tryParse(data['machineId']?.toString() ?? '1') ?? 1;
        final String signature = data['signature']?.toString() ?? '';
        final bool isClear = data['clear'] == true || signature.isEmpty;

        if (_machines.containsKey(machineId)) {
          _machines[machineId]!['signatureBase64'] = signature;
          _machines[machineId]!['signatureRequired'] = false;

          if (isClear) {
            // 🧹 Clear mode — ล้างลายเซ็นเก่าออก ไม่เปลี่ยน status ของ ESP32
            _machines[machineId]!['signatureReceivedAt'] = '';
          } else {
            // ✅ Real signature received — เปลี่ยน status เป็น COMPLETED
            _machines[machineId]!['status'] = 'COMPLETED';
            _machines[machineId]!['signatureReceivedAt'] = DateTime.now().toIso8601String();
            _sseController.add(jsonEncode({
              'machineId': machineId,
              'event': 'SIGNATURE_RECEIVED',
              'signature': signature,
            }));
          }
        }

        return Response.ok(
          jsonEncode({'status': 'ok', 'message': isClear ? 'Signature cleared' : 'Signature recorded'}),
          headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
        );
      } catch (e) {
        return Response.badRequest(body: 'Invalid signature payload: $e');
      }
    });

    // 6. GET /api/v1/cashier-feed/stream (SSE Stream สำหรับ ESP32 และ Supervisor View)
    router.get('/stream', (Request req) async {
      req.hijack((streamChannel) {
        final sink = streamChannel.sink;
        sink.add(
          utf8.encode(
            "HTTP/1.1 200 OK\r\n"
            "Content-Type: text/event-stream\r\n"
            "Cache-Control: no-cache\r\n"
            "Connection: keep-alive\r\n"
            "Access-Control-Allow-Origin: *\r\n"
            "X-Accel-Buffering: no\r\n\r\n",
          ),
        );

        void sendEvent(String data) => sink.add(utf8.encode('data: $data\n\n'));

        // ส่ง snapshot เริ่มต้นของทุกเครื่อง
        for (final m in _machines.values) {
          sendEvent(jsonEncode(m));
        }

        // Heartbeat ping ทุก 10 วินาที
        final pingTimer = Timer.periodic(const Duration(seconds: 10), (_) {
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
    });

    return router;
  }
}
