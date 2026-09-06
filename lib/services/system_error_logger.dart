import 'dart:io';
import 'package:flutter/foundation.dart';
import '../repositories/activity_repository.dart';

/// Global System Error Logger for POS Desktop
/// Captures unhandled exceptions, UI rendering errors, and platform errors,
/// then persists them to MySQL `activity_log` (action: 'APP_ERROR')
/// and a local fallback log file (`logs/pos_error.log`).
class SystemErrorLogger {
  static final SystemErrorLogger _instance = SystemErrorLogger._internal();
  factory SystemErrorLogger() => _instance;
  SystemErrorLogger._internal();

  final ActivityRepository _activityRepo = ActivityRepository();
  final Set<String> _recentErrors = {};
  DateTime? _lastClearTime;

  /// Initialize global Flutter error hooks
  void init() {
    FlutterError.onError = (FlutterErrorDetails details) {
      // Print in debug mode
      FlutterError.presentError(details);
      logError(
        details.exception,
        details.stack,
        context: 'FlutterError: ${details.context?.toDescription() ?? "UI Exception"}',
      );
    };

    PlatformDispatcher.instance.onError = (error, stack) {
      logError(error, stack, context: 'PlatformDispatcher (Async Unhandled)');
      return true; // Mark as handled to prevent hard OS crash where possible
    };
  }

  /// Log an error with throttling and deduplication
  Future<void> logError(dynamic error, dynamic stack, {String? context}) async {
    try {
      final now = DateTime.now();
      // Clear throttle cache every 60 seconds
      if (_lastClearTime == null || now.difference(_lastClearTime!).inSeconds > 60) {
        _recentErrors.clear();
        _lastClearTime = now;
      }

      final errorStr = error?.toString() ?? 'Unknown Error';
      // Deduplicate identical errors within 60s
      final cacheKey = '$context:$errorStr';
      if (_recentErrors.contains(cacheKey)) {
        return;
      }
      _recentErrors.add(cacheKey);

      final hostname = Platform.localHostname;
      String shortStack = '';
      if (stack != null) {
        final lines = stack.toString().split('\n');
        // Take top 3 lines of stack trace
        shortStack = lines.take(3).map((l) => l.trim()).join(' | ');
      }

      final details = '[$hostname] ${context ?? "Error"}: $errorStr ${shortStack.isNotEmpty ? "($shortStack)" : ""}';

      // 1. Asynchronously log to MySQL activity_log (non-blocking, 3s timeout)
      _activityRepo.log(
        action: 'APP_ERROR',
        details: details.length > 1000 ? details.substring(0, 1000) : details,
      ).timeout(const Duration(seconds: 3), onTimeout: () {});

      // 2. Fallback: Local log file in logs/pos_error.log
      _writeToLocalFile(details);
    } catch (e) {
      debugPrint('Failed in SystemErrorLogger: $e');
    }
  }

  void _writeToLocalFile(String details) {
    try {
      final logDir = Directory('logs');
      if (!logDir.existsSync()) {
        logDir.createSync(recursive: true);
      }
      final file = File('logs/pos_error.log');
      final line = '[${DateTime.now().toIso8601String()}] $details\n';
      file.writeAsStringSync(line, mode: FileMode.append, flush: false);
    } catch (_) {}
  }
}
