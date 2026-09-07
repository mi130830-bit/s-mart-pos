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

  // Notification Toggles
  static const String keyNotifyPayment = 'telegram_notify_payment';
  static const String keyNotifyDebt = 'telegram_notify_debt';
  static const String keyNotifyShiftOpen = 'telegram_notify_shift_open';
  static const String keyNotifyShiftClose = 'telegram_notify_shift_close';
  static const String keyNotifyLowStock = 'telegram_notify_low_stock';
  static const String keyNotifyDeleteBill = 'telegram_notify_delete_bill';
  static const String keyNotifyAppOpen = 'telegram_notify_app_open';
  static const String keyNotifyHourlySales = 'telegram_notify_hourly_sales';
  static const String keyNotifyDelivery = 'telegram_notify_delivery'; // ✅
  static const String keyNotifyStockAdjust =
      'telegram_notify_stock_adjust'; // ✅
  static const String keyNotifyDeleteProduct =
      'telegram_notify_delete_product'; // ✅
  static const String keyNotifyBackup = 'telegram_notify_backup'; // ✅

  Future<void> sendMessage(
    String message, {
    String? event,
    Map<String, dynamic>? data,
  }) async {
    // ✅ Use SettingsService (Synced with UI/DB)
    final settings = SettingsService();
    String token = settings.telegramToken;
    String chatId = settings.telegramChatId;
    bool enabled = settings.telegramEnabled;

    // 🚨 Failsafe: If empty, try reloading settings (maybe main init failed or race condition)
    if (token.isEmpty || chatId.isEmpty) {
      debugPrint('⚠️ Telegram Token/ChatID empty. Attempting force reload...');
      await settings.loadSettings();
      token = settings.telegramToken;
      chatId = settings.telegramChatId;
      enabled = settings.telegramEnabled;
    }

    if (!enabled) {
      debugPrint('❌ Telegram Cancelled: Disabled in settings.');
      return;
    }

    // 🚀 STEP 1: Dispatch exclusively via n8n Automation Hub Webhook (LXC 105)
    final String n8nWebhookUrl = settings.telegramN8nWebhookUrl.isNotEmpty
        ? settings.telegramN8nWebhookUrl
        : 'http://192.168.1.205:5678/webhook/pos-notify';

    try {
      final n8nUri = Uri.parse(n8nWebhookUrl);
      final payload = {
        'event': event ?? 'general',
        'message': message,
        'data': data ?? {},
        'timestamp': DateTime.now().toIso8601String(),
        'source': 'POS_DESKTOP',
      };

      final n8nResponse = await http
          .post(
            n8nUri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 4));

      if (n8nResponse.statusCode == 200) {
        debugPrint('✅ [TelegramService] Dispatched via n8n Hub (LXC 105) successfully');
        return;
      } else {
        debugPrint(
            '⚠️ [TelegramService] n8n Webhook returned status ${n8nResponse.statusCode}');
      }
    } catch (e) {
      debugPrint('⚠️ [TelegramService] Failed to dispatch to n8n Hub ($e)');
    }
  }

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
          'message': '🤖 <b>ทดสอบเชื่อมต่อจาก POS Desktop</b>\n'
              '━━━━━━━━━━━━━━━━━━\n'
              '✅ ระบบ POS เชื่อมต่อกับ n8n Hub (LXC 105) สำเร็จแล้ว\n'
              '📅 เวลา: ${DateTime.now().toString().substring(0, 19)}',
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

  // Helper to check specific notification setting
  Future<bool> shouldNotify(String key) async {
    final settings = SettingsService();

    // Check Global Switch (Default False)
    if (!settings.telegramEnabled) return false;

    // Check Specific Setting with Defaults matching SettingsService
    bool defaultValue = false;
    if (key == keyNotifyPayment ||
        key == keyNotifyDebt ||
        key == keyNotifyDeleteBill ||
        key == keyNotifyDelivery ||
        key == keyNotifyStockAdjust ||
        key == keyNotifyBackup ||
        key == keyNotifyShiftClose ||
        key == keyNotifyDeleteProduct) {
      defaultValue = true;
    }

    return settings.getBool(key, defaultValue: defaultValue);
  }

  // ✅ New helper method to save secure credentials
  Future<void> saveCredentials(String token, String chatId) async {
    const storage = FlutterSecureStorage();
    await storage.write(key: keyToken, value: token);
    await storage.write(key: keyChatId, value: chatId);
  }

  // 🧪 Simulation Method for Testing
  Future<void> verifySimulation() async {
    debugPrint('🚀 Starting Telegram Simulation...');

    // 1. Simulate Hourly Report
    await sendMessage('''
⏰ *รายงานยอดขายรายชั่วโมง* (Hourly Sales) [TEST]
━━━━━━━━━━━━━━━━━━
📅 *ช่วงเวลา:* 10:00 - 11:00
💰 *ยอดชั่วโมงนี้:* 1500.00 บาท (5 บิล)
📈 *ยอดสะสมวันนี้* (ถึง 11:00)
━━━━━━━━━━━━━━━━━━
💰 *ยอดรวม:* 5000.00 บาท
📄 *บิลรวม:* 20 ใบ
━━━━━━━━━━━━━━━━━━
''');

    await Future.delayed(const Duration(seconds: 1));

    // 2. Simulate Sales Notification with Items
    await sendMessage('''
💰 *แจ้งเตือนการขาย* (New Sale) [TEST]
━━━━━━━━━━━━━━━━━━
🧾 *บิล:* #9999
⏰ *เวลา:* 12:30
💵 *ยอดเงิน:* 250.00 บาท
� *รับเงิน:* 300.00 บาท
💸 *เงินทอน:* 50.00 บาท
�💳 *ชำระโดย:* Cash
📦 *รายการสินค้า:* 2 รายการ
- Coca Cola x 2
- Lay's Chips x 1
━━━━━━━━━━━━━━━━━━
''');

    await Future.delayed(const Duration(seconds: 1));

    // 3. Simulate Stock Adjustment
    await sendMessage('''
📦 *ปรับสต็อกสินค้า* (Stock Adjust) [TEST]
━━━━━━━━━━━━━━━━━━
สินค้า: Singha Water 600ml
เปลี่ยนแปลง: +12.0
คงเหลือ: 50.0
เหตุผล: ADJUST_ADD (Manual Restock)
━━━━━━━━━━━━━━━━━━
''');

    debugPrint('✅ Simulation Requests Sent.');
  }
}
