import 'dart:async';
import 'dart:io';
import 'package:firedart/firedart.dart';

/// Weekly auto-purge for legacy Firestore collections (> 7 days old).
/// Keeps Firestore lightweight while MySQL remains the Single Source of Truth.
class FirestoreCleanupService {
  static final FirestoreCleanupService _instance =
      FirestoreCleanupService._internal();
  factory FirestoreCleanupService() => _instance;
  FirestoreCleanupService._internal();

  static const _projectId = 'fir-link-a8266';
  static const _collections = <String>[
    'jobs',
    'commands',
    'stock_alerts',
    'shop_work_logs',
    'holiday_logs',
    'advance_money_requests',
    'attendance_logs',
    'orders',
  ];

  Timer? _timer;
  bool _running = false;

  void start() {
    _timer?.cancel();
    unawaited(purgeExpired());
    _timer = Timer.periodic(const Duration(hours: 24), (_) {
      unawaited(purgeExpired());
    });
    stdout.writeln('🧹 [FirestoreCleanup] Weekly 7-day auto-purge scheduled.');
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  DateTime? _extractDocDate(Map<String, dynamic> data) {
    const keys = [
      'created_at',
      'createdAt',
      'logged_at',
      'loggedAt',
      'updated_at',
      'completed_at',
      'timestamp',
    ];
    for (final k in keys) {
      final raw = data[k];
      if (raw is DateTime) return raw.toUtc();
      if (raw != null) {
        final parsed = DateTime.tryParse(raw.toString());
        if (parsed != null) return parsed.toUtc();
      }
    }
    return null;
  }

  Future<int> purgeExpired({Duration maxAge = const Duration(days: 7)}) async {
    if (_running) return 0;
    _running = true;
    int deletedCount = 0;
    try {
      if (!Firestore.initialized) {
        Firestore.initialize(_projectId);
      }
      final cutoff = DateTime.now().toUtc().subtract(maxAge);
      for (final col in _collections) {
        try {
          final docs = await Firestore.instance.collection(col).limit(200).get();
          for (final doc in docs) {
            final dt = _extractDocDate(doc.map);
            if (dt != null && dt.isBefore(cutoff)) {
              await Firestore.instance.collection(col).document(doc.id).delete();
              deletedCount++;
            }
          }
        } catch (e) {
          // Non-fatal: Firestore rules or offline network must never block POS API
          stderr.writeln('⚠️ [FirestoreCleanup] Skip $col: $e');
        }
      }
      if (deletedCount > 0) {
        stdout.writeln(
            '🧹 [FirestoreCleanup] Purged $deletedCount Firestore docs (>7 days).');
      }
    } catch (e) {
      stderr.writeln('⚠️ [FirestoreCleanup] Non-fatal init error: $e');
    } finally {
      _running = false;
    }
    return deletedCount;
  }
}
