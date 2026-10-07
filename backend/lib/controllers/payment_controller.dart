import 'dart:convert';
import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../services/verification_service.dart';
import '../db_config.dart';
import '../env_config.dart';
import 'cashier_feed_controller.dart';

class PaymentController {
  final VerificationService _verifier = VerificationService();

  Router get router {
    final router = Router();
    router.post('/verify-slip', _handleVerifySlip);
    router.post('/webhook', _handlePaymentWebhook);
    return router;
  }


  Future<Response> _handleVerifySlip(Request request) async {
    try {
      final payload = await request.readAsString();
      final body = jsonDecode(payload);

      final String? base64Image = body['image'];
      final double amount = double.tryParse(body['amount'].toString()) ?? 0.0;

      if (base64Image == null || base64Image.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'No image provided'}),
        );
      }

      // Call Service
      final result = await _verifier.verifySlip(
        fileBase64: base64Image,
        amount: amount,
      );

      // Check Mock Result
      if (result['status'] == 200) {
        final data = result['data'];
        // Simple validation: Check amount
        final slipAmount = double.tryParse(data['amount'].toString()) ?? 0.0;

        if ((slipAmount - amount).abs() < 0.01) {
          return Response.ok(
            jsonEncode({
              'success': true,
              'message': 'ตรวจสอบสลิปสำเร็จ',
              'data': data,
            }),
          );
        } else {
          return Response.ok(
            jsonEncode({
              'success': false,
              'message': 'ยอดเงินไม่ตรง (Slip: $slipAmount, Bill: $amount)',
            }),
          );
        }
      } else {
        return Response.internalServerError(
          body: jsonEncode({'error': 'Verification failed'}),
        );
      }
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Server Error: $e'}),
      );
    }
  }

  /// 📲 รับสัญญาณ Webhook ยอดเงินเข้าจาก S-Link (ดักจากแอปธนาคาร: มั่งมี, แม่มณี, K SHOP, ถุงเงิน, ttb)
  Future<Response> _handlePaymentWebhook(Request request) async {
    try {
      final payload = await request.readAsString();
      if (payload.trim().isEmpty) {
        return Response.badRequest(body: jsonEncode({'error': 'Empty payload'}));
      }
      final body = jsonDecode(payload) as Map<String, dynamic>;

      final String rawSource = (body['source'] ?? body['bank'] ?? 'mungmee').toString().toLowerCase().trim();
      final String rawPackage = (body['packageName'] ?? '').toString().trim();
      final String title = (body['title'] ?? '').toString().trim();
      final String text = (body['text'] ?? body['raw_text'] ?? '').toString().trim();

      // สกัดชื่อผู้ให้บริการ / ธนาคารที่อ่านเข้าใจง่าย
      String sourceLabel = 'กรุงศรี มั่งมี ช้อป';
      if (rawSource.contains('maemanee') || rawPackage.contains('maemanee')) {
        sourceLabel = 'แม่มณี (SCB)';
      } else if (rawSource.contains('kshop') || rawPackage.contains('kshop')) {
        sourceLabel = 'K SHOP (กสิกร)';
      } else if (rawSource.contains('dungngern') || rawPackage.contains('dungngern') || rawSource.contains('paotung')) {
        sourceLabel = 'ถุงเงิน (กรุงไทย)';
      } else if (rawSource.contains('ttb') || rawPackage.contains('smartshop')) {
        sourceLabel = 'ttb smart shop';
      } else if (rawSource.contains('kplus') || rawPackage.contains('mbanking')) {
        sourceLabel = 'K PLUS (กสิกร)';
      } else if (rawSource.contains('scbeasy') || rawPackage.contains('scb.easy')) {
        sourceLabel = 'SCB EASY (ไทยพาณิชย์)';
      } else if (rawSource.contains('custom')) {
        sourceLabel = 'ระบบแจ้งเตือนร้านค้า';
      }

      // ดึงยอดเงิน (ถ้าส่ง amount มา หรือสกัดจาก Regex ในข้อความ)
      double amount = (body['amount'] as num?)?.toDouble() ?? 0.0;
      if (amount <= 0) {
        final combined = '$title $text';
        final reg = RegExp(r'(?:ยอดเงิน|ยอด|เงินเข้า|จำนวน|รับเงิน|ได้รับเงิน)?[:\s]*([0-9]{1,3}(?:,[0-9]{3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)\s*บาท?');
        final match = reg.firstMatch(combined);
        if (match != null) {
          final str = match.group(1)!.replaceAll(',', '');
          amount = double.tryParse(str) ?? 0.0;
        }
      }

      final now = DateTime.now();
      final amountStr = (amount == amount.truncateToDouble())
          ? amount.toInt().toString()
          : amount.toStringAsFixed(2);

      // 1. กระจายสัญญาณ SSE ไปยัง POS Desktop ทุกเครื่องทันที!
      CashierFeedController.broadcastPaymentEvent({
        'event': 'PAYMENT_RECEIVED',
        'source': rawSource,
        'sourceLabel': sourceLabel,
        'amount': amount,
        'title': title,
        'text': text,
        'receivedAt': now.toIso8601String(),
      });

      // 2. บันทึกลงฐานข้อมูล MySQL (Audit Log)
      String clientIp = '';
      try {
        final connInfo = request.context['shelf.io.connection_info'] as HttpConnectionInfo?;
        if (connInfo != null) clientIp = connInfo.remoteAddress.address;
        if (clientIp.isEmpty) {
          clientIp = request.headers['x-forwarded-for'] ?? request.headers['x-real-ip'] ?? '';
        }

        final conn = await DbConfig().connection;
        await conn.execute(
          "INSERT INTO cashier_payment_confirm_logs (machineId, amount, deviceIp, source, status, createdAt) "
          "VALUES (1, :amount, :deviceIp, :source, 'RECEIVED', NOW())",
          {
            'amount': amount,
            'deviceIp': clientIp.isNotEmpty ? clientIp : null,
            'source': sourceLabel,
          },
        );
      } catch (dbErr) {
        stderr.writeln('⚠️ [PaymentController] DB error: $dbErr');
      }

      // 3. ส่งแจ้งเตือนเข้า Telegram กลุ่ม 'POS notfy'
      final timeFormatted = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
      final tgMessage =
          '💰 *เงินเข้าบัญชีร้านค้า!*\n'
          '🏦 *ช่องทาง:* $sourceLabel\n'
          '💵 *ยอดเงิน:* *$amountStr บาท*\n'
          '⏰ *เวลา:* $timeFormatted น.\n'
          '📝 *ข้อความ:* `${text.isNotEmpty ? text : title}`';
      _sendTelegramPaymentAlert(tgMessage);

      return Response.ok(
        jsonEncode({
          'status': 'ok',
          'message': 'Payment notification received and broadcasted',
          'amount': amount,
          'source': sourceLabel,
        }),
        headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
      );
    } catch (e) {
      return Response.badRequest(
        body: jsonEncode({'error': 'Invalid webhook request: $e'}),
        headers: {'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*'},
      );
    }
  }

  /// ส่งแจ้งเตือน Telegram บอท 'POS notfy'
  void _sendTelegramPaymentAlert(String message) {
    try {
      final token = EnvConfig().telegramNotifyToken;
      final chatId = EnvConfig().telegramNotifyChatId;
      if (token.isEmpty || chatId.isEmpty) return;

      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 4);
      final uri = Uri.parse('https://api.telegram.org/bot$token/sendMessage');

      client.postUrl(uri).then((req) {
        req.headers.set('Content-Type', 'application/json');
        req.add(utf8.encode(jsonEncode({
          'chat_id': chatId,
          'text': message,
          'parse_mode': 'Markdown',
        })));
        return req.close();
      }).then((resp) {
        client.close();
      }).catchError((err) {
        client.close();
        stderr.writeln('⚠️ [PaymentController/Telegram] Send failed: $err');
      });
    } catch (_) {}
  }
}

