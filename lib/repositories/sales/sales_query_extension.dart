part of '../sales_repository.dart';

extension SalesQueryExtension on SalesRepository {
  // --- 2. ดึงข้อมูลการขาย (สำหรับ Dashboard) ---
  Future<List<Map<String, dynamic>>> getOrdersByDateRange(
    DateTime start,
    DateTime end, {
    int? limit,
    int offset = 0,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final costSql = await reportItemCostSql();
      final sql = '''
        (SELECT 
          o.id, 
          o.orderNumber,
          o.sales_channel,
          o.grandTotal as amount, 
          o.received, 
          o.paymentMethod, 
          o.createdAt, 
          o.status,
          c.firstName as customerName,
          (SELECT COUNT(*) FROM orderitem WHERE orderId = o.id) as itemCount,
          (SELECT CASE WHEN COUNT(*) = COUNT($costSql) THEN COALESCE(SUM($costSql), 0) ELSE NULL END FROM orderitem oi WHERE oi.orderId = o.id) as totalCost,
          o.id as refId,
          o.note,
          COALESCE(o.bill_entity, 'PERSONAL_OLD') as billEntity,
          'ORDER' as type
        FROM `order` o
        LEFT JOIN customer c ON o.customerId = c.id
        WHERE o.createdAt BETWEEN :start AND :end
          AND o.status IN ('COMPLETED', 'HELD', 'UNPAID', 'PAID'))

        UNION ALL

        (SELECT 
          dt.id, 
          NULL as orderNumber,
          'POS' as sales_channel,
          ABS(dt.amount) as amount, 
          ABS(dt.amount) as received,
          COALESCE(dt.paymentMethod, 'TRANSFER') as paymentMethod, 
          dt.createdAt, 
          'COMPLETED' as status,
          c.firstName as customerName,
          0 as itemCount,
          0 as totalCost,
          dt.orderId as refId,
          dt.note,
          'PERSONAL_OLD' as billEntity,
          'DEBT_PAYMENT' as type
        FROM debtor_transaction dt
        JOIN customer c ON dt.customerId = c.id
        WHERE dt.createdAt BETWEEN :start AND :end
          AND dt.transactionType IN ('DEBT_PAYMENT', 'PAYMENT')
          AND (dt.isDeleted = 0 OR dt.isDeleted IS NULL))

        ORDER BY createdAt DESC
        ${limit == null ? '' : 'LIMIT $limit OFFSET $offset'};
      ''';
      return await _dbService.query(sql, {
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
      });
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error in getOrdersByDateRange', e);
      return [];
    }
  }

  // --- 3. ดึงรายละเอียดบิล ---
  Future<Map<String, dynamic>?> getOrderWithItems(int orderId) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final sqlOrder = '''
        SELECT o.*, c.firstName, c.lastName, c.phone, c.line_user_id
        FROM `order` o
        LEFT JOIN customer c ON o.customerId = c.id
        WHERE o.id = :id
      ''';

      final orderRes = await _dbService.query(sqlOrder, {'id': orderId});
      if (orderRes.isEmpty) return null;

      final orderData = orderRes.first;
      final costSql = await reportItemCostSql();
      final itemsRes = await _dbService.query(
        '''
        SELECT oi.*, $costSql AS reportCost
        FROM orderitem oi 
        LEFT JOIN product p ON oi.productId = p.id 
        WHERE oi.orderId = :id ORDER BY oi.id ASC
        ''',
        {'id': orderId},
      );

      orderData['reportCost'] = itemsRes.any((r) => r['reportCost'] == null)
          ? null : itemsRes.fold<double>(0, (sum, r) => sum + (double.tryParse('${r['reportCost']}') ?? 0));
      final List<OrderItem> items = [];
      final List<OrderItem> returns = [];
      final Map<int, double> returnedMap = {};

      for (var row in itemsRes) {
        double qty = double.tryParse(row['quantity'].toString()) ?? 0;
        if (qty < 0) {
          final item = OrderItem.fromJson(row);
          returns.add(item);
          returnedMap[item.productId] =
              (returnedMap[item.productId] ?? 0) + qty.abs();
        } else {
          items.add(OrderItem.fromJson(row));
        }
      }

      return {
        'order': orderData,
        'items': items,
        'returns': returns,
        'returnedMap': returnedMap,
      };
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error fetching order details', e);
      return null;
    }
  }

  // --- 4. ค้นหาบิลจากสินค้า ---
  Future<List<Map<String, dynamic>>> findOrdersByProduct(int productId) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      const sql = '''
        SELECT 
          o.id as orderId, 
          o.createdAt, 
          oi.quantity, 
          oi.price, 
          c.firstName, 
          c.lastName, 
          c.phone
        FROM orderitem oi
        JOIN `order` o ON oi.orderId = o.id
        LEFT JOIN customer c ON o.customerId = c.id
        WHERE oi.productId = :pid AND o.status IN ('COMPLETED', 'UNPAID')
        ORDER BY o.createdAt DESC
        LIMIT 20;
      ''';
      return await _dbService.query(sql, {'pid': productId});
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error finding orders by product', e);
      return [];
    }
  }

  // --- 6. ประวัติการซื้อลูกค้า ---
  Future<List<Map<String, dynamic>>> getOrdersByCustomer(int customerId, {int? limit, int? offset}) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      String limitClause = '';
      if (limit != null) {
        limitClause = 'LIMIT $limit';
        if (offset != null) {
          limitClause += ' OFFSET $offset';
        }
      }

      final sql = '''
        SELECT o.id, o.grandTotal, o.paymentMethod, o.createdAt, o.status,
               (SELECT COUNT(*) FROM orderitem WHERE orderId = o.id) as itemCount
        FROM `order` o
        WHERE o.customerId = :cid
        ORDER BY o.createdAt DESC
        $limitClause;
      ''';
      return await _dbService.query(sql, {'cid': customerId});
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error in getOrdersByCustomer', e);
      return [];
    }
  }

  // 11. Helper to get Voided Orders
  Future<List<Map<String, dynamic>>> getVoidedOrders() async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      const sql = '''
        SELECT o.*, c.firstName, c.lastName
        FROM `order` o
        LEFT JOIN customer c ON o.customerId = c.id
        WHERE o.status = 'VOID'
        ORDER BY o.createdAt DESC
        LIMIT 100;
      ''';
      return await _dbService.query(sql);
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error fetching voided orders', e);
      return [];
    }
  }

  // Fix 6 Phase 7.1: ย้าย raw SQL ออกจาก PosStateManager.sendToDeliveryFromHistory
  // Manager ไม่ควรรู้จัก SQL — ให้ Repository จัดการแทน
  Future<Map<String, dynamic>?> getOrderForDelivery(int orderId) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final sqlOrder = '''
        SELECT o.*, c.*, o.id AS orderId, c.id AS customerId
        FROM `order` o
        LEFT JOIN customer c ON o.customerId = c.id
        WHERE o.id = :id
      ''';
      final orderRes = await _dbService.query(sqlOrder, {'id': orderId});
      if (orderRes.isEmpty) return null;

      final orderData = orderRes.first;
      final itemsRes = await _dbService.query(
        'SELECT * FROM orderitem WHERE orderId = :id',
        {'id': orderId},
      );

      return {
        'orderData': orderData,
        'items': itemsRes,
      };
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error fetching order for delivery', e);
      return null;
    }
  }

  // --- 12. ค้นหาบิลตามรหัสบิล, ชื่อลูกค้า หรือเบอร์โทรศัพท์ ---
  Future<List<Map<String, dynamic>>> searchOrders(String query) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final cleanQuery = query.replaceAll('#', '').trim();
      final isNum = int.tryParse(cleanQuery) != null;
      final queryId = isNum ? int.parse(cleanQuery) : -1;
      final searchPattern = '%$cleanQuery%';

      final costSql = await reportItemCostSql();
      final sql = '''
        (SELECT 
          o.id, 
          o.grandTotal as amount, 
          o.received, 
          o.paymentMethod, 
          o.createdAt, 
          o.status,
          c.firstName as customerName,
          (SELECT COUNT(*) FROM orderitem WHERE orderId = o.id) as itemCount,
          (SELECT CASE WHEN COUNT(*) = COUNT($costSql) THEN COALESCE(SUM($costSql), 0) ELSE NULL END FROM orderitem oi WHERE oi.orderId = o.id) as totalCost,
          o.id as refId,
          '' as note,
          COALESCE(o.bill_entity, 'PERSONAL_OLD') as billEntity,
          'ORDER' as type
        FROM `order` o
        LEFT JOIN customer c ON o.customerId = c.id
        WHERE (o.id = :queryId 
               OR c.firstName LIKE :pattern 
               OR c.lastName LIKE :pattern 
               OR c.phone LIKE :pattern)
          AND o.status IN ('COMPLETED', 'HELD', 'UNPAID', 'PAID', 'VOID', 'CANCELLED'))

        UNION ALL

        (SELECT 
          dt.id, 
          ABS(dt.amount) as amount, 
          ABS(dt.amount) as received,
          COALESCE(dt.paymentMethod, 'TRANSFER') as paymentMethod, 
          dt.createdAt, 
          'COMPLETED' as status,
          c.firstName as customerName,
          0 as itemCount,
          0 as totalCost,
          dt.orderId as refId,
          dt.note,
          'PERSONAL_OLD' as billEntity,
          'DEBT_PAYMENT' as type
        FROM debtor_transaction dt
        JOIN customer c ON dt.customerId = c.id
        WHERE (dt.id = :queryId 
               OR dt.orderId = :queryId
               OR c.firstName LIKE :pattern 
               OR c.lastName LIKE :pattern 
               OR c.phone LIKE :pattern)
          AND dt.transactionType IN ('DEBT_PAYMENT', 'PAYMENT')
          AND (dt.isDeleted = 0 OR dt.isDeleted IS NULL))

        ORDER BY createdAt DESC
        LIMIT 100;
      ''';

      return await _dbService.query(sql, {
        'queryId': queryId,
        'pattern': searchPattern,
      });
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error searching orders', e);
      return [];
    }
  }

  // --- 11. ดึงประวัติราคาเดิมที่เคยขายลูกค้า (Quick Customer Last Price) ---
  Future<List<Map<String, dynamic>>> getCustomerLastPrices({
    required int customerId,
    required int productId,
    int limit = 3,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final sql = '''
        SELECT 
          oi.price, 
          oi.discount, 
          oi.total, 
          oi.quantity, 
          oi.conversionFactor,
          ROUND((oi.total / oi.quantity), 2) AS netUnitPrice,
          o.id AS orderId, 
          o.createdAt
        FROM orderitem oi
        JOIN `order` o ON oi.orderId = o.id
        WHERE o.customerId = :customerId
          AND oi.productId = :productId
          AND o.status NOT IN ('VOID', 'CANCELLED')
          AND oi.quantity > 0
        ORDER BY o.createdAt DESC
        LIMIT $limit;
      ''';
      return await _dbService.query(sql, {
        'customerId': customerId,
        'productId': productId,
      });
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error getting customer last prices', e);
      return [];
    }
  }

  // --- 12. ค้นหาบิลสำหรับคืนสินค้า (Phase 2 Safe Linked Returns) ---
  Future<List<Map<String, dynamic>>> findEligibleOrdersForReturn({
    int? customerId,
    int? productId,
    String? query,
    int limit = 30,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final whereClauses = <String>[
        "o.status IN ('COMPLETED', 'UNPAID', 'PAID')",
        "o.status != 'VOID'",
        "(o.grandTotal > 0 OR o.total > 0)",
      ];
      final params = <String, dynamic>{};

      if (customerId != null && customerId > 0) {
        whereClauses.add("o.customerId = :customerId");
        params['customerId'] = customerId;
      }

      if (productId != null && productId > 0) {
        whereClauses.add(
            "EXISTS (SELECT 1 FROM orderitem oi_m WHERE oi_m.orderId = o.id AND oi_m.productId = :productId AND oi_m.quantity > 0)");
        params['productId'] = productId;
      }

      if (query != null && query.trim().isNotEmpty) {
        final q = query.trim();
        final exactId = int.tryParse(q);
        if (exactId != null) {
          whereClauses.add("(o.id = :exactId OR o.orderNumber LIKE :likeQ OR c.phone LIKE :likeQ)");
          params['exactId'] = exactId;
          params['likeQ'] = '%$q%';
        } else {
          whereClauses.add("(o.orderNumber LIKE :likeQ OR c.firstName LIKE :likeQ OR c.lastName LIKE :likeQ OR c.phone LIKE :likeQ)");
          params['likeQ'] = '%$q%';
        }
      }

      final whereSql = whereClauses.join(' AND ');
      final sql = '''
        SELECT 
          o.id, 
          o.orderNumber, 
          o.customerId, 
          o.total, 
          o.discount, 
          o.grandTotal, 
          o.paymentMethod, 
          o.status, 
          o.createdAt, 
          c.firstName, 
          c.lastName, 
          c.phone,
          (SELECT COUNT(*) FROM reward_coupon rc WHERE rc.order_id = o.id) AS couponCount,
          (SELECT COUNT(*) FROM order_point_usage opu WHERE opu.order_id = o.id) AS pointUsageCount,
          (SELECT COUNT(*) FROM orderitem oi_ret WHERE oi_ret.orderId = o.id AND oi_ret.quantity < 0) AS legacyReturnCount
        FROM `order` o
        LEFT JOIN customer c ON o.customerId = c.id
        WHERE $whereSql
        ORDER BY o.createdAt DESC
        LIMIT $limit;
      ''';

      final orders = await _dbService.query(sql, params);
      if (orders.isEmpty) return orders;

      // แนบข้อมูลโปรโมชันของแต่ละบิล (ถ้าตาราง order_promotion_usage พร้อมใช้งาน)
      try {
        final idsCsv = orders
            .map((r) => int.tryParse(r['id']?.toString() ?? '0') ?? 0)
            .where((id) => id > 0)
            .join(',');
        if (idsCsv.isNotEmpty) {
          final promoRows = await _dbService.query('''
            SELECT order_id, GROUP_CONCAT(promotion_name SEPARATOR ' + ') AS promoNames,
                   COUNT(*) AS promoCount, COALESCE(SUM(discount_amount), 0) AS promoDiscount
            FROM order_promotion_usage
            WHERE order_id IN ($idsCsv)
            GROUP BY order_id
          ''');
          final promoByOrder = <int, Map<String, dynamic>>{
            for (final pr in promoRows)
              (int.tryParse(pr['order_id']?.toString() ?? '0') ?? 0): pr,
          };
          return orders.map((ord) {
            final oid = int.tryParse(ord['id']?.toString() ?? '0') ?? 0;
            final pr = promoByOrder[oid];
            if (pr == null) return ord;
            return {
              ...ord,
              'promoCount': pr['promoCount'],
              'promoNames': pr['promoNames'],
              'promoDiscount': pr['promoDiscount'],
            };
          }).toList();
        }
      } catch (_) {}

      return orders;
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error in findEligibleOrdersForReturn', e);
      return [];
    }
  }

  // --- 13. ดึงรายการสินค้าและโควตาคืนของบิล (Phase 2 Safe Linked Returns) ---
  Future<Map<String, dynamic>?> getOrderReturnQuotaDetails(int orderId) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final orderRes = await _dbService.query('''
        SELECT 
          o.id, 
          o.orderNumber, 
          o.customerId, 
          o.total, 
          o.discount, 
          o.grandTotal, 
          o.paymentMethod, 
          o.status, 
          o.createdAt, 
          c.firstName, 
          c.lastName, 
          c.phone,
          (SELECT COUNT(*) FROM reward_coupon rc WHERE rc.order_id = o.id) AS couponCount,
          (SELECT COUNT(*) FROM order_point_usage opu WHERE opu.order_id = o.id) AS pointUsageCount,
          (SELECT COUNT(*) FROM orderitem oi_ret WHERE oi_ret.orderId = o.id AND oi_ret.quantity < 0) AS legacyReturnCount
        FROM `order` o
        LEFT JOIN customer c ON o.customerId = c.id
        WHERE o.id = :id
      ''', {'id': orderId});

      if (orderRes.isEmpty) return null;
      final orderData = orderRes.first;

      final itemsRes = await _dbService.query('''
        SELECT 
          oi.id,
          oi.orderId,
          oi.productId,
          oi.productName,
          oi.quantity,
          oi.price,
          oi.discount,
          oi.total,
          oi.conversionFactor,
          oi.comment,
          COALESCE(p.costPrice, oi.costPrice) as costPrice,
          p.barcode
        FROM orderitem oi
        LEFT JOIN product p ON oi.productId = p.id
        WHERE oi.orderId = :id AND oi.quantity > 0
        ORDER BY oi.id ASC
      ''', {'id': orderId});

      // 1. ดึงประวัติการคืนแบบเชื่อมโยง (External Linked Returns จากบิลอื่น)
      final externalReturnsRes = await _dbService.query('''
        SELECT 
          oi.original_order_item_id,
          oi.productId,
          SUM(ABS(oi.quantity)) as returnedQty,
          SUM(ABS(oi.total)) as refundedTotal
        FROM orderitem oi
        JOIN `order` o ON o.id = oi.orderId
        WHERE (oi.original_order_id = :id OR oi.original_order_item_id IN (SELECT id FROM orderitem WHERE orderId = :id))
          AND oi.quantity < 0
          AND o.status NOT IN ('VOID', 'CANCELLED')
        GROUP BY oi.original_order_item_id, oi.productId
      ''', {'id': orderId});

      // 2. ดึงประวัติการคืนแบบเดิมในบิลเดียวกัน (Legacy Internal Returns)
      final internalReturnsRes = await _dbService.query('''
        SELECT productId, SUM(ABS(quantity)) as returnedQty, SUM(ABS(total)) as refundedTotal
        FROM orderitem
        WHERE orderId = :id AND quantity < 0 AND (original_order_item_id IS NULL OR original_order_item_id = 0)
        GROUP BY productId
      ''', {'id': orderId});

      final Map<int, double> combinedReturnedQtyMap = {};
      final Map<int, double> combinedRefundedTotalMap = {};

      for (var row in externalReturnsRes) {
        final origItemId = int.tryParse(row['original_order_item_id']?.toString() ?? '') ?? 0;
        final pid = int.tryParse(row['productId']?.toString() ?? '') ?? 0;
        final q = double.tryParse(row['returnedQty']?.toString() ?? '') ?? 0.0;
        final t = double.tryParse(row['refundedTotal']?.toString() ?? '') ?? 0.0;

        if (origItemId > 0) {
          combinedReturnedQtyMap[origItemId] = (combinedReturnedQtyMap[origItemId] ?? 0.0) + q;
          combinedRefundedTotalMap[origItemId] = (combinedRefundedTotalMap[origItemId] ?? 0.0) + t;
        } else if (pid > 0) {
          combinedReturnedQtyMap[pid] = (combinedReturnedQtyMap[pid] ?? 0.0) + q;
          combinedRefundedTotalMap[pid] = (combinedRefundedTotalMap[pid] ?? 0.0) + t;
        }
      }

      for (var row in internalReturnsRes) {
        final pid = int.tryParse(row['productId']?.toString() ?? '') ?? 0;
        final q = double.tryParse(row['returnedQty']?.toString() ?? '') ?? 0.0;
        final t = double.tryParse(row['refundedTotal']?.toString() ?? '') ?? 0.0;
        if (pid > 0) {
          combinedReturnedQtyMap[pid] = (combinedReturnedQtyMap[pid] ?? 0.0) + q;
          combinedRefundedTotalMap[pid] = (combinedRefundedTotalMap[pid] ?? 0.0) + t;
        }
      }

      List<Map<String, dynamic>> promoUsages = const [];
      try {
        promoUsages = await _dbService.query('''
          SELECT promotion_id, promotion_name, promotion_type, discount_amount, promo_snapshot
          FROM order_promotion_usage
          WHERE order_id = :id
          ORDER BY id ASC
        ''', {'id': orderId});
      } catch (_) {}

      return {
        'order': orderData,
        'items': itemsRes,
        'returnedQtyMap': combinedReturnedQtyMap,
        'refundedTotalMap': combinedRefundedTotalMap,
        'promoUsages': promoUsages,
      };
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error in getOrderReturnQuotaDetails', e);
      return null;
    }
  }

  // --- 14. ตรวจสอบว่าเคยมีประวัติคืนสินค้านี้แบบไม่ผูกบิลหรือไม่ ---
  Future<bool> checkCustomerUnlinkedReturnHistory({
    required int customerId,
    required int productId,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final res = await _dbService.query('''
        SELECT oi.id
        FROM orderitem oi
        JOIN `order` o ON oi.orderId = o.id
        WHERE o.customerId = :customerId
          AND oi.productId = :productId
          AND oi.quantity < 0
          AND (o.note NOT LIKE '%อ้างอิงบิล%' OR o.note IS NULL)
        LIMIT 1;
      ''', {
        'customerId': customerId,
        'productId': productId,
      });
      return res.isNotEmpty;
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error checking unlinked return history', e);
      return false;
    }
  }
}

