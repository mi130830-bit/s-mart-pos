import '../../services/mysql_service.dart';

enum DeliveryQueueRange {
  today,
  week,
  month,
}

extension DeliveryQueueRangeLabel on DeliveryQueueRange {
  String get label {
    switch (this) {
      case DeliveryQueueRange.today:
        return 'วันนี้';
      case DeliveryQueueRange.week:
        return 'สัปดาห์นี้';
      case DeliveryQueueRange.month:
        return 'เดือนนี้';
    }
  }
}

class PendingDeliveryJobItem {
  final int orderId;
  final String customerName;
  final String status;
  final DateTime? createdAt;

  const PendingDeliveryJobItem({
    required this.orderId,
    required this.customerName,
    required this.status,
    this.createdAt,
  });

  bool get isInProgress {
    final s = status.toUpperCase();
    return s == 'IN_PROGRESS' ||
        s == 'DELIVERING' ||
        s == 'PICKED_UP' ||
        s == 'ON_THE_WAY';
  }

  String get statusLabel => isInProgress ? 'กำลังวิ่งส่ง' : 'รอจัดส่ง';
}

class PendingDeliveryQueueSummary {
  final List<PendingDeliveryJobItem> jobs;

  const PendingDeliveryQueueSummary({required this.jobs});

  int get totalCount => jobs.length;
  int get inProgressCount => jobs.where((j) => j.isInProgress).length;
  int get pendingCount => totalCount - inProgressCount;
  bool get hasPending => totalCount > 0;
}

class DeliveryQueueService {
  static final DeliveryQueueService _instance = DeliveryQueueService._internal();
  factory DeliveryQueueService() => _instance;
  DeliveryQueueService._internal();

  /// ดึงรายการคิวจัดส่ง (Delivery) ที่ยังไม่เสร็จสมบูรณ์ (ไม่นับงานรับเอง pickup)
  Future<PendingDeliveryQueueSummary> fetchPendingDeliveryQueue({
    DeliveryQueueRange range = DeliveryQueueRange.today,
  }) async {
    try {
      final db = MySQLService();
      final dateFilter = switch (range) {
        DeliveryQueueRange.today => 'AND DATE(dj.createdAt) >= CURDATE()',
        DeliveryQueueRange.week =>
          'AND DATE(dj.createdAt) >= CURDATE() - INTERVAL 6 DAY',
        DeliveryQueueRange.month =>
          'AND YEAR(dj.createdAt) = YEAR(CURDATE()) AND MONTH(dj.createdAt) = MONTH(CURDATE())',
      };
      final result = await db.execute('''
        SELECT
          dj.orderId,
          COALESCE(dj.status, 'PENDING') AS status,
          dj.createdAt,
          COALESCE(
            NULLIF(TRIM(CONCAT(COALESCE(c.firstName, ''), ' ', COALESCE(c.lastName, ''))), ''),
            'ลูกค้าทั่วไป'
          ) AS customerName
        FROM delivery_jobs dj
        LEFT JOIN `order` o ON o.id = dj.orderId
        LEFT JOIN customer c ON c.id = o.customerId
        WHERE UPPER(COALESCE(dj.status, 'PENDING')) NOT IN ('COMPLETED', 'CANCELLED', 'DELIVERED')
          AND LOWER(COALESCE(dj.jobType, 'delivery')) = 'delivery'
          $dateFilter
        ORDER BY dj.createdAt ASC
        LIMIT 50
      ''');

      final items = result.rows.map((row) {
        final orderId = int.tryParse(row.colByName('orderId')?.toString() ?? '') ?? 0;
        final status = row.colByName('status')?.toString() ?? 'PENDING';
        final customerName = row.colByName('customerName')?.toString().trim() ?? 'ลูกค้าทั่วไป';
        final createdRaw = row.colByName('createdAt')?.toString();
        final createdAt = createdRaw != null ? DateTime.tryParse(createdRaw) : null;
        return PendingDeliveryJobItem(
          orderId: orderId,
          customerName: customerName.isEmpty ? 'ลูกค้าทั่วไป' : customerName,
          status: status,
          createdAt: createdAt,
        );
      }).toList();

      return PendingDeliveryQueueSummary(jobs: items);
    } catch (_) {
      return const PendingDeliveryQueueSummary(jobs: []);
    }
  }
}
