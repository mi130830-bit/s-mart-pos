part of '../sales_repository.dart';

extension SalesAnalyticsExtension on SalesRepository {
  // ✅ Direct cost calculation with fallback to product master cost price
  Future<String> reportItemCostSql() async {
    final exists = await _dbService.query("SHOW TABLES LIKE 'order_item_audit_snapshot'");
    final snapshot = exists.isEmpty ? 'NULL' : '''(SELECT s.cost_amount
      FROM order_item_audit_snapshot s WHERE s.order_item_id = oi.id
      AND s.quantity = oi.quantity AND s.line_total = oi.total
      AND s.conversion_factor = COALESCE(oi.conversionFactor, 1))''';
    return '''COALESCE($snapshot, CASE
      WHEN oi.costPrice > 0 THEN oi.costPrice * oi.quantity * COALESCE(oi.conversionFactor, 1)
      WHEN (SELECT p.costPrice FROM product p WHERE p.id = oi.productId) > 0 
        THEN (SELECT p.costPrice FROM product p WHERE p.id = oi.productId) * oi.quantity * COALESCE(oi.conversionFactor, 1)
      WHEN oi.productId <= 0 THEN 0 
      ELSE 0 END)''';
  }

  Future<double> getCashReceiptsByDateRange(DateTime start, DateTime end) async {
    final orders = await PaymentTotalsService(_dbService).byOrder(start, end, strictLegacy: true);
    double total = 0;
    for (final order in orders) {
      final tenders = order['totals'] as Map<String, double>;
      if ((tenders['UNKNOWN'] ?? 0).abs() > 0.001) {
        throw StateError('บิล #${order['id']} ไม่ระบุวิธีรับเงิน ตรวจยอดรับเงินจริงก่อน');
      }
      total += (tenders['CASH'] ?? 0) + (tenders['TRANSFER'] ?? 0);
    }
    final debt = await _dbService.query('''SELECT COALESCE(SUM(-amount), 0) AS total
      FROM debtor_transaction WHERE createdAt BETWEEN :start AND :end
      AND transactionType IN ('DEBT_PAYMENT', 'PAYMENT') AND COALESCE(isDeleted, 0) = 0''',
      {'start': start.toIso8601String(), 'end': end.toIso8601String()});
    return total + (double.tryParse('${debt.first['total']}') ?? 0);
  }
  // --- 7. Analytics & Schema ---

  // ✅ New Method for Credit Sales Summary
  Future<Map<String, dynamic>> getCreditStats(
      DateTime start, DateTime end) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      const sql = '''
        SELECT SUM(GREATEST(grandTotal - COALESCE(received, 0), 0)) as totalAmount, COUNT(id) as billCount
        FROM `order`
        WHERE createdAt BETWEEN :start AND :end
          AND status = 'UNPAID' AND grandTotal - COALESCE(received, 0) > 0.01
      ''';
      final res = await _dbService.query(sql, {
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
      });

      if (res.isNotEmpty) {
        return {
          'amount': double.tryParse(res.first['totalAmount'].toString()) ?? 0.0,
          'count': int.tryParse(res.first['billCount'].toString()) ?? 0,
        };
      }
      return {'amount': 0.0, 'count': 0};
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error getting credit stats', e);
      return {'amount': 0.0, 'count': 0};
    }
  }

  Future<List<Map<String, dynamic>>> getSalesStatsByDateRange(
      DateTime start, DateTime end, String periodType) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      String groupByFormat = periodType == 'DAILY'
          ? '%Y-%m-%d'
          : (periodType == 'MONTHLY' ? '%Y-%m' : '%Y');

      final sqlSales = """
        SELECT DATE_FORMAT(createdAt, '$groupByFormat') AS label,
          SUM(grandTotal) AS totalSales, COUNT(*) AS orderCount
        FROM `order` WHERE createdAt BETWEEN :start AND :end
          AND status IN ('COMPLETED', 'UNPAID', 'PAID')
        GROUP BY label ORDER BY label
      """;
      final salesRes = await _dbService.query(sqlSales,
          {'start': start.toIso8601String(), 'end': end.toIso8601String()});

      final itemCost = await reportItemCostSql();
      final sqlCost = """
        SELECT DATE_FORMAT(o.createdAt, '$groupByFormat') AS label,
          SUM($itemCost) AS totalCost,
          SUM(CASE WHEN $itemCost IS NULL THEN 1 ELSE 0 END) AS missingCostCount
        FROM `order` o JOIN orderitem oi ON oi.orderId = o.id
        WHERE o.createdAt BETWEEN :start AND :end
          AND o.status IN ('COMPLETED', 'UNPAID', 'PAID')
        GROUP BY label ORDER BY label
      """;
      final costRes = await _dbService.query(sqlCost,
          {'start': start.toIso8601String(), 'end': end.toIso8601String()});

      // 3. Merge Data
      Map<String, Map<String, dynamic>> merged = {};

      for (var row in salesRes) {
        String label = row['label'].toString();
        merged[label] = {
          'label': label,
          'totalSales': double.tryParse(row['totalSales'].toString()) ?? 0.0,
          'orderCount': int.tryParse(row['orderCount'].toString()) ?? 0,
          'totalCost': 0.0,
        };
      }

      for (var row in costRes) {
        String label = row['label'].toString();
        final missing = int.tryParse('${row['missingCostCount']}') ?? 0;
        double cost = double.tryParse('${row['totalCost']}') ?? 0.0;
        if (merged.containsKey(label)) {
          merged[label]!['totalCost'] = cost;
          merged[label]!['missingCostCount'] = missing;
        } else {
          // If there's cost but no sales (unlikely but possible if logic changes), default sales to 0
          merged[label] = {
            'label': label,
            'totalSales': 0.0,
            'orderCount': 0,
            'totalCost': cost,
          };
        }
      }

      return merged.values.toList();
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error getting sales stats', e);
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> getTopProductsByDateRange(
      DateTime start, DateTime end,
      {int limit = 10}) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final sql = '''
        SELECT oi.productName as name, SUM(oi.quantity) as qty, SUM(oi.total) as totalSales
        FROM orderitem oi JOIN `order` o ON oi.orderId = o.id
        WHERE o.createdAt BETWEEN :start AND :end AND o.status IN ('COMPLETED', 'UNPAID')
        GROUP BY oi.productId, oi.productName ORDER BY qty DESC LIMIT $limit;
      ''';
      return await _dbService.query(sql,
          {'start': start.toIso8601String(), 'end': end.toIso8601String()});
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error in getTopProductsByDateRange', e);
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> getDetailedOrdersForExport(
      DateTime start, DateTime end) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      const sql = '''
        SELECT o.id as orderId, o.createdAt, c.id as customerId, c.memberCode, c.firstName as customerName,
               oi.productName, oi.quantity, oi.price as unitPrice, oi.total as amount
        FROM `order` o JOIN orderitem oi ON o.id = oi.orderId LEFT JOIN customer c ON o.customerId = c.id
        WHERE o.createdAt BETWEEN :start AND :end AND o.status IN ('COMPLETED', 'UNPAID')
        ORDER BY o.createdAt DESC;
      ''';
      return await _dbService.query(sql,
          {'start': start.toIso8601String(), 'end': end.toIso8601String()});
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error in getDetailedOrdersForExport', e);
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> getPaymentMethodStats(
      DateTime start, DateTime end) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final orders = await PaymentTotalsService(_dbService).byOrder(start, end);
      final stats = <String, Map<String, dynamic>>{};
      for (final order in orders) {
        final totals = order['totals'] as Map<String, double>;
        for (final entry in totals.entries) {
          final row = stats.putIfAbsent(entry.key,
              () => {'method': entry.key, 'total': 0.0, 'count': 0});
          row['total'] = (row['total'] as double) + entry.value;
          row['count'] = (row['count'] as int) + 1;
        }
      }
      return stats.values.toList()
        ..sort((a, b) => (b['total'] as double).compareTo(a['total'] as double));
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error in getPaymentMethodStats', e);
      return [];
    }
  }


}
