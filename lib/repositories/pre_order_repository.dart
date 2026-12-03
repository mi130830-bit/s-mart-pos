import 'package:intl/intl.dart';
import '../services/mysql_service.dart';
import '../services/logger_service.dart';

class PreOrderQueueItem {
  final int id;
  final int orderId;
  final int productId;
  final String productName;
  final int? customerId;
  final String customerName;
  final String? customerPhone;
  final double qtyOrdered;
  final double qtyFulfilled;
  final String unitName;
  final double conversionFactor;
  final DateTime promisedDate;
  final String status; // WAITING, READY, COMPLETED, CANCELLED
  final String? note;
  final DateTime createdAt;
  final DateTime? readyAt;
  final DateTime? completedAt;

  const PreOrderQueueItem({
    required this.id,
    required this.orderId,
    required this.productId,
    required this.productName,
    this.customerId,
    required this.customerName,
    this.customerPhone,
    required this.qtyOrdered,
    required this.qtyFulfilled,
    this.unitName = '',
    this.conversionFactor = 1.0,
    required this.promisedDate,
    required this.status,
    this.note,
    required this.createdAt,
    this.readyAt,
    this.completedAt,
  });

  double get remainingQty =>
      (qtyOrdered - qtyFulfilled).clamp(0.0, double.infinity);

  factory PreOrderQueueItem.fromRow(Map<String, dynamic> row) {
    return PreOrderQueueItem(
      id: int.tryParse(row['id']?.toString() ?? '0') ?? 0,
      orderId: int.tryParse(row['order_id']?.toString() ?? '0') ?? 0,
      productId: int.tryParse(row['product_id']?.toString() ?? '0') ?? 0,
      productName: row['product_name']?.toString() ?? '',
      customerId: int.tryParse(row['customer_id']?.toString() ?? ''),
      customerName: row['customer_name']?.toString() ?? '',
      customerPhone: row['customer_phone']?.toString(),
      qtyOrdered: double.tryParse(row['qty_ordered']?.toString() ?? '0') ?? 0.0,
      qtyFulfilled:
          double.tryParse(row['qty_fulfilled']?.toString() ?? '0') ?? 0.0,
      unitName: row['unit_name']?.toString() ?? '',
      conversionFactor:
          double.tryParse(row['conversion_factor']?.toString() ?? '1') ?? 1.0,
      promisedDate:
          DateTime.tryParse(row['promised_date']?.toString() ?? '') ??
              DateTime.now(),
      status: row['status']?.toString() ?? 'WAITING',
      note: row['note']?.toString(),
      createdAt: DateTime.tryParse(row['created_at']?.toString() ?? '') ??
          DateTime.now(),
      readyAt: DateTime.tryParse(row['ready_at']?.toString() ?? ''),
      completedAt: DateTime.tryParse(row['completed_at']?.toString() ?? ''),
    );
  }
}

class PreOrderFulfillMatch {
  final int queueId;
  final int orderId;
  final int productId;
  final String productName;
  final String customerName;
  final String? customerPhone;
  final double allocatedQty;
  final double qtyOrdered;
  final double newQtyFulfilled;
  final bool isFullyReady;
  final DateTime promisedDate;

  const PreOrderFulfillMatch({
    required this.queueId,
    required this.orderId,
    required this.productId,
    required this.productName,
    required this.customerName,
    this.customerPhone,
    required this.allocatedQty,
    required this.qtyOrdered,
    required this.newQtyFulfilled,
    required this.isFullyReady,
    required this.promisedDate,
  });
}

class PreOrderRepository {
  final MySQLService _db;
  static bool _tableEnsured = false;

  PreOrderRepository({MySQLService? db}) : _db = db ?? MySQLService();

  Future<void> ensureTable() async {
    if (_tableEnsured) return;
    if (!_db.isConnected()) await _db.connect();
    await _db.execute('''
      CREATE TABLE IF NOT EXISTS pos_pre_order_queue (
        id INT AUTO_INCREMENT PRIMARY KEY,
        order_id INT NOT NULL,
        product_id INT NOT NULL,
        product_name VARCHAR(255) NOT NULL,
        customer_id INT NULL,
        customer_name VARCHAR(255) NOT NULL,
        customer_phone VARCHAR(64) NULL,
        qty_ordered DECIMAL(12,4) NOT NULL,
        qty_fulfilled DECIMAL(12,4) NOT NULL DEFAULT 0.0000,
        unit_name VARCHAR(64) NULL,
        conversion_factor DECIMAL(12,4) NOT NULL DEFAULT 1.0000,
        promised_date DATE NOT NULL,
        status ENUM('WAITING','READY','COMPLETED','CANCELLED') NOT NULL DEFAULT 'WAITING',
        note TEXT NULL,
        created_by INT NULL,
        created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        ready_at DATETIME NULL,
        completed_at DATETIME NULL,
        KEY idx_preorder_product_status (product_id, status),
        KEY idx_preorder_order (order_id),
        KEY idx_preorder_promised (promised_date, status)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ''');
    _tableEnsured = true;
  }

  Future<void> insertQueueItem({
    required int orderId,
    required int productId,
    required String productName,
    int? customerId,
    required String customerName,
    String? customerPhone,
    required double qtyOrdered,
    String unitName = '',
    double conversionFactor = 1.0,
    required DateTime promisedDate,
    String? note,
    int? createdBy,
  }) async {
    await ensureTable();
    await _db.execute('''
      INSERT INTO pos_pre_order_queue (
        order_id, product_id, product_name, customer_id, customer_name, customer_phone,
        qty_ordered, qty_fulfilled, unit_name, conversion_factor, promised_date, status, note, created_by
      ) VALUES (
        :oid, :pid, :pname, :cid, :cname, :cphone,
        :qty, 0, :unit, :factor, :pdate, 'WAITING', :note, :uid
      )
    ''', {
      'oid': orderId,
      'pid': productId,
      'pname': productName,
      'cid': (customerId != null && customerId > 0) ? customerId : null,
      'cname': customerName,
      'cphone': customerPhone,
      'qty': qtyOrdered,
      'unit': unitName,
      'factor': conversionFactor,
      'pdate': DateFormat('yyyy-MM-dd').format(promisedDate),
      'note': note,
      'uid': createdBy,
    });
  }

  Future<List<PreOrderQueueItem>> getQueueItems({
    String? status,
    String? search,
  }) async {
    await ensureTable();
    final where = <String>[];
    final params = <String, dynamic>{};
    if (status != null && status.isNotEmpty && status != 'ALL') {
      where.add('status = :status');
      params['status'] = status;
    }
    if (search != null && search.trim().isNotEmpty) {
      where.add(
          '(product_name LIKE :q OR customer_name LIKE :q OR customer_phone LIKE :q OR CAST(order_id AS CHAR) LIKE :q)');
      params['q'] = '%${search.trim()}%';
    }
    final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    final rows = await _db.query('''
      SELECT * FROM pos_pre_order_queue
      $whereSql
      ORDER BY FIELD(status, 'READY', 'WAITING', 'COMPLETED', 'CANCELLED'),
               promised_date ASC, id ASC
      LIMIT 300
    ''', params);
    return rows.map(PreOrderQueueItem.fromRow).toList();
  }

  Future<int> getActiveCount() async {
    try {
      await ensureTable();
      final rows = await _db.query(
        "SELECT COUNT(*) AS cnt FROM pos_pre_order_queue WHERE status IN ('WAITING', 'READY')",
      );
      if (rows.isEmpty) return 0;
      return int.tryParse(rows.first['cnt']?.toString() ?? '0') ?? 0;
    } catch (e) {
      LoggerService.warning('PreOrderRepo', 'getActiveCount error: $e');
      return 0;
    }
  }

  Future<({int count, double totalQty})> getWaitingSummaryForProduct(
      int productId) async {
    try {
      await ensureTable();
      final rows = await _db.query('''
        SELECT COUNT(*) AS cnt,
               COALESCE(SUM(GREATEST(qty_ordered - qty_fulfilled, 0)), 0) AS qty
        FROM pos_pre_order_queue
        WHERE product_id = :pid AND status IN ('WAITING', 'READY')
      ''', {'pid': productId});
      if (rows.isEmpty) return (count: 0, totalQty: 0.0);
      final cnt = int.tryParse(rows.first['cnt']?.toString() ?? '0') ?? 0;
      final qty = double.tryParse(rows.first['qty']?.toString() ?? '0') ?? 0.0;
      return (count: cnt, totalQty: qty);
    } catch (_) {
      return (count: 0, totalQty: 0.0);
    }
  }

  Future<void> updateStatus(int queueId, String newStatus) async {
    await ensureTable();
    if (newStatus == 'READY') {
      await _db.execute(
        "UPDATE pos_pre_order_queue SET status = 'READY', qty_fulfilled = qty_ordered, ready_at = COALESCE(ready_at, NOW()) WHERE id = :id",
        {'id': queueId},
      );
    } else if (newStatus == 'COMPLETED') {
      await _db.execute(
        "UPDATE pos_pre_order_queue SET status = 'COMPLETED', qty_fulfilled = qty_ordered, ready_at = COALESCE(ready_at, NOW()), completed_at = NOW() WHERE id = :id",
        {'id': queueId},
      );
    } else if (newStatus == 'CANCELLED') {
      await _db.execute(
        "UPDATE pos_pre_order_queue SET status = 'CANCELLED' WHERE id = :id",
        {'id': queueId},
      );
    }
  }

  /// จับคู่ตัดคิว Pre-Order แบบ FIFO (ตามวันนัดก่อน-หลัง) เมื่อรับสินค้าเข้าสต็อก
  Future<List<PreOrderFulfillMatch>> matchWaitingOrdersOnStockIn(
    int productId,
    double addedQty,
  ) async {
    if (productId <= 0 || addedQty <= 0.0001) return const [];
    await ensureTable();

    final rows = await _db.query('''
      SELECT * FROM pos_pre_order_queue
      WHERE product_id = :pid AND status = 'WAITING'
      ORDER BY promised_date ASC, id ASC
    ''', {'pid': productId});

    if (rows.isEmpty) return const [];

    final matches = <PreOrderFulfillMatch>[];
    double remaining = addedQty;

    for (final row in rows) {
      if (remaining <= 0.0001) break;
      final item = PreOrderQueueItem.fromRow(row);
      final need = item.remainingQty;
      if (need <= 0.0001) continue;

      final alloc = remaining >= need ? need : remaining;
      final newFulfilled = item.qtyFulfilled + alloc;
      final isReady = newFulfilled >= item.qtyOrdered - 0.0001;

      if (isReady) {
        await _db.execute('''
          UPDATE pos_pre_order_queue
          SET qty_fulfilled = qty_ordered, status = 'READY', ready_at = NOW()
          WHERE id = :id
        ''', {'id': item.id});
      } else {
        await _db.execute('''
          UPDATE pos_pre_order_queue
          SET qty_fulfilled = :fulfilled
          WHERE id = :id
        ''', {'fulfilled': newFulfilled, 'id': item.id});
      }

      matches.add(PreOrderFulfillMatch(
        queueId: item.id,
        orderId: item.orderId,
        productId: item.productId,
        productName: item.productName,
        customerName: item.customerName,
        customerPhone: item.customerPhone,
        allocatedQty: alloc,
        qtyOrdered: item.qtyOrdered,
        newQtyFulfilled: isReady ? item.qtyOrdered : newFulfilled,
        isFullyReady: isReady,
        promisedDate: item.promisedDate,
      ));
      remaining -= alloc;
    }

    return matches;
  }
}
