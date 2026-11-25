part of 'product_controller.dart';

extension _ProductWriteHandlers on ProductController {
  // GET /api/v1/products/id/:id
  Future<Response> _getProductById(Request request, String idStr) async {
    try {
      stdout.writeln('🆔 API: Fetching product by ID: $idStr'); // Log
      final id = int.tryParse(idStr);
      if (id == null) {
        return Response.badRequest(body: jsonEncode({'error': 'Invalid ID'}));
      }

      final conn = await DbConfig().connection;
      final result = await conn.execute(
        'SELECT * FROM product WHERE id = :id LIMIT 1',
        {'id': id},
      );

      if (result.rows.isEmpty) {
        return Response.notFound(jsonEncode({'error': 'Product not found'}));
      }

      final product = _mapProduct(result.rows.first.assoc());

      return Response.ok(
        jsonEncode(product),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Fetch by ID failed: $e'}),
      );
    }
  }

  /// PUT /api/v1/products/:id/price
  /// Updates retail price and optionally wholesale price, with audit log in activity_log
  Future<Response> _updateProductPrice(Request request, String idStr) async {
    try {
      final id = int.tryParse(idStr);
      if (id == null || id <= 0) {
        return Response.badRequest(body: jsonEncode({'error': 'Invalid product ID'}));
      }

      final payload = await request.readAsString();
      final Map<String, dynamic> data = jsonDecode(payload);

      final double? newRetail = data['retailPrice'] != null
          ? double.tryParse(data['retailPrice'].toString())
          : (data['price'] != null ? double.tryParse(data['price'].toString()) : null);

      if (newRetail == null || newRetail < 0) {
        return Response.badRequest(body: jsonEncode({'error': 'Invalid retail price'}));
      }

      final double? newWholesale = data['wholesalePrice'] != null
          ? double.tryParse(data['wholesalePrice'].toString())
          : null;

      final String reason = data['reason']?.toString().trim() ?? 'แก้ไขราคาผ่าน S-Link';
      final String updatedBy = data['updatedBy']?.toString().trim() ?? 'Admin';

      final conn = await DbConfig().connection;

      // 1. Fetch existing product data
      final existingRes = await conn.execute(
        'SELECT id, name, barcode, retailPrice, wholesalePrice FROM product WHERE id = :id',
        {'id': id},
      );

      if (existingRes.rows.isEmpty) {
        return Response.notFound(jsonEncode({'error': 'Product not found'}));
      }

      final oldRow = existingRes.rows.first.assoc();
      final String prodName = oldRow['name']?.toString() ?? 'Product #$id';
      final double oldRetail = double.tryParse(oldRow['retailPrice']?.toString() ?? '0') ?? 0.0;
      final double oldWholesale = double.tryParse(oldRow['wholesalePrice']?.toString() ?? '0') ?? 0.0;

      // 2. Build Update SQL
      final Map<String, dynamic> params = {
        'id': id,
        'retailPrice': newRetail,
      };

      String updateSql = 'UPDATE product SET retailPrice = :retailPrice';
      if (newWholesale != null) {
        updateSql += ', wholesalePrice = :wholesalePrice';
        params['wholesalePrice'] = newWholesale;
      }
      updateSql += ' WHERE id = :id';

      await conn.execute(updateSql, params);

      // 3. Write Audit Log to activity_log
      try {
        final wholesaleInfo = newWholesale != null
            ? ', ส่ง ฿${oldWholesale.toStringAsFixed(2)} -> ฿${newWholesale.toStringAsFixed(2)}'
            : '';
        final auditDetails =
            'เปลี่ยนราคา [$prodName]: ปลีก ฿${oldRetail.toStringAsFixed(2)} -> ฿${newRetail.toStringAsFixed(2)}$wholesaleInfo โดย $updatedBy (เหตุผล: $reason)';

        await conn.execute(
          '''
          INSERT INTO activity_log (action, details, createdAt)
          VALUES ('PRODUCT_PRICE_UPDATE', :details, NOW())
          ''',
          {
            'details': 'Product #$id | $auditDetails',
          },
        );
      } catch (logErr) {
        stdout.writeln('⚠️ Failed to write activity_log for price update: $logErr');
      }

      stdout.writeln('✅ Price updated for product $id ($prodName): $oldRetail -> $newRetail by $updatedBy');

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'ปรับปรุงราคาสำเร็จ',
          'productId': id,
          'oldRetailPrice': oldRetail,
          'newRetailPrice': newRetail,
          'wholesalePrice': newWholesale,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Update price failed: $e'}),
      );
    }
  }

  /// GET /api/v1/products/:id/sales-history?limit=50&offset=0
  /// Fetches summary and chronological sales history for a specific product
  Future<Response> _getProductSalesHistory(Request request, String idStr) async {
    try {
      final id = int.tryParse(idStr);
      if (id == null || id <= 0) {
        return Response.badRequest(body: jsonEncode({'error': 'Invalid product ID'}));
      }

      final limit = int.tryParse(request.url.queryParameters['limit'] ?? '50') ?? 50;
      final offset = int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;

      final conn = await DbConfig().connection;

      // 1. Fetch Product Basic Info
      final prodRes = await conn.execute(
        '''
        SELECT p.id, p.name, p.barcode, p.retailPrice, p.stockQuantity, COALESCE(u.name, 'ชิ้น') as unit 
        FROM product p 
        LEFT JOIN unit u ON p.unitId = u.id 
        WHERE p.id = :id
        ''',
        {'id': id},
      );

      if (prodRes.rows.isEmpty) {
        return Response.notFound(jsonEncode({'error': 'Product not found'}));
      }

      final prodRow = prodRes.rows.first.assoc();

      // 2. Fetch Summary Statistics
      final summaryRes = await conn.execute(
        '''
        SELECT 
          COUNT(DISTINCT oi.orderId) as totalOrders,
          COALESCE(SUM(oi.quantity), 0) as totalQuantitySold,
          COALESCE(SUM(oi.total), 0) as totalSalesAmount,
          MAX(o.createdAt) as lastSaleDate
        FROM orderitem oi
        INNER JOIN `order` o ON oi.orderId = o.id
        WHERE oi.productId = :pid AND o.status != 'CANCELLED'
        ''',
        {'pid': id},
      );

      final summaryRow = summaryRes.rows.isNotEmpty ? summaryRes.rows.first.assoc() : {};
      final int totalOrders = int.tryParse(summaryRow['totalOrders']?.toString() ?? '0') ?? 0;
      final double totalQuantitySold = double.tryParse(summaryRow['totalQuantitySold']?.toString() ?? '0') ?? 0.0;
      final double totalSalesAmount = double.tryParse(summaryRow['totalSalesAmount']?.toString() ?? '0') ?? 0.0;
      final String? lastSaleDate = summaryRow['lastSaleDate']?.toString();

      // 3. Fetch Itemized Sales Timeline
      final historyRes = await conn.execute(
        '''
        SELECT 
          oi.id as orderItemId,
          oi.orderId,
          oi.productId,
          oi.productName,
          oi.quantity,
          oi.price,
          oi.discount,
          oi.total as itemTotal,
          o.createdAt as saleDate,
          o.paymentMethod,
          o.status as orderStatus,
          COALESCE(NULLIF(TRIM(CONCAT(IFNULL(c.firstName, ''), ' ', IFNULL(c.lastName, ''))), ''), 'ลูกค้าทั่วไป') as customerName,
          c.phone as customerPhone,
          COALESCE(u.displayName, u.username, 'แคชเชียร์') as cashierName
        FROM orderitem oi
        INNER JOIN `order` o ON oi.orderId = o.id
        LEFT JOIN customer c ON o.customerId = c.id
        LEFT JOIN user u ON o.userId = u.id
        WHERE oi.productId = :pid AND o.status != 'CANCELLED'
        ORDER BY o.createdAt DESC
        LIMIT :limit OFFSET :offset
        ''',
        {
          'pid': id,
          'limit': limit,
          'offset': offset,
        },
      );

      final historyList = historyRes.rows.map((row) {
        final d = row.assoc();
        return {
          'orderItemId': int.tryParse(d['orderItemId']?.toString() ?? '0') ?? 0,
          'orderId': int.tryParse(d['orderId']?.toString() ?? '0') ?? 0,
          'productId': int.tryParse(d['productId']?.toString() ?? '0') ?? 0,
          'productName': d['productName']?.toString() ?? '',
          'quantity': double.tryParse(d['quantity']?.toString() ?? '0') ?? 0.0,
          'price': double.tryParse(d['price']?.toString() ?? '0') ?? 0.0,
          'discount': double.tryParse(d['discount']?.toString() ?? '0') ?? 0.0,
          'itemTotal': double.tryParse(d['itemTotal']?.toString() ?? '0') ?? 0.0,
          'saleDate': d['saleDate']?.toString() ?? '',
          'paymentMethod': d['paymentMethod']?.toString() ?? 'CASH',
          'orderStatus': d['orderStatus']?.toString() ?? 'COMPLETED',
          'customerName': d['customerName']?.toString() ?? 'ลูกค้าทั่วไป',
          'customerPhone': d['customerPhone']?.toString(),
          'cashierName': d['cashierName']?.toString() ?? 'แคชเชียร์',
        };
      }).toList();

      return Response.ok(
        jsonEncode({
          'product': {
            'id': int.tryParse(prodRow['id']?.toString() ?? '0') ?? 0,
            'name': prodRow['name']?.toString() ?? '',
            'barcode': prodRow['barcode']?.toString() ?? '',
            'retailPrice': double.tryParse(prodRow['retailPrice']?.toString() ?? '0') ?? 0.0,
            'stockQuantity': double.tryParse(prodRow['stockQuantity']?.toString() ?? '0') ?? 0.0,
            'unit': prodRow['unit']?.toString() ?? 'ชิ้น',
          },
          'summary': {
            'totalOrders': totalOrders,
            'totalQuantitySold': totalQuantitySold,
            'totalSalesAmount': totalSalesAmount,
            'lastSaleDate': lastSaleDate,
          },
          'history': historyList,
          'hasMore': historyList.length == limit,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to fetch sales history: $e'}),
      );
    }
  }
}

// PUT /api/v1/products/:id
Future<Response> _updateProduct(Request request, String idStr) async {
  try {
    final id = int.tryParse(idStr);
    if (id == null) {
      return Response.badRequest(body: jsonEncode({'error': 'Invalid ID'}));
    }

    final payload = await request.readAsString();
    final Map<String, dynamic> data = jsonDecode(payload);

    stdout.writeln('✏️ API: Updating product ID: $id');

    final conn = await DbConfig().connection;

    // Build Dynamic Update Query
    List<String> updates = [];
    Map<String, dynamic> params = {'id': id};

    if (data.containsKey('name')) {
      updates.add('name = :name');
      params['name'] = data['name'];
    }
    if (data.containsKey('barcode')) {
      updates.add('barcode = :barcode');
      params['barcode'] = data['barcode'];
    }
    if (data.containsKey('retailPrice')) {
      updates.add('retailPrice = :retailPrice');
      params['retailPrice'] = data['retailPrice'];
    }
    if (data.containsKey('wholesalePrice')) {
      updates.add('wholesalePrice = :wholesalePrice');
      params['wholesalePrice'] = data['wholesalePrice'];
    }
    else if (data.containsKey('price') && !data.containsKey('retailPrice')) {
      // Alias for retailPrice
      updates.add('retailPrice = :price');
      params['price'] = data['price'];
    }

    if (updates.isEmpty) {
      return Response.badRequest(
        body: jsonEncode({'error': 'No fields to update'}),
      );
    }

    final sql = 'UPDATE product SET ${updates.join(', ')} WHERE id = :id';

    final result = await conn.execute(sql, params);

    if (result.affectedRows > BigInt.zero) {
      return Response.ok(
        jsonEncode({
          'message': 'Product updated successfully',
          'success': true,
        }),
        headers: {'content-type': 'application/json'},
      );
    } else {
      // Check if product exists if no rows affected
      final check = await conn.execute(
        'SELECT id FROM product WHERE id = :id',
        {'id': id},
      );
      if (check.rows.isEmpty) {
        return Response.notFound(jsonEncode({'error': 'Product not found'}));
      }
      // Exists but nothing changed
      return Response.ok(
        jsonEncode({'message': 'No changes made', 'success': true}),
        headers: {'content-type': 'application/json'},
      );
    }
  } catch (e) {
    return Response.internalServerError(
      body: jsonEncode({'error': 'Update failed: $e'}),
    );
  }
}
