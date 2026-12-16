import 'dart:async';
import '../logger_service.dart';

class AdvanceSyncService {
  Timer? _syncTimer;

  void startSyncTimer() {
    _syncTimer?.cancel();
    LoggerService.info(
        'AdvanceSync', 'Firestore polling disabled (SQL Single Source of Truth).');
  }

  void stopSyncTimer() {
    _syncTimer?.cancel();
  }

  Future<void> syncAdvanceRequestsFromCloud() async {
    LoggerService.info(
        'AdvanceSync', 'Skipped Firestore sync — HR advances read directly from MySQL.');
  }
}
