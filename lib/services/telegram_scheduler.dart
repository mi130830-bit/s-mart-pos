import 'dart:async';
import 'package:flutter/foundation.dart';

class TelegramScheduler {
  static final TelegramScheduler _instance = TelegramScheduler._internal();
  factory TelegramScheduler() => _instance;
  TelegramScheduler._internal();

  Timer? _timer;

  // Key to store the last reported hour (e.g., "2023-10-27 10:00")
  static const String keyLastReportedHour = 'telegram_last_reported_hour';

  // Start the scheduler - Deactivated because n8n Hub (LXC 105) handles hourly sales centrally
  void start() {
    _timer?.cancel();
    _timer = null;
    debugPrint('ℹ️ [TelegramScheduler] Deactivated: Hourly sales is managed centrally by n8n on LXC 105.');
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
