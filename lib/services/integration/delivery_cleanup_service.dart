import 'dart:async';
import '../../services/firebase_service.dart';
import '../../services/firestore_rest_service.dart';
import '../../services/mysql_service.dart';
import 'delivery_distance_service.dart';
import '../logger_service.dart';

class DeliveryCleanupService {
  final MySQLService _dbService;
  // ignore: unused_field
  final FirebaseService _firebaseService;
  // ignore: unused_field
  final DeliveryDistanceService _distanceService;
  Timer? _cleanupTimer;
  DateTime? _lastFirestorePurgeAt;

  DeliveryCleanupService(
    this._dbService,
    this._firebaseService,
    this._distanceService,
  );

  void startAutoCleanupTimer() {
    LoggerService.info('DeliveryCleanup', 'Starting Auto-Cleanup Timer for Pickup Jobs (SQL)...');
    _cleanupTimer?.cancel();
    unawaited(_purgeExpiredFirestoreDocsIfDue());
    _cleanupTimer = Timer.periodic(const Duration(hours: 1), (_) async {
      await cleanupExpiredPickupJobs();
      await cleanupArchivableJobs();
      await _purgeExpiredFirestoreDocsIfDue();
    });
  }

  Future<bool> ensureAuth({bool forceRefresh = false}) async => true;

  Future<void> cleanupExpiredPickupJobs() async {
    try {
      await _dbService.execute('''
        UPDATE delivery_jobs
        SET status = 'CANCELLED'
        WHERE jobType IN ('pickup', 'customer_pickup')
          AND status = 'PENDING'
          AND TIMESTAMPDIFF(MINUTE, createdAt, NOW()) >= 15
      ''');
    } catch (e) {
      LoggerService.error('DeliveryCleanup', 'Error in cleanupExpiredPickupJobs', e);
    }
  }

  Future<void> cleanupArchivableJobs() async {
    // SQL-First: Backend /api/v1/jobs/complete archives directly to delivery_history
    // and marks delivery_jobs COMPLETED. Kept for backward compatibility.
  }

  Future<void> _purgeExpiredFirestoreDocsIfDue() async {
    final now = DateTime.now();
    if (_lastFirestorePurgeAt != null &&
        now.difference(_lastFirestorePurgeAt!) < const Duration(hours: 24)) {
      return;
    }
    _lastFirestorePurgeAt = now;
    try {
      final deleted = await FirestoreRestService().purgeExpiredFirestoreDocs();
      if (deleted > 0) {
        LoggerService.info(
          'DeliveryCleanup',
          'Purged $deleted expired Firestore docs (>7 days)',
        );
      }
    } catch (e) {
      LoggerService.warning(
        'DeliveryCleanup',
        'Skipped periodic Firestore cleanup: $e',
      );
    }
  }

  void dispose() {
    _cleanupTimer?.cancel();
    LoggerService.info('DeliveryCleanup', 'Auto-Cleanup Timer Cancelled (disposed).');
  }
}
