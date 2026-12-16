import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/mysql_service.dart';

class PendingWorkLogState {
  final int pendingCount;
  final String latestDeliverer;
  final String latestSyncId;
  final String latestLogType;
  final bool isLoading;

  const PendingWorkLogState({
    this.pendingCount = 0,
    this.latestDeliverer = '',
    this.latestSyncId = '',
    this.latestLogType = 'stock_check',
    this.isLoading = false,
  });

  PendingWorkLogState copyWith({
    int? pendingCount,
    String? latestDeliverer,
    String? latestSyncId,
    String? latestLogType,
    bool? isLoading,
  }) {
    return PendingWorkLogState(
      pendingCount: pendingCount ?? this.pendingCount,
      latestDeliverer: latestDeliverer ?? this.latestDeliverer,
      latestSyncId: latestSyncId ?? this.latestSyncId,
      latestLogType: latestLogType ?? this.latestLogType,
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

      final countRows = await _db.query('''
        SELECT COUNT(DISTINCT l.sync_id) AS total
        FROM shop_work_logs l
        WHERE l.stock_checked_at IS NULL
          AND l.created_at >= DATE_SUB(NOW(), INTERVAL 7 DAY)
      ''');

      final int count = countRows.isNotEmpty
          ? (int.tryParse(countRows.first['total']?.toString() ?? '0') ?? 0)
          : 0;

      String deliverer = 'พนักงาน';
      String latestSyncId = '';
      String latestLogType = 'stock_check';

      if (count > 0) {
        final latestRows = await _db.query('''
          SELECT l.sync_id,
                 COALESCE(l.log_type, 'stock_check') AS log_type,
                 COALESCE(
                   CONVERT(e.display_name USING utf8mb4) COLLATE utf8mb4_unicode_ci,
                   CONVERT(u.displayName USING utf8mb4) COLLATE utf8mb4_unicode_ci,
                   CONVERT(l.deliverer_id USING utf8mb4) COLLATE utf8mb4_unicode_ci,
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
          ORDER BY l.created_at DESC
          LIMIT 1
        ''');
        if (latestRows.isNotEmpty) {
          latestSyncId = latestRows.first['sync_id']?.toString() ?? '';
          latestLogType =
              latestRows.first['log_type']?.toString() ?? 'stock_check';
          deliverer =
              latestRows.first['deliverer_name']?.toString() ?? 'พนักงาน';
        }
      }

      if (count > _lastKnownCount) {
        SystemSound.play(SystemSoundType.alert);
      }
      _lastKnownCount = count;

      state = state.copyWith(
        pendingCount: count,
        latestDeliverer: deliverer,
        latestSyncId: latestSyncId,
        latestLogType: latestLogType,
      );
    } catch (_) {}
  }

  void refresh() => checkPendingSilent();

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

final pendingWorkLogProvider =
    StateNotifierProvider<PendingWorkLogNotifier, PendingWorkLogState>(
  (ref) => PendingWorkLogNotifier(),
);
