import 'dart:async';
import 'dart:convert';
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

  Router get router {
    final router = Router();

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
