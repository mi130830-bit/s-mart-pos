part of '../stock_repository.dart';

extension PurchaseOrderCommandExtension on StockRepository {
  Future<void> _ensurePoTaxColumns() async {
    await _dbService.ensureColumn('purchase_order', 'supplierInvoiceNo', 'VARCHAR(100) NULL');
    await _dbService.ensureColumn('purchase_order', 'tax_invoice_date', 'DATE NULL');
    await _dbService.ensureColumn('purchase_order', 'vat_base_amount', 'DECIMAL(15,2) NULL');
    await _dbService.ensureColumn('purchase_order', 'vat_amount', 'DECIMAL(15,2) NULL');
    await _dbService.ensureColumn('purchase_order', 'is_disallowed_vat', 'TINYINT(1) NOT NULL DEFAULT 0');
    await _dbService.ensureColumn(
        'purchase_order', 'owner_type', "VARCHAR(20) NOT NULL DEFAULT 'PERSONAL_OLD'");
  }

  Future<int> createPurchaseOrder({
    required String idempotencyKey,
    required int supplierId,
    required double totalAmount,
    required List<Map<String, dynamic>> items,
    String? documentNo,
    String? note,
    String status = 'DRAFT',
    int vatType = 0,
    int creditDays = 0,
    DateTime? dueDate,
    bool isPaid = false,
    DateTime? paidAt,
    String ownerType = 'PERSONAL_OLD',
    String? supplierInvoiceNo,
    DateTime? taxInvoiceDate,
    double? vatBaseAmount,
    double? vatAmount,
    bool isDisallowedVat = false,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    if (!{'DRAFT', 'ORDERED'}.contains(status)) {
      throw StateError(
          'สร้าง PO ได้เฉพาะ DRAFT หรือ ORDERED; กรุณาใช้ขั้นตอนรับสินค้าแบบปลอดภัย');
    }
    await _dbService.ensurePurchaseOrderAuditSchema();
    await _ensurePoTaxColumns();
    await _dbService.ensureColumn(
        'purchase_order', 'owner_type', "VARCHAR(20) NOT NULL DEFAULT 'PERSONAL_OLD'");
    final cleanSupInv = (supplierInvoiceNo != null && supplierInvoiceNo.trim().isNotEmpty)
        ? supplierInvoiceNo.trim()
        : null;
    final taxInvDateStr = taxInvoiceDate?.toIso8601String().split('T').first;
    final actualPaidAt = isPaid ? (paidAt ?? DateTime.now()) : null;
    final paidAtStr = actualPaidAt?.toIso8601String().replaceAll('T', ' ').split('.').first;
    final payloadHash = canonicalPayloadHash({
      'supplierId': supplierId,
      'totalAmount': totalAmount.toStringAsFixed(4),
      'documentNo': documentNo ?? '',
      'note': note ?? '',
      'status': status,
      'vatType': vatType,
      'creditDays': creditDays,
      'dueDate': dueDate != null ? dueDate.toIso8601String().split('T').first : '',
      'isPaid': isPaid,
      'paidAt': paidAtStr ?? '',
      'items': items
          .map((item) => {
                'productId': item['productId'].toString(),
                'productName': item['productName'].toString(),
                'quantity': item['quantity'].toString(),
                'costPrice': item['costPrice'].toString(),
                'retailPrice': item['retailPrice'].toString(),
                'total': item['total'].toString(),
              })
          .toList(),
    });

    Future<int?> reconcile() async {
      final rows = await _dbService.query('''
        SELECT id, idempotencyPayloadHash FROM purchase_order
        WHERE idempotencyKey = :key LIMIT 1
      ''', {'key': idempotencyKey});
      if (rows.isEmpty) return null;
      if (rows.first['idempotencyPayloadHash']?.toString() != payloadHash) {
        throw StateError('รหัสคำสั่งซื้อเดิมถูกใช้กับข้อมูลคนละชุด');
      }
      return int.parse(rows.first['id'].toString());
    }

    try {
      return await _dbService.runExclusiveTransaction(() async {
        final previous = await reconcile();
        if (previous != null) return previous;
        await _dbService.execute('START TRANSACTION;');
        try {
          final res = await _dbService.execute(
            '''
        INSERT INTO purchase_order (supplierId, documentNo, supplierInvoiceNo, tax_invoice_date, totalAmount, vat_base_amount, vat_amount, is_disallowed_vat, status, note, vatType, creditDays, dueDate, isPaid, paidAt, owner_type, idempotencyKey, idempotencyPayloadHash, createdAt)
        VALUES (:supId, :docNo, :supInvNo, :taxInvDate, :total, :vatBase, :vatAmt, :disallowedVat, :status, :note, :vat, :creditDays, :dueDate, :paid, :paidAt, :ownerType, :idempotencyKey, :payloadHash, NOW())
        ''',
            {
              'supId': supplierId,
              'docNo': documentNo,
              'supInvNo': cleanSupInv,
              'taxInvDate': taxInvDateStr,
              'total': totalAmount,
              'vatBase': vatBaseAmount,
              'vatAmt': vatAmount,
              'disallowedVat': isDisallowedVat ? 1 : 0,
              'status': status,
              'note': note,
              'vat': vatType,
              'creditDays': creditDays,
              'dueDate': dueDate?.toIso8601String().split('T').first,
              'paid': isPaid ? 1 : 0,
              'paidAt': paidAtStr,
              'ownerType': ownerType,
              'idempotencyKey': idempotencyKey,
              'payloadHash': payloadHash,
            },
          );
          final poId = res.lastInsertID.toInt();

          for (var item in items) {
            final qty = double.tryParse(item['quantity'].toString()) ?? 0.0;
            final retail = double.tryParse(item['retailPrice']?.toString() ?? '') ?? 0.0;
            final pId = item['productId'];
            await _dbService.execute(
              '''
          INSERT INTO purchase_order_item (poId, productId, productName, quantity, receivedQuantity, costPrice, retailPrice, total)
          VALUES (:poId, :pId, :pName, :qty, :recvQty, :cost, :retail, :total)
          ''',
              {
                'poId': poId,
                'pId': pId,
                'pName': item['productName'],
                'qty': qty,
                'recvQty': 0,
                'cost': item['costPrice'],
                'retail': retail,
                'total': item['total'],
              },
            );
            if (retail > 0 && pId != null && (pId is int ? pId > 0 : int.tryParse(pId.toString()) != null && int.parse(pId.toString()) > 0)) {
              await _dbService.execute(
                'UPDATE product SET retailPrice = :retail, updatedAt = NOW() WHERE id = :id',
                {'retail': retail, 'id': pId},
              );
            }
          }

          await _writePurchaseOrderAudit(
            poId: poId,
            eventType: 'PO_CREATED',
            payload: {
              'status': status,
              'supplierId': supplierId,
              'totalAmount': totalAmount,
              'items': items,
            },
          );

          await _dbService.execute('COMMIT;');
          return poId;
        } catch (e) {
          try {
            await _dbService.execute('ROLLBACK;');
          } catch (_) {
            // The outer reconciliation handles a lost COMMIT/ROLLBACK reply.
          }
          rethrow;
        }
      });
    } catch (e) {
      // If MySQL committed but its reply was lost (or another workstation won
      // the unique-key race), return only the matching original operation.
      final previous = await reconcile();
      if (previous != null) return previous;
      debugPrint('Error creating PO: $e');
      rethrow;
    }
  }

  Future<void> updatePurchaseOrder({
    required int poId,
    required double totalAmount,
    required List<Map<String, dynamic>> items,
    int? supplierId,
    String? documentNo,
    String? note,
    String status = 'ORDERED',
    int vatType = 0,
    int creditDays = 0,
    DateTime? dueDate,
    bool isPaid = false,
    DateTime? paidAt,
    String? ownerType,
    String? supplierInvoiceNo,
    DateTime? taxInvoiceDate,
    bool clearTaxInvoiceDate = false,
    double? vatBaseAmount,
    double? vatAmount,
    bool? isDisallowedVat,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    if (!{'DRAFT', 'ORDERED', 'RECEIVED', 'PARTIAL'}.contains(status)) {
      throw StateError('สถานะใบสั่งซื้อไม่ถูกต้อง: $status');
    }
    await _dbService.ensurePurchaseOrderAuditSchema();
    await _ensurePoTaxColumns();
    await _dbService.ensureColumn(
        'purchase_order', 'owner_type', "VARCHAR(20) NOT NULL DEFAULT 'PERSONAL_OLD'");
    final actualPaidAt = isPaid ? paidAt : null;
    final paidAtStr = actualPaidAt?.toIso8601String().replaceAll('T', ' ').split('.').first;
    final isarSyncQueue = <({int pid, double? cost, double? retail, double delta})>[];
    await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION');
      try {
        final headerRows = await _dbService.query(
          "SELECT id, status, COALESCE(owner_type, 'PERSONAL_OLD') AS owner_type FROM purchase_order WHERE id = :id FOR UPDATE",
          {'id': poId},
        );
        if (headerRows.length != 1) {
          throw StateError('ไม่พบใบสั่งซื้อ');
        }
        final oldStatus = (headerRows.first['status']?.toString() ?? '').toUpperCase();
        final oldOwnerType = (headerRows.first['owner_type']?.toString() ?? 'PERSONAL_OLD').toUpperCase();
        final effectiveOwnerType = (ownerType ?? oldOwnerType).toUpperCase();

        final oldItems = await _dbService.query('''
          SELECT id, productId, productName,
                 COALESCE(quantity, 0) AS quantity,
                 COALESCE(receivedQuantity, 0) AS receivedQuantity
          FROM purchase_order_item WHERE poId = :id FOR UPDATE
        ''', {'id': poId});

        final bool oldWasReceived = oldStatus == 'RECEIVED' ||
            oldStatus == 'PARTIAL' ||
            oldItems.any((r) => (double.tryParse('${r['receivedQuantity']}') ?? 0) > 0);
        if (oldWasReceived && (status == 'DRAFT' || status == 'ORDERED')) {
          throw StateError('ไม่สามารถย้อนใบสั่งซื้อที่มีการรับสินค้าแล้วกลับเป็น $status ได้');
        }

        final oldQtyByPid = <int, double>{};
        if (oldWasReceived) {
          for (final oldRow in oldItems) {
            final oldPid = int.tryParse('${oldRow['productId']}') ?? 0;
            final oldOrderQty = double.tryParse('${oldRow['quantity']}') ?? 0.0;
            final oldRecv = double.tryParse('${oldRow['receivedQuantity']}') ?? 0.0;
            final oldRecvQty = oldRecv > 0 ? oldRecv : (oldStatus == 'RECEIVED' ? oldOrderQty : 0.0);
            if (oldPid > 0 && oldRecvQty > 0) {
              oldQtyByPid[oldPid] = (oldQtyByPid[oldPid] ?? 0.0) + oldRecvQty;
              await _adjustRecursive(
                oldPid,
                -oldRecvQty,
                'PO_EDIT_REVERT',
                'ปรับแก้ใบ PO #$poId (หักยอดรับเดิมออก)',
                poId,
                maxDepth: 10,
                ownerType: oldOwnerType,
              );
            }
          }
        }

        final supplierUpdateClause =
            supplierId != null ? 'supplierId = :supplierId,' : '';
        final ownerTypeClause =
            ownerType != null ? 'owner_type = :ownerType,' : '';
        final supInvClause = supplierInvoiceNo != null
            ? 'supplierInvoiceNo = :supInvNo,'
            : '';
        final taxDateClause = (taxInvoiceDate != null || clearTaxInvoiceDate)
            ? 'tax_invoice_date = :taxInvDate,'
            : '';
        final vatBaseClause =
            vatBaseAmount != null ? 'vat_base_amount = :vatBase,' : '';
        final vatAmtClause =
            vatAmount != null ? 'vat_amount = :vatAmt,' : '';
        final disallowedClause = isDisallowedVat != null
            ? 'is_disallowed_vat = :disallowedVat,'
            : '';
        final params = <String, dynamic>{
          'total': totalAmount,
          'docNo': documentNo,
          'note': note,
          'status': status,
          'vat': vatType,
          'creditDays': creditDays,
          'dueDate': dueDate?.toIso8601String().split('T').first,
          'paid': isPaid ? 1 : 0,
          'paidAt': paidAtStr,
          'id': poId,
        };
        if (supplierId != null) {
          params['supplierId'] = supplierId;
        }
        if (ownerType != null) {
          params['ownerType'] = effectiveOwnerType;
        }
        if (supplierInvoiceNo != null) {
          params['supInvNo'] = supplierInvoiceNo.trim().isEmpty
              ? null
              : supplierInvoiceNo.trim();
        }
        if (taxInvoiceDate != null || clearTaxInvoiceDate) {
          params['taxInvDate'] = taxInvoiceDate?.toIso8601String().split('T').first;
        }
        if (vatBaseAmount != null) {
          params['vatBase'] = vatBaseAmount;
        }
        if (vatAmount != null) {
          params['vatAmt'] = vatAmount;
        }
        if (isDisallowedVat != null) {
          params['disallowedVat'] = isDisallowedVat ? 1 : 0;
        }

        await _dbService.execute(
          '''
        UPDATE purchase_order 
        SET totalAmount = :total, documentNo = :docNo, note = :note, status = :status, vatType = :vat,
            creditDays = :creditDays, dueDate = :dueDate, isPaid = :paid,
            paidAt = CASE WHEN :paid = 1 THEN COALESCE(:paidAt, paidAt, NOW()) ELSE NULL END,
            $supplierUpdateClause
            $ownerTypeClause
            $supInvClause
            $taxDateClause
            $vatBaseClause
            $vatAmtClause
            $disallowedClause
            updatedAt = NOW()
        WHERE id = :id
        ''',
          params,
        );

        await _dbService.execute(
          'DELETE FROM purchase_order_item WHERE poId = :id',
          {'id': poId},
        );

        final newQtyByPid = <int, double>{};
        final newCostByPid = <int, double>{};
        final newRetailByPid = <int, double>{};

        for (var item in items) {
          final qty = double.tryParse(item['quantity'].toString()) ?? 0.0;
          final recvQty = (status == 'RECEIVED') ? qty : 0.0;
          final cost = double.tryParse(item['costPrice']?.toString() ?? '') ?? 0.0;
          final retail = double.tryParse(item['retailPrice']?.toString() ?? '') ?? 0.0;
          final pIdRaw = item['productId'];
          final pId = pIdRaw is int ? pIdRaw : int.tryParse(pIdRaw?.toString() ?? '') ?? 0;

          await _dbService.execute(
            '''
          INSERT INTO purchase_order_item (poId, productId, productName, quantity, receivedQuantity, costPrice, retailPrice, total)
          VALUES (:poId, :pId, :pName, :qty, :recvQty, :cost, :retail, :total)
          ''',
            {
              'poId': poId,
              'pId': pIdRaw,
              'pName': item['productName'],
              'qty': qty,
              'recvQty': recvQty,
              'cost': cost,
              'retail': retail,
              'total': item['total'],
            },
          );

          if (status == 'RECEIVED' && pId > 0) {
            if (qty > 0) {
              newQtyByPid[pId] = (newQtyByPid[pId] ?? 0.0) + qty;
              await _adjustRecursive(
                pId,
                qty,
                'PO_EDIT_APPLY',
                'ปรับแก้ใบ PO #$poId (บวกยอดรับใหม่)',
                poId,
                maxDepth: 10,
                ownerType: effectiveOwnerType,
              );
            }
            if (cost > 0) newCostByPid[pId] = cost;
            if (retail > 0) newRetailByPid[pId] = retail;
            if (cost > 0 && retail > 0) {
              await _dbService.execute(
                'UPDATE product SET costPrice = :cost, retailPrice = :retail, updatedAt = NOW() WHERE id = :id',
                {'cost': cost, 'retail': retail, 'id': pId},
              );
            } else if (cost > 0) {
              await _dbService.execute(
                'UPDATE product SET costPrice = :cost, updatedAt = NOW() WHERE id = :id',
                {'cost': cost, 'id': pId},
              );
            } else if (retail > 0) {
              await _dbService.execute(
                'UPDATE product SET retailPrice = :retail, updatedAt = NOW() WHERE id = :id',
                {'retail': retail, 'id': pId},
              );
            }
          } else if (retail > 0 && pId > 0) {
            await _dbService.execute(
              'UPDATE product SET retailPrice = :retail, updatedAt = NOW() WHERE id = :id',
              {'retail': retail, 'id': pId},
            );
          }
        }

        final affectedPids = {...oldQtyByPid.keys, ...newQtyByPid.keys, ...newCostByPid.keys};
        for (final pid in affectedPids) {
          final delta = (newQtyByPid[pid] ?? 0.0) - (oldQtyByPid[pid] ?? 0.0);
          isarSyncQueue.add((
            pid: pid,
            cost: newCostByPid[pid],
            retail: newRetailByPid[pid],
            delta: delta,
          ));
        }

        await _writePurchaseOrderAudit(
          poId: poId,
          eventType: oldWasReceived ? 'PO_UPDATED_RECEIVED' : 'PO_UPDATED',
          payload: {
            'status': status,
            'totalAmount': totalAmount,
            if (supplierId != null) 'supplierId': supplierId,
            'items': items
          },
        );
        await _dbService.execute('COMMIT');
      } catch (_) {
        try {
          await _dbService.execute('ROLLBACK');
        } catch (_) {}
        rethrow;
      }
    });

    for (final entry in isarSyncQueue) {
      if (entry.delta.abs() > 0.0001 || entry.cost != null || entry.retail != null) {
        _syncReceiptToIsar(
          entry.pid,
          entry.cost,
          entry.retail,
          entry.delta.abs() > 0.0001 ? entry.delta : null,
        );
      }
    }
  }

  Future<void> deletePurchaseOrder(int poId) async {
    if (!_dbService.isConnected()) await _dbService.connect();

    await _dbService.ensurePurchaseOrderAuditSchema();
    await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION');
      try {
        await _lockMutablePurchaseOrder(poId);
        await _dbService.execute(
          "UPDATE purchase_order SET status = 'CANCELLED', updatedAt = NOW() WHERE id = :id",
          {'id': poId},
        );
        await _writePurchaseOrderAudit(
          poId: poId,
          eventType: 'PO_CANCELLED',
          payload: const {'reason': 'User cancelled mutable purchase order'},
        );
        await _dbService.execute('COMMIT');
      } catch (_) {
        try {
          await _dbService.execute('ROLLBACK');
        } catch (_) {}
        rethrow;
      }
    });
  }

  /// Updates editable header metadata of an in-progress PO (such as PARTIAL)
  /// without touching purchase_order_item rows or reverting received stock.
  Future<void> updatePurchaseOrderHeaderMetadata({
    required int poId,
    int? supplierId,
    String? documentNo,
    String? note,
    int? vatType,
    int? creditDays,
    DateTime? dueDate,
    bool? isPaid,
    DateTime? paidAt,
    String? ownerType,
    String? supplierInvoiceNo,
    DateTime? taxInvoiceDate,
    bool clearTaxInvoiceDate = false,
    double? vatBaseAmount,
    double? vatAmount,
    bool? isDisallowedVat,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    await _dbService.ensurePurchaseOrderAuditSchema();
    await _ensurePoTaxColumns();
    await _dbService.ensureColumn(
        'purchase_order', 'owner_type', "VARCHAR(20) NOT NULL DEFAULT 'PERSONAL_OLD'");
    final paidAtStr =
        paidAt?.toIso8601String().replaceAll('T', ' ').split('.').first;
    await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION');
      try {
        final rows = await _dbService.query(
          'SELECT id, status FROM purchase_order WHERE id = :id FOR UPDATE',
          {'id': poId},
        );
        if (rows.length != 1) throw StateError('ไม่พบใบสั่งซื้อ');
        if (rows.first['status']?.toString().toUpperCase() == 'CANCELLED') {
          throw StateError('ไม่สามารถแก้ไขใบสั่งซื้อที่ถูกยกเลิกแล้ว');
        }
        final setClauses = <String>['updatedAt = NOW()'];
        final params = <String, dynamic>{'id': poId};
        if (supplierId != null) {
          setClauses.add('supplierId = :supId');
          params['supId'] = supplierId;
        }
        if (documentNo != null) {
          setClauses.add('documentNo = :docNo');
          params['docNo'] = documentNo;
        }
        if (note != null) {
          setClauses.add('note = :note');
          params['note'] = note;
        }
        if (vatType != null) {
          setClauses.add('vatType = :vat');
          params['vat'] = vatType;
        }
        if (creditDays != null) {
          setClauses.add('creditDays = :creditDays');
          params['creditDays'] = creditDays;
        }
        if (dueDate != null || (creditDays != null && creditDays == 0)) {
          setClauses.add('dueDate = :dueDate');
          params['dueDate'] = dueDate?.toIso8601String().split('T').first;
        }
        if (isPaid != null) {
          setClauses.add('isPaid = :paid');
          setClauses.add(
              'paidAt = CASE WHEN :paid = 1 THEN COALESCE(:paidAt, paidAt, NOW()) ELSE NULL END');
          params['paid'] = isPaid ? 1 : 0;
          params['paidAt'] = isPaid ? paidAtStr : null;
        }
        if (ownerType != null) {
          setClauses.add('owner_type = :ownerType');
          params['ownerType'] = ownerType.toUpperCase();
        }
        if (supplierInvoiceNo != null) {
          setClauses.add('supplierInvoiceNo = :supInvNo');
          params['supInvNo'] = supplierInvoiceNo.trim().isEmpty
              ? null
              : supplierInvoiceNo.trim();
        }
        if (taxInvoiceDate != null || clearTaxInvoiceDate) {
          setClauses.add('tax_invoice_date = :taxInvDate');
          params['taxInvDate'] = taxInvoiceDate?.toIso8601String().split('T').first;
        }
        if (vatBaseAmount != null) {
          setClauses.add('vat_base_amount = :vatBase');
          params['vatBase'] = vatBaseAmount;
        }
        if (vatAmount != null) {
          setClauses.add('vat_amount = :vatAmt');
          params['vatAmt'] = vatAmount;
        }
        if (isDisallowedVat != null) {
          setClauses.add('is_disallowed_vat = :disallowedVat');
          params['disallowedVat'] = isDisallowedVat ? 1 : 0;
        }
        await _dbService.execute(
          'UPDATE purchase_order SET ${setClauses.join(', ')} WHERE id = :id',
          params,
        );
        await _dbService.execute('COMMIT');
      } catch (_) {
        try {
          await _dbService.execute('ROLLBACK');
        } catch (_) {}
        rethrow;
      }
    });
  }

  Future<void> updatePaymentStatus(
    int poId,
    bool isPaid, {
    DateTime? paidAt,
    String? paymentMethod,
    String? paymentBank,
    String? slipImageUrl,
    String? paymentNote,
  }) =>
      updateBatchPaymentStatus(
        [poId],
        isPaid,
        paidAt: paidAt,
        paymentMethod: paymentMethod,
        paymentBank: paymentBank,
        slipImageUrl: slipImageUrl,
        paymentNote: paymentNote,
      );

  Future<void> updateBatchPaymentStatus(
    List<int> poIds,
    bool isPaid, {
    DateTime? paidAt,
    String? paymentMethod,
    String? paymentBank,
    String? slipImageUrl,
    String? paymentNote,
  }) async {
    if (poIds.isEmpty) return;
    if (!_dbService.isConnected()) await _dbService.connect();
    await _dbService.ensurePurchaseOrderAuditSchema();
    final actualPaidAt = isPaid ? (paidAt ?? DateTime.now()) : null;
    final paidAtStr =
        actualPaidAt?.toIso8601String().replaceAll('T', ' ').split('.').first;
    await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION');
      try {
        for (final id in poIds) {
          final rows = await _dbService.query(
            'SELECT id, status, totalAmount, isPaid FROM purchase_order WHERE id = :id FOR UPDATE',
            {'id': id},
          );
          if (rows.isEmpty) {
            throw StateError('ไม่พบใบสั่งซื้อ #$id');
          }
          final status = rows.first['status']?.toString().toUpperCase() ?? '';
          if (status == 'CANCELLED') {
            throw StateError('ไม่สามารถบันทึกการจ่ายเงินสำหรับใบสั่งซื้อที่ยกเลิกแล้ว (#$id)');
          }
          await _dbService.execute(
            '''UPDATE purchase_order 
               SET isPaid = :paid, 
                   paidAt = :paidAt, 
                   paymentMethod = :method,
                   paymentBank = :bank,
                   slipImageUrl = :slip,
                   paymentNote = :note,
                   updatedAt = NOW() 
               WHERE id = :id''',
            {
              'paid': isPaid ? 1 : 0,
              'paidAt': paidAtStr,
              'method': isPaid ? (paymentMethod ?? 'BANK_TRANSFER') : null,
              'bank': isPaid ? paymentBank : null,
              'slip': isPaid ? slipImageUrl : null,
              'note': isPaid ? paymentNote : null,
              'id': id,
            },
          );
          await _writePurchaseOrderAudit(
            poId: id,
            eventType: poIds.length > 1
                ? 'PO_BATCH_PAYMENT_UPDATED'
                : 'PO_PAYMENT_UPDATED',
            payload: {
              'isPaid': isPaid,
              'paidAt': paidAtStr,
              'paymentMethod': isPaid ? (paymentMethod ?? 'BANK_TRANSFER') : null,
              'paymentBank': isPaid ? paymentBank : null,
              'paymentNote': isPaid ? paymentNote : null,
              'batchIds': poIds,
            },
          );
        }
        await _dbService.execute('COMMIT');
      } catch (_) {
        try {
          await _dbService.execute('ROLLBACK');
        } catch (_) {}
        rethrow;
      }
    });
  }

  Future<void> _lockMutablePurchaseOrder(int poId) async {
    final headers = await _dbService.query('''
      SELECT id, status FROM purchase_order WHERE id = :id FOR UPDATE
    ''', {'id': poId});
    if (headers.length != 1) throw StateError('ไม่พบใบสั่งซื้อ');
    final status = headers.first['status']?.toString() ?? '';
    if (!{'DRAFT', 'ORDERED'}.contains(status)) {
      throw StateError('ใบที่เริ่มรับสินค้าแล้วหรือปิดแล้วห้ามแก้ไข/ลบ');
    }
    final received = await _dbService.query('''
      SELECT id FROM purchase_order_item
      WHERE poId = :id AND receivedQuantity > 0 LIMIT 1 FOR UPDATE
    ''', {'id': poId});
    if (received.isNotEmpty) {
      throw StateError('ใบที่มีการรับสินค้าแล้วห้ามแก้ไข/ลบ');
    }
  }

  /// Safely updates pending (unreceived) items and header metadata of a PARTIAL
  /// (or ORDERED/DRAFT) PO without reverting or altering already-received stock.
  Future<String> updatePartialPurchaseOrderPendingItems({
    required int poId,
    required double totalAmount,
    required List<Map<String, dynamic>> items,
    int? supplierId,
    String? documentNo,
    String? note,
    int? vatType,
    int? creditDays,
    DateTime? dueDate,
    bool? isPaid,
    DateTime? paidAt,
    String? ownerType,
    String? supplierInvoiceNo,
    DateTime? taxInvoiceDate,
    bool clearTaxInvoiceDate = false,
    double? vatBaseAmount,
    double? vatAmount,
    bool? isDisallowedVat,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    await _dbService.ensurePurchaseOrderAuditSchema();
    await _ensurePoTaxColumns();
    const eps = 0.000001;
    final paidAtStr =
        paidAt?.toIso8601String().replaceAll('T', ' ').split('.').first;

    return _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION');
      try {
        final headerRows = await _dbService.query(
          'SELECT id, status FROM purchase_order WHERE id = :id FOR UPDATE',
          {'id': poId},
        );
        if (headerRows.length != 1) throw StateError('ไม่พบใบสั่งซื้อ #$poId');
        final oldStatus =
            (headerRows.first['status']?.toString() ?? '').toUpperCase();
        if (!{'DRAFT', 'ORDERED', 'PARTIAL'}.contains(oldStatus)) {
          throw StateError(
              'แก้ไขรายการค้างรับได้เฉพาะ PO สถานะ DRAFT/ORDERED/PARTIAL (ปัจจุบัน: $oldStatus)');
        }

        final oldRows = await _dbService.query('''
          SELECT id, productId, productName,
                 COALESCE(quantity, 0) AS quantity,
                 COALESCE(receivedQuantity, 0) AS receivedQuantity,
                 COALESCE(costPrice, 0) AS costPrice,
                 COALESCE(retailPrice, 0) AS retailPrice,
                 COALESCE(total, 0) AS total
          FROM purchase_order_item WHERE poId = :id FOR UPDATE
        ''', {'id': poId});

        final seenPids = <int>{};
        for (final item in items) {
          final pid = int.tryParse('${item['productId']}') ?? 0;
          if (pid > 0 && !seenPids.add(pid)) {
            throw StateError('พบสินค้าซ้ำกันในใบสั่งซื้อ (${item['productName']})');
          }
        }
        if (items.isEmpty) {
          throw StateError('ต้องมีรายการสินค้าอย่างน้อย 1 รายการในใบสั่งซื้อ');
        }

        final oldById = <int, Map<String, dynamic>>{
          for (final r in oldRows) (int.tryParse('${r['id']}') ?? 0): r,
        };
        final oldByPid = <int, Map<String, dynamic>>{
          for (final r in oldRows)
            if ((int.tryParse('${r['productId']}') ?? 0) > 0)
              (int.tryParse('${r['productId']}') ?? 0): r,
        };
        final matchedOldIds = <int>{};
        final resultRows = <({double qty, double recv})>[];

        for (final item in items) {
          final poItemId = int.tryParse('${item['poItemId']}') ?? 0;
          final pid = int.tryParse('${item['productId']}') ?? 0;
          final pName = item['productName']?.toString() ?? '';
          final newQty = double.tryParse('${item['quantity']}') ?? 0.0;
          final newCost = double.tryParse('${item['costPrice']}') ?? 0.0;
          final newRetail = double.tryParse('${item['retailPrice']}') ?? 0.0;
          final newTotal = double.tryParse('${item['total']}') ?? (newQty * newCost);

          final oldRow = (poItemId > 0 ? oldById[poItemId] : null) ??
              (pid > 0 ? oldByPid[pid] : null);

          if (oldRow != null) {
            final oldId = int.tryParse('${oldRow['id']}') ?? 0;
            matchedOldIds.add(oldId);
            final oldQty = double.tryParse('${oldRow['quantity']}') ?? 0.0;
            final oldRecv =
                double.tryParse('${oldRow['receivedQuantity']}') ?? 0.0;

            if (oldRecv > eps && oldRecv + eps >= oldQty) {
              // Fully received row: keep immutable to protect stock integrity
              resultRows.add((qty: oldQty, recv: oldRecv));
              continue;
            }
            if (oldRecv > eps && newQty + eps < oldRecv) {
              throw StateError(
                  'จำนวนสั่งของ "$pName" ต้องไม่น้อยกว่ายอดที่รับเข้าแล้ว ($oldRecv)');
            }

            await _dbService.execute('''
              UPDATE purchase_order_item
              SET productId = :pId, productName = :pName,
                  quantity = :qty, costPrice = :cost, retailPrice = :retail, total = :total
              WHERE id = :id
            ''', {
              'id': oldId,
              'pId': item['productId'],
              'pName': pName,
              'qty': newQty,
              'cost': newCost,
              'retail': newRetail,
              'total': newTotal,
            });
            resultRows.add((qty: newQty, recv: oldRecv));
          } else {
            await _dbService.execute('''
              INSERT INTO purchase_order_item
                (poId, productId, productName, quantity, receivedQuantity, costPrice, retailPrice, total)
              VALUES (:poId, :pId, :pName, :qty, 0, :cost, :retail, :total)
            ''', {
              'poId': poId,
              'pId': item['productId'],
              'pName': pName,
              'qty': newQty,
              'cost': newCost,
              'retail': newRetail,
              'total': newTotal,
            });
            resultRows.add((qty: newQty, recv: 0.0));
          }
        }

        for (final oldRow in oldRows) {
          final oldId = int.tryParse('${oldRow['id']}') ?? 0;
          if (matchedOldIds.contains(oldId)) continue;
          final oldRecv = double.tryParse('${oldRow['receivedQuantity']}') ?? 0.0;
          if (oldRecv > eps) {
            throw StateError(
                'ไม่สามารถลบรายการที่รับเข้าสต็อกแล้วได้ (${oldRow['productName']})');
          }
          await _dbService.execute(
            'DELETE FROM purchase_order_item WHERE id = :id',
            {'id': oldId},
          );
        }

        final anyReceived = resultRows.any((r) => r.recv > eps);
        final allCompleted =
            resultRows.isNotEmpty && resultRows.every((r) => r.recv + eps >= r.qty);
        final nextStatus = allCompleted && anyReceived
            ? 'RECEIVED'
            : (anyReceived ? 'PARTIAL' : 'ORDERED');

        final setClauses = <String>[
          'status = :status',
          'totalAmount = :total',
          'updatedAt = NOW()',
        ];
        final params = <String, dynamic>{
          'id': poId,
          'status': nextStatus,
          'total': totalAmount,
        };
        if (supplierId != null) {
          setClauses.add('supplierId = :supId');
          params['supId'] = supplierId;
        }
        if (documentNo != null) {
          setClauses.add('documentNo = :docNo');
          params['docNo'] = documentNo;
        }
        if (note != null) {
          setClauses.add('note = :note');
          params['note'] = note;
        }
        if (vatType != null) {
          setClauses.add('vatType = :vat');
          params['vat'] = vatType;
        }
        if (creditDays != null) {
          setClauses.add('creditDays = :creditDays');
          params['creditDays'] = creditDays;
        }
        if (dueDate != null || (creditDays != null && creditDays == 0)) {
          setClauses.add('dueDate = :dueDate');
          params['dueDate'] = dueDate?.toIso8601String().split('T').first;
        }
        if (isPaid != null) {
          setClauses.add('isPaid = :paid');
          setClauses.add(
              'paidAt = CASE WHEN :paid = 1 THEN COALESCE(:paidAt, paidAt, NOW()) ELSE NULL END');
          params['paid'] = isPaid ? 1 : 0;
          params['paidAt'] = isPaid ? paidAtStr : null;
        }
        if (ownerType != null) {
          setClauses.add('owner_type = :ownerType');
          params['ownerType'] = ownerType.toUpperCase();
        }
        if (supplierInvoiceNo != null) {
          setClauses.add('supplierInvoiceNo = :supInvNo');
          params['supInvNo'] = supplierInvoiceNo.trim().isEmpty
              ? null
              : supplierInvoiceNo.trim();
        }
        if (taxInvoiceDate != null || clearTaxInvoiceDate) {
          setClauses.add('tax_invoice_date = :taxInvDate');
          params['taxInvDate'] = taxInvoiceDate?.toIso8601String().split('T').first;
        }
        if (vatBaseAmount != null) {
          setClauses.add('vat_base_amount = :vatBase');
          params['vatBase'] = vatBaseAmount;
        }
        if (vatAmount != null) {
          setClauses.add('vat_amount = :vatAmt');
          params['vatAmt'] = vatAmount;
        }
        if (isDisallowedVat != null) {
          setClauses.add('is_disallowed_vat = :disallowedVat');
          params['disallowedVat'] = isDisallowedVat ? 1 : 0;
        }

        await _dbService.execute(
          'UPDATE purchase_order SET ${setClauses.join(', ')} WHERE id = :id',
          params,
        );

        await _writePurchaseOrderAudit(
          poId: poId,
          eventType: 'PO_PARTIAL_ITEMS_UPDATED',
          payload: {
            'previousStatus': oldStatus,
            'nextStatus': nextStatus,
            'totalAmount': totalAmount,
            'items': items,
          },
        );
        await _dbService.execute('COMMIT');
        return nextStatus;
      } catch (_) {
        try {
          await _dbService.execute('ROLLBACK');
        } catch (_) {}
        rethrow;
      }
    });
  }

  Future<void> _writePurchaseOrderAudit({
    required int poId,
    required String eventType,
    required Map<String, dynamic> payload,
  }) =>
      _dbService.execute('''
        INSERT INTO purchase_order_audit_log (poId, eventType, payloadJson)
        VALUES (:poId, :eventType, :payload)
      ''', {
        'poId': poId,
        'eventType': eventType,
        'payload': jsonEncode(payload),
      });
}
