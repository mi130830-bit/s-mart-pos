import 'dart:async';
import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

/// CashierFeedController
/// จัดการสตรีมสถานะเครื่องคิดเงินหน้าร้าน (เครื่อง 1 และ เครื่อง 2)
/// แบบ Real-time SSE สำหรับจอ ESP32 2.8" และหน้าจอดูยอดของผู้บริหาร
class CashierFeedController {
  // SSE Broadcast Controller
  static final StreamController<String> _sseController =
      StreamController<String>.broadcast();

  // สถานะล่าสุดของเครื่องคิดเงินแต่ละเครื่อง (In-memory)
  static final Map<int, Map<String, dynamic>> _machines = {
    1: {
      'machineId': 1,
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

    // 3. POST /api/v1/cashier-feed/update (แคชเชียร์ 1 หรือ 2 ส่งยอดเข้ามาแบบ Non-blocking)
    router.post('/update', (Request req) async {
      try {
        final bodyStr = await req.readAsString();
        final data = jsonDecode(bodyStr) as Map<String, dynamic>;

        final int machineId = int.tryParse(data['machineId']?.toString() ?? '1') ?? 1;
        if (!_machines.containsKey(machineId)) {
          _machines[machineId] = {
            'machineId': machineId,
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
        if (data.containsKey('status')) machine['status'] = data['status'];
        if (data.containsKey('total')) machine['total'] = (data['total'] as num).toDouble();
        if (data.containsKey('received')) machine['received'] = (data['received'] as num).toDouble();
        if (data.containsKey('change')) machine['change'] = (data['change'] as num).toDouble();
        if (data.containsKey('itemCount')) machine['itemCount'] = data['itemCount'];
        if (data.containsKey('paymentType')) machine['paymentType'] = data['paymentType'];
        if (data.containsKey('customerName')) machine['customerName'] = data['customerName'];
        if (data.containsKey('qrPayload')) machine['qrPayload'] = data['qrPayload'];
        if (data.containsKey('signatureRequired')) machine['signatureRequired'] = data['signatureRequired'];
        machine['updatedAt'] = DateTime.now().toIso8601String();

        // Broadcast to all SSE listeners (ESP32 and Supervisor screens)
        _sseController.add(jsonEncode(machine));

        return Response.ok(
          jsonEncode({'status': 'ok', 'machineId': machineId}),
          headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
        );
      } catch (e) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Invalid request: $e'}),
          headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
        );
      }
    });

    // 4. POST /api/v1/cashier-feed/signature (ส่งลายเซ็นที่ลูกค้าเซ็นบนจอ ESP32 เข้ามา)
    router.post('/signature', (Request req) async {
      try {
        final bodyStr = await req.readAsString();
        final data = jsonDecode(bodyStr) as Map<String, dynamic>;
        final int machineId = int.tryParse(data['machineId']?.toString() ?? '1') ?? 1;
        final String signature = data['signature']?.toString() ?? '';

        if (_machines.containsKey(machineId)) {
          _machines[machineId]!['signatureBase64'] = signature;
          _machines[machineId]!['signatureReceivedAt'] = DateTime.now().toIso8601String();
          _sseController.add(jsonEncode({
            'machineId': machineId,
            'event': 'SIGNATURE_RECEIVED',
            'signature': signature,
          }));
        }

        return Response.ok(
          jsonEncode({'status': 'ok', 'message': 'Signature recorded'}),
          headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
        );
      } catch (e) {
        return Response.badRequest(body: 'Invalid signature payload: $e');
      }
    });

    // 5. GET /api/v1/cashier-feed/stream (SSE Stream สำหรับ ESP32 และ Supervisor View)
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
