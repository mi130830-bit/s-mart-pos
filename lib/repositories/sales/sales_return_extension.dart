part of '../sales_repository.dart';

extension SalesReturnExtension on SalesRepository {
  // --- 5. ประมวลผลการรับคืนสินค้า ---
  Future<bool> processReturn({
    required int orderId,
    required int productId,
    required String productName,
    required double returnQty,
    required double price,
  }) async {
    if (returnQty <= 0) return false;
    if (!_dbService.isConnected()) await _dbService.connect();
    if (!_dbService.isConnected()) return false;

    return await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION;');
      try {
        final checkRes = await _dbService.query(
          'SELECT quantity, COALESCE(conversionFactor, 1) AS conversionFactor FROM orderitem WHERE orderId = :oid AND productId = :pid FOR UPDATE',
          {'oid': orderId, 'pid': productId},
        );

        double bought = 0;
        double returned = 0;
        double factor = 1.0;

        for (final row in checkRes) {
          final q = double.tryParse(row['quantity'].toString()) ?? 0;
          if (q > 0) {
            bought += q;
            final rowFactor =
                double.tryParse(row['conversionFactor']?.toString() ?? '1') ??
                    1.0;
            if (rowFactor > 0) factor = rowFactor;
          } else {
            returned += q.abs();
          }
        }

        if (returned + returnQty > bought + 0.0001) {
          await _dbService.execute('ROLLBACK;');
          return false;
        }

        final orderDetails = await _dbService.query(
          "SELECT customerId, paymentMethod, grandTotal, received, status, COALESCE(bill_entity, 'PERSONAL_OLD') AS bill_entity FROM `order` WHERE id = :id FOR UPDATE",
          {'id': orderId},
        );
        if (orderDetails.isEmpty) {
          await _dbService.execute('ROLLBACK;');
          return false;
        }

        final orderRow = orderDetails.first;
        final isCredit =
            orderRow['paymentMethod']?.toString().toLowerCase().contains('credit') ??
                false;
        final int customerId =
            int.tryParse(orderRow['customerId']?.toString() ?? '') ?? 0;
        final double oldGrandTotal =
            double.tryParse(orderRow['grandTotal']?.toString() ?? '0') ?? 0.0;
        final double oldReceived =
            double.tryParse(orderRow['received']?.toString() ?? '0') ?? 0.0;
        final String billEntity =
            (orderRow['bill_entity']?.toString() ?? 'PERSONAL_OLD').toUpperCase();

        final double totalRefund = returnQty * price;
        final double newGrandTotal = oldGrandTotal - totalRefund;
        final double unpaidBefore =
            (oldGrandTotal - oldReceived).clamp(0.0, double.infinity);

        await _dbService.execute(
          'INSERT INTO orderitem (orderId, productId, productName, quantity, price, total, conversionFactor) VALUES (:oid, :pid, :pname, :qty, :price, :total, :factor)',
          {
            'oid': orderId,
            'pid': productId,
            'pname': '$productName (คืน)',
            'qty': -returnQty,
            'price': price,
            'total': -totalRefund,
            'factor': factor,
          },
        );

        await _stockRepo.adjustStock(
          productId: productId,
          quantityChange: returnQty * factor,
          type: 'RETURN_IN',
          note: 'รับคืนสินค้าจากบิล #$orderId',
          orderId: orderId,
          useTransaction: false,
          ownerType: billEntity,
        );

        final bool becomesCompleted =
            isCredit && (oldReceived + 0.01 >= newGrandTotal);
        await _dbService.execute(
          '''UPDATE `order`
             SET grandTotal = grandTotal - :refund,
                 total = total - :refund,
                 status = CASE WHEN :becomesCompleted = 1 THEN 'COMPLETED' ELSE status END
             WHERE id = :id''',
          {
            'refund': totalRefund,
            'becomesCompleted': becomesCompleted ? 1 : 0,
            'id': orderId,
          },
        );

        if (isCredit && customerId > 0) {
          final double debtRefund =
              totalRefund < unpaidBefore ? totalRefund : unpaidBefore;
          if (debtRefund > 0.01) {
            await _debtorRepo.transactDebt(
              customerId: customerId,
              amountChange: -Decimal.parse(debtRefund.toStringAsFixed(2)),
              transactionType: 'RETURN_REFUND',
              note: 'คืนสินค้าจากบิล #$orderId',
              orderId: orderId,
            );
          }
        }

        await _dbService.execute('COMMIT;');
        await _activityRepo.log(
          action: 'RETURN',
          details: 'คืนสินค้า: $productName จำนวน $returnQty บิล #$orderId',
        );
        return true;
      } catch (e) {
        try {
          await _dbService.execute('ROLLBACK;');
        } catch (_) {}
        return false;
      }
    });
  }

  Future<List<Map<String, dynamic>>> getReturnHistory() async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      const sql = '''
        SELECT oi.productName, oi.quantity, oi.total, o.id as orderId, o.createdAt, c.firstName
        FROM orderitem oi
        JOIN `order` o ON oi.orderId = o.id
        LEFT JOIN customer c ON o.customerId = c.id
        WHERE oi.quantity < 0
        ORDER BY o.createdAt DESC LIMIT 50;
      ''';
      return await _dbService.query(sql);
    } catch (e) {
      LoggerService.error('SalesRepository', 'Error in getReturnHistory', e);
      return [];
    }
  }

}
