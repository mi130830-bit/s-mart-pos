part of '../stock_repository.dart';

extension PurchaseOrderReceivingExtension on StockRepository {
  /// Receives only quantities still outstanding on this PO.  A supplied
  /// operation key is retained by the caller while it retries, so a lost
  /// response cannot add stock a second time.
  Future<int> receiveRemainingPurchaseOrder({
    required int poId,
    required String operationKey,
  }) async {
    final payloadHash = canonicalPayloadHash({'poId': poId, 'mode': 'FULL'});
    final outcome = await _runReceiptOperation(
      poId: poId,
      operationKey: operationKey,
      payloadHash: payloadHash,
      mode: 'FULL',
      apply: (header, items, notifyQueue) async {
        _validateReceivableHeader(header);
        _validateResolvedItems(items);
        final docNo = header['documentNo']?.toString() ?? '-';
        final poOwnerType = (header['owner_type']?.toString() ?? 'COMPANY').toUpperCase();
        final isCompanyPo = poOwnerType == 'COMPANY';
        var receivedAny = false;
        for (final item in items) {
          final productId = _asInt(item['productId']);
          final ordered = _asDouble(item['quantity']);
          final received = _asDouble(item['receivedQuantity']);
          final remaining = ordered - received;
          if (remaining <= _receiptEpsilon) continue;
          final cost = _asDouble(item['costPrice']);
          final retail = _asDouble(item['retailPrice']);
          receivedAny = true;
          await _dbService.execute('''
            UPDATE purchase_order_item
            SET receivedQuantity = quantity
            WHERE id = :itemId AND poId = :poId
          ''', {'itemId': item['id'], 'poId': poId});
          await _adjustRecursive(productId, remaining, 'PURCHASE_IN',
              'Ref: $docNo | Cost: $cost | PO: #$poId | Entity: $poOwnerType', null,
              maxDepth: 10, ownerType: poOwnerType);
          if (isCompanyPo && productId > 0) {
            try {
              await _dbService.execute('''
                UPDATE product
                SET owner_type = CASE
                      WHEN TRIM(name) IN ('ดิน', 'ดินถุง', 'ดีเซล', 'แก๊สโซฮอล์ 95', 'แก๊สฯ 95') THEN 'PERSONAL_OLD'
                      ELSE 'COMPANY'
                    END,
                    company_stock_qty = CASE
                      WHEN TRIM(name) IN ('ดิน', 'ดินถุง', 'ดีเซล', 'แก๊สโซฮอล์ 95', 'แก๊สฯ 95') THEN 0
                      ELSE COALESCE(company_stock_qty, 0) + :qty
                    END,
                    company_lot_source = COALESCE(company_lot_source, 'COMPANY_PO_NEW')
                WHERE id = :id
              ''', {'qty': remaining, 'id': productId});
            } catch (e) {
              debugPrint('Non-fatal error updating company_stock_qty on full receive: $e');
            }
          }
          // Audit log price/cost changes from PO into product_price_history
          try {
            final oldRows = await _dbService.query(
              'SELECT costPrice, retailPrice FROM product WHERE id = :id LIMIT 1',
              {'id': productId},
            );
            if (oldRows.isNotEmpty) {
              final oldCost = double.tryParse(oldRows.first['costPrice']?.toString() ?? '0') ?? 0.0;
              final oldRetail = double.tryParse(oldRows.first['retailPrice']?.toString() ?? '0') ?? 0.0;
              final newRetail = retail > 0 ? retail : oldRetail;
              if ((cost - oldCost).abs() > 0.001 || (newRetail - oldRetail).abs() > 0.001) {
                await _dbService.execute(
                  '''
                  INSERT INTO product_price_history (
                    productId, oldCostPrice, newCostPrice, oldRetailPrice, newRetailPrice,
                    changeType, referenceId, note
                  ) VALUES (
                    :pId, :oldCost, :newCost, :oldRetail, :newRetail,
                    'PO_STOCK_IN', :refId, :note
                  )
                  ''',
                  {
                    'pId': productId,
                    'oldCost': oldCost,
                    'newCost': cost,
                    'oldRetail': oldRetail,
                    'newRetail': newRetail,
                    'refId': 'PO #$poId',
                    'note': 'รับเข้าสินค้าตามใบสั่งซื้อ $docNo',
                  },
                );
              }
            }
          } catch (e) {
            debugPrint('Non-fatal error logging PO price history: $e');
          }

          // Calculate Weighted Average Cost (WAC)
          double newAvgCost = cost;
          try {
            final prodRows = await _dbService.query(
              'SELECT stockQuantity, costPrice, averageCostPrice FROM product WHERE id = :id LIMIT 1',
              {'id': productId},
            );
            if (prodRows.isNotEmpty) {
              final currentStock = double.tryParse(prodRows.first['stockQuantity']?.toString() ?? '0') ?? 0.0;
              final currentCost = double.tryParse(prodRows.first['costPrice']?.toString() ?? '0') ?? 0.0;
              final currentAvg = double.tryParse(prodRows.first['averageCostPrice']?.toString() ?? '') ?? currentCost;
              if (currentStock > 0 && (currentStock + remaining) > 0) {
                newAvgCost = ((currentStock * currentAvg) + (remaining * cost)) / (currentStock + remaining);
              } else {
                newAvgCost = cost;
              }
            }
          } catch (e) {
            debugPrint('Error calculating weighted average cost: $e');
          }

          if (retail > 0) {
            await _dbService.execute(
              'UPDATE product SET costPrice = :cost, averageCostPrice = :avgCost, retailPrice = :retail WHERE id = :id',
              {'cost': cost, 'avgCost': newAvgCost, 'retail': retail, 'id': productId},
            );
          } else {
            await _dbService.execute(
              'UPDATE product SET costPrice = :cost, averageCostPrice = :avgCost WHERE id = :id',
              {'cost': cost, 'avgCost': newAvgCost, 'id': productId},
            );
          }
          notifyQueue.add({
            'id': productId,
            'qty': remaining,
            'type': 'PURCHASE_IN',
            'note': 'PO #$poId',
            'cost': cost,
            'retail': retail,
          });
        }
        if (!receivedAny) {
          throw StateError('ไม่มีจำนวนสินค้าคงเหลือให้รับเข้า');
        }
        await _updateReceiptHeader(poId, items, forceReceived: true);
      },
    );
    _notifyReceipt(outcome.notifications);
    return outcome.poId;
  }

  Future<int> receivePartialPurchaseOrder({
    required int originalPoId,
    required List<Map<String, dynamic>> receivedItems,
    required String operationKey,
  }) async {
    if (receivedItems.isEmpty) throw Exception('No items to receive');
    final normalizedItems = receivedItems
        .map((item) => {
              'productId': _asInt(item['productId']),
              'quantity': _asDouble(item['quantity']).toStringAsFixed(4),
              'costPrice': _asDouble(item['costPrice']).toStringAsFixed(4),
              'retailPrice': _asDouble(item['retailPrice']).toStringAsFixed(4),
            })
        .toList();
    final payloadHash = canonicalPayloadHash({
      'poId': originalPoId,
      'mode': 'PARTIAL',
      'items': normalizedItems,
    });
    final outcome = await _runReceiptOperation(
      poId: originalPoId,
      operationKey: operationKey,
      payloadHash: payloadHash,
      mode: 'PARTIAL',
      apply: (header, lockedItems, notifyQueue) async {
        _validateReceivableHeader(header);
        _validateResolvedItems(lockedItems);
        final byProduct = <int, Map<String, dynamic>>{};
        for (final item in lockedItems) {
          final productId = _asInt(item['productId']);
          if (byProduct.containsKey(productId)) {
            throw StateError('PO มีสินค้าเดิมซ้ำ จึงไม่ปลอดภัยที่จะรับสินค้า');
          }
          byProduct[productId] = item;
        }
        final seen = <int>{};
        final docNo = header['documentNo']?.toString() ?? '-';
        final poOwnerType = (header['owner_type']?.toString() ?? 'COMPANY').toUpperCase();
        final isCompanyPo = poOwnerType == 'COMPANY';
        for (final requested in receivedItems) {
          final productId = _asInt(requested['productId']);
          final quantity = _asDouble(requested['quantity']);
          if (productId <= 0 ||
              quantity <= _receiptEpsilon ||
              !seen.add(productId)) {
            throw StateError('รายการรับสินค้าไม่ถูกต้องหรือมีสินค้าซ้ำ');
          }
          final line = byProduct[productId];
          if (line == null) {
            throw StateError('สินค้า #$productId ไม่อยู่ในใบสั่งซื้อ');
          }
          final remaining =
              _asDouble(line['quantity']) - _asDouble(line['receivedQuantity']);
          if (quantity - remaining > _receiptEpsilon) {
            throw StateError(
                'จำนวนรับสินค้าเกินยอดคงเหลือของสินค้า #$productId');
          }
          final cost = _asDouble(requested['costPrice']);
          final retail = _asDouble(requested['retailPrice']);
          await _dbService.execute('''
            UPDATE purchase_order_item
            SET receivedQuantity = receivedQuantity + :qty,
                costPrice = :cost, total = quantity * :cost
            WHERE id = :itemId AND poId = :poId
          ''', {
            'qty': quantity,
            'cost': cost,
            'itemId': line['id'],
            'poId': originalPoId,
          });
          await _adjustRecursive(productId, quantity, 'PURCHASE_IN',
              'Ref: $docNo | Cost: $cost | PO: #$originalPoId (Partial) | Entity: $poOwnerType', null,
              maxDepth: 10, ownerType: poOwnerType);
          if (isCompanyPo && productId > 0) {
            try {
              await _dbService.execute('''
                UPDATE product
                SET owner_type = CASE
                      WHEN TRIM(name) IN ('ดิน', 'ดินถุง', 'ดีเซล', 'แก๊สโซฮอล์ 95', 'แก๊สฯ 95') THEN 'PERSONAL_OLD'
                      ELSE 'COMPANY'
                    END,
                    company_stock_qty = CASE
                      WHEN TRIM(name) IN ('ดิน', 'ดินถุง', 'ดีเซล', 'แก๊สโซฮอล์ 95', 'แก๊สฯ 95') THEN 0
                      ELSE COALESCE(company_stock_qty, 0) + :qty
                    END,
                    company_lot_source = COALESCE(company_lot_source, 'COMPANY_PO_NEW')
                WHERE id = :id
              ''', {'qty': quantity, 'id': productId});
            } catch (e) {
              debugPrint('Non-fatal error updating company_stock_qty on partial receive: $e');
            }
          }
          await _dbService.execute(
            'UPDATE product SET costPrice = :cost, retailPrice = :retail WHERE id = :id',
            {'cost': cost, 'retail': retail, 'id': productId},
          );
          notifyQueue.add({
            'id': productId,
            'qty': quantity,
            'type': 'PURCHASE_IN',
            'note': 'PO #$originalPoId (Partial)',
            'cost': cost,
            'retail': retail,
          });
        }
        final refreshedItems = await _dbService.query(
          'SELECT id, productId, quantity, receivedQuantity, costPrice, retailPrice FROM purchase_order_item WHERE poId = :id FOR UPDATE',
          {'id': originalPoId},
        );
        await _updateReceiptHeader(originalPoId, refreshedItems);
      },
    );
    _notifyReceipt(outcome.notifications);
    return outcome.poId;
  }

  Future<_ReceiptOutcome> _runReceiptOperation({
    required int poId,
    required String operationKey,
    required String payloadHash,
    required String mode,
    required Future<void> Function(
            Map<String, dynamic> header,
            List<Map<String, dynamic>> items,
            List<Map<String, dynamic>> notifications)
        apply,
  }) async {
    if (operationKey.trim().isEmpty || operationKey.length > 64) {
      throw ArgumentError.value(
          operationKey, 'operationKey', 'ต้องเป็นรหัส UUID ที่ถูกต้อง');
    }
    if (!_dbService.isConnected()) await _dbService.connect();
    await _dbService.ensurePurchaseOrderReceiptOperationSchema();

    Future<_ReceiptOutcome?> reconcile() async {
      final rows = await _dbService.query('''
        SELECT poId, payloadHash, receiptMode FROM purchase_order_receipt_operation
        WHERE operationKey = :key LIMIT 1
      ''', {'key': operationKey});
      if (rows.isEmpty) return null;
      if (rows.first['payloadHash']?.toString() != payloadHash ||
          rows.first['receiptMode']?.toString() != mode ||
          _asInt(rows.first['poId']) != poId) {
        throw StateError('รหัสการรับสินค้าเดิมถูกใช้กับข้อมูลคนละชุด');
      }
      return _ReceiptOutcome(poId: poId, notifications: const []);
    }

    try {
      return await _dbService.runExclusiveTransaction(() async {
        await _dbService.execute('START TRANSACTION');
        try {
          final existing = await _lockOrCreateReceiptOperation(
            poId: poId,
            operationKey: operationKey,
            payloadHash: payloadHash,
            mode: mode,
          );
          if (existing) {
            await _dbService.execute('COMMIT');
            return _ReceiptOutcome(poId: poId, notifications: const []);
          }
          final headers = await _dbService.query(
            'SELECT id, documentNo, status, vatType FROM purchase_order WHERE id = :id FOR UPDATE',
            {'id': poId},
          );
          if (headers.length != 1) throw StateError('ไม่พบใบสั่งซื้อ');
          final items = await _dbService.query('''
            SELECT id, productId, quantity, receivedQuantity, costPrice, retailPrice
            FROM purchase_order_item WHERE poId = :id FOR UPDATE
          ''', {'id': poId});
          if (items.isEmpty) throw StateError('ไม่พบรายการสินค้าในใบสั่งซื้อ');
          final notifications = <Map<String, dynamic>>[];
          await apply(headers.first, items, notifications);
          await _writePurchaseOrderAudit(
            poId: poId,
            eventType: 'RECEIPT_$mode',
            operationKey: operationKey,
            payload: {
              'header': headers.first,
              'items': items,
              'payloadHash': payloadHash,
            },
          );
          await _dbService.execute('''
            UPDATE purchase_order_receipt_operation
            SET completedAt = NOW() WHERE operationKey = :key
          ''', {'key': operationKey});
          await _dbService.execute('COMMIT');
          return _ReceiptOutcome(poId: poId, notifications: notifications);
        } catch (_) {
          try {
            await _dbService.execute('ROLLBACK');
          } catch (_) {
            // The operation-key reconciliation below is the only safe retry.
          }
          rethrow;
        }
      });
    } catch (_) {
      final completed = await reconcile();
      if (completed != null) return completed;
      rethrow;
    }
  }

  Future<bool> _lockOrCreateReceiptOperation({
    required int poId,
    required String operationKey,
    required String payloadHash,
    required String mode,
  }) async {
    final insert = await _dbService.execute('''
      INSERT INTO purchase_order_receipt_operation
        (poId, operationKey, payloadHash, receiptMode)
      VALUES (:poId, :key, :hash, :mode)
      ON DUPLICATE KEY UPDATE operationKey = VALUES(operationKey)
    ''',
        {'poId': poId, 'key': operationKey, 'hash': payloadHash, 'mode': mode});
    final rows = await _dbService.query('''
      SELECT poId, payloadHash, receiptMode FROM purchase_order_receipt_operation
      WHERE operationKey = :key FOR UPDATE
    ''', {'key': operationKey});
    if (rows.length != 1) throw StateError('ไม่สามารถยืนยันรหัสการรับสินค้า');
    final row = rows.first;
    if (_asInt(row['poId']) != poId ||
        row['payloadHash']?.toString() != payloadHash ||
        row['receiptMode']?.toString() != mode) {
      throw StateError('รหัสการรับสินค้าเดิมถูกใช้กับข้อมูลคนละชุด');
    }
    // The row can only exist here if a previous transaction committed it.
    // `affectedRows == 1` means this transaction created the operation row.
    return insert.affectedRows.toInt() != 1;
  }

  void _validateReceivableHeader(Map<String, dynamic> header) {
    final status = header['status']?.toString() ?? '';
    if (!{'DRAFT', 'ORDERED', 'PARTIAL'}.contains(status)) {
      throw StateError('ใบสั่งซื้อนี้ไม่อยู่ในสถานะที่รับสินค้าได้');
    }
  }

  void _validateResolvedItems(List<Map<String, dynamic>> items) {
    if (items.any((item) => _asInt(item['productId']) <= 0)) {
      throw StateError(
          'มีรายการที่ยังไม่ได้จับคู่สินค้า กรุณาแก้ไขใบสั่งซื้อก่อนรับสินค้า');
    }
  }

  Future<void> _updateReceiptHeader(int poId, List<Map<String, dynamic>> items,
      {bool forceReceived = false}) async {
    final allCompleted = forceReceived ||
        items.every((item) =>
            _asDouble(item['receivedQuantity']) + _receiptEpsilon >=
            _asDouble(item['quantity']));
    final anyReceived = items
        .any((item) => _asDouble(item['receivedQuantity']) > _receiptEpsilon);
    var status = 'ORDERED';
    if (allCompleted) {
      status = 'RECEIVED';
    } else if (anyReceived) {
      status = 'PARTIAL';
    }
    final totalRows = await _dbService.query(
      'SELECT COALESCE(SUM(total), 0) AS total FROM purchase_order_item WHERE poId = :id',
      {'id': poId},
    );
    var total = totalRows.isEmpty ? 0.0 : _asDouble(totalRows.first['total']);
    final vatRows = await _dbService.query(
        'SELECT vatType FROM purchase_order WHERE id = :id', {'id': poId});
    if (vatRows.isNotEmpty && _asInt(vatRows.first['vatType']) == 1) {
      total *= 1.07;
    }
    await _dbService.execute('''
      UPDATE purchase_order
      SET status = :status, totalAmount = :total, updatedAt = NOW()
      WHERE id = :id
    ''', {'status': status, 'total': total, 'id': poId});
  }

  void _notifyReceipt(List<Map<String, dynamic>> notifications) {
    for (final item in notifications) {
      _checkAndNotify(item['id'] as int, item['qty'] as double,
          item['type'] as String, item['note'] as String);
      _syncReceiptToIsar(
        item['id'] as int,
        item['cost'] as double?,
        item['retail'] as double?,
        item['qty'] as double?,
      );
    }
  }

  Future<void> _syncReceiptToIsar(
      int productId, double? cost, double? retail, double? qty) async {
    try {
      final isar = LocalDbService().db;
      await isar.writeTxn(() async {
        final existing = await isar.productCollections
            .filter()
            .remoteIdEqualTo(productId)
            .findFirst();
        if (existing != null) {
          if (cost != null && cost > 0) existing.costPrice = cost;
          if (retail != null && retail > 0) existing.price = retail;
          if (qty != null) {
            existing.stock = (existing.stock + qty).toInt();
          }
          existing.lastUpdated = DateTime.now();
          await isar.productCollections.put(existing);
        }
      });
    } catch (e) {
      debugPrint('⚠️ Failed to sync receipt to Isar cache: $e');
    }
  }

  int _asInt(Object? value) => int.tryParse(value?.toString() ?? '') ?? 0;
  double _asDouble(Object? value) =>
      double.tryParse(value?.toString() ?? '') ?? 0.0;

  Future<int> closePartialPurchaseOrder({
    required int poId,
    required String operationKey,
  }) async {
    final payloadHash = canonicalPayloadHash({'poId': poId, 'mode': 'CLOSE'});
    final outcome = await _runReceiptOperation(
      poId: poId,
      operationKey: operationKey,
      payloadHash: payloadHash,
      mode: 'CLOSE',
      apply: (header, items, _) async {
        if (header['status']?.toString() != 'PARTIAL') {
          throw StateError('ปิดได้เฉพาะใบสั่งซื้อที่รับบางส่วนเท่านั้น');
        }
        // Keep the immutable pre-close snapshot in the audit log, then cancel
        // every outstanding quantity by reducing each line to what was received.
        await _dbService.execute('''
          UPDATE purchase_order_item
          SET quantity = receivedQuantity,
              total = receivedQuantity * costPrice
          WHERE poId = :id
        ''', {'id': poId});
        final totalRows = await _dbService.query('''
          SELECT COALESCE(SUM(total), 0) AS total
          FROM purchase_order_item WHERE poId = :id
        ''', {'id': poId});
        var total =
            totalRows.isEmpty ? 0.0 : _asDouble(totalRows.first['total']);
        if (_asInt(header['vatType']) == 1) total *= 1.07;
        await _dbService.execute('''
          UPDATE purchase_order
          SET status = 'RECEIVED', totalAmount = :total, updatedAt = NOW()
          WHERE id = :id AND status = 'PARTIAL'
        ''', {'id': poId, 'total': total});
      },
    );
    return outcome.poId;
  }

  Future<void> updateReceivedPurchaseOrderQty({
    required int poId,
    required List<Map<String, dynamic>> newItems,
    required double totalAmount,
    String? documentNo,
    String? note,
    int vatType = 0,
    bool isPaid = false,
    int? userId,
    String? userName,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    if (!_dbService.isConnected()) {
      throw StateError('ไม่สามารถเชื่อมต่อฐานข้อมูลได้');
    }

    await _dbService.execute('START TRANSACTION;');

    try {
      // 1. Lock and validate Header
      final headerRows = await _dbService.query('''
        SELECT id, documentNo, status, createdAt, vatType, isPaid, totalAmount, note
        FROM purchase_order
        WHERE id = :id FOR UPDATE;
      ''', {'id': poId});

      if (headerRows.isEmpty) {
        throw StateError('ไม่พบใบสั่งซื้อ/รับเข้า #$poId');
      }

      final header = headerRows.first;
      final status = header['status']?.toString();
      if (status != 'RECEIVED' && status != 'PARTIAL') {
        throw StateError('แก้ไขได้เฉพาะใบสั่งซื้อที่รับสินค้าแล้วเท่านั้น (สถานะปัจจุบัน: $status)');
      }

      // 2. Strict Same-Day Check: Only allow same-day edits
      final createdAtRaw = header['createdAt'];
      final DateTime? createdAt = DateTime.tryParse(createdAtRaw?.toString() ?? '');
      final now = DateTime.now();
      if (createdAt == null ||
          createdAt.year != now.year ||
          createdAt.month != now.month ||
          createdAt.day != now.day) {
        throw StateError('อนุญาตให้แก้ไขได้เฉพาะบิลรับเข้าภายในวันเดียวกันเท่านั้น (เพื่อป้องกันผลกระทบต่องวดบัญชีปิดรอบ)');
      }

      // 3. Query existing lines for update
      final itemRows = await _dbService.query('''
        SELECT id, productId, productName, quantity, receivedQuantity, costPrice, total
        FROM purchase_order_item
        WHERE poId = :id FOR UPDATE;
      ''', {'id': poId});

      final Map<int, Map<String, dynamic>> existingById = {
        for (var r in itemRows) _asInt(r['id']): r,
      };
      final Map<int, Map<String, dynamic>> existingByProductId = {
        for (var r in itemRows) _asInt(r['productId']): r,
      };

      final docNo = documentNo ?? header['documentNo']?.toString() ?? '#$poId';
      final List<Map<String, dynamic>> changeAuditList = [];
      double recalculatedSubtotal = 0.0;

      // 4. Process each item change and calculate delta
      for (final newItem in newItems) {
        final itemId = _asInt(newItem['id']);
        final productId = _asInt(newItem['productId']);
        final newQty = _asDouble(newItem['quantity']);
        final newCost = _asDouble(newItem['costPrice']);

        Map<String, dynamic>? oldItem;
        if (itemId > 0 && existingById.containsKey(itemId)) {
          oldItem = existingById[itemId];
        } else if (productId > 0 && existingByProductId.containsKey(productId)) {
          oldItem = existingByProductId[productId];
        }

        if (oldItem == null) {
          continue;
        }

        final targetItemId = _asInt(oldItem['id']);
        final oldQty = _asDouble(oldItem['receivedQuantity'] ?? oldItem['quantity']);
        final oldCost = _asDouble(oldItem['costPrice']);
        final double deltaQty = newQty - oldQty;
        final double lineTotal = newQty * newCost;
        recalculatedSubtotal += lineTotal;

        // Apply Delta Stock Sync
        if (deltaQty.abs() > _receiptEpsilon) {
          if (deltaQty > 0) {
            // Received more -> increase stock
            await _adjustRecursive(
              productId,
              deltaQty,
              'PURCHASE_IN',
              'Ref: $docNo | ปรับเพิ่มจากการแก้ไข PO #$poId (+${deltaQty.toStringAsFixed(2)})',
              poId,
              maxDepth: 10,
            );
          } else {
            // Received less (e.g. broken items returned) -> decrease stock
            await _adjustRecursive(
              productId,
              deltaQty, // negative value decreases stock
              'PURCHASE_ADJUST',
              'Ref: $docNo | ปรับลดจากการแก้ไข PO #$poId (${deltaQty.toStringAsFixed(2)})',
              poId,
              maxDepth: 10,
            );
          }
        }

        // Update cost in product if modified
        if ((newCost - oldCost).abs() > 0.001 && newCost > 0) {
          await _dbService.execute(
            'UPDATE product SET costPrice = :cost WHERE id = :id',
            {'cost': newCost, 'id': productId},
          );
        }

        // Update purchase_order_item
        await _dbService.execute('''
          UPDATE purchase_order_item
          SET quantity = :qty,
              receivedQuantity = :recvQty,
              costPrice = :cost,
              total = :total
          WHERE id = :itemId AND poId = :poId;
        ''', {
          'qty': newQty,
          'recvQty': newQty,
          'cost': newCost,
          'total': lineTotal,
          'itemId': targetItemId,
          'poId': poId,
        });

        changeAuditList.add({
          'itemId': targetItemId,
          'productId': productId,
          'productName': oldItem['productName'],
          'oldQty': oldQty,
          'newQty': newQty,
          'deltaQty': deltaQty,
          'oldCost': oldCost,
          'newCost': newCost,
          'oldTotal': _asDouble(oldItem['total']),
          'newTotal': lineTotal,
        });
      }

      // 5. Calculate Final PO Total with VAT
      double finalTotal = recalculatedSubtotal;
      if (vatType == 1) {
        finalTotal = recalculatedSubtotal * 1.07;
      }

      final editTag = 'แก้ไขจำนวนเมื่อ ${DateFormat('HH:mm').format(DateTime.now())}';
      final existingNote = header['note']?.toString() ?? '';
      final updatedNote = existingNote.isNotEmpty ? '$existingNote ($editTag)' : editTag;

      // 6. Update PO Header
      await _dbService.execute('''
        UPDATE purchase_order
        SET totalAmount = :total,
            vatType = :vat,
            isPaid = :isPaid,
            paidAt = CASE WHEN :isPaid = 1 THEN COALESCE(paidAt, NOW()) ELSE NULL END,
            note = :note,
            updatedAt = NOW()
        WHERE id = :id;
      ''', {
        'total': finalTotal,
        'vat': vatType,
        'isPaid': isPaid ? 1 : 0,
        'note': updatedNote,
        'id': poId,
      });

      // 7. Write Audit Log
      await _writePurchaseOrderAudit(
        poId: poId,
        eventType: 'PO_EDITED_SAME_DAY',
        operationKey: 'EDIT_${DateTime.now().millisecondsSinceEpoch}',
        payload: {
          'action': 'PO_EDITED_SAME_DAY',
          'userId': userId,
          'userName': userName ?? 'พนักงาน',
          'documentNo': docNo,
          'oldTotal': _asDouble(header['totalAmount']),
          'newTotal': finalTotal,
          'changes': changeAuditList,
          'timestamp': DateTime.now().toIso8601String(),
        },
      );

      await _dbService.execute('COMMIT;');

      try {
        ActivityRepository().log(
          action: 'EDIT_RECEIVED_PO',
          details: 'แก้ไขบิลรับเข้า PO #$poId ($docNo): ยอดรวม ฿${finalTotal.toStringAsFixed(2)}',
        );
      } catch (_) {}
    } catch (e) {
      await _dbService.execute('ROLLBACK;');
      debugPrint('Error updating received PO qty: $e');
      rethrow;
    }
  }

  Future<void> _writePurchaseOrderAudit({
    required int poId,
    required String eventType,
    String? operationKey,
    required Map<String, dynamic> payload,
  }) =>
      _dbService.execute('''
        INSERT INTO purchase_order_audit_log
          (poId, eventType, operationKey, payloadJson)
        VALUES (:poId, :eventType, :operationKey, :payload)
      ''', {
        'poId': poId,
        'eventType': eventType,
        'operationKey': operationKey,
        'payload': jsonEncode(payload),
      });
}

class _ReceiptOutcome {
  const _ReceiptOutcome({required this.poId, required this.notifications});

  final int poId;
  final List<Map<String, dynamic>> notifications;
}

const double _receiptEpsilon = 0.000001;
