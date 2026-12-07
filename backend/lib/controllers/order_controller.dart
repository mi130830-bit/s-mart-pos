import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../db_config.dart';
import 'dart:io';
import '../services/line_service.dart';
import '../services/linked_stock_service.dart';
import '../services/loyalty_award_service.dart';
import '../firebase_config.dart';
import '../services/notification_dispatcher.dart';

class OrderController {
  Router get router {
    final router = Router();
    router.post('/', _createOrder);
    router.get('/daily-summary', _getDailySummary);
    router.get('/', _getOrders);
    router.get('/<id>', _getOrderDetail);
    return router;
  }

  // POST /api/v1/orders
  Future<Response> _createOrder(Request request) async {
    try {
      final payload =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;

      // Log for verification
      stdout.writeln('🧾 API: Creating Order...');
      stdout.writeln('📦 Payload: $payload');

      final conn = await DbConfig().connection;

      // Extract Header Data
      // ✅ Fix: Handle 0 or null customerId to avoid foreign key constraint errors
      var rawCustomerId = payload['customerId'];
      int? customerId;

      if (rawCustomerId != null) {
        if (rawCustomerId is int) {
          customerId = rawCustomerId > 0 ? rawCustomerId : null;
        } else if (rawCustomerId is String) {
          final parsed = int.tryParse(rawCustomerId);
          if (parsed != null && parsed > 0) {
            customerId = parsed;
          }
        }
      }

      final rawItems = payload['items'] as List? ?? [];
      if (rawItems.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Order items required'}),
          headers: {'content-type': 'application/json'},
        );
      }

      final String paymentMethod =
          (payload['paymentMethod']?.toString() ?? 'CASH').trim().toUpperCase();
      final jwtUser = request.context['user'];
      final int? jwtUserId = jwtUser is Map
          ? int.tryParse(jwtUser['id']?.toString() ?? '')
          : null;
      final int? userId = (payload['userId'] is int
              ? payload['userId'] as int
              : int.tryParse(payload['userId']?.toString() ?? '')) ??
          jwtUserId ??
          1;
      final String? note = payload['note']?.toString();
      final String? deliveryType = payload['deliveryType']?.toString() ??
          (note == 'DELIVERY_REQ' ? 'delivery' : null);
      final String? idempotencyKey =
          (payload['idempotencyKey'] ?? payload['clientRequestId'])
              ?.toString()
              .trim();
      final bool isCredit = paymentMethod == 'CREDIT';
      if (isCredit && customerId == null) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Customer required for CREDIT order'}),
          headers: {'content-type': 'application/json'},
        );
      }

      if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
        final existing = await conn.execute(
          'SELECT id FROM `order` WHERE idempotencyKey = :key LIMIT 1',
          {'key': idempotencyKey},
        );
        if (existing.rows.isNotEmpty) {
          final existingId =
              int.tryParse(existing.rows.first.colAt(0)?.toString() ?? '0') ?? 0;
          return Response.ok(
            jsonEncode({'message': 'Order already created', 'orderId': existingId}),
            headers: {'content-type': 'application/json'},
          );
        }
      }

      int newOrderId = 0;

      // Start Transaction
      await conn.execute('START TRANSACTION');

      try {
        double computedTotal = 0.0;
        final List<Map<String, dynamic>> resolvedItems = [];
        for (final rawItem in rawItems) {
          final pid = int.tryParse(rawItem['productId']?.toString() ?? '0') ?? 0;
          final qty = double.tryParse(rawItem['quantity']?.toString() ?? '0') ?? 0.0;
          if (pid <= 0 || qty <= 0) {
            throw FormatException('Invalid item productId=$pid quantity=$qty');
          }
          final pRes = await conn.execute(
            "SELECT id, name, COALESCE(retailPrice, 0) AS retailPrice, COALESCE(costPrice, 0) AS costPrice, COALESCE(owner_type, 'PERSONAL_OLD') AS owner_type, COALESCE(trackStock, 1) AS trackStock FROM product WHERE id = :id FOR UPDATE",
            {'id': pid},
          );
          if (pRes.rows.isEmpty) {
            throw StateError('Product #$pid not found');
          }
          final pRow = pRes.rows.first.assoc();
          final dbName = pRow['name']?.toString() ?? rawItem['productName']?.toString() ?? 'สินค้า #$pid';
          final dbRetail = double.tryParse(pRow['retailPrice']?.toString() ?? '0') ?? 0.0;
          final dbCost = double.tryParse(pRow['costPrice']?.toString() ?? '0') ?? 0.0;
          final ownerType = (pRow['owner_type']?.toString() ?? 'PERSONAL_OLD').toUpperCase();
          final trackStock = pRow['trackStock']?.toString() != '0';
          final lineDiscount = double.tryParse(rawItem['discount']?.toString() ?? '0') ?? 0.0;
          final lineTotal = (dbRetail * qty) - (lineDiscount > 0 ? lineDiscount : 0.0);
          computedTotal += lineTotal;
          resolvedItems.add({
            'productId': pid,
            'productName': dbName,
            'quantity': qty,
            'price': dbRetail,
            'costPrice': dbCost,
            'discount': lineDiscount > 0 ? lineDiscount : 0.0,
            'total': lineTotal,
            'ownerType': ownerType,
            'trackStock': trackStock,
          });
        }

        final double discount =
            (double.tryParse(payload['discount']?.toString() ?? '0') ?? 0.0)
                .clamp(0.0, computedTotal);
        final double grandTotal = (computedTotal - discount).clamp(0.0, double.infinity);
        final String status = isCredit ? 'UNPAID' : 'COMPLETED';
        final double receivedAmount = isCredit ? 0.0 : grandTotal;
        final String orderEntity = resolvedItems.every((e) => e['ownerType'] == 'COMPANY')
            ? 'COMPANY'
            : 'PERSONAL_OLD';

        // 1. Insert Order Header
        final sqlOrder = customerId == null
            ? '''
          INSERT INTO `order` (customerId, total, discount, grandTotal, paymentMethod, received, userId, branchId, status, deliveryType, note, idempotencyKey, bill_entity, createdAt)
          VALUES (NULL, :total, :disc, :grand, :pay, :recv, :uid, :bid, :status, :dtype, :note, :idem, :entity, NOW())
        '''
            : '''
          INSERT INTO `order` (customerId, total, discount, grandTotal, paymentMethod, received, userId, branchId, status, deliveryType, note, idempotencyKey, bill_entity, createdAt)
          VALUES (:cid, :total, :disc, :grand, :pay, :recv, :uid, :bid, :status, :dtype, :note, :idem, :entity, NOW())
        ''';

        final resOrder = await conn.execute(sqlOrder, {
          ...(customerId != null ? {'cid': customerId} : {}),
          'total': computedTotal,
          'disc': discount,
          'grand': grandTotal,
          'pay': paymentMethod,
          'recv': receivedAmount,
          'uid': userId,
          'bid': 1,
          'status': status,
          'dtype': deliveryType,
          'note': note,
          'idem': (idempotencyKey != null && idempotencyKey.isNotEmpty) ? idempotencyKey : null,
          'entity': orderEntity,
        });

        newOrderId = resOrder.lastInsertID.toInt();
        if (newOrderId == 0) throw Exception('Failed to get Order ID');

        // 2. Insert Order Items, deduct stock & log stockledger
        for (final item in resolvedItems) {
          final pid = item['productId'] as int;
          final qty = item['quantity'] as double;
          final ownerType = item['ownerType'] as String;
          await conn.execute(
            'INSERT INTO orderitem (orderId, productId, productName, quantity, price, costPrice, discount, total) VALUES (:oid, :pid, :pname, :qty, :price, :cost, :discount, :total)',
            {
              'oid': newOrderId,
              'pid': pid,
              'pname': item['productName'],
              'qty': qty,
              'price': item['price'],
              'cost': item['costPrice'],
              'discount': item['discount'],
              'total': item['total'],
            },
          );
          if (item['trackStock'] == true) {
            await LinkedStockService.deductStock(
              conn,
              productId: pid,
              qtyToDeduct: qty,
              orderId: newOrderId,
              note: 'Sale via S-Link Order',
            );
            await conn.execute(
              "UPDATE stockledger SET owner_type = :ownerType WHERE orderId = :oid AND productId = :pid AND transactionType = 'SALE'",
              {'ownerType': ownerType, 'oid': newOrderId, 'pid': pid},
            );
            if (ownerType == 'COMPANY') {
              await conn.execute(
                'UPDATE product SET company_stock_qty = GREATEST(0, COALESCE(company_stock_qty, 0) - :qty) WHERE id = :id',
                {'qty': qty, 'id': pid},
              );
            }
          }
        }

        // Track Mobile POS delivery orders in MySQL delivery_jobs for offline sync
        if (deliveryType == 'delivery') {
          await conn.execute(
            '''INSERT INTO delivery_jobs (orderId, status, createdAt)
               SELECT :oid, 'PENDING', NOW() FROM DUAL
               WHERE NOT EXISTS (SELECT 1 FROM delivery_jobs WHERE orderId = :oid)''',
            {'oid': newOrderId},
          );
        }

        // Record order_payment only when money is actually collected (skip unpaid CREDIT)
        if (!isCredit && receivedAmount > 0) {
          await conn.execute(
            '''INSERT INTO order_payment (orderId, paymentMethod, amount, createdAt)
               VALUES (:oid, :method, :amt, NOW())''',
            {
              'oid': newOrderId,
              'method': paymentMethod,
              'amt': receivedAmount,
            },
          );
        }

        final List items = resolvedItems;

        // ✅ 3. CREDIT: บันทึกหนี้ลูกค้าในตาราง debtor_transaction (ภายใน Transaction เดียวกัน)
        if (isCredit && customerId != null) {
          // ดึงยอดหนี้ปัจจุบันก่อน (FOR UPDATE ล็อกแถว)
          final debtRes = await conn.execute(
            'SELECT COALESCE(currentDebt, 0) as currentDebt FROM customer WHERE id = :id FOR UPDATE',
            {'id': customerId},
          );
          double currentDebt = 0.0;
          if (debtRes.numOfRows > 0) {
            currentDebt = double.tryParse(
                    debtRes.rows.first.colAt(0)?.toString() ?? '0') ??
                0.0;
          }
          final double balanceBefore = currentDebt;
          final double balanceAfter = currentDebt + grandTotal;

          // บันทึก Transaction Log
          await conn.execute(
            '''INSERT INTO debtor_transaction 
               (customerId, orderId, transactionType, amount, balanceBefore, balanceAfter, note, createdAt)
               VALUES (:cid, :oid, 'CREDIT_SALE', :amt, :bBefore, :bAfter, :note, NOW())''',
            {
              'cid': customerId,
              'oid': newOrderId,
              'amt': grandTotal,
              'bBefore': balanceBefore,
              'bAfter': balanceAfter,
              'note': 'ขายเชื่อจาก S-Link บิล #$newOrderId',
            },
          );

          // อัปเดต currentDebt ในตาราง customer
          await conn.execute(
            'UPDATE customer SET currentDebt = :amt WHERE id = :id',
            {'amt': balanceAfter, 'id': customerId},
          );

          stdout.writeln(
              '💳 CREDIT: Debt $grandTotal บาท บันทึกให้ Customer #$customerId แล้ว (หนี้รวม: $balanceAfter)');
        } else if (!isCredit && customerId != null) {
          await LoyaltyAwardService().awardClosedOrderWithinTransaction(
            conn,
            orderId: newOrderId,
            source: 'SLINK_ORDER',
          );
        }

        // Commit
        await conn.execute('COMMIT');
        stdout.writeln('✅ API: Order #$newOrderId created successfully.');

        // ---------------------------------------------------------
        // 🚀 [Line CRM] Send E-Receipt & n8n Sale Notification
        // ---------------------------------------------------------
        String? resolvedCustomerName = payload['customerName']?.toString();
        if (customerId != null) {
          try {
            final custRes = await conn.execute(
              'SELECT firstName, lastName, line_user_id FROM customer WHERE id = :id',
              {'id': customerId},
            );

            if (custRes.numOfRows > 0) {
              final row = custRes.rows.first;
              final fn = row.colAt(0)?.toString() ?? '';
              final ln = row.colAt(1)?.toString() ?? '';
              final fullName = '$fn $ln'.trim();
              if (fullName.isNotEmpty) resolvedCustomerName = fullName;
              final lineUserId = row.colAt(2); // line_user_id

              if (lineUserId != null && lineUserId.toString().isNotEmpty) {
                final receiptText =
                    '🧾 ขอบคุณที่ใช้บริการครับ\n'
                    'บิลเลขที่: #$newOrderId\n'
                    'ยอดสุทธิ: ${grandTotal.toStringAsFixed(2)} บาท\n'
                    'แต้มสะสมปัจจุบัน: (ยังไม่เปิดใช้งาน...)\n\n'
                    'ขอบคุณที่ไว้วางใจ ร้านส.บริการ ท่าข้าม';

                await LineService().pushMessage(
                  lineUserId.toString(),
                  receiptText,
                );
                stdout.writeln('   📱 Sent E-Receipt to Line ID: $lineUserId');
              }
            }
          } catch (e) {
            stderr.writeln('⚠️ Failed to send E-Receipt: $e');
          }
        }

        // 🚀 แจ้งเตือนการขายไปยัง n8n Automation Hub บน LXC 105
        NotificationDispatcher.dispatchSale(
          orderId: newOrderId,
          grandTotal: grandTotal,
          paymentMethod: paymentMethod,
          customerName: resolvedCustomerName,
          itemsCount: items.length,
          source: 'SLINK_API',
        );
        // ---------------------------------------------------------

        // ---------------------------------------------------------
        // 📱 [Firestore Sync] บันทึกลง Firestore เพื่อ Trigger Cloud Function
        // ---------------------------------------------------------
        try {
          final itemsForFirestore = items
              .map(
                (item) => {
                  'productId': item['productId'],
                  'productName': item['productName'],
                  'quantity': item['quantity'],
                  'price': item['price'],
                  'total': item['total'],
                },
              )
              .toList();

          await FirebaseConfig.syncOrderToFirestore(
            orderId: newOrderId,
            customerId: customerId ?? 0,
            grandTotal: grandTotal,
            paymentMethod: paymentMethod,
            items: itemsForFirestore,
            note: note,
          );
        } catch (e) {
          stderr.writeln('⚠️ Firestore sync failed (non-critical): $e');
        }
        // ---------------------------------------------------------

        return Response.ok(
          jsonEncode({'message': 'Order created', 'orderId': newOrderId}),
          headers: {'content-type': 'application/json'},
        );
      } catch (e) {
        // Rollback
        await conn.execute('ROLLBACK');
        stdout.writeln(
          '❌ API: Create Order Failed. Rollback performed. Error: $e',
        );
        rethrow;
      }
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to create order: $e'}),
      );
    }
  }
  // GET /api/v1/orders/daily-summary
  Future<Response> _getDailySummary(Request request) async {
    try {
      final conn = await DbConfig().connection;

      final result = await conn.execute('''
        SELECT
          COUNT(*) as orderCount,
          COALESCE(SUM(grandTotal), 0) as totalSales,
          COALESCE(SUM(CASE WHEN paymentMethod != 'CREDIT' THEN grandTotal ELSE 0 END), 0) as cashTotal,
          COALESCE(SUM(CASE WHEN paymentMethod = 'CREDIT' THEN grandTotal ELSE 0 END), 0) as creditTotal
        FROM `order`
        WHERE DATE(createdAt) = CURDATE()
          AND status IN ('COMPLETED', 'HELD', 'UNPAID')
      ''');

      final row = result.rows.first;
      final data = {
        'date': DateTime.now().toIso8601String().substring(0, 10),
        'orderCount': int.tryParse(row.colAt(0).toString()) ?? 0,
        'totalSales': double.tryParse(row.colAt(1).toString()) ?? 0.0,
        'cashTotal': double.tryParse(row.colAt(2).toString()) ?? 0.0,
        'creditTotal': double.tryParse(row.colAt(3).toString()) ?? 0.0,
      };

      return Response.ok(
        jsonEncode(data),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      stderr.writeln('❌ API: Get Daily Summary Failed: $e');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to get daily summary: $e'}),
      );
    }
  }

  // GET /api/v1/orders
  Future<Response> _getOrders(Request request) async {
    try {
      final queryParams = request.url.queryParameters;
      final startDate = queryParams['startDate']; // YYYY-MM-DD
      final endDate = queryParams['endDate']; // YYYY-MM-DD
      final search = queryParams['search']?.trim();
      final paymentMethod = queryParams['paymentMethod']?.trim().toUpperCase();
      final status = queryParams['status']?.trim().toUpperCase();
      final limit = int.tryParse(queryParams['limit'] ?? '30') ?? 30;
      final offset = int.tryParse(queryParams['offset'] ?? '0') ?? 0;

      final conn = await DbConfig().connection;

      List<String> whereClauses = [];
      Map<String, dynamic> params = {};

      if (status != null && status.isNotEmpty && status != 'ALL') {
        whereClauses.add('o.status = :status');
        params['status'] = status;
      } else {
        whereClauses.add("o.status != 'CANCELLED'");
      }

      if (startDate != null && startDate.isNotEmpty) {
        whereClauses.add('DATE(o.createdAt) >= :startDate');
        params['startDate'] = startDate;
      }
      if (endDate != null && endDate.isNotEmpty) {
        whereClauses.add('DATE(o.createdAt) <= :endDate');
        params['endDate'] = endDate;
      }

      if (paymentMethod != null && paymentMethod.isNotEmpty && paymentMethod != 'ALL') {
        whereClauses.add('UPPER(o.paymentMethod) = :paymentMethod');
        params['paymentMethod'] = paymentMethod;
      }

      if (search != null && search.isNotEmpty) {
        final searchNum = int.tryParse(search);
        if (searchNum != null) {
          whereClauses.add('(o.id = :searchNum OR c.phone LIKE :searchLike)');
          params['searchNum'] = searchNum;
          params['searchLike'] = '%$search%';
        } else {
          whereClauses.add('(c.firstName LIKE :searchLike OR c.lastName LIKE :searchLike OR c.phone LIKE :searchLike)');
          params['searchLike'] = '%$search%';
        }
      }

      final whereSql = whereClauses.isNotEmpty ? 'WHERE ${whereClauses.join(' AND ')}' : '';

      // 1. Fetch Summary Stats
      final countSql = '''
        SELECT 
          COUNT(*) as totalOrders,
          COALESCE(SUM(o.grandTotal), 0) as totalSalesAmount
        FROM `order` o
        LEFT JOIN customer c ON o.customerId = c.id
        $whereSql
      ''';
      final countRes = await conn.execute(countSql, params);
      final countRow = countRes.rows.isNotEmpty ? countRes.rows.first.assoc() : {};
      final totalOrders = int.tryParse(countRow['totalOrders']?.toString() ?? '0') ?? 0;
      final totalSalesAmount = double.tryParse(countRow['totalSalesAmount']?.toString() ?? '0') ?? 0.0;

      // 2. Fetch Orders
      params['limit'] = limit;
      params['offset'] = offset;

      final listSql = '''
        SELECT 
          o.id,
          o.customerId,
          o.total,
          o.discount,
          o.grandTotal,
          o.paymentMethod,
          o.received,
          o.changeAmount,
          o.status,
          o.deliveryType,
          o.note,
          o.createdAt,
          COALESCE(NULLIF(TRIM(CONCAT(IFNULL(c.firstName, ''), ' ', IFNULL(c.lastName, ''))), ''), 'ลูกค้าทั่วไป') as customerName,
          c.phone as customerPhone,
          COALESCE(u.displayName, u.username, 'แคชเชียร์') as cashierName,
          (SELECT COUNT(*) FROM orderitem oi WHERE oi.orderId = o.id) as itemCount,
          COALESCE(dj.status, 'NO_DELIVERY') as deliveryJobStatus
        FROM `order` o
        LEFT JOIN customer c ON o.customerId = c.id
        LEFT JOIN user u ON o.userId = u.id
        LEFT JOIN delivery_jobs dj ON dj.orderId = o.id
        $whereSql
        ORDER BY o.createdAt DESC, o.id DESC
        LIMIT :limit OFFSET :offset
      ''';

      final listRes = await conn.execute(listSql, params);

      final orders = listRes.rows.map((r) {
        final d = r.assoc();
        return {
          'id': int.tryParse(d['id']?.toString() ?? '0') ?? 0,
          'customerId': int.tryParse(d['customerId']?.toString() ?? '0'),
          'total': double.tryParse(d['total']?.toString() ?? '0') ?? 0.0,
          'discount': double.tryParse(d['discount']?.toString() ?? '0') ?? 0.0,
          'grandTotal': double.tryParse(d['grandTotal']?.toString() ?? '0') ?? 0.0,
          'paymentMethod': d['paymentMethod']?.toString() ?? 'CASH',
          'received': double.tryParse(d['received']?.toString() ?? '0') ?? 0.0,
          'changeAmount': double.tryParse(d['changeAmount']?.toString() ?? '0') ?? 0.0,
          'status': d['status']?.toString() ?? 'COMPLETED',
          'deliveryType': d['deliveryType']?.toString() ?? 'PICKUP',
          'note': d['note']?.toString(),
          'createdAt': d['createdAt']?.toString() ?? '',
          'customerName': d['customerName']?.toString() ?? 'ลูกค้าทั่วไป',
          'customerPhone': d['customerPhone']?.toString(),
          'cashierName': d['cashierName']?.toString() ?? 'แคชเชียร์',
          'itemCount': int.tryParse(d['itemCount']?.toString() ?? '0') ?? 0,
          'deliveryJobStatus': d['deliveryJobStatus']?.toString() ?? 'NO_DELIVERY',
        };
      }).toList();

      return Response.ok(
        jsonEncode({
          'summary': {
            'totalOrders': totalOrders,
            'totalSalesAmount': totalSalesAmount,
          },
          'orders': orders,
          'hasMore': (offset + orders.length) < totalOrders,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      stderr.writeln('❌ API: Get Orders Failed: $e');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to get orders: $e'}),
      );
    }
  }

  // GET /api/v1/orders/:id
  Future<Response> _getOrderDetail(Request request, String idStr) async {
    try {
      final id = int.tryParse(idStr);
      if (id == null) {
        return Response.badRequest(body: jsonEncode({'error': 'Invalid order ID'}));
      }

      final conn = await DbConfig().connection;

      // 1. Order Header
      final orderRes = await conn.execute(
        '''
        SELECT 
          o.id,
          o.customerId,
          o.total,
          o.discount,
          o.grandTotal,
          o.paymentMethod,
          o.received,
          o.changeAmount,
          o.userId,
          o.branchId,
          o.status,
          o.deliveryType,
          o.note,
          o.sales_channel,
          o.createdAt,
          COALESCE(NULLIF(TRIM(CONCAT(IFNULL(c.firstName, ''), ' ', IFNULL(c.lastName, ''))), ''), 'ลูกค้าทั่วไป') as customerName,
          c.phone as customerPhone,
          c.address as customerAddress,
          c.shippingAddress as customerShippingAddress,
          COALESCE(u.displayName, u.username, 'แคชเชียร์') as cashierName
        FROM `order` o
        LEFT JOIN customer c ON o.customerId = c.id
        LEFT JOIN user u ON o.userId = u.id
        WHERE o.id = :id
        ''',
        {'id': id},
      );

      if (orderRes.rows.isEmpty) {
        return Response.notFound(jsonEncode({'error': 'Order not found'}));
      }

      final orderRow = orderRes.rows.first.assoc();

      // 2. Order Items
      final itemsRes = await conn.execute(
        '''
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
          COALESCE(u.name, 'ชิ้น') as unit
        FROM orderitem oi
        LEFT JOIN product p ON oi.productId = p.id
        LEFT JOIN unit u ON p.unitId = u.id
        WHERE oi.orderId = :id
        ORDER BY oi.id ASC
        ''',
        {'id': id},
      );

      final items = itemsRes.rows.map((r) {
        final d = r.assoc();
        return {
          'id': int.tryParse(d['id']?.toString() ?? '0') ?? 0,
          'orderId': int.tryParse(d['orderId']?.toString() ?? '0') ?? 0,
          'productId': int.tryParse(d['productId']?.toString() ?? '0') ?? 0,
          'productName': d['productName']?.toString() ?? '',
          'quantity': double.tryParse(d['quantity']?.toString() ?? '0') ?? 0.0,
          'price': double.tryParse(d['price']?.toString() ?? '0') ?? 0.0,
          'discount': double.tryParse(d['discount']?.toString() ?? '0') ?? 0.0,
          'total': double.tryParse(d['total']?.toString() ?? '0') ?? 0.0,
          'conversionFactor': double.tryParse(d['conversionFactor']?.toString() ?? '1') ?? 1.0,
          'unit': d['unit']?.toString() ?? 'ชิ้น',
        };
      }).toList();

      // 3. Payment Records
      final paymentRes = await conn.execute(
        '''
        SELECT id, paymentMethod, amount, createdAt 
        FROM order_payment 
        WHERE orderId = :id 
        ORDER BY id ASC
        ''',
        {'id': id},
      );

      final payments = paymentRes.rows.map((r) {
        final d = r.assoc();
        return {
          'id': int.tryParse(d['id']?.toString() ?? '0') ?? 0,
          'paymentMethod': d['paymentMethod']?.toString() ?? '',
          'amount': double.tryParse(d['amount']?.toString() ?? '0') ?? 0.0,
          'createdAt': d['createdAt']?.toString() ?? '',
        };
      }).toList();

      // 4. Delivery Job Info (if any)
      final deliveryRes = await conn.execute(
        '''
        SELECT 
          dj.orderId,
          dj.firebaseJobId,
          dj.status as deliveryStatus,
          dj.jobType
        FROM delivery_jobs dj
        WHERE dj.orderId = :id
        LIMIT 1
        ''',
        {'id': id},
      );

      Map<String, dynamic>? deliveryInfo;
      if (deliveryRes.rows.isNotEmpty) {
        final d = deliveryRes.rows.first.assoc();
        deliveryInfo = {
          'orderId': int.tryParse(d['orderId']?.toString() ?? '0') ?? 0,
          'firebaseJobId': d['firebaseJobId']?.toString(),
          'deliveryStatus': d['deliveryStatus']?.toString() ?? '',
          'jobType': d['jobType']?.toString() ?? '',
        };
      }

      return Response.ok(
        jsonEncode({
          'order': {
            'id': int.tryParse(orderRow['id']?.toString() ?? '0') ?? 0,
            'customerId': int.tryParse(orderRow['customerId']?.toString() ?? '0'),
            'total': double.tryParse(orderRow['total']?.toString() ?? '0') ?? 0.0,
            'discount': double.tryParse(orderRow['discount']?.toString() ?? '0') ?? 0.0,
            'grandTotal': double.tryParse(orderRow['grandTotal']?.toString() ?? '0') ?? 0.0,
            'paymentMethod': orderRow['paymentMethod']?.toString() ?? 'CASH',
            'received': double.tryParse(orderRow['received']?.toString() ?? '0') ?? 0.0,
            'changeAmount': double.tryParse(orderRow['changeAmount']?.toString() ?? '0') ?? 0.0,
            'userId': int.tryParse(orderRow['userId']?.toString() ?? '0'),
            'status': orderRow['status']?.toString() ?? 'COMPLETED',
            'deliveryType': orderRow['deliveryType']?.toString() ?? 'PICKUP',
            'note': orderRow['note']?.toString(),
            'salesChannel': orderRow['sales_channel']?.toString() ?? 'POS',
            'createdAt': orderRow['createdAt']?.toString() ?? '',
            'customerName': orderRow['customerName']?.toString() ?? 'ลูกค้าทั่วไป',
            'customerPhone': orderRow['customerPhone']?.toString(),
            'customerAddress': orderRow['customerAddress']?.toString(),
            'customerShippingAddress': orderRow['customerShippingAddress']?.toString(),
            'cashierName': orderRow['cashierName']?.toString() ?? 'แคชเชียร์',
          },
          'items': items,
          'payments': payments,
          'delivery': deliveryInfo,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      stderr.writeln('❌ API: Get Order Detail Failed: $e');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to get order detail: $e'}),
      );
    }
  }
}
