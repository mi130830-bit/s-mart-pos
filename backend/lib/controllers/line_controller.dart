import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../db_config.dart';
import '../env_config.dart';
import '../services/image_storage_service.dart';
import '../services/line_service.dart';
import '../services/line_webhook_signature_verifier.dart';
import 'customer_tracking_controller.dart';

part 'line_push_handlers.dart';
part 'line_webhook_handlers.dart';

class LineController {
  final LineService _lineService = LineService();
  final LineWebhookSignatureVerifier _webhookSignatureVerifier =
      const LineWebhookSignatureVerifier();

  /// Format currency with comma thousands separator and sensible decimals
  static String formatCurrency(double amount) {
    final isInt = (amount % 1 == 0);
    final parts = (isInt ? amount.toInt().toString() : amount.toStringAsFixed(2)).split('.');
    final whole = parts[0].replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]},',
    );
    return isInt ? whole : '$whole.${parts[1]}';
  }


  Router get publicRouter {
    final router = Router();
    router.post('/webhook', (Request r) => _handleWebhook(r));
    return router;
  }

  Router get internalRouter {
    stdout.writeln('✅ Registering protected LINE internal routes');
    final router = Router();
    router.post('/push-receipt', (Request r) => _handlePushReceipt(r));
    router.post('/push-receipt-image', (Request r) => _handlePushReceiptImage(r)); // ✅ New
    router.post('/push-message', (Request r) => _handlePushMessage(r));
    router.post('/push-image', (Request r) => _handlePushImage(r));
    router.post('/push-scenario', (Request r) => _handlePushScenario(r)); // ✅ New Phase 8
    router.post('/notify-stage2/<orderId>', _handleNotifyStage2);
    router.post('/notify-stage3/<orderId>', _handleNotifyStage3);
    return router;
  }

  static final Set<int> _recentStage2Notified = {};

  /// Directly sends Stage 2 (Out for Delivery Flex Card + GPS tracking link)
  /// to the customer via LINE OA, guarded by session idempotency.
  Future<({bool ok, int statusCode, String message})> sendStage2Notification({
    required int orderId,
    String vehicleKey = '',
    bool notifyN8n = false,
  }) async {
    if (orderId <= 0) {
      return (ok: false, statusCode: 400, message: 'Invalid orderId');
    }
    if (_recentStage2Notified.contains(orderId)) {
      stdout.writeln(
        '⏭️ [LineController] Order #$orderId already notified Stage 2 recently. Skipping duplicate.',
      );
      return (ok: true, statusCode: 200, message: 'Stage 2 Notification Sent');
    }

    final conn = await DbConfig().connection;

    // หา line_user_id จาก order_id
    final res = await conn.execute(
      '''
      SELECT c.line_user_id 
      FROM `order` o
      INNER JOIN customer c ON o.customerId = c.id
      WHERE o.id = :orderId
    ''',
      {'orderId': orderId},
    );

    if (res.numOfRows == 0) {
      stdout.writeln('⚠️  Order #$orderId not found');
      return (ok: false, statusCode: 404, message: 'Order not found');
    }

    final lineUserId = res.rows.first.colAt(0);

    if (lineUserId == null || lineUserId.isEmpty) {
      stdout.writeln('⚠️  No line_user_id for Order #$orderId');
      return (ok: false, statusCode: 400, message: 'Customer has no Line account');
    }

    _recentStage2Notified.add(orderId);
    if (_recentStage2Notified.length > 500) {
      _recentStage2Notified.clear();
    }

    final trackingToken = await CustomerTrackingController.issue(
      orderId: orderId,
      vehicleKey: vehicleKey,
    );
    final trackingUrl = trackingToken == null
        ? null
        : '${EnvConfig().publicUrl}/public/customer_tracking.html#$trackingToken';
    if (trackingUrl != null) {
      final flexCard = {
        'type': 'bubble',
        'size': 'mega',
        'header': {
          'type': 'box',
          'layout': 'vertical',
          'contents': [
            {
              'type': 'text',
              'text': '🚚 สินค้ากำลังเดินทางจัดส่ง',
              'weight': 'bold',
              'size': 'lg',
              'color': '#ffffff',
            },
          ],
          'backgroundColor': '#0f766e',
          'paddingAll': '16px',
        },
        'body': {
          'type': 'box',
          'layout': 'vertical',
          'spacing': 'md',
          'contents': [
            {
              'type': 'text',
              'text':
                  'สินค้าของท่านถูกปล่อยออกจากร้านแล้วครับ กำลังมุ่งหน้าไปจัดส่งให้ท่านถึงหน้างาน',
              'wrap': true,
              'size': 'sm',
              'color': '#334155',
            },
            {
              'type': 'box',
              'layout': 'vertical',
              'margin': 'md',
              'spacing': 'xs',
              'contents': [
                {
                  'type': 'box',
                  'layout': 'baseline',
                  'spacing': 'sm',
                  'contents': [
                    {
                      'type': 'text',
                      'text': '🔖 ออเดอร์:',
                      'color': '#64748b',
                      'size': 'sm',
                      'flex': 2,
                    },
                    {
                      'type': 'text',
                      'text': '#$orderId',
                      'weight': 'bold',
                      'color': '#0f766e',
                      'size': 'sm',
                      'flex': 4,
                    },
                  ],
                },
                {
                  'type': 'box',
                  'layout': 'baseline',
                  'spacing': 'sm',
                  'contents': [
                    {
                      'type': 'text',
                      'text': '📞 ติดต่อร้าน:',
                      'color': '#64748b',
                      'size': 'sm',
                      'flex': 2,
                    },
                    {
                      'type': 'text',
                      'text': '085-1377402',
                      'weight': 'bold',
                      'color': '#334155',
                      'size': 'sm',
                      'flex': 4,
                    },
                  ],
                },
              ],
            },
            {'type': 'separator', 'margin': 'md', 'color': '#e2e8f0'},
            {
              'type': 'text',
              'text': 'แตะปุ่มด้านล่างเพื่อดูตำแหน่งรถสดบนแผนที่ 📍',
              'size': 'xs',
              'color': '#94a3b8',
              'wrap': true,
            },
          ],
          'paddingAll': '16px',
        },
        'footer': {
          'type': 'box',
          'layout': 'vertical',
          'spacing': 'sm',
          'contents': [
            {
              'type': 'button',
              'style': 'primary',
              'height': 'sm',
              'action': {
                'type': 'uri',
                'label': '📍 กดติดตามตำแหน่งรถบนแผนที่',
                'uri': trackingUrl,
              },
              'color': '#0f766e',
            },
          ],
          'paddingAll': '16px',
          'paddingTop': '0px',
        },
      };

      final sent = await _lineService.pushFlexMessage(
        lineUserId,
        '🚚 สินค้าของท่านกำลังเดินทางจัดส่งครับ (กดดูตำแหน่งรถ)',
        flexCard,
      );

      if (!sent) {
        final fallbackMessage =
            '🚚 สินค้าของท่านกำลังเดินทางจัดส่งครับ\n'
            '🔖 ออเดอร์: #$orderId\n'
            '📞 โทร: 085-1377402\n\n'
            '📍 ติดตามตำแหน่งรถได้ที่:\n$trackingUrl';
        await _lineService.pushMessage(lineUserId, fallbackMessage);
      }
    } else {
      final message =
          '🚚 สินค้าของท่านกำลังเดินทางจัดส่งครับ\n'
          '🔖 ออเดอร์: #$orderId\n'
          'หากมีข้อสงสัยสามารถติดต่อได้ที่เบอร์ร้าน 085-1377402 ครับ';
      await _lineService.pushMessage(lineUserId, message);
    }

    stdout.writeln('✅ Stage 2 Line sent to $lineUserId for Order #$orderId');
    if (notifyN8n) {
      _notifyN8nDeparture(
        orderId: orderId,
        vehicleKey: vehicleKey,
        trackingUrl: trackingUrl,
      );
    }
    return (ok: true, statusCode: 200, message: 'Stage 2 Notification Sent');
  }

  // POST /api/v1/line/notify-stage2/{orderId}
  // เรียกจาก Cloud Functions เมื่อกด "ปล่อยรถ"
  Future<Response> _handleNotifyStage2(Request request, String orderId) async {
    try {
      stdout.writeln('📦 Stage 2 Notification Request for Order #$orderId');

      String vehicleKey = '';
      try {
        final body = await request.readAsString();
        if (body.isNotEmpty) {
          vehicleKey =
              (jsonDecode(body) as Map<String, dynamic>)['vehicle']
                  ?.toString()
                  .trim() ??
              '';
        }
      } catch (_) {}

      final oid = int.tryParse(orderId) ?? 0;
      final res = await sendStage2Notification(
        orderId: oid,
        vehicleKey: vehicleKey,
        notifyN8n: true,
      );
      return Response(res.statusCode, body: res.message);
    } catch (e) {
      stderr.writeln('❌ Stage 2 Notification Error: $e');
      return Response.internalServerError(body: 'Failed: $e');
    }
  }

  void _notifyN8nDeparture({
    required int orderId,
    required String vehicleKey,
    String? trackingUrl,
  }) {
    try {
      final uri = Uri.parse('http://192.168.1.205:5678/webhook/pos-notify');
      http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'event': 'delivery_departure',
              'orderId': orderId,
              'vehicle': vehicleKey,
              'trackingUrl': trackingUrl ?? '',
            }),
          )
          .timeout(const Duration(seconds: 3))
          .catchError((e) {
            stderr.writeln(
              '⚠️ [LineController] n8n departure notification error: $e',
            );
            return http.Response('', 500);
          });
    } catch (e) {
      stderr.writeln('⚠️ [LineController] Failed to dispatch n8n departure: $e');
    }
  }

  // Idempotency cache: prevents sending duplicate Stage 3 notifications if both S-Link and Firebase call it
  static final Set<int> _recentStage3Notified = {};

  /// Directly sends Stage 3 (Delivered + Proof of Delivery image) to the customer via LINE OA.
  /// Safe and idempotent: will not send duplicate notifications for the same order within session.
  Future<bool> sendStage3Notification({
    required int orderId,
    String? imageUrl,
    String? locationUrl,
    double? collectedCod,
  }) async {
    try {
      stdout.writeln(
        '📦 [LineController] sendStage3Notification for Order #$orderId (collectedCod: $collectedCod)',
      );

      if (_recentStage3Notified.contains(orderId)) {
        stdout.writeln(
          '⏭️ [LineController] Order #$orderId already notified Stage 3 recently. Skipping duplicate.',
        );
        return true;
      }

      final conn = await DbConfig().connection;

      // หา line_user_id และชื่อลูกค้า จาก order_id
      final res = await conn.execute(
        '''
        SELECT c.line_user_id,
               TRIM(CONCAT(COALESCE(c.firstName, ''), ' ', COALESCE(c.lastName, ''))) AS name
        FROM `order` o
        INNER JOIN customer c ON o.customerId = c.id
        WHERE o.id = :orderId
      ''',
        {'orderId': orderId},
      );

      if (res.numOfRows == 0) {
        stdout.writeln(
          '⚠️ [LineController] Order #$orderId not found for Stage 3',
        );
        return false;
      }

      final lineUserId = res.rows.first.colAt(0);
      final customerName = res.rows.first.colAt(1) ?? 'ลูกค้า';

      if (lineUserId == null || lineUserId.isEmpty) {
        stdout.writeln(
          '⚠️ [LineController] No line_user_id for Order #$orderId',
        );
        return false;
      }

      // Mark as notified in memory cache
      _recentStage3Notified.add(orderId);
      if (_recentStage3Notified.length > 500) {
        _recentStage3Notified.clear();
      }

      // ส่ง Line Message
      String message = '';
      if (collectedCod != null && collectedCod > 0) {
        final codFmt = collectedCod % 1 == 0
            ? collectedCod.toInt().toString()
            : collectedCod.toStringAsFixed(2);
        message =
            '✅ *จัดส่งสินค้าเรียบร้อยแล้ว*\n'
            'คุณ $customerName\n\n'
            '🔖 ออเดอร์เลขที่: #$orderId\n'
            '💰 *ได้รับชำระเงิน (COD) เรียบร้อยแล้ว*: ฿$codFmt\n'
            '─────────────────\n'
            'ขอบคุณที่เลือกใช้บริการและให้ความไว้วางใจ\n'
            'ร้าน ส.บริการ ท่าข้าม ยินดีให้บริการครับ 🙏';
      } else {
        message =
            '✅ *ส่งสินค้าเรียบร้อยแล้ว*\n'
            'คุณ $customerName\n\n'
            '🔖 ออเดอร์เลขที่: #$orderId\n'
            '─────────────────\n'
            'ขอบคุณที่เลือกใช้บริการและให้ความไว้วางใจ\n'
            'ร้าน ส.บริการ ท่าข้าม ยินดีให้บริการครับ 🙏';
      }

      if (locationUrl != null && locationUrl.isNotEmpty) {
        message += '\n\n📍 พิกัดจัดส่ง:\n$locationUrl';
      }

      await _lineService.pushMessage(lineUserId, message);

      if (imageUrl != null && imageUrl.isNotEmpty) {
        await _lineService.pushImage(lineUserId, imageUrl).catchError((e) {
          stderr.writeln(
            'Warning: Failed to push POD receipt image for Stage 3: $e',
          );
          return false;
        });
      }

      stdout.writeln(
        '✅ [LineController] Stage 3 Line sent to $lineUserId for Order #$orderId',
      );
      return true;
    } catch (e, stack) {
      stderr.writeln('❌ [LineController] Stage 3 Error: $e');
      stderr.writeln(stack);
      return false;
    }
  }

  // POST /api/v1/line/notify-stage3/{orderId}
  // เรียกจาก Cloud Functions เมื่อกด "จบงาน" หรือเรียกภายใน
  Future<Response> _handleNotifyStage3(Request request, String orderId) async {
    try {
      stdout.writeln('📦 Stage 3 Notification Request for Order #$orderId');

      String? imageUrl;
      String? locationUrl;
      double? collectedCod;
      try {
        final payload = await request.readAsString();
        if (payload.isNotEmpty) {
          final body = jsonDecode(payload);
          imageUrl = body['imageUrl'];
          locationUrl = body['locationUrl'];
          final lat = body['lat'];
          final lng = body['lng'];
          if (locationUrl == null && lat != null && lng != null) {
            locationUrl = 'https://maps.google.com/?q=$lat,$lng';
          }
          if (body['collectedCod'] != null) {
            collectedCod = double.tryParse(body['collectedCod'].toString());
          }
        }
      } catch (_) {}

      final oid = int.tryParse(orderId) ?? 0;
      if (oid <= 0) {
        return Response.badRequest(body: 'Invalid orderId');
      }

      final success = await sendStage3Notification(
        orderId: oid,
        imageUrl: imageUrl,
        locationUrl: locationUrl,
        collectedCod: collectedCod,
      );

      if (!success) {
        return Response(
          400,
          body: 'Customer has no Line account or order not found',
        );
      }

      return Response.ok('Stage 3 Notification Sent');
    } catch (e) {
      stderr.writeln('❌ Stage 3 Notification Error: $e');
      return Response.internalServerError(body: 'Failed: $e');
    }
  }
}
