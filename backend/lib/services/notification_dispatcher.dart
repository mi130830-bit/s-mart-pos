import 'dart:convert';
import 'dart:developer' as developer;
import 'package:http/http.dart' as http;

class NotificationDispatcher {
  static const String defaultWebhookUrl =
      'http://192.168.1.205:5678/webhook/pos-notify';

  /// Dispatches an event payload asynchronously to the n8n Automation Hub on LXC 105.
  static void dispatchEvent({
    required String event,
    required String message,
    Map<String, dynamic>? data,
    String source = 'BACKEND_API',
    String? target,
  }) {
    Future.microtask(() async {
      try {
        final uri = Uri.parse(defaultWebhookUrl);
        final payload = {
          'event': event,
          'message': message,
          'target': target ?? 'notify',
          'data': data ?? {},
          'source': source,
          'timestamp': DateTime.now().toIso8601String(),
        };

        final res = await http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 4));

        if (res.statusCode == 200) {
          developer.log(
              '✅ [NotificationDispatcher] Event "$event" sent to n8n successfully');
        } else {
          developer.log(
              '⚠️ [NotificationDispatcher] n8n returned status ${res.statusCode}');
        }
      } catch (e) {
        developer.log('⚠️ [NotificationDispatcher] Failed to dispatch to n8n: $e');
      }
    });
  }

  /// Convenience method for reporting a completed mobile sale from S-Link
  static void dispatchSale({
    required int orderId,
    required double grandTotal,
    required String paymentMethod,
    String? customerName,
    int? itemsCount,
    String source = 'SLINK_MOBILE',
  }) {
    final cName = (customerName != null && customerName.trim().isNotEmpty)
        ? customerName.trim()
        : 'ลูกค้าทั่วไป (หน้าร้าน)';
    final methodLabel = paymentMethod.toUpperCase() == 'CREDIT'
        ? '📝 ลูกค้าลงบัญชี (Credit)'
        : (paymentMethod.toUpperCase() == 'PROMPTPAY'
            ? '📱 โอนพร้อมเพย์ (PromptPay)'
            : '💵 เงินสด (Cash)');

    final msg =
        '💰 <b>แจ้งเตือนการขาย ($source)</b> 📱✨\n'
        '━━━━━━━━━━━━━━━━━━\n'
        '🧾 <b>บิล:</b> #$orderId\n'
        '💵 <b>ยอดสุทธิ:</b> ฿${grandTotal.toStringAsFixed(2)}\n'
        '💳 <b>ชำระโดย:</b> $methodLabel\n'
        '👤 <b>ลูกค้า:</b> $cName\n'
        '━━━━━━━━━━━━━━━━━━\n'
        '🤖 <i>ระบบอัตโนมัติ n8n บน Proxmox LXC 105</i>';

    dispatchEvent(
      event: 'sale',
      source: source,
      message: msg,
      data: {
        'orderId': orderId,
        'grandTotal': grandTotal,
        'paymentMethod': paymentMethod,
        'customerName': cName,
        'itemsCount': itemsCount ?? 0,
      },
    );
  }
}
