import '../services/sales/order_point_usage_service.dart';
import '../services/sales/payment_totals_service.dart';
import '../services/sales/linked_return_guard.dart';
import '../services/logger_service.dart';
import '../services/mysql_service.dart';
import '../services/telegram_service.dart';
import '../services/settings_service.dart';
// import '../services/api_service.dart';
import '../models/order_item.dart';
import '../models/payment_record.dart';
import '../services/ai_office_service.dart'; // [Added] AI Office Webhook
import './activity_repository.dart';
import './debtor_repository.dart'; // Added
import './stock_repository.dart'; // ✅ Added for composite stock deduction
import 'package:decimal/decimal.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/schema/order_collection.dart';
import '../services/local_db_service.dart';
import '../services/sync_service.dart';
import '../services/sales/loyalty_award_service.dart';

part 'sales/sales_command_extension.dart';
part 'sales/sales_query_extension.dart';
part 'sales/sales_analytics_extension.dart';
part 'sales/sales_return_extension.dart';
part 'sales/sales_edit_order_extension.dart'; // ✅ [NEW] แก้ไขบิล UNPAID

class SalesRepository {
  final MySQLService _dbService;
  final ActivityRepository _activityRepo;
  final DebtorRepository _debtorRepo;
  final StockRepository _stockRepo;
  late final LoyaltyAwardService _loyaltyAwardService =
      LoyaltyAwardService(db: _dbService);

  SalesRepository({
    MySQLService? dbService,
    ActivityRepository? activityRepo,
    DebtorRepository? debtorRepo,
    StockRepository? stockRepo,
  })  : _dbService = dbService ?? MySQLService(),
        _activityRepo = activityRepo ?? ActivityRepository(),
        _debtorRepo = debtorRepo ?? DebtorRepository(dbService: dbService),
        _stockRepo = stockRepo ?? StockRepository();

  // --- Helpers ---
  // --- 9. Helpers ---
  Future<void> _triggerLineReceipt(
      int orderId, int customerId, double amount) async {
    try {
      // 1. Get Customer Line ID & Points from Local DB
      if (!_dbService.isConnected()) await _dbService.connect();
      final res = await _dbService.query(
        'SELECT line_user_id, currentPoints FROM customer WHERE id = :id',
        {'id': customerId},
      );

      if (res.isNotEmpty) {
        final lineUserId = res.first['line_user_id'];
        final currentPoints = res.first['currentPoints'];

        if (lineUserId != null && lineUserId.toString().isNotEmpty) {
          // 2. Call Backend API (Fire & Forget)
          final baseUrl = SettingsService().apiUrl;
          final url = Uri.parse('$baseUrl/line-internal/push-receipt');
          http
              .post(
            url,
            headers: SettingsService().internalApiHeaders,
            body: jsonEncode({
              'lineUserId': lineUserId.toString(),
              'orderId': orderId.toString(),
              'amount': amount,
              'points': currentPoints ?? 0,
            }),
          )
              .timeout(const Duration(seconds: 5), onTimeout: () {
            return http.Response('Timeout', 408);
          }).then((response) {
            if (response.statusCode != 200) {
              LoggerService.warning('SalesRepository',
                  'Line Receipt Push Failed: ${response.body}');
            } else {
              LoggerService.info('SalesRepository',
                  'Line Receipt Triggered for Order #$orderId');
            }
          }).catchError((e) {
            LoggerService.error(
                'SalesRepository', 'Line Receipt Connection Error', e);
          });
        }
      }
    } catch (e) {
      LoggerService.error('SalesRepository', 'Line Receipt Logic Error', e);
    }
  }

  // ✅ Helper for Telegram Notification
  Future<void> _notifyTelegram(
      int orderId, double amount, String method, List<OrderItem> items) async {
    LoggerService.info(
        'SalesRepository', 'Triggering Telegram Notify for Order #$orderId...');
    try {
      final bool isCredit = method.toUpperCase().contains('CREDIT') ||
          method.contains('เงินเชื่อ') ||
          method.contains('ลงบัญชี');

      // แจ้งเตือนผ่าน n8n Hub (LXC 105)
      TelegramService().sendEvent(
        isCredit ? 'credit_sale' : 'payment',
        data: {
          'orderId': orderId,
          'grandTotal': amount,
          'paymentMethod': method,
          'isCredit': isCredit,
          'itemsCount': items.length,
        },
      );
    } catch (e) {
      LoggerService.error('SalesRepository', 'Telegram Notify Error', e);
    }
  }
}
