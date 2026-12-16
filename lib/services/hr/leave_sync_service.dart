import 'dart:async';
import '../logger_service.dart';

class LeaveSyncService {
  Timer? _syncTimer;

  void startSyncTimer() {
    _syncTimer?.cancel();
    LoggerService.info(
        'LeaveSync', 'Firestore polling disabled (SQL Single Source of Truth).');
  }

  void stopSyncTimer() {
    _syncTimer?.cancel();
  }

  Future<void> syncLeaveRequestsFromCloud() async {
    LoggerService.info(
        'LeaveSync', 'Skipped Firestore sync — HR leaves read directly from MySQL.');
  }
}
