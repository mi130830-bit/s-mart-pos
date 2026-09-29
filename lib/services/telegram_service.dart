import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'settings_service.dart';

class TelegramService {
  static final TelegramService _instance = TelegramService._internal();
  factory TelegramService() => _instance;
  TelegramService._internal();

  // Settings Keys
  static const String keyEnabled = 'telegram_enabled';
  static const String keyToken = 'telegram_token';
  static const String keyChatId = 'telegram_chat_id';

  // Notification Toggles (11 Keys in system_settings)
  static const String keyNotifyPayment = 'telegram_notify_payment';
  static const String keyNotifyDebt = 'telegram_notify_debt';
  static const String keyNotifyShiftOpen = 'telegram_notify_shift_open';
  static const String keyNotifyShiftClose = 'telegram_notify_shift_close';
  static const String keyNotifyLowStock = 'telegram_notify_low_stock';
  static const String keyNotifyDeleteBill = 'telegram_notify_delete_bill';
  static const String keyNotifyAppOpen = 'telegram_notify_app_open';
  static const String keyNotifyHourlySales = 'telegram_notify_hourly_sales';
  static const String keyNotifyDelivery = 'telegram_notify_delivery';
  static const String keyNotifyStockAdjust = 'telegram_notify_stock_adjust';
  static const String keyNotifyDeleteProduct = 'telegram_notify_delete_product';
  static const String keyNotifyBackup = 'telegram_notify_backup';

  /// 🚀 Core Event Dispatcher: ส่ง Event แบบ Lightweight JSON ไปยัง n8n Hub (LXC 105)
  /// n8n จะเป็นผู้ตรวจสอบสวิตช์ใน system_settings และจัดฟอร์แมตข้อความส่ง Telegram เอง
  void sendEvent(
    String event, {
    Map<String, dynamic>? data,
    String? message,
  }) {
    Future.microtask(() async {
      final settings = SettingsService();
      final String n8nWebhookUrl = settings.telegramN8nWebhookUrl.isNotEmpty
          ? settings.telegramN8nWebhookUrl
          : 'http://192.168.1.205:5678/webhook/pos-notify';

      try {
        final uri = Uri.parse(n8nWebhookUrl);
        final payload = {
          'event': event,
          'data': data ?? {},
          'message': message ?? '',
          'timestamp': DateTime.now().toIso8601String(),
          'source': 'POS_DESKTOP',
        };

        final res = await http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 4));

        if (res.statusCode == 200) {
          debugPrint('✅ [TelegramService] Event "$event" sent to n8n successfully');
        } else {
          debugPrint('⚠️ [TelegramService] n8n returned status ${res.statusCode}');
        }
      } catch (e) {
        debugPrint('⚠️ [TelegramService] Failed to dispatch event "$event" to n8n: $e');
      }
    });
  }

  /// 🔄 Legacy Forwarder: ส่งข้อความดิบไปยัง n8n (fallback)
  Future<void> sendMessage(
    String message, {
    String? event,
    Map<String, dynamic>? data,
  }) async {
    sendEvent(event ?? 'general', data: data, message: message);
  }

  /// 🧪 Test Connection: ทดสอบการเชื่อมต่อไปยัง n8n Hub
  Future<bool> testToken(String token, String chatId) async {
    final settings = SettingsService();
    final String n8nWebhookUrl = settings.telegramN8nWebhookUrl.isNotEmpty
        ? settings.telegramN8nWebhookUrl
        : 'http://192.168.1.205:5678/webhook/pos-notify';

    try {
      final response = await http.post(
        Uri.parse(n8nWebhookUrl),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'event': 'test_connection',
          'source': 'POS_DESKTOP',
          'timestamp': DateTime.now().toIso8601String(),
        }),
      ).timeout(const Duration(seconds: 5));
      return response.statusCode == 200;
    } catch (e) {
      debugPrint('n8n Hub Test Error: $e');
      return false;
    }
  }

  /// Helper to check specific notification setting from local cache
  Future<bool> shouldNotify(String key) async {
    final settings = SettingsService();
    return settings.getBool(key, defaultValue: false);
  }

  Future<void> saveCredentials(String token, String chatId) async {
    const storage = FlutterSecureStorage();
    await storage.write(key: keyToken, value: token);
    await storage.write(key: keyChatId, value: chatId);
  }
}
