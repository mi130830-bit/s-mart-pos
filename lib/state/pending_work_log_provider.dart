import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/mysql_service.dart';

class PendingWorkLogState {
  final int pendingCount;
  final String latestDeliverer;
  final String latestSyncId;
  final bool isLoading;

  const PendingWorkLogState({
    this.pendingCount = 0,
    this.latestDeliverer = '',
    this.latestSyncId = '',
    this.isLoading = false,
  });

  PendingWorkLogState copyWith({
    int? pendingCount,
    String? latestDeliverer,
    String? latestSyncId,
    bool? isLoading,
  }) {
    return PendingWorkLogState(
      pendingCount: pendingCount ?? this.pendingCount,
      latestDeliverer: latestDeliverer ?? this.latestDeliverer,
      latestSyncId: latestSyncId ?? this.latestSyncId,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

class PendingWorkLogNotifier extends StateNotifier<PendingWorkLogState> {
  final MySQLService _db = MySQLService();
  Timer? _timer;
  int _lastKnownCount = 0;

  PendingWorkLogNotifier() : super(const PendingWorkLogState()) {
    checkPendingSilent();
    startPolling();
  }

  void startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 12), (_) {
      checkPendingSilent();
    });
  }

  Future<void> checkPendingSilent() async {
    try {
      if (!_db.isConnected()) {
        await _db.connect();
      }
      if (!_db.isConnected()) return;

      final rows = await _db.query('''
        SELECT COUNT(DISTINCT l.sync_id) as total,
               MAX(l.sync_id) as latest_sync_id,
               COALESCE(
                 MAX(CONVERT(e.display_name USING utf8mb4) COLLATE utf8mb4_unicode_ci),
                 MAX(CONVERT(u.displayName USING utf8mb4) COLLATE utf8mb4_unicode_ci),
                 MAX(CONVERT(l.deliverer_id USING utf8mb4) COLLATE utf8mb4_unicode_ci),
                 'พนักงาน'
               ) AS deliverer_name
        FROM shop_work_logs l
        LEFT JOIN employee_profile e
          ON e.id = (
            SELECT ep.id
            FROM employee_profile ep
            WHERE CONVERT(ep.firebase_uid USING utf8mb4) COLLATE utf8mb4_bin =
                  CONVERT(l.deliverer_id USING utf8mb4) COLLATE utf8mb4_bin
               OR CONVERT(CAST(ep.user_id AS CHAR) USING utf8mb4) COLLATE utf8mb4_unicode_ci =
                  CONVERT(l.deliverer_id USING utf8mb4) COLLATE utf8mb4_unicode_ci
               OR CONVERT(CAST(ep.id AS CHAR) USING utf8mb4) COLLATE utf8mb4_unicode_ci =
                  CONVERT(l.deliverer_id USING utf8mb4) COLLATE utf8mb4_unicode_ci
            ORDER BY ep.id ASC
            LIMIT 1
          )
        LEFT JOIN user u ON u.id = e.user_id
        WHERE l.stock_checked_at IS NULL
          AND l.created_at >= DATE_SUB(NOW(), INTERVAL 7 DAY)
      ''');

      int count = 0;
      String deliverer = 'พนักงาน';
      String latestSyncId = '';
      if (rows.isNotEmpty) {
        count = int.tryParse(rows.first['total']?.toString() ?? '0') ?? 0;
        deliverer = rows.first['deliverer_name']?.toString() ?? 'พนักงาน';
        latestSyncId = rows.first['latest_sync_id']?.toString() ?? '';
      }

      if (count > _lastKnownCount) {
        // 🔔 Play alert chime through computer speakers
        SystemSound.play(SystemSoundType.alert);
      }
      _lastKnownCount = count;

      state = state.copyWith(
        pendingCount: count,
        latestDeliverer: deliverer,
        latestSyncId: latestSyncId,
        isLoading: false,
      );
    } catch (_) {}
  }

  void refresh() {
    checkPendingSilent();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

final pendingWorkLogProvider =
    StateNotifierProvider<PendingWorkLogNotifier, PendingWorkLogState>((ref) {
  return PendingWorkLogNotifier();
});

final pendingWorkLogCountProvider = Provider<int>((ref) {
  return ref.watch(pendingWorkLogProvider).pendingCount;
});
