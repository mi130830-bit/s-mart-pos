part of '../sales_repository.dart';

extension SalesCommandExtension on SalesRepository {
  // --- 1. บันทึกการขาย (Save Order) ---
  Future<int> saveOrder({
    required int customerId,
    required double total,
    required double discount,
    required double grandTotal,
    required String paymentMethod, // 'CASH', 'qr', 'card', 'credit'
    required List<OrderItem> items,
    int? userId,
    String status = 'COMPLETED',
  }) async {
    // 💡 ส่งสัญญาณให้ AI นั่งคิดงาน (Dashboard)
    AIOfficeService.startThinking(agentId: 'Dev_Agent');

    // 1. Offline-First Strategy: Prepare Payload for Sync
    final payload = {
      'customerId': customerId,
      'total': total,
      'discount': discount,
      'grandTotal': grandTotal,
      'paymentMethod': paymentMethod,
      'userId': userId,
      'status': status,
      'items': items
          .map((e) => {
                'productId': e.productId,
                'productName': e.productName,
                'quantity': e.quantity,
                'price': e.price,
                'costPrice': e.costPrice.toDouble(),
                'discount': e.discount,
                'total': e.total,
              })
          .toList(),
    };

    // We will save to Isar OrderCollection (Queue) AFTER saving to local MySQL to ensure consistency
    // or BEFORE?
    // Let's do it after successful MySQL commit to ensure we have a valid local transaction.
    // Actually, to be truly Offline-First/Safe, we should save to Queue.
    // But since we rely on MySQL for receipts/stock logic locally in this phase,
    // we keep the MySQL save as the "Real" save, and Isar as the "Sync Mechanism".

    // 2. Local Fallback (Original Logic)
    if (!_dbService.isConnected()) await _dbService.connect();

    return await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION;');

      try {
      // 1.1 สร้าง Order Header
      const sqlOrder = '''
        INSERT INTO `order` (customerId, total, discount, grandTotal, paymentMethod, received, userId, branchId, status, createdAt)
        VALUES (:cid, :total, :disc, :grand, :pay, :recv, :uid, :bid, :status, NOW());
      ''';

      // ✅ Validate Customer Logic (Prevent FK Error)
      dynamic validCid = (customerId == 0) ? null : customerId;
      if (validCid != null) {
        final checkCid = await _dbService
            .query('SELECT id FROM customer WHERE id = :id', {'id': validCid});
        if (checkCid.isEmpty) {
          LoggerService.warning('SalesRepository',
              'Customer ID $validCid not found in MySQL. Fallback to Walk-in (NULL).');
          validCid = null;
        }
      }

      final bool isCredit = paymentMethod.toUpperCase() == 'CREDIT';
      final double receivedAmount =
          isCredit ? 0.0 : grandTotal; // If credit, received 0. Unless partial?
      // Note: Current UI passes full amount usually. If partial, logic needs update, but for now Standard Credit = 0 received.

      final resOrder = await _dbService.execute(sqlOrder, {
        'cid': validCid,
        'total': total,
        'disc': discount,
        'grand': grandTotal,
        'pay': paymentMethod,
        'recv': receivedAmount, // ✅ Fix: Credit = 0 received
        'uid': userId,
        'bid': 1,
        'status': status,
      });

      int orderId = resOrder.lastInsertID.toInt();
      if (orderId == 0) throw Exception('Failed to get Order ID');

      // 1.2 บันทึกรายการสินค้า (Order Items)
      final stockRepo = StockRepository();
      for (var item in items) {
        await _dbService.execute(
          'INSERT INTO orderitem (orderId, productId, productName, quantity, price, costPrice, discount, total) VALUES (:oid, :pid, :pname, :qty, :price, :cost, :discount, :total)',
          {
            'oid': orderId,
            'pid': item.productId,
            'pname': item.productName,
            'qty': item.quantity,
            'price': item.price,
            'cost': item.costPrice.toDouble(),
            'discount': item.discount,
            'total': item.total,
          },
        );

        // ✅ ตัดสต๊อกผ่าน StockRepository เพื่อตัด/เพิ่มส่วนประกอบ (Components)
        final bool isReturn = item.quantity < Decimal.zero;
        await stockRepo.adjustStock(
          productId: item.productId,
          quantityChange: -item.quantity.toDouble(), // หักออก (ลบซ้อนลบเป็นบวก)
          type: isReturn ? 'RETURN_IN' : 'SALE_OUT',
          note: isReturn
              ? 'รับคืนในบิลขาย #$orderId (${item.productName})'
              : 'ขายหน้าร้านบิล #$orderId',
          orderId: orderId,
          useTransaction:
              false, // ⚠️ สำคัญมาก: เราอยู่ใน Transaction ของ saveOrder แล้ว
        );
      }

      // -----------------------------------------------------------------------
      // 📱 Line OA E-Receipt Trigger & Debt Management
      // -----------------------------------------------------------------------
      if (customerId > 0) {
        _triggerLineReceipt(orderId, customerId, grandTotal);

        // ✅ Add Debt Transaction if Credit Sale (Before COMMIT)
        if (paymentMethod.toUpperCase() == 'CREDIT') {
          await _debtorRepo.transactDebt(
            customerId: customerId,
            amountChange: Decimal.parse(grandTotal.toString()),
            transactionType: 'CREDIT_SALE',
            note: 'ขายเชื่อจากบิล #$orderId',
            orderId: orderId,
          );
        }
      }
      // -----------------------------------------------------------------------

      await _dbService
          .execute('COMMIT;'); // ✅ Commit หลังจากจัดการหนี้เสร็จแล้ว

      // ✅ 1.3 Queue to Isar for Background Sync
      try {
        final isar = LocalDbService().db;
        await isar.writeTxn(() async {
          final orderCollection = OrderCollection()
            ..payload = jsonEncode(payload)
            ..isSynced = false
            ..createdAt = DateTime.now();
          await isar.orderCollections.put(orderCollection);
        });

        // 🚀 Trigger Background Sync (Fire & Forget)
        SyncService().pushOrders();
      } catch (e) {
        LoggerService.warning(
            'SalesRepository', 'Change to Isar Queue Failed: $e');
        // Don't fail the order if queueing fails, but log it.
      }

      // ✅ Telegram Notification (Fire & Forget)
      _notifyTelegram(orderId, grandTotal, paymentMethod, items);

      // 💡 ส่งสัญญาณให้ AI กลับไปทำงานต่อ/พัก (สำเร็จ)
      AIOfficeService.startWorking(agentId: 'Dev_Agent');

      return orderId;
    } catch (e) {
      try {
        await _dbService.execute('ROLLBACK;');
      } catch (_) {}
      LoggerService.error('SalesRepository', 'Error saving order', e);

      // 💡 ส่งสัญญาณให้ AI ทำท่าตกใจ/Error
      AIOfficeService.reportError(agentId: 'Dev_Agent');

      rethrow;
    }
    });
  }

  Future<void> initTable() async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final result = await _dbService.query('''
        SELECT count(*) as count FROM information_schema.columns 
        WHERE table_schema = DATABASE() AND table_name = 'orderitem' AND column_name = 'costPrice'
      ''');
      if (result.isNotEmpty && result.first['count'] == 0) {
        await _dbService.execute(
            'ALTER TABLE `orderitem` ADD COLUMN `costPrice` DECIMAL(10,2) DEFAULT 0.0 AFTER `price`;');
      }
      await _dbService.execute(
          'ALTER TABLE `order` MODIFY COLUMN `status` VARCHAR(20) DEFAULT \'COMPLETED\';');
    } catch (e) {
      // Ignored: Schema update may fail if already updated
    }
  }

  // Backward compatibility for existing code calls
  Future<void> deleteOrder(int orderId, {bool returnToStock = false}) async {
    return voidOrder(orderId,
        reason: 'Legacy Delete', returnToStock: returnToStock);
  }

  // --- 8. ยกเลิกบิล (Void Order) แทนการลบ ---
  Future<void> updateOrderCustomer(int orderId, int customerId) async {
    await OrderPointUsageService(_dbService).ensureSchema();
    await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION');
      try {
        final orders = await _dbService.query(
            'SELECT customerId, grandTotal, status, received FROM `order` WHERE id = :id FOR UPDATE',
            {'id': orderId});
        if (orders.isEmpty) throw StateError('ไม่พบบิล');
        final order = orders.first;
        final oldId = int.tryParse(order['customerId']?.toString() ?? '') ?? 0;
        if (oldId == customerId) {
          await _dbService.execute('COMMIT');
          return;
        }
        if (order['status'] == 'VOID') {
          throw StateError('ห้ามเปลี่ยนสมาชิกของบิลที่ยกเลิกแล้ว');
        }
        if (customerId > 0) {
          final target = await _dbService.query(
              'SELECT id FROM customer WHERE id = :id AND (isDeleted = 0 OR isDeleted IS NULL) FOR UPDATE',
              {'id': customerId});
          if (target.isEmpty) throw StateError('ไม่พบสมาชิกปลายทาง');
        }
        final usages = await _dbService.query(
            'SELECT order_id FROM order_point_usage WHERE order_id = :id AND refunded_at IS NULL LIMIT 1 FOR UPDATE',
            {'id': orderId});
        final coupons = await _dbService.query(
            'SELECT id FROM reward_coupon WHERE order_id = :id LIMIT 1 FOR UPDATE',
            {'id': orderId});
        if (usages.isNotEmpty || coupons.isNotEmpty) {
          throw StateError(
              'บิลที่ใช้แต้ม/คูปองต้องยกเลิกและเปิดใหม่ จึงจะเปลี่ยนเจ้าของสิทธิ์ได้');
        }
        final awards = await _dbService.query(
            'SELECT customer_id, point_ledger_id, base_amount, awarded_points FROM loyalty_order_award WHERE order_id = :id AND reversed_at IS NULL FOR UPDATE',
            {'id': orderId});
        if (awards.isNotEmpty) {
          final award = awards.first;
          if (int.parse(award['customer_id'].toString()) != oldId) {
            throw StateError('เจ้าของแต้มไม่ตรงกับบิล กรุณาตรวจสอบ');
          }
          if (customerId == 0) {
            await _loyaltyAwardService.reverseAwardWithinTransaction(
                orderId: orderId,
                reason: 'Remove order member',
                source: 'TRANSFER_MEMBER');
          } else {
            final lots = await _dbService.query(
                'SELECT customer_id, points_earned, points_used FROM point_ledger WHERE id = :id FOR UPDATE',
                {'id': award['point_ledger_id']});
            if (lots.length != 1 ||
                int.parse(lots.first['points_used'].toString()) != 0 ||
                lots.first['customer_id'].toString() != oldId.toString() ||
                lots.first['points_earned'].toString() !=
                    award['awarded_points'].toString()) {
              throw StateError(
                  'แต้มบิลนี้ถูกใช้แล้วหรือข้อมูลไม่ตรง ไม่สามารถย้ายสมาชิกได้');
            }
            await _dbService.execute(
                'UPDATE point_ledger SET customer_id = :cid WHERE id = :id',
                {'cid': customerId, 'id': award['point_ledger_id']});
            await _dbService.execute(
                'UPDATE loyalty_order_award SET customer_id = :cid WHERE order_id = :id',
                {'cid': customerId, 'id': orderId});
            await _dbService.execute(
                'UPDATE loyalty_payment_event SET customer_id = :cid WHERE id = (SELECT current_payment_event_id FROM loyalty_order_award WHERE order_id = :id)',
                {'cid': customerId, 'id': orderId});
            final moved = await _dbService.execute(
                'UPDATE customer SET totalSpending = totalSpending - :amount WHERE id = :id AND totalSpending >= :amount',
                {'amount': award['base_amount'], 'id': oldId});
            if (moved.affectedRows != BigInt.one) {
              throw StateError('ยอดซื้อเดิมไม่ตรง กรุณาตรวจสอบ');
            }
            await _dbService.execute(
                'UPDATE customer SET totalSpending = COALESCE(totalSpending, 0) + :amount WHERE id = :id',
                {'amount': award['base_amount'], 'id': customerId});
          }
        } else {
          final legacy = await _dbService.query(
              'SELECT id FROM point_ledger WHERE order_id = :id LIMIT 1',
              {'id': orderId});
          if (legacy.isNotEmpty) {
            throw StateError(
                'บิลเก่ามีแต้มที่ยังไม่ผูกประวัติ กรุณาตรวจสอบก่อนย้าย');
          }
          final paid = {'COMPLETED', 'PAID'}.contains(order['status']) &&
              (double.tryParse(order['received'].toString()) ?? 0) + .01 >=
                  (double.tryParse(order['grandTotal'].toString()) ?? 0);
          if (paid && oldId > 0) {
            final amount = order['grandTotal'];
            final moved = await _dbService.execute(
                'UPDATE customer SET totalSpending = totalSpending - :amount WHERE id = :id AND totalSpending >= :amount',
                {'amount': amount, 'id': oldId});
            if (moved.affectedRows != BigInt.one) {
              throw StateError('ยอดซื้อเดิมไม่ตรง กรุณาตรวจสอบ');
            }
            if (customerId > 0) {
              await _dbService.execute(
                  'UPDATE customer SET totalSpending = COALESCE(totalSpending, 0) + :amount WHERE id = :id',
                  {'amount': amount, 'id': customerId});
            }
          }
        }
        await _dbService.execute(
            'UPDATE `order` SET customerId = :cid WHERE id = :id',
            {'cid': customerId == 0 ? null : customerId, 'id': orderId});
        if (oldId == 0 && customerId > 0) {
          await _loyaltyAwardService.awardClosedOrderWithinTransaction(
              orderId: orderId, source: 'TRANSFER_MEMBER');
        }
        for (final id in {oldId, customerId}.where((id) => id > 0)) {
          await _dbService.execute('''UPDATE customer SET currentPoints = (
            SELECT COALESCE(SUM(points_earned - points_used),0) FROM point_ledger
            WHERE customer_id = :id AND (expires_at IS NULL OR expires_at > NOW())) WHERE id = :id''',
              {'id': id});
        }
        await _activityRepo.log(
            action: 'UPDATE_ORDER_CUSTOMER',
            details:
                'เปลี่ยนสมาชิกบิล #$orderId จาก $oldId เป็น $customerId พร้อมบัญชีแต้ม');
        await _dbService.execute('COMMIT');
      } catch (_) {
        await _dbService.execute('ROLLBACK');
        rethrow;
      }
    });
  }

  Future<void> voidOrder(int orderId,
      {String reason = '', bool returnToStock = true}) async {
    await OrderPointUsageService(_dbService).ensureSchema();
    return _dbService.runExclusiveTransaction(() => _voidOrderLocked(orderId,
        reason: reason, returnToStock: returnToStock));
  }

  Future<void> _voidOrderLocked(int orderId,
      {String reason = '', bool returnToStock = true}) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    var grandTotal = 0.0;
    await _dbService.execute('START TRANSACTION;');
    try {
      final orderRes = await _dbService.query(
        'SELECT * FROM `order` WHERE id = :id FOR UPDATE',
        {'id': orderId},
      );
      if (orderRes.isEmpty || orderRes.first['status'] == 'VOID') {
        await _dbService.execute('COMMIT;');
        return;
      }
      await LinkedReturnGuard(_dbService).preventSourceCancellation(orderId);
      final paymentCheck = await _dbService.query(
        "SELECT id FROM debtor_transaction WHERE orderId = :oid AND transactionType = 'DEBT_PAYMENT' AND (isDeleted = 0 OR isDeleted IS NULL)",
        {'oid': orderId},
      );
      if (paymentCheck.isNotEmpty) {
        throw Exception(
            'ไม่สามารถยกเลิกบิลที่ชำระหนี้แล้วได้ กรุณายกเลิกรายการรับชำระหนี้ก่อน');
      }
      grandTotal =
          double.tryParse(orderRes.first['grandTotal'].toString()) ?? 0.0;
      await OrderPointUsageService(_dbService).refundWithinTransaction(orderId);
      await _loyaltyAwardService.reverseAwardWithinTransaction(
        orderId: orderId,
        reason: reason.trim().isEmpty ? 'Void order' : reason,
        source: 'VOID_ORDER',
      );

      // 8.1 คืนสต็อก (ถ้าเลือก) - Default TRUE for Void
      final billEntity =
          (orderRes.first['bill_entity']?.toString() ?? 'PERSONAL_OLD')
              .toUpperCase();
      if (returnToStock) {
        final items = await _dbService.query(
            'SELECT * FROM orderitem WHERE orderId = :id', {'id': orderId});
        final stockRepo = _stockRepo;
        for (var item in items) {
          int pid = int.tryParse(item['productId'].toString()) ?? 0;
          double qty = double.tryParse(item['quantity'].toString()) ?? 0.0;
          final factor = double.tryParse('${item['conversionFactor'] ?? 1}') ?? 1;
          if (pid > 0 && qty != 0) {
            // ✅ คืนสต๊อกผ่าน StockRepository เพื่อให้จัดการตัวประกอบแบบ Recursive ด้วย
            await stockRepo.adjustStock(
              productId: pid,
              quantityChange: qty * factor,
              type: 'VOID_RETURN',
              note: 'คืนสินค้าจากการยกเลิกบิล #$orderId',
              orderId: orderId,
              useTransaction: false, // สำคัญ: ใช้ Transaction ร่วมกัน
              ownerType: billEntity,
            );
          }
        }
      }

      // 8.2 จัดการยอดเงินและหนี้ (Revert Financials)

      // (A) ลบ/ยกเลิก Delivery Jobs
      try {
        await _dbService.execute(
            'DELETE FROM delivery_jobs WHERE orderId = :oid', {'oid': orderId});
      } catch (_) {}

      // (B) ลบลูกหนี้/เครดิต และคำนวณยอดหนี้คงเหลือใหม่จาก Ledger
      final debtTrans = await _dbService.query(
          'SELECT DISTINCT customerId FROM debtor_transaction WHERE orderId = :oid AND (isDeleted = 0 OR isDeleted IS NULL) FOR UPDATE',
          {'oid': orderId});

      await _dbService.execute('''
          UPDATE debtor_transaction 
          SET isDeleted = 1, deletedAt = NOW(), deleteReason = :reason 
          WHERE orderId = :oid AND (isDeleted = 0 OR isDeleted IS NULL)
          ''', {'oid': orderId, 'reason': 'Void Order #$orderId'});

      try {
        await _dbService.execute(
            'DELETE FROM customer_ledger WHERE orderId = :oid',
            {'oid': orderId});
      } catch (_) {}

      // (C) Update Order Status to VOID & cancel linked tax_invoices
      await _dbService.execute(
          "UPDATE `order` SET status = 'VOID', voidReason = :reason WHERE id = :id",
          {'id': orderId, 'reason': reason});
      try {
        final hasTi = await _dbService.query("SHOW TABLES LIKE 'tax_invoices'");
        if (hasTi.isNotEmpty) {
          await _dbService.execute('''
            UPDATE tax_invoices
            SET is_cancelled = 1,
                status = 'CANCELLED',
                remark = CASE
                  WHEN COALESCE(remark, '') = '' THEN CONCAT('Void Order #', :oid, ': ', :reason)
                  ELSE CONCAT(remark, ' [Void: ', :reason, ']')
                END
            WHERE order_id = :oid AND is_cancelled = 0
          ''', {'oid': orderId, 'reason': reason});
        }
      } catch (_) {}

      // Recalculate debt accurately for all affected customers from remaining valid transactions
      final affectedCustomerIds = <int>{};
      if (orderRes.first['customerId'] != null) {
        final cid = int.tryParse(orderRes.first['customerId'].toString()) ?? 0;
        if (cid > 0) affectedCustomerIds.add(cid);
      }
      for (var t in debtTrans) {
        final int cid = int.tryParse(t['customerId'].toString()) ?? 0;
        if (cid > 0) affectedCustomerIds.add(cid);
      }
      for (var cid in affectedCustomerIds) {
        final res = await _dbService.query('''
          SELECT SUM(dt.amount) as total 
          FROM debtor_transaction dt
          LEFT JOIN `order` o ON dt.orderId = o.id
          WHERE dt.customerId = :id 
            AND (dt.isDeleted = 0 OR dt.isDeleted IS NULL)
            AND (o.status IS NULL OR o.status != 'VOID')
        ''', {'id': cid});
        double totalDebt = 0.0;
        if (res.isNotEmpty && res.first['total'] != null) {
          totalDebt = double.tryParse(res.first['total'].toString()) ?? 0.0;
        }
        await _dbService.execute(
          'UPDATE customer SET currentDebt = :debt WHERE id = :id',
          {'debt': totalDebt, 'id': cid},
        );
      }

      await _dbService.execute('COMMIT;');

      // Log Activity
      await _activityRepo.log(
          action: 'VOID_BILL',
          details:
              'ยกเลิกบิล #$orderId ยอด ${grandTotal.toStringAsFixed(2)} บาท สาเหตุ: $reason');

      // แจ้งเตือนผ่าน n8n Hub (LXC 105)
      if (await TelegramService()
          .shouldNotify(TelegramService.keyNotifyDeleteBill)) {
        TelegramService().sendEvent('delete_bill', data: {
          'orderId': orderId,
          'grandTotal': grandTotal,
          'reason': reason,
        });
      }
    } catch (e) {
      await _dbService.execute('ROLLBACK;');
      LoggerService.error('SalesRepository', 'Error voiding order', e);
      rethrow;
    }
  }

  // 10. กู้คืนบิล (Un-Void)
  // Restore only stock movements actually reversed by the latest void cycle.
  Future<void> unvoidOrder(int orderId, String reason) async {
    await OrderPointUsageService(_dbService).ensureSchema();
    return _dbService
        .runExclusiveTransaction(() => _unvoidOrderLocked(orderId, reason));
  }

  Future<void> _unvoidOrderLocked(int orderId, String reason) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      await _dbService.execute('START TRANSACTION;');

      final orderRows = await _dbService.query(
        '''SELECT status, received, grandTotal, customerId, COALESCE(bill_entity, 'PERSONAL_OLD') AS bill_entity FROM `order`
           WHERE id = :id LIMIT 1 FOR UPDATE''',
        {'id': orderId},
      );
      if (orderRows.isEmpty) throw Exception('ไม่พบบิล #$orderId');
      if (orderRows.first['status']?.toString() != 'VOID') {
        await _dbService.execute('COMMIT;');
        return;
      }
      final unvoidBillEntity =
          (orderRows.first['bill_entity']?.toString() ?? 'PERSONAL_OLD')
              .toUpperCase();
      final received =
          double.tryParse(orderRows.first['received']?.toString() ?? '0') ?? 0;
      final grandTotal = double.tryParse(
            orderRows.first['grandTotal']?.toString() ?? '0',
          ) ??
          0;
      final fullyPaid = received + 0.01 >= grandTotal;

      final returnRows = await _dbService.query('''SELECT * FROM orderitem
        WHERE orderId = :id AND quantity < 0 AND original_order_item_id IS NOT NULL
        FOR UPDATE''', {'id': orderId});
      await LinkedReturnGuard(_dbService).validate(returnRows.map((row) =>
          OrderItem.fromJson({...row,
            'originalOrderItemId': row['original_order_item_id'],
            'originalOrderId': row['original_order_id'],
          })).toList());

      if (grandTotal < 0 && orderRows.first['customerId'] != null) {
        final customers = await _dbService.query(
          'SELECT currentDebt FROM customer WHERE id = :id FOR UPDATE',
          {'id': orderRows.first['customerId']});
        final credits = await _dbService.query('''
          SELECT amount FROM debtor_transaction WHERE orderId = :id
            AND transactionType = 'RETURN_CREDIT' AND isDeleted = 1
            AND deleteReason = :reason
        ''', {'id': orderId, 'reason': 'Void Order #$orderId'});
        final amount = credits.fold<double>(0, (sum, r) => sum +
            (double.tryParse('${r['amount']}') ?? 0).abs());
        final debt = customers.isEmpty ? 0.0 :
            double.tryParse('${customers.first['currentDebt']}') ?? 0.0;
        if (amount > debt + 0.001) {
          throw StateError('กู้คืนไม่ได้: เครดิตคืนสินค้าเกินหนี้คงเหลือ กรุณาตรวจบิล');
        }
      }

      await OrderPointUsageService(_dbService)
          .restoreWithinTransaction(orderId);

      // 1. Restore Order Status
      await _dbService.query(
        'UPDATE `order` SET status = :status, voidReason = NULL WHERE id = :id',
        {'status': fullyPaid ? 'COMPLETED' : 'UNPAID', 'id': orderId},
      );

      // 2. Restore Debt Transaction (if any)
      // Reverse the soft-delete done in voidOrder
      await _dbService.query(
        "UPDATE debtor_transaction SET isDeleted = 0, deletedAt = NULL, deleteReason = NULL WHERE transactionType IN ('CREDIT_SALE', 'RETURN_CREDIT', 'RETURN_REFUND', 'CREDIT_ADJUSTMENT') AND orderId = :id AND deleteReason = :reason",
        {'id': orderId, 'reason': 'Void Order #$orderId'},
      );

      // Recalculate debt for customer
      if (orderRows.first['customerId'] != null) {
        final cid = int.tryParse(orderRows.first['customerId'].toString()) ?? 0;
        if (cid > 0) {
          final res = await _dbService.query('''
            SELECT SUM(dt.amount) as total 
            FROM debtor_transaction dt
            LEFT JOIN `order` o ON dt.orderId = o.id
            WHERE dt.customerId = :id 
              AND (dt.isDeleted = 0 OR dt.isDeleted IS NULL)
              AND (o.status IS NULL OR o.status != 'VOID')
          ''', {'id': cid});
          double totalDebt = 0.0;
          if (res.isNotEmpty && res.first['total'] != null) {
            totalDebt = double.tryParse(res.first['total'].toString()) ?? 0.0;
          }
          await _dbService.execute(
            'UPDATE customer SET currentDebt = :debt WHERE id = :id',
            {'debt': totalDebt, 'id': cid},
          );
        }
      }

      // ✅ ตัดสต๊อกออกอีกครั้งเมื่อมีการกู้คืนบิล
      final items = await _dbService.query(
          '''SELECT productId, SUM(quantityChange) AS quantity FROM stockledger
             WHERE orderId = :id AND transactionType IN ('VOID_RETURN', 'UNVOID_OUT')
             GROUP BY productId HAVING ABS(SUM(quantityChange)) > 0.000001''',
          {'id': orderId});
      for (var item in items) {
        int pid = int.tryParse(item['productId'].toString()) ?? 0;
        double qty = double.tryParse(item['quantity'].toString()) ?? 0.0;
        if (pid > 0 && qty != 0) {
          // Ledger already includes component movements; do not recurse twice.
          if (unvoidBillEntity == 'COMPANY') {
            await _dbService.execute('''
              UPDATE product
              SET stockQuantity = stockQuantity + :qty,
                  company_stock_qty = GREATEST(0, COALESCE(company_stock_qty, 0) + :qty)
              WHERE id = :id
            ''', {'qty': -qty, 'id': pid});
          } else {
            await _dbService.execute('UPDATE product SET stockQuantity = stockQuantity + :qty WHERE id = :id',
              {'qty': -qty, 'id': pid});
          }
          await _dbService.execute('''INSERT INTO stockledger
            (productId, transactionType, quantityChange, orderId, note, owner_type, createdAt)
            VALUES (:pid, 'UNVOID_OUT', :qty, :oid, :note, :ownerType, NOW())''',
            {'pid': pid, 'qty': -qty, 'oid': orderId, 'note': 'กู้คืนบิล #$orderId', 'ownerType': unvoidBillEntity});
        }
      }

      if (fullyPaid && grandTotal > 0) {
        await _loyaltyAwardService.awardClosedOrderWithinTransaction(
          orderId: orderId,
          source: 'UNVOID_ORDER',
        );
      }

      // 3. Log Activity
      await _activityRepo.log(
        action: 'UNVOID_ORDER',
        details: 'กู้คืนบิล #$orderId',
      );

      await _dbService.execute('COMMIT;');
      LoggerService.info('SalesRepository', 'Un-voided order #$orderId');
    } catch (e) {
      await _dbService.execute('ROLLBACK;');
      LoggerService.error('SalesRepository', 'Error un-voiding order', e);
      rethrow;
    }
  }

  // 11. เปลี่ยนบิลที่จ่ายแล้วเป็น "ยังไม่ได้จ่าย" (Mark as Unpaid)
  Future<void> markOrderAsUnpaid(int orderId) async {
    await OrderPointUsageService(_dbService).ensureSchema();
    return _dbService
        .runExclusiveTransaction(() => _markOrderAsUnpaidLocked(orderId));
  }

  Future<void> _markOrderAsUnpaidLocked(int orderId) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    var grandTotal = 0.0;
    await _dbService.execute('START TRANSACTION;');
    try {
      final orderRes = await _dbService.query(
        '''SELECT status, paymentMethod, customerId, grandTotal
           FROM `order` WHERE id = :id FOR UPDATE''',
        {'id': orderId},
      );
      if (orderRes.isEmpty) throw Exception('ไม่พบบิล #$orderId');
      final order = orderRes.first;
      if (order['status'] == 'VOID') {
        throw Exception('บิลถูกยกเลิกไปแล้ว ไม่สามารถเปลี่ยนสถานะได้');
      }
      if (order['status'] == 'UNPAID') {
        await _dbService.execute('COMMIT;');
        return;
      }
      final paymentCheck = await _dbService.query(
        "SELECT id FROM debtor_transaction WHERE orderId = :oid AND transactionType = 'DEBT_PAYMENT' AND (isDeleted = 0 OR isDeleted IS NULL)",
        {'oid': orderId},
      );
      if (paymentCheck.isNotEmpty) {
        throw Exception(
            'ไม่สามารถเปลี่ยนสถานะบิลที่ชำระหนี้แล้วได้ กรุณายกเลิกรายการรับชำระหนี้ก่อน');
      }
      final usedPoints = await _dbService.query(
          'SELECT order_id FROM order_point_usage WHERE order_id = :id AND refunded_at IS NULL LIMIT 1',
          {'id': orderId});
      if (usedPoints.isNotEmpty) {
        throw StateError(
            'บิลนี้ใช้แต้ม กรุณายกเลิกบิลและเปิดใหม่เพื่อคืนแต้มและคำนวณยอดใหม่');
      }
      final paymentMethod =
          order['paymentMethod']?.toString().toUpperCase() ?? '';
      grandTotal = double.tryParse(order['grandTotal'].toString()) ?? 0.0;
      await _loyaltyAwardService.reverseAwardWithinTransaction(
        orderId: orderId,
        reason: 'Mark order as unpaid',
        source: 'MARK_UNPAID',
      );

      // 2. ถ้าเป็นเครดิตที่ลงบัญชีไปแล้ว ต้องคืนยอดหนี้
      if (paymentMethod == 'CREDIT') {
        await _dbService.execute(
            "UPDATE debtor_transaction SET isDeleted = 1, deletedAt = NOW(), deleteReason = 'เปลี่ยนเป็นยังไม่ได้จ่าย' WHERE orderId = :oid AND transactionType = 'CREDIT_SALE' AND (isDeleted = 0 OR isDeleted IS NULL)",
            {'oid': orderId});
        try {
          await _dbService.execute(
              'DELETE FROM customer_ledger WHERE orderId = :oid AND action = "CREDIT_SALE"',
              {'oid': orderId});
        } catch (_) {}

        final cid = int.tryParse(order['customerId']?.toString() ?? '0') ?? 0;
        if (cid > 0) {
          final res = await _dbService.query('''
            SELECT SUM(dt.amount) as total 
            FROM debtor_transaction dt
            LEFT JOIN `order` o ON dt.orderId = o.id
            WHERE dt.customerId = :id 
              AND (dt.isDeleted = 0 OR dt.isDeleted IS NULL)
              AND (o.status IS NULL OR o.status != 'VOID')
          ''', {'id': cid});
          double totalDebt = 0.0;
          if (res.isNotEmpty && res.first['total'] != null) {
            totalDebt = double.tryParse(res.first['total'].toString()) ?? 0.0;
          }
          await _dbService.execute(
            'UPDATE customer SET currentDebt = :debt WHERE id = :id',
            {'debt': totalDebt, 'id': cid},
          );
        }
      }

      // 3. เปลี่ยนสถานะบิลและลดยอดรับเงิน
      await _dbService.execute(
          "UPDATE `order` SET status = 'UNPAID', received = 0, paymentMethod = '' WHERE id = :id",
          {'id': orderId});

      // 4. บันทึกประวัติ
      await _activityRepo.log(
          action: 'MARK_UNPAID',
          details: 'เปลี่ยนสถานะบิล #$orderId กลับเป็นยังไม่ได้จ่าย');

      await _dbService.execute('COMMIT;');

      // 5. แจ้งเตือนผ่าน n8n Hub (LXC 105)
      if (await TelegramService()
          .shouldNotify(TelegramService.keyNotifyDeleteBill)) {
        TelegramService().sendEvent('edit_bill', data: {
          'orderId': orderId,
          'newAmount': grandTotal,
          'reason': 'ถูกเปลี่ยนสถานะเป็นยังไม่ได้จ่าย',
        });
      }
    } catch (e) {
      await _dbService.execute('ROLLBACK;');
      LoggerService.error(
          'SalesRepository', 'Error marking order as unpaid', e);
      rethrow;
    }
  }
}
