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
        final poOwnerType =
            (header['owner_type']?.toString() ?? 'PERSONAL_OLD').toUpperCase();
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
          await _applyReceivedProductStockAndPricing(
            productId: productId,
            qtyReceived: remaining,
            cost: cost,
            retail: retail,
            docNo: docNo,
            poId: poId,
            poOwnerType: poOwnerType,
            ledgerNote:
                'Ref: $docNo | Cost: $cost | PO: #$poId | Entity: $poOwnerType',
            notifyNote: 'PO #$poId',
            notifyQueue: notifyQueue,
          );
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
        final poOwnerType =
            (header['owner_type']?.toString() ?? 'PERSONAL_OLD').toUpperCase();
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
                costPrice = :cost,
                total = quantity * :cost,
                retailPrice = CASE WHEN :retail > 0 THEN :retail ELSE retailPrice END
            WHERE id = :itemId AND poId = :poId
          ''', {
            'qty': quantity,
            'cost': cost,
            'retail': retail,
            'itemId': line['id'],
            'poId': originalPoId,
          });
          await _applyReceivedProductStockAndPricing(
            productId: productId,
            qtyReceived: quantity,
            cost: cost,
            retail: retail,
            docNo: docNo,
            poId: originalPoId,
            poOwnerType: poOwnerType,
            ledgerNote:
                'Ref: $docNo | Cost: $cost | PO: #$originalPoId (Partial) | Entity: $poOwnerType',
            notifyNote: 'PO #$originalPoId (Partial)',
            notifyQueue: notifyQueue,
          );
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

  Future<void> _applyReceivedProductStockAndPricing({
    required int productId,
    required double qtyReceived,
    required double cost,
    required double retail,
    required String docNo,
    required int poId,
    required String poOwnerType,
    required String ledgerNote,
    required String notifyNote,
    required List<Map<String, dynamic>> notifyQueue,
  }) async {
    double stockBefore = 0.0;
    double oldCost = 0.0;
    double oldRetail = 0.0;
    double currentAvg = 0.0;
    bool hasProductRow = false;

    if (productId > 0) {
      final prodRows = await _dbService.query(
        'SELECT stockQuantity, costPrice, averageCostPrice, retailPrice FROM product WHERE id = :id LIMIT 1',
        {'id': productId},
      );
      if (prodRows.isNotEmpty) {
        hasProductRow = true;
        stockBefore = _asDouble(prodRows.first['stockQuantity']);
        oldCost = _asDouble(prodRows.first['costPrice']);
        oldRetail = _asDouble(prodRows.first['retailPrice']);
        final rawAvg = double.tryParse(
            prodRows.first['averageCostPrice']?.toString() ?? '');
        currentAvg = (rawAvg != null && rawAvg > 0) ? rawAvg : oldCost;
      }
    }

    await _adjustRecursive(
      productId,
      qtyReceived,
      'PURCHASE_IN',
      ledgerNote,
      null,
      maxDepth: 10,
      ownerType: poOwnerType,
    );

    if (poOwnerType == 'COMPANY' && productId > 0) {
      try {
        // Note: _adjustRecursive already incremented company_stock_qty once.
        await _dbService.execute('''
          UPDATE product
          SET owner_type = CASE
                WHEN TRIM(name) IN ('ดิน', 'ดินถุง', 'ดีเซล', 'แก๊สโซฮอล์ 95', 'แก๊สฯ 95') THEN 'PERSONAL_OLD'
                ELSE 'COMPANY'
              END,
              company_lot_source = COALESCE(company_lot_source, 'COMPANY_PO_NEW')
          WHERE id = :id
        ''', {'id': productId});
      } catch (e) {
        debugPrint('Non-fatal error updating PO owner_type metadata: $e');
      }
    }

    if (hasProductRow) {
      final effectiveCost = cost > 0 ? cost : oldCost;
      final effectiveRetail = retail > 0 ? retail : oldRetail;
      try {
        if ((effectiveCost - oldCost).abs() > 0.001 ||
            (effectiveRetail - oldRetail).abs() > 0.001) {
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
              'newCost': effectiveCost,
              'oldRetail': oldRetail,
              'newRetail': effectiveRetail,
              'refId': 'PO #$poId',
              'note': 'รับเข้าสินค้าตามใบสั่งซื้อ $docNo',
            },
          );
        }
      } catch (e) {
        debugPrint('Non-fatal error logging PO price history: $e');
      }

      double newAvgCost = effectiveCost;
      if (stockBefore > 0 && (stockBefore + qtyReceived) > 0) {
        newAvgCost = ((stockBefore * currentAvg) + (qtyReceived * effectiveCost)) /
            (stockBefore + qtyReceived);
      }

      if (retail > 0) {
        await _dbService.execute(
          'UPDATE product SET costPrice = :cost, averageCostPrice = :avgCost, retailPrice = :retail WHERE id = :id',
          {
            'cost': effectiveCost,
            'avgCost': newAvgCost,
            'retail': retail,
            'id': productId,
          },
        );
      } else {
        await _dbService.execute(
          'UPDATE product SET costPrice = :cost, averageCostPrice = :avgCost WHERE id = :id',
          {
            'cost': effectiveCost,
            'avgCost': newAvgCost,
            'id': productId,
          },
        );
      }
    }

    notifyQueue.add({
      'id': productId,
      'qty': qtyReceived,
      'type': 'PURCHASE_IN',
      'note': notifyNote,
      'cost': cost,
      'retail': retail,
    });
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
            'SELECT id, documentNo, status, vatType, owner_type FROM purchase_order WHERE id = :id FOR UPDATE',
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
    var total = _round2(totalRows.isEmpty ? 0.0 : _asDouble(totalRows.first['total']));
    final vatRows = await _dbService.query(
        'SELECT vatType FROM purchase_order WHERE id = :id', {'id': poId});
    final vatType = vatRows.isNotEmpty ? _asInt(vatRows.first['vatType']) : 2;
    final vatBreakdown = _computePoVatBreakdown(total, vatType);
    total = vatBreakdown.grandTotal;
    await _dbService.execute('''
      UPDATE purchase_order
      SET status = :status, totalAmount = :total,
          vat_base_amount = :vatBase, vat_amount = :vatAmt, updatedAt = NOW()
      WHERE id = :id
    ''', {
      'status': status,
      'total': total,
      'vatBase': vatBreakdown.vatBase,
      'vatAmt': vatBreakdown.vatAmount,
      'id': poId,
    });
  }

  double _round2(double v) => (v * 100).roundToDouble() / 100;

  ({double vatBase, double vatAmount, double grandTotal}) _computePoVatBreakdown(
      double itemsTotal, int vatType) {
    final roundedItems = _round2(itemsTotal);
    if (vatType == 1) {
      // Excluded VAT: itemsTotal is pre-VAT
      final vat = _round2(roundedItems * 0.07);
      return (vatBase: roundedItems, vatAmount: vat, grandTotal: _round2(roundedItems + vat));
    }
    if (vatType == 0) {
      // Included VAT: itemsTotal already includes 7% VAT
      final vat = _round2(roundedItems * 7 / 107);
      return (vatBase: _round2(roundedItems - vat), vatAmount: vat, grandTotal: roundedItems);
    }
    // No VAT (vatType == 2)
    return (vatBase: roundedItems, vatAmount: 0.0, grandTotal: roundedItems);
  }

  void _notifyReceipt(List<Map<String, dynamic>> notifications) {
    for (final item in notifications) {
      final pid = item['id'] as int;
      final qty = item['qty'] as double;
      _checkAndNotify(pid, qty, item['type'] as String, item['note'] as String);
      if (qty > 0) {
        PreOrderService().onStockIncreased(pid, qty);
      }
      _syncReceiptToIsar(
        pid,
        item['cost'] as double?,
        item['retail'] as double?,
        qty,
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
        final itemsSum =
            totalRows.isEmpty ? 0.0 : _asDouble(totalRows.first['total']);
        final vatBreakdown = _computePoVatBreakdown(itemsSum, _asInt(header['vatType']));
        await _dbService.execute('''
          UPDATE purchase_order
          SET status = 'RECEIVED', totalAmount = :total,
              vat_base_amount = :vatBase, vat_amount = :vatAmt, updatedAt = NOW()
          WHERE id = :id AND status = 'PARTIAL'
        ''', {
          'id': poId,
          'total': vatBreakdown.grandTotal,
          'vatBase': vatBreakdown.vatBase,
          'vatAmt': vatBreakdown.vatAmount,
        });
      },
    );
    return outcome.poId;
  }

  /// Checks whether the proposed PO edit will drive any product's stock below zero
  /// because previously received stock was already sold or deducted.
  Future<List<Map<String, dynamic>>> previewPoEditNegativeStockImpacts({
    required int poId,
    required List<Map<String, dynamic>> newItems,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    if (!_dbService.isConnected()) return const [];

    final oldRows = await _dbService.query('''
      SELECT productId, productName, COALESCE(receivedQuantity, quantity) AS recvQty
      FROM purchase_order_item
      WHERE poId = :id
    ''', {'id': poId});

    final oldByProduct = <int, double>{};
    final nameByProduct = <int, String>{};
    for (final r in oldRows) {
      final pid = _asInt(r['productId']);
      if (pid <= 0) continue;
      oldByProduct[pid] = (oldByProduct[pid] ?? 0.0) + _asDouble(r['recvQty']);
      nameByProduct[pid] = r['productName']?.toString() ?? 'Product #$pid';
    }

    final newByProduct = <int, double>{};
    for (final item in newItems) {
      final pid = _asInt(item['productId']);
      final qty = _asDouble(item['quantity']);
      if (pid <= 0 || qty <= _receiptEpsilon) continue;
      newByProduct[pid] = (newByProduct[pid] ?? 0.0) + qty;
      final name = item['productName']?.toString().trim() ?? '';
      if (name.isNotEmpty) nameByProduct[pid] = name;
    }

    final impacted = <Map<String, dynamic>>[];
    final allIds = {...oldByProduct.keys, ...newByProduct.keys};
    for (final pid in allIds) {
      final delta = (newByProduct[pid] ?? 0.0) - (oldByProduct[pid] ?? 0.0);
      if (delta >= -_receiptEpsilon) continue;

      final prodRows = await _dbService.query(
        'SELECT name, stockQuantity FROM product WHERE id = :id LIMIT 1',
        {'id': pid},
      );
      if (prodRows.isEmpty) continue;
      final currentStock = _asDouble(prodRows.first['stockQuantity']);
      final resultingStock = currentStock + delta;
      if (resultingStock < -0.0001) {
        impacted.add({
          'productId': pid,
          'productName': prodRows.first['name']?.toString() ?? nameByProduct[pid] ?? 'Product #$pid',
          'currentStock': currentStock,
          'deductQty': -delta,
          'resultingStock': resultingStock,
        });
      }
    }
    return impacted;
  }

  Future<void> updateReceivedPurchaseOrderQty({
    required int poId,
    required List<Map<String, dynamic>> newItems,
    required double totalAmount,
    int? supplierId,
    String? documentNo,
    String? supplierInvoiceNo,
    DateTime? taxInvoiceDate,
    bool clearTaxInvoiceDate = false,
    bool? isDisallowedVat,
    String? ownerType,
    int? creditDays,
    DateTime? dueDate,
    bool clearDueDate = false,
    String? note,
    int vatType = 0,
    bool isPaid = false,
    int? userId,
    String? userName,
    bool allowRetroactiveAdmin = false,
    String? editReason,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    if (!_dbService.isConnected()) {
      throw StateError('ไม่สามารถเชื่อมต่อฐานข้อมูลได้');
    }

    await _ensurePoTaxColumns();
    await _dbService.ensureColumn(
      'purchase_order',
      'owner_type',
      "VARCHAR(20) NOT NULL DEFAULT 'PERSONAL_OLD'",
    );

    return await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION;');

      try {
      // 1. Lock and validate Header
      final headerRows = await _dbService.query('''
        SELECT id, supplierId, documentNo, supplierInvoiceNo, tax_invoice_date,
               is_disallowed_vat, status, createdAt, vatType, creditDays, dueDate,
               isPaid, totalAmount, note, owner_type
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

      final createdAtRaw = header['createdAt'];
      final DateTime? createdAt = DateTime.tryParse(createdAtRaw?.toString() ?? '');
      final now = DateTime.now();
      final isSameDay = createdAt != null &&
          createdAt.year == now.year &&
          createdAt.month == now.month &&
          createdAt.day == now.day;
      final cleanReason = (editReason ?? '').trim();

      // 3. Query existing lines for update
      final itemRows = await _dbService.query('''
        SELECT id, productId, productName, quantity, receivedQuantity, costPrice, retailPrice, total
        FROM purchase_order_item
        WHERE poId = :id FOR UPDATE;
      ''', {'id': poId});

      final Map<int, Map<String, dynamic>> existingById = {
        for (var r in itemRows) _asInt(r['id']): r,
      };
      final Map<int, Map<String, dynamic>> existingByProductId = {
        for (var r in itemRows) _asInt(r['productId']): r,
      };

      final docNo = (documentNo != null && documentNo.trim().isNotEmpty)
          ? documentNo.trim()
          : (header['documentNo']?.toString() ?? '#$poId');
      final poOwnerType = (ownerType ?? header['owner_type']?.toString() ?? 'PERSONAL_OLD').toUpperCase();
      final reasonSuffix = cleanReason.isNotEmpty ? ' | เหตุผล: $cleanReason' : '';
      final editTagPrefix = isSameDay ? 'แก้ไข PO' : 'แก้ไข PO ย้อนหลัง (Admin)';

      final List<Map<String, dynamic>> changeAuditList = [];
      final Map<int, double> oldQtyByProduct = {};
      final Map<int, double> oldCostByProduct = {};
      for (final oldRow in itemRows) {
        final oldPid = _asInt(oldRow['productId']);
        if (oldPid > 0) {
          oldQtyByProduct[oldPid] =
              (oldQtyByProduct[oldPid] ?? 0.0) +
              _asDouble(oldRow['receivedQuantity'] ?? oldRow['quantity']);
          oldCostByProduct[oldPid] = _asDouble(oldRow['costPrice']);
        }
      }

      final Map<int, double> newQtyByProduct = {};
      final Map<int, double> newCostByProduct = {};
      final Map<int, double> newRetailByProduct = {};
      final Set<int> matchedOldIds = {};
      double recalculatedSubtotal = 0.0;

      // 4. Process row additions, replacements, modifications, or zeroed removals
      for (final newItem in newItems) {
        final itemId = _asInt(newItem['id']);
        final newProductId = _asInt(newItem['productId']);
        final newProductName = newItem['productName']?.toString().trim() ?? '';
        final newQty = _asDouble(newItem['quantity']);
        final newCost = _asDouble(newItem['costPrice']);
        final newRetail = _asDouble(newItem['retailPrice']);

        Map<String, dynamic>? oldItem;
        if (itemId > 0 && existingById.containsKey(itemId)) {
          oldItem = existingById[itemId];
        } else if (itemId <= 0 &&
            newProductId > 0 &&
            existingByProductId.containsKey(newProductId)) {
          final candidate = existingByProductId[newProductId]!;
          if (!matchedOldIds.contains(_asInt(candidate['id']))) {
            oldItem = candidate;
          }
        }

        if (oldItem != null) {
          final targetItemId = _asInt(oldItem['id']);
          matchedOldIds.add(targetItemId);
          final oldProductId = _asInt(oldItem['productId']);
          final oldQty = _asDouble(oldItem['receivedQuantity'] ?? oldItem['quantity']);
          final oldCost = _asDouble(oldItem['costPrice']);

          if (newQty <= _receiptEpsilon) {
            await _dbService.execute(
              'DELETE FROM purchase_order_item WHERE id = :itemId AND poId = :poId;',
              {'itemId': targetItemId, 'poId': poId},
            );
            changeAuditList.add({
              'action': 'REMOVED',
              'itemId': targetItemId,
              'productId': oldProductId,
              'productName': oldItem['productName'],
              'oldQty': oldQty,
              'newQty': 0.0,
              'deltaQty': -oldQty,
              'oldCost': oldCost,
              'newCost': 0.0,
              'oldTotal': _asDouble(oldItem['total']),
              'newTotal': 0.0,
            });
            continue;
          }

          if (newProductId <= 0) {
            throw StateError('กรุณาเลือกรายการสินค้าให้ครบถ้วน');
          }

          final double lineTotal = newQty * newCost;
          recalculatedSubtotal += lineTotal;
          newQtyByProduct[newProductId] =
              (newQtyByProduct[newProductId] ?? 0.0) + newQty;
          if (newCost > 0) newCostByProduct[newProductId] = newCost;
          if (newRetail > 0) newRetailByProduct[newProductId] = newRetail;

          if (oldProductId != newProductId) {
            final effectiveName = newProductName.isNotEmpty
                ? newProductName
                : 'Product #$newProductId';
            double effectiveRetail = newRetail;
            if (effectiveRetail <= 0) {
              final pRows = await _dbService.query(
                'SELECT retailPrice FROM product WHERE id = :id LIMIT 1',
                {'id': newProductId},
              );
              if (pRows.isNotEmpty) {
                effectiveRetail = _asDouble(pRows.first['retailPrice']);
              }
            }
            await _dbService.execute('''
              UPDATE purchase_order_item
              SET productId = :pId,
                  productName = :pName,
                  quantity = :qty,
                  receivedQuantity = :recvQty,
                  costPrice = :cost,
                  retailPrice = :retail,
                  total = :total
              WHERE id = :itemId AND poId = :poId;
            ''', {
              'pId': newProductId,
              'pName': effectiveName,
              'qty': newQty,
              'recvQty': newQty,
              'cost': newCost,
              'retail': effectiveRetail,
              'total': lineTotal,
              'itemId': targetItemId,
              'poId': poId,
            });
            changeAuditList.add({
              'action': 'REPLACED_PRODUCT',
              'itemId': targetItemId,
              'oldProductId': oldProductId,
              'oldProductName': oldItem['productName'],
              'productId': newProductId,
              'newProductId': newProductId,
              'productName': effectiveName,
              'oldQty': oldQty,
              'newQty': newQty,
              'deltaQty': newQty,
              'oldCost': oldCost,
              'newCost': newCost,
              'oldTotal': _asDouble(oldItem['total']),
              'newTotal': lineTotal,
            });
          } else {
            final double deltaQty = newQty - oldQty;
            final effectiveRetail = newRetail > 0 ? newRetail : _asDouble(oldItem['retailPrice']);
            await _dbService.execute('''
              UPDATE purchase_order_item
              SET quantity = :qty,
                  receivedQuantity = :recvQty,
                  costPrice = :cost,
                  retailPrice = :retail,
                  total = :total
              WHERE id = :itemId AND poId = :poId;
            ''', {
              'qty': newQty,
              'recvQty': newQty,
              'cost': newCost,
              'retail': effectiveRetail,
              'total': lineTotal,
              'itemId': targetItemId,
              'poId': poId,
            });
            changeAuditList.add({
              'action': 'MODIFIED',
              'itemId': targetItemId,
              'productId': newProductId,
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
        } else if (newProductId > 0 && newQty > _receiptEpsilon) {
          final double lineTotal = newQty * newCost;
          recalculatedSubtotal += lineTotal;
          newQtyByProduct[newProductId] =
              (newQtyByProduct[newProductId] ?? 0.0) + newQty;
          if (newCost > 0) newCostByProduct[newProductId] = newCost;
          if (newRetail > 0) newRetailByProduct[newProductId] = newRetail;

          double retail = newRetail;
          if (retail <= 0) {
            final pRows = await _dbService.query(
              'SELECT retailPrice FROM product WHERE id = :id LIMIT 1',
              {'id': newProductId},
            );
            if (pRows.isNotEmpty) {
              retail = _asDouble(pRows.first['retailPrice']);
            }
          }
          final effectiveName = newProductName.isNotEmpty
              ? newProductName
              : 'Product #$newProductId';
          await _dbService.execute('''
            INSERT INTO purchase_order_item
              (poId, productId, productName, quantity, receivedQuantity, costPrice, retailPrice, total)
            VALUES (:poId, :pId, :pName, :qty, :recvQty, :cost, :retail, :total);
          ''', {
            'poId': poId,
            'pId': newProductId,
            'pName': effectiveName,
            'qty': newQty,
            'recvQty': newQty,
            'cost': newCost,
            'retail': retail,
            'total': lineTotal,
          });
          changeAuditList.add({
            'action': 'ADDED',
            'productId': newProductId,
            'productName': effectiveName,
            'oldQty': 0.0,
            'newQty': newQty,
            'deltaQty': newQty,
            'oldCost': 0.0,
            'newCost': newCost,
            'oldTotal': 0.0,
            'newTotal': lineTotal,
          });
        }
      }

      // 4b. Delete any old rows omitted by the editor
      for (final oldItem in itemRows) {
        final targetItemId = _asInt(oldItem['id']);
        if (matchedOldIds.contains(targetItemId)) continue;
        final oldProductId = _asInt(oldItem['productId']);
        final oldQty = _asDouble(oldItem['receivedQuantity'] ?? oldItem['quantity']);
        final oldCost = _asDouble(oldItem['costPrice']);
        await _dbService.execute(
          'DELETE FROM purchase_order_item WHERE id = :itemId AND poId = :poId;',
          {'itemId': targetItemId, 'poId': poId},
        );
        changeAuditList.add({
          'action': 'REMOVED',
          'itemId': targetItemId,
          'productId': oldProductId,
          'productName': oldItem['productName'],
          'oldQty': oldQty,
          'newQty': 0.0,
          'deltaQty': -oldQty,
          'oldCost': oldCost,
          'newCost': 0.0,
          'oldTotal': _asDouble(oldItem['total']),
          'newTotal': 0.0,
        });
      }

      if (newQtyByProduct.isEmpty) {
        throw StateError('ต้องมีรายการสินค้าที่รับเข้ามากกว่า 0 อย่างน้อย 1 รายการ');
      }

      // 5. Apply net stock deltas atomically across all affected products
      final netDeltasForAudit = <String, double>{};
      final allAffectedProductIds = {...oldQtyByProduct.keys, ...newQtyByProduct.keys};
      for (final pid in allAffectedProductIds) {
        final delta = (newQtyByProduct[pid] ?? 0.0) - (oldQtyByProduct[pid] ?? 0.0);
        if (delta.abs() > _receiptEpsilon) {
          netDeltasForAudit['$pid'] = delta;
          if (delta > 0) {
            await _adjustRecursive(
              pid,
              delta,
              'PURCHASE_IN',
              'Ref: $docNo | ปรับเพิ่มจาก$editTagPrefix #$poId (+${delta.toStringAsFixed(2)})$reasonSuffix',
              poId,
              maxDepth: 10,
              ownerType: poOwnerType,
            );
          } else {
            await _adjustRecursive(
              pid,
              delta,
              'PURCHASE_ADJUST',
              'Ref: $docNo | หักคืนจาก$editTagPrefix #$poId (${delta.toStringAsFixed(2)})$reasonSuffix',
              poId,
              maxDepth: 10,
              ownerType: poOwnerType,
            );
          }
        }

        final updatedCost = newCostByProduct[pid];
        final prevCost = oldCostByProduct[pid] ?? 0.0;
        if (updatedCost != null &&
            updatedCost > 0 &&
            (prevCost <= 0 || (updatedCost - prevCost).abs() > 0.001)) {
          await _dbService.execute(
            'UPDATE product SET costPrice = :cost WHERE id = :id',
            {'cost': updatedCost, 'id': pid},
          );
        }

        final updatedRetail = newRetailByProduct[pid];
        if (updatedRetail != null && updatedRetail > 0) {
          await _dbService.execute(
            'UPDATE product SET retailPrice = :retail WHERE id = :id',
            {'retail': updatedRetail, 'id': pid},
          );
        }
      }

      // 6. Calculate Final PO Total with VAT (rounded cleanly to 2 decimals)
      final vatBreakdown = _computePoVatBreakdown(recalculatedSubtotal, vatType);
      final double finalTotal = vatBreakdown.grandTotal;

      final editorLabel = userName ?? 'พนักงาน';
      final String updatedNote;
      if (note != null) {
        updatedNote = note.trim();
      } else {
        final editTag = 'แก้ไขเมื่อ ${DateFormat('dd/MM HH:mm').format(DateTime.now())}${cleanReason.isNotEmpty ? " [$cleanReason]" : ""}';
        final existingNote = header['note']?.toString() ?? '';
        updatedNote = existingNote.isNotEmpty ? '$existingNote ($editTag)' : editTag;
      }

      final effectiveSupplierId = supplierId ?? _asInt(header['supplierId']);
      final effectiveSupplierInvNo = supplierInvoiceNo != null
          ? (supplierInvoiceNo.trim().isEmpty ? null : supplierInvoiceNo.trim())
          : header['supplierInvoiceNo'];
      final effectiveTaxDate = clearTaxInvoiceDate
          ? null
          : (taxInvoiceDate != null
              ? taxInvoiceDate.toIso8601String().split('T').first
              : header['tax_invoice_date']);
      final effectiveDisallowedVat =
          isDisallowedVat ?? (_asInt(header['is_disallowed_vat']) == 1);
      final effectiveCreditDays = creditDays ?? _asInt(header['creditDays']);
      final effectiveDueDate = clearDueDate || effectiveCreditDays <= 0
          ? null
          : (dueDate != null
              ? dueDate.toIso8601String().split('T').first
              : header['dueDate']);

      // 7. Update PO Header
      await _dbService.execute('''
        UPDATE purchase_order
        SET supplierId = :supId,
            documentNo = :docNo,
            supplierInvoiceNo = :supInvNo,
            tax_invoice_date = :taxInvDate,
            is_disallowed_vat = :isDisallowedVat,
            owner_type = :ownerType,
            creditDays = :creditDays,
            dueDate = :dueDate,
            totalAmount = :total,
            vat_base_amount = :vatBase,
            vat_amount = :vatAmt,
            vatType = :vat,
            isPaid = :isPaid,
            paidAt = CASE WHEN :isPaid = 1 THEN COALESCE(paidAt, NOW()) ELSE NULL END,
            note = :note,
            updatedAt = NOW()
        WHERE id = :id;
      ''', {
        'supId': effectiveSupplierId > 0 ? effectiveSupplierId : null,
        'docNo': docNo,
        'supInvNo': effectiveSupplierInvNo,
        'taxInvDate': effectiveTaxDate,
        'isDisallowedVat': effectiveDisallowedVat ? 1 : 0,
        'ownerType': poOwnerType,
        'creditDays': effectiveCreditDays,
        'dueDate': effectiveDueDate,
        'total': finalTotal,
        'vatBase': vatBreakdown.vatBase,
        'vatAmt': vatBreakdown.vatAmount,
        'vat': vatType,
        'isPaid': isPaid ? 1 : 0,
        'note': updatedNote,
        'id': poId,
      });

      // 8. Write Audit Log
      final eventType = isSameDay ? 'PO_EDITED_SAME_DAY' : 'PO_EDITED_RETROACTIVE_ADMIN';
      await _writePurchaseOrderAudit(
        poId: poId,
        eventType: eventType,
        operationKey: 'EDIT_${DateTime.now().millisecondsSinceEpoch}',
        payload: {
          'action': eventType,
          'isRetroactive': !isSameDay,
          'allowRetroactiveAdmin': allowRetroactiveAdmin,
          'editReason': cleanReason,
          'userId': userId,
          'userName': editorLabel,
          'documentNo': docNo,
          'oldTotal': _asDouble(header['totalAmount']),
          'newTotal': finalTotal,
          'netStockDeltas': netDeltasForAudit,
          'changes': changeAuditList,
          'timestamp': DateTime.now().toIso8601String(),
        },
      );

      await _dbService.execute('COMMIT;');

      for (final pid in allAffectedProductIds) {
        final delta = (newQtyByProduct[pid] ?? 0.0) - (oldQtyByProduct[pid] ?? 0.0);
        final cost = newCostByProduct[pid];
        final retail = newRetailByProduct[pid];
        if (delta.abs() > _receiptEpsilon || (cost != null && cost > 0) || (retail != null && retail > 0)) {
          _syncReceiptToIsar(pid, cost, retail, delta.abs() > _receiptEpsilon ? delta : null);
        }
      }

      try {
        await _dbService.execute(
          '''
          INSERT INTO activity_log (userId, branchId, action, details, createdAt)
          VALUES (:uid, 1, :act, :det, NOW())
          ''',
          {
            'uid': userId,
            'act': isSameDay ? 'EDIT_RECEIVED_PO' : 'EDIT_RECEIVED_PO_RETROACTIVE',
            'det':
                '${isSameDay ? "แก้ไขบิลรับเข้า" : "Admin แก้ไขบิลรับเข้าย้อนหลัง"} PO #$poId ($docNo) โดย $editorLabel: ยอดรวม ฿${finalTotal.toStringAsFixed(2)}$reasonSuffix',
          },
        );
      } catch (_) {}
    } catch (e) {
      try {
        await _dbService.execute('ROLLBACK;');
      } catch (_) {}
      debugPrint('Error updating received PO qty: $e');
      rethrow;
    }
    });
  }

  /// Deletes/cancels a received or partial purchase order and reverts all received stock atomically.
  Future<void> deleteReceivedPurchaseOrder({
    required int poId,
    int? userId,
    String? userName,
    String? reason,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    if (!_dbService.isConnected()) {
      throw StateError('ไม่สามารถเชื่อมต่อฐานข้อมูลได้');
    }

    await _dbService.ensurePurchaseOrderAuditSchema();
    final Map<int, double> revertedQtyByProduct = {};
    String docNo = '#$poId';

    await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION;');
      try {
        final headers = await _dbService.query('''
          SELECT id, documentNo, status, owner_type, note
          FROM purchase_order
          WHERE id = :id FOR UPDATE;
        ''', {'id': poId});
        if (headers.isEmpty) {
          throw StateError('ไม่พบใบรับเข้า #$poId');
        }
        final header = headers.first;
        final status = (header['status']?.toString() ?? '').toUpperCase();
        if (status == 'CANCELLED') {
          throw StateError('ใบรับเข้านี้ถูกยกเลิก/ลบไปแล้ว');
        }
        docNo = header['documentNo']?.toString() ?? '#$poId';
        final poOwnerType = (header['owner_type']?.toString() ?? 'PERSONAL_OLD').toUpperCase();

        final items = await _dbService.query('''
          SELECT id, productId, productName, quantity, receivedQuantity
          FROM purchase_order_item
          WHERE poId = :id FOR UPDATE;
        ''', {'id': poId});

        for (final row in items) {
          final pid = _asInt(row['productId']);
          if (pid <= 0) continue;
          final recvQty = _asDouble(row['receivedQuantity']);
          final effectiveQty = recvQty > _receiptEpsilon
              ? recvQty
              : (status == 'RECEIVED' ? _asDouble(row['quantity']) : 0.0);
          if (effectiveQty > _receiptEpsilon) {
            revertedQtyByProduct[pid] =
                (revertedQtyByProduct[pid] ?? 0.0) + effectiveQty;
          }
        }

        final cleanReason = (reason ?? '').trim();
        final reasonSuffix = cleanReason.isNotEmpty ? ' | เหตุผล: $cleanReason' : '';
        for (final entry in revertedQtyByProduct.entries) {
          await _adjustRecursive(
            entry.key,
            -entry.value,
            'PURCHASE_CANCEL',
            'Ref: $docNo | ลบใบรับเข้า #$poId (-${entry.value.toStringAsFixed(2)})$reasonSuffix',
            poId,
            maxDepth: 10,
            ownerType: poOwnerType,
          );
        }

        final editorLabel = userName ?? 'พนักงาน';
        final cancelTag = 'ลบใบรับเข้าโดย $editorLabel เมื่อ ${DateFormat('dd/MM HH:mm').format(DateTime.now())}$reasonSuffix';
        final existingNote = header['note']?.toString() ?? '';
        final updatedNote = existingNote.isNotEmpty ? '$existingNote ($cancelTag)' : cancelTag;

        await _dbService.execute('''
          UPDATE purchase_order
          SET status = 'CANCELLED',
              note = :note,
              updatedAt = NOW()
          WHERE id = :id;
        ''', {'note': updatedNote, 'id': poId});

        await _writePurchaseOrderAudit(
          poId: poId,
          eventType: 'PO_RECEIVED_DELETED',
          operationKey: 'DEL_${DateTime.now().millisecondsSinceEpoch}',
          payload: {
            'action': 'PO_RECEIVED_DELETED',
            'previousStatus': status,
            'documentNo': docNo,
            'userId': userId,
            'userName': editorLabel,
            'reason': cleanReason,
            'revertedStock': {
              for (final e in revertedQtyByProduct.entries) '${e.key}': -e.value,
            },
            'timestamp': DateTime.now().toIso8601String(),
          },
        );

        await _dbService.execute('COMMIT;');
      } catch (e) {
        try {
          await _dbService.execute('ROLLBACK;');
        } catch (_) {}
        debugPrint('Error deleting received PO #$poId: $e');
        rethrow;
      }
    });

    for (final entry in revertedQtyByProduct.entries) {
      _syncReceiptToIsar(entry.key, null, null, -entry.value);
    }

    try {
      await _dbService.execute('''
        INSERT INTO activity_log (userId, branchId, action, details, createdAt)
        VALUES (:uid, 1, 'DELETE_RECEIVED_PO', :det, NOW())
      ''', {
        'uid': userId,
        'det': 'ลบใบรับเข้า PO #$poId ($docNo) และคืนสต็อก ${revertedQtyByProduct.length} รายการ โดย ${userName ?? 'พนักงาน'}',
      });
    } catch (_) {}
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
