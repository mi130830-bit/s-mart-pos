part of '../stock_repository.dart';

extension PurchaseOrderQueryExtension on StockRepository {
  ({String whereClause, Map<String, dynamic> params}) _buildPurchaseOrderFilter({
    String? status,
    DateTime? startDate,
    DateTime? endDate,
    int? supplierId,
    bool? isPaid,
  }) {
    final List<String> conditions = [];
    final params = <String, dynamic>{};

    if (status != null) {
      conditions.add('po.status = :status');
      params['status'] = status;
    }
    if (startDate != null) {
      conditions.add('po.createdAt >= :startDate');
      params['startDate'] = startDate.toIso8601String();
    }
    if (endDate != null) {
      conditions.add('po.createdAt <= :endDate');
      params['endDate'] = endDate.toIso8601String();
    }
    if (supplierId != null) {
      conditions.add('po.supplierId = :supplierId');
      params['supplierId'] = supplierId;
    }
    if (isPaid != null) {
      conditions.add('po.isPaid = :isPaid');
      params['isPaid'] = isPaid ? 1 : 0;
    }

    final whereClause =
        conditions.isNotEmpty ? 'WHERE ${conditions.join(" AND ")}' : '';
    return (whereClause: whereClause, params: params);
  }

  Future<List<Map<String, dynamic>>> getPurchaseOrders({
    String? status,
    DateTime? startDate,
    DateTime? endDate,
    int? supplierId,
    bool? isPaid,
    int limit = 50,
    int offset = 0,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();

    final filter = _buildPurchaseOrderFilter(
      status: status,
      startDate: startDate,
      endDate: endDate,
      supplierId: supplierId,
      isPaid: isPaid,
    );
    final params = Map<String, dynamic>.from(filter.params)
      ..['limit'] = limit
      ..['offset'] = offset;

    final sql = '''
      SELECT po.id, po.supplierId, po.documentNo, po.supplierInvoiceNo, po.tax_invoice_date,
             po.totalAmount, po.vat_base_amount, po.vat_amount, po.is_disallowed_vat, po.owner_type,
             po.status,
             po.note, po.vatType, po.creditDays, po.dueDate, po.isPaid, po.paidAt,
             po.paymentMethod, po.paymentBank, po.slipImageUrl, po.paymentNote,
             po.createdAt, po.updatedAt,
             s.name as supplierName, 
             (SELECT COUNT(*) FROM purchase_order_item WHERE poId = po.id) as itemCount
      FROM purchase_order po
      LEFT JOIN supplier s ON po.supplierId = s.id
      ${filter.whereClause}
      ORDER BY po.createdAt DESC
      LIMIT :limit OFFSET :offset
    ''';

    return await _dbService.query(sql, params);
  }

  /// Aggregate totals across all matching purchase orders (not limited by page size).
  Future<Map<String, dynamic>> getPurchaseOrderSummary({
    String? status,
    DateTime? startDate,
    DateTime? endDate,
    int? supplierId,
    bool? isPaid,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();

    final filter = _buildPurchaseOrderFilter(
      status: status,
      startDate: startDate,
      endDate: endDate,
      supplierId: supplierId,
      isPaid: isPaid,
    );

    final sql = '''
      SELECT COUNT(*) AS billCount,
             COALESCE(SUM(po.totalAmount), 0) AS totalAmount,
             COALESCE(SUM(CASE WHEN po.isPaid = 1 THEN po.totalAmount ELSE 0 END), 0) AS paidAmount,
             COALESCE(SUM(CASE WHEN COALESCE(po.isPaid, 0) = 0 THEN po.totalAmount ELSE 0 END), 0) AS unpaidAmount
      FROM purchase_order po
      ${filter.whereClause}
    ''';

    final res = await _dbService.query(sql, filter.params);
    return res.isNotEmpty
        ? res.first
        : {
            'billCount': 0,
            'totalAmount': 0,
            'paidAmount': 0,
            'unpaidAmount': 0,
          };
  }

  /// Monthly receiving summary grouped by YYYY-MM.
  Future<List<Map<String, dynamic>>> getPurchaseOrderMonthlySummary({
    String status = 'RECEIVED',
    int? supplierId,
    bool? isPaid,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();

    final filter = _buildPurchaseOrderFilter(
      status: status,
      supplierId: supplierId,
      isPaid: isPaid,
    );

    final sql = '''
      SELECT DATE_FORMAT(po.createdAt, '%Y-%m') AS ym,
             COUNT(*) AS billCount,
             COALESCE(SUM(po.totalAmount), 0) AS totalAmount,
             COALESCE(SUM(CASE WHEN po.isPaid = 1 THEN po.totalAmount ELSE 0 END), 0) AS paidAmount,
             COALESCE(SUM(CASE WHEN COALESCE(po.isPaid, 0) = 0 THEN po.totalAmount ELSE 0 END), 0) AS unpaidAmount
      FROM purchase_order po
      ${filter.whereClause}
      GROUP BY ym
      ORDER BY ym DESC
    ''';

    return await _dbService.query(sql, filter.params);
  }

  Future<List<Map<String, dynamic>>> getPurchaseOrderItems(int poId) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    const sql = 'SELECT * FROM purchase_order_item WHERE poId = :id';
    return await _dbService.query(sql, {'id': poId});
  }

  Future<Map<String, dynamic>?> getPurchaseOrderById(int id) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    final sql = '''
      SELECT po.*, s.name as supplierName, 
             (SELECT COUNT(*) FROM purchase_order_item WHERE poId = po.id) as itemCount
      FROM purchase_order po
      LEFT JOIN supplier s ON po.supplierId = s.id
      WHERE po.id = :id
    ''';
    final res = await _dbService.query(sql, {'id': id});
    return res.isNotEmpty ? res.first : null;
  }
}
