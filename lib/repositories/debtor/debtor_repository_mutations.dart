part of '../debtor_repository.dart';

extension DebtorRepositoryMutations on DebtorRepository {
  Future<String> generateNextReceiptNoLocked() async {
    final now = DateTime.now();
    final datePrefix =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final seqRes = await _dbService.query(
      "SELECT COALESCE(MAX(CAST(SUBSTRING_INDEX(receiptNo, '-', -1) AS UNSIGNED)), 0) AS maxSeq FROM debt_payment_receipt WHERE receiptNo LIKE :pattern FOR UPDATE",
      {'pattern': 'RCP-$datePrefix-%'},
    );
    final seq = (int.tryParse(seqRes.first['maxSeq']?.toString() ?? '0') ?? 0) + 1;
    return 'RCP-$datePrefix-${seq.toString().padLeft(4, '0')}';
  }

  // 1. บันทึกหนี้ใหม่ (ใช้ตอนจบการขายแบบ "เชื่อ")
  Future<bool> addDebt({
    required int customerId,
    required int orderId,
    required double amount,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    return await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION;');

      try {
        await transactDebt(
          customerId: customerId,
          amountChange: Decimal.parse(amount.toString()),
          transactionType: 'CREDIT_SALE',
          note: 'ขายเชื่อจากบิล #$orderId',
          orderId: orderId,
        );

        await _dbService.execute('COMMIT;');

        // ✅ Notify Telegram
        await _notifyTelegram(
          amount: amount,
          type: 'CREDIT_SALE',
          note: 'ขายเชื่อจากบิล #$orderId',
          orderId: orderId,
        );

        return true;
      } catch (e) {
        try {
          await _dbService.execute('ROLLBACK;');
        } catch (_) {}
        debugPrint('Error adding debt: $e');
        return false;
      }
    });
  }

  // 2. บันทึกการชำระหนี้ (ลูกค้าเอาเงินมาจ่าย)
  Future<bool> payDebt({
    required int customerId,
    required double amount, // ยอดที่ลูกค้าจ่ายมา (Positive)
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    return await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION;');

      try {
        // Pay Debt = Reduce Debt (Negative Change)
        // Safety: Take absolute of amount then negate it to ensure it reduces debt
        final Decimal payAmount = -Decimal.parse(amount.abs().toString());

        final Decimal newDebt = await transactDebt(
          customerId: customerId,
          amountChange: payAmount,
          transactionType: 'PAYMENT',
          note: 'ชำระหนี้',
        );

        await syncPendingBillingNotes(customerId);
        await _dbService.execute('COMMIT;');

        // ✅ Notify Debt Payment (Line OA Case 5 + Telegram)
        await notifyDebtPayment(
          customerId: customerId,
          amountPaid: amount.abs(),
          newTotalDebt: newDebt,
        );

        return true;
      } catch (e) {
        try {
          await _dbService.execute('ROLLBACK;');
        } catch (_) {}
        debugPrint('Error paying debt: $e');
        return false;
      }
    });
  }

  // 7. ชำระเงินรายบิล (Pay Specific Bill)
  Future<bool> paySpecificBill({
    required int orderId,
    required double amount,
    String paymentMethod = 'CASH',
    int? shiftId,
    int? receivedBy,
  }) async {
    if (amount <= 0) return false;
    if (!_dbService.isConnected()) await _dbService.connect();
    return await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION;');

      try {
        // 7.1 ดึงข้อมูลบิลปัจจุบัน
        final orderRes = await _dbService.query(
          'SELECT customerId, grandTotal, received, status FROM `order` WHERE id = :id FOR UPDATE',
          {'id': orderId},
        );

        if (orderRes.isEmpty) throw Exception('Order #$orderId not found');

        final orderData = orderRes.first;
        if (orderData['status']?.toString().toUpperCase() == 'VOID') {
          throw StateError('ไม่สามารถชำระบิลที่ถูกยกเลิกแล้ว (#$orderId)');
        }
        final int customerId =
            int.tryParse(orderData['customerId'].toString()) ?? 0;
        final Decimal currentReceived =
            Decimal.parse(orderData['received'].toString());
        final Decimal grandTotal =
            Decimal.parse(orderData['grandTotal'].toString());
        final Decimal epsilon = Decimal.parse('0.01');
        final Decimal outstanding = grandTotal - currentReceived;

        final Decimal payAmount = Decimal.parse(amount.toString());
        if (outstanding <= epsilon) {
          throw StateError('บิล #$orderId ชำระครบแล้ว');
        }
        if (payAmount > outstanding + epsilon) {
          throw StateError(
              'ยอดชำระ ($payAmount) เกินยอดค้างของบิล #$orderId ($outstanding)');
        }

        // 7.1.1 สร้าง Receipt ด้วย MAX+1 FOR UPDATE
        final receiptNo = await generateNextReceiptNoLocked();

        final double cashAmt = paymentMethod == 'CASH' ? amount : 0.0;
        final double xferAmt = paymentMethod != 'CASH' ? amount : 0.0;

        const insertReceiptSql = '''
          INSERT INTO debt_payment_receipt (
            receiptNo, customerId, amountDue, cashAmount, transferAmount, 
            changeAmount, netCash, totalPaid, paymentMethod, shiftId, 
            receivedBy, status, note, createdAt
          ) VALUES (
            :no, :cid, :due, :cash, :xfer,
            0.00, :netCash, :paid, :pm, :shiftId,
            :uid, 'COMPLETED', :note, NOW()
          )
        ''';

        final resReceipt = await _dbService.execute(insertReceiptSql, {
          'no': receiptNo,
          'cid': customerId,
          'due': amount,
          'cash': cashAmt,
          'xfer': xferAmt,
          'netCash': cashAmt,
          'paid': amount,
          'pm': paymentMethod,
          'shiftId': shiftId,
          'uid': receivedBy ?? 1,
          'note': 'ชำระรายบิล #$orderId',
        });
        final int receiptId = resReceipt.lastInsertID.toInt();

        // Calculate new received amount
        final Decimal newReceived = currentReceived + payAmount;

        // Update Order received
        await _dbService.execute(
            'UPDATE `order` SET received = :recv WHERE id = :id',
            {'recv': newReceived.toDouble(), 'id': orderId});

        final bool isFullyPaid = newReceived + epsilon >= grandTotal;

        final String note = isFullyPaid
            ? 'ชำระปิดบิล #$orderId (ใบรับเงิน #$receiptNo)'
            : 'ชำระบางส่วน #$orderId (เหลือ ${(grandTotal - newReceived).toStringAsFixed(2)}) (ใบรับเงิน #$receiptNo)';

        final Decimal newDebt = await transactDebt(
          customerId: customerId,
          amountChange: -payAmount, // ลดหนี้
          transactionType: 'DEBT_PAYMENT',
          note: note,
          orderId: orderId,
          receiptId: receiptId,
          paymentMethod: paymentMethod,
        );

        // 7.4 ถ้าจ่ายครบแล้ว ให้ปิดบิลโดยไม่ทับ paymentMethod เดิม
        if (isFullyPaid) {
          await _dbService.execute(
              "UPDATE `order` SET status = 'COMPLETED' WHERE id = :id",
              {'id': orderId});
          await _loyaltyAwardService.awardClosedOrderWithinTransaction(
            orderId: orderId,
            source: 'DEBT_SPECIFIC',
          );
        }

        await syncPendingBillingNotes(customerId);
        await _dbService.execute('COMMIT;');

        // ✅ แจ้งเตือน Line OA/Telegram ว่าชำระหนี้แล้ว
        await notifyDebtPayment(
          customerId: customerId,
          amountPaid: amount,
          newTotalDebt: newDebt,
          orderId: orderId,
        );

        // ✅ อัปเดตสถานะชำระเงินขึ้น Cloud Firestore Job (Fire & Forget - ไม่ block transaction)
        unawaited(DeliveryIntegrationService.onOrderPaymentChanged?.call(orderId));

        return true;
      } catch (e) {
        try {
          await _dbService.execute('ROLLBACK;');
        } catch (_) {}
        debugPrint('Error paying specific bill: $e');
        return false;
      }
    });
  }

  // 9. Process Batch Payment (Multiple Bills)
  Future<bool> processBatchPayment({
    required int customerId,
    required double payAmount,
    required List<int> orderIds, // Selected Orders to clear
  }) async {
    if (payAmount <= 0) return false;
    if (!_dbService.isConnected()) await _dbService.connect();
    return await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION;');

      try {
        double remainingToAssign = payAmount;
        final List<String> paidBillNotes = [];

        for (final orderId in orderIds) {
          if (remainingToAssign <= 0) break;

          // Get Order Details
          final orderRes = await _dbService.query(
            'SELECT grandTotal, received, status FROM `order` WHERE id = :id FOR UPDATE',
            {'id': orderId},
          );

          if (orderRes.isEmpty) continue;
          if (orderRes.first['status']?.toString().toUpperCase() == 'VOID') continue;

          final double grandTotal =
              double.tryParse(orderRes.first['grandTotal'].toString()) ?? 0.0;
          final double received =
              double.tryParse(orderRes.first['received'].toString()) ?? 0.0;
          final double outstanding = grandTotal - received;

          if (outstanding <= 0.01) continue; // Already paid

          // Amount to pay for this bill
          double payForThis = 0.0;
          if (remainingToAssign >= outstanding) {
            payForThis = outstanding;
          } else {
            payForThis = remainingToAssign;
          }

          // Update Order
          final double newReceived = received + payForThis;
          await _dbService.execute(
            'UPDATE `order` SET received = :recv WHERE id = :id',
            {'recv': newReceived, 'id': orderId},
          );

          // Check if fully paid
          if (newReceived + 0.01 >= grandTotal) {
            await _dbService.execute(
                "UPDATE `order` SET status = 'COMPLETED' WHERE id = :id",
                {'id': orderId});
            await _loyaltyAwardService.awardClosedOrderWithinTransaction(
              orderId: orderId,
              source: 'DEBT_BATCH',
            );
          }

          // ✅ สร้าง Transaction แยกลงแต่ละบิล (เพื่อให้สามารถกดยกเลิก/Revert การจ่ายเงินรายบิลได้)
          final String note = 'ชำระหนี้บิล #$orderId';
          final Decimal payDecimal = -Decimal.parse(payForThis.toString());

          await transactDebt(
              customerId: customerId,
              amountChange: payDecimal,
              transactionType: 'DEBT_PAYMENT',
              orderId: orderId, // ผูกกับบิลนี้
              note: note);

          paidBillNotes.add('#$orderId');
          remainingToAssign -= payForThis;
        }

        // ถ้าเงินเหลือแต่ไม่มีบิลให้ตัดแล้ว (จ่ายเกิน) ค่อยทำ Transaction เปล่า (เก็บเครดิต)
        if (remainingToAssign > 0.01) {
          final Decimal payDecimal = -Decimal.parse(remainingToAssign.toString());
          await transactDebt(
              customerId: customerId,
              amountChange: payDecimal,
              transactionType: 'DEBT_PAYMENT',
              note: 'ชำระหนี้ (ไม่ระบุบิล/ชำระเกิน)');
        }

        await syncPendingBillingNotes(customerId);
        await _dbService.execute('COMMIT;');

        // Notify ยอดรวม
        // คำนวณหนี้คงเหลือหลังสุด เพื่อส่งให้แจ้งเตือน
        final custRes = await _dbService.query(
          'SELECT currentDebt FROM customer WHERE id = :id',
          {'id': customerId},
        );
        Decimal currentDebt = Decimal.zero;
        if (custRes.isNotEmpty) {
          currentDebt = Decimal.parse(custRes.first['currentDebt'].toString());
        }

        // Notify
        await notifyDebtPayment(
          customerId: customerId,
          amountPaid: payAmount,
          newTotalDebt: currentDebt,
        );

        // ✅ อัปเดตสถานะชำระเงินขึ้น Cloud Firestore Job ทุกบิลที่ถูก batch (Fire & Forget)
        for (final oId in orderIds) {
          unawaited(DeliveryIntegrationService.onOrderPaymentChanged?.call(oId));
        }

        return true;
      } catch (e) {
        try {
          await _dbService.execute('ROLLBACK;');
        } catch (_) {}
        debugPrint('Error batch payment: $e');
        return false;
      }
    });
  }

  // 5. คำนวณยอดหนี้ใหม่ (Recalculate Debt from Ledger)
  // ใช้สำหรับกรณีข้อมูลไม่ตรง หรือต้องการความแม่นยำสูง
  Future<Decimal> recalculateDebt(int customerId) async {
    if (!_dbService.isConnected()) await _dbService.connect();

    // 1. Sum valid transactions
    // Updated Logic: Check both isDeleted AND Order Status (Double Safety)
    final res = await _dbService.query('''
      SELECT SUM(dt.amount) as total 
      FROM debtor_transaction dt
      LEFT JOIN `order` o ON dt.orderId = o.id
      WHERE dt.customerId = :id 
        AND (dt.isDeleted = 0 OR dt.isDeleted IS NULL)
        AND (o.status IS NULL OR o.status != 'VOID')
    ''', {'id': customerId});

    Decimal totalDebt = Decimal.zero;
    if (res.isNotEmpty && res.first['total'] != null) {
      totalDebt = Decimal.parse(res.first['total'].toString());
    }

    // 2. Update Customer Record
    await _dbService.execute(
      'UPDATE customer SET currentDebt = :debt WHERE id = :id',
      {'debt': totalDebt.toDouble(), 'id': customerId},
    );

    debugPrint('Recalculated debt for #$customerId: $totalDebt');
    return totalDebt;
  }

  /// รับชำระหนี้แบบมีหลักฐานใบรับเงิน (Receipt) และแยกช่องทางเงินสด/โอน/ผสม
  Future<DebtPaymentReceipt> settleDebtPayment({
    required int customerId,
    required double amountDue,
    required double cashReceived,
    required double transferAmount,
    required String paymentMethod,
    List<int>? orderIds,
    int? shiftId,
    int? receivedBy,
    String? note,
    String? idempotencyKey,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();

    final Decimal decAmountDue = Decimal.parse(amountDue.toString());
    final Decimal decCashReceived = Decimal.parse(cashReceived.toString());
    final Decimal decTransferAmount = Decimal.parse(transferAmount.toString());

    // คำนวณเงินทอน และเงินสดสุทธิ
    final Decimal neededCash = (decAmountDue - decTransferAmount).clamp(Decimal.zero, decAmountDue);
    final Decimal decChange = decCashReceived > neededCash ? decCashReceived - neededCash : Decimal.zero;
    final Decimal decNetCash = decCashReceived - decChange;
    final Decimal decTotalPaid = decNetCash + decTransferAmount;

    if ((decTotalPaid - decAmountDue).abs() > Decimal.parse('0.01')) {
      throw StateError('ยอดเงินสุทธิ ($decTotalPaid) ไม่ตรงกับยอดชำระหนี้ ($decAmountDue)');
    }

    if (decTotalPaid <= Decimal.zero) {
      throw StateError('ยอดชำระหนี้ต้องมากกว่า 0');
    }

    return await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION;');

      try {
        // 1. Idempotency Check
        if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
          final existing = await _dbService.query(
            'SELECT * FROM debt_payment_receipt WHERE idempotencyKey = :key LIMIT 1',
            {'key': idempotencyKey},
          );
          if (existing.isNotEmpty) {
            await _dbService.execute('COMMIT;');
            return DebtPaymentReceipt.fromJson(existing.first);
          }
        }

        // 2. Lock & Check customer debt
        final custRes = await _dbService.query(
          'SELECT currentDebt FROM customer WHERE id = :id FOR UPDATE',
          {'id': customerId},
        );
        if (custRes.isEmpty) {
          throw StateError('ไม่พบข้อมูลลูกค้า #$customerId');
        }

        final Decimal currentDebt =
            Decimal.parse(custRes.first['currentDebt']?.toString() ?? '0');
        if (currentDebt < decTotalPaid - Decimal.parse('0.01')) {
          throw StateError(
              'ยอดชำระหนี้ ($decTotalPaid) เกินยอดหนี้คงค้างสุทธิ ($currentDebt)');
        }

        // 3. Generate Receipt Number (Atomic MAX+1 lock)
        final receiptNo = await generateNextReceiptNoLocked();

        // 4. Insert Receipt
        const insertReceiptSql = '''
          INSERT INTO debt_payment_receipt (
            receiptNo, customerId, amountDue, cashAmount, transferAmount, 
            changeAmount, netCash, totalPaid, paymentMethod, shiftId, 
            receivedBy, status, idempotencyKey, note, createdAt
          ) VALUES (
            :no, :cid, :due, :cash, :xfer,
            :chg, :netCash, :paid, :pm, :shiftId,
            :uid, 'COMPLETED', :idem, :note, NOW()
          )
        ''';

        final resReceipt = await _dbService.execute(insertReceiptSql, {
          'no': receiptNo,
          'cid': customerId,
          'due': decAmountDue.toDouble(),
          'cash': decCashReceived.toDouble(),
          'xfer': decTransferAmount.toDouble(),
          'chg': decChange.toDouble(),
          'netCash': decNetCash.toDouble(),
          'paid': decTotalPaid.toDouble(),
          'pm': paymentMethod,
          'shiftId': shiftId,
          'uid': receivedBy ?? 1,
          'idem': idempotencyKey,
          'note': note,
        });

        final int receiptId = resReceipt.lastInsertID.toInt();

        // 5. Process bill deductions or general debt reduction
        List<int> targetOrderIds = orderIds ?? [];
        if (targetOrderIds.isEmpty) {
          final pendingBills = await getPendingBills(customerId);
          targetOrderIds = pendingBills.map((b) => b.orderId).toList();
        }

        final Decimal epsilon = Decimal.parse('0.01');
        Decimal remainingToAssign = decTotalPaid;

        for (final oId in targetOrderIds) {
          if (remainingToAssign <= epsilon) break;

          final oRes = await _dbService.query(
            'SELECT grandTotal, received, status FROM `order` WHERE id = :id FOR UPDATE',
            {'id': oId},
          );
          if (oRes.isEmpty) continue;
          if (oRes.first['status']?.toString() == 'VOID') continue;

          final Decimal grandTotal =
              Decimal.parse(oRes.first['grandTotal']?.toString() ?? '0');
          final Decimal received =
              Decimal.parse(oRes.first['received']?.toString() ?? '0');
          final Decimal outstanding = grandTotal - received;

          if (outstanding <= epsilon) continue;

          final Decimal payForThis =
              remainingToAssign >= outstanding ? outstanding : remainingToAssign;
          final Decimal newReceived = received + payForThis;

          await _dbService.execute(
            'UPDATE `order` SET received = :recv WHERE id = :id',
            {'recv': newReceived.toDouble(), 'id': oId},
          );

          final bool isBillClosed = newReceived + epsilon >= grandTotal;
          if (isBillClosed) {
            await _dbService.execute(
              "UPDATE `order` SET status = 'COMPLETED' WHERE id = :id",
              {'id': oId},
            );
            await _loyaltyAwardService.awardClosedOrderWithinTransaction(
              orderId: oId,
              source: 'DEBT_RECEIPT',
            );
          }

          final String billNote = isBillClosed
              ? 'ชำระหนี้บิล #$oId (ใบรับเงิน #$receiptNo)'
              : 'ชำระบางส่วนบิล #$oId (เหลือ ${(grandTotal - newReceived).toStringAsFixed(2)}) (ใบรับเงิน #$receiptNo)';

          await transactDebt(
            customerId: customerId,
            amountChange: -payForThis,
            transactionType: 'DEBT_PAYMENT',
            note: billNote,
            orderId: oId,
            receiptId: receiptId,
            paymentMethod: paymentMethod,
          );

          remainingToAssign -= payForThis;
        }

        // ถ้ายังมียอดเหลือจากการตัดบิล (หรือไม่มีบิลค้างให้อัปเดต)
        if (remainingToAssign > epsilon) {
          final String generalNote = (note != null && note.trim().isNotEmpty)
              ? '${note.trim()} (ใบรับเงิน #$receiptNo)'
              : 'ชำระหนี้ (ใบรับเงิน #$receiptNo)';
          await transactDebt(
            customerId: customerId,
            amountChange: -remainingToAssign,
            transactionType: 'DEBT_PAYMENT',
            note: generalNote,
            receiptId: receiptId,
            paymentMethod: paymentMethod,
          );
        }

        await syncPendingBillingNotes(customerId);
        await _dbService.execute('COMMIT;');

        // Fetch created receipt
        final createdRows = await _dbService.query(
          'SELECT * FROM debt_payment_receipt WHERE id = :id LIMIT 1',
          {'id': receiptId},
        );
        final createdReceipt = DebtPaymentReceipt.fromJson(createdRows.first);

        // Notify Telegram & Line OA
        final newDebt = currentDebt - decTotalPaid;
        await notifyDebtPayment(
          customerId: customerId,
          amountPaid: decTotalPaid.toDouble(),
          newTotalDebt: newDebt,
        );

        // ✅ อัปเดตสถานะชำระเงินขึ้น Cloud Firestore Job ทุกบิลที่ถูกลดหนี้ (Fire & Forget)
        for (final oId in targetOrderIds) {
          unawaited(DeliveryIntegrationService.onOrderPaymentChanged?.call(oId));
        }

        return createdReceipt;
      } catch (e) {
        try {
          await _dbService.execute('ROLLBACK;');
        } catch (_) {}
        debugPrint('Error settling debt payment: $e');
        rethrow;
      }
    });
  }

  /// ขอยกเลิกใบรับชำระหนี้ พร้อมย้อนยอดหนี้และยอดเงิน
  Future<bool> voidDebtPaymentReceipt({
    required int receiptId,
    required String reason,
    required int voidedBy,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    return await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION;');

      try {
        final receiptRows = await _dbService.query(
          'SELECT * FROM debt_payment_receipt WHERE id = :id FOR UPDATE',
          {'id': receiptId},
        );
        if (receiptRows.isEmpty) throw StateError('ไม่พบใบรับชำระหนี้ #$receiptId');

        final receipt = receiptRows.first;
        if (receipt['status'] == 'VOID') {
          throw StateError('ใบรับชำระหนี้นี้ถูกยกเลิกไปแล้ว');
        }

        final int customerId = int.parse(receipt['customerId'].toString());
        final Decimal totalPaid = Decimal.parse(receipt['totalPaid'].toString());

        // 1. ดึงรายการ debtor_transaction ที่ผูกกับใบรับนี้
        final dtRows = await _dbService.query(
          'SELECT * FROM debtor_transaction WHERE receiptId = :rid AND (isDeleted = 0 OR isDeleted IS NULL) FOR UPDATE',
          {'rid': receiptId},
        );

        // 2. ย้อนผลใน order.received และแต้มสะสมสำหรับแต่ละบิล
        for (final dt in dtRows) {
          final orderId = dt['orderId'] != null ? int.tryParse(dt['orderId'].toString()) : null;
          final amountReduced = (double.tryParse(dt['amount'].toString()) ?? 0.0).abs();

          if (orderId != null && amountReduced > 0.01) {
            final oRes = await _dbService.query(
              'SELECT grandTotal, received FROM `order` WHERE id = :id FOR UPDATE',
              {'id': orderId},
            );
            if (oRes.isNotEmpty) {
              final double currentReceived = double.tryParse(oRes.first['received'].toString()) ?? 0.0;
              final double newReceived = (currentReceived - amountReduced).clamp(0.0, double.infinity);
              await _dbService.execute(
                "UPDATE `order` SET received = :recv, status = 'UNPAID' WHERE id = :id",
                {'recv': newReceived, 'id': orderId},
              );
              await _loyaltyAwardService.reverseAwardWithinTransaction(
                orderId: orderId,
                reason: 'Void debt receipt #${receipt['receiptNo']}: $reason',
                source: 'VOID_DEBT_RECEIPT',
              );
            }
          }
        }

        // 3. Mark debtor_transaction as deleted
        await _dbService.execute(
          '''UPDATE debtor_transaction 
             SET isDeleted = 1, deletedAt = NOW(), deleteReason = :reason 
             WHERE receiptId = :rid AND (isDeleted = 0 OR isDeleted IS NULL)''',
          {'rid': receiptId, 'reason': 'Void Receipt #${receipt['receiptNo']} by #$voidedBy: $reason'},
        );

        // 4. Update customer debt back
        await _dbService.execute(
          'UPDATE customer SET currentDebt = currentDebt + :paid WHERE id = :cid',
          {'paid': totalPaid.toDouble(), 'cid': customerId},
        );

        // 5. Update debt_payment_receipt status
        await _dbService.execute(
          '''UPDATE debt_payment_receipt 
             SET status = 'VOID', note = CONCAT(COALESCE(note, ''), ' [ยกเลิกโดย #', :uid, ': ', :reason, ']')
             WHERE id = :rid''',
          {'rid': receiptId, 'uid': voidedBy, 'reason': reason},
        );

        await syncBillingNotesOnReversal(customerId);
        await _dbService.execute('COMMIT;');
        return true;
      } catch (e) {
        try {
          await _dbService.execute('ROLLBACK;');
        } catch (_) {}
        debugPrint('Error voiding debt payment receipt: $e');
        rethrow;
      }
    });
  }

  /// ซิงค์ใบวางบิลที่ยังค้างอยู่ (PENDING) ให้ปิดเป็น PAID อัตโนมัติเมื่อบิลข้างในถูกชำระ/หักกลบครบแล้ว
  Future<void> syncPendingBillingNotes(int customerId) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final rows = await _dbService.query('''
        SELECT 
          b.id,
          b.totalAmount,
          MAX(COALESCE(c.currentDebt, 0)) as customerCurrentDebt,
          COUNT(bni.id) as itemCount,
          COALESCE(SUM(
            CASE 
              WHEN o.id IS NULL THEN bni.amount
              WHEN o.status = 'VOID' THEN 0
              WHEN bni.amount < 0 THEN bni.amount
              ELSE LEAST(bni.amount, GREATEST(o.grandTotal - o.received, 0))
            END
          ), 0) as rawRemainingAmount
        FROM billing_notes b
        LEFT JOIN customer c ON b.customerId = c.id
        LEFT JOIN billing_note_items bni ON b.id = bni.billingNoteId
        LEFT JOIN `order` o ON bni.orderId = o.id
        WHERE b.customerId = :cid
          AND b.status NOT IN ('PAID', 'CANCELLED')
        GROUP BY b.id
      ''', {'cid': customerId});

      for (final r in rows) {
        final int? bid = int.tryParse(r['id']?.toString() ?? '');
        if (bid == null) continue;
        final double totalAmount =
            double.tryParse(r['totalAmount']?.toString() ?? '') ?? 0.0;
        if (totalAmount <= 0) continue;
        final int itemCount =
            int.tryParse(r['itemCount']?.toString() ?? '') ?? 0;
        if (itemCount <= 0) continue;

        final double rawRemaining =
            double.tryParse(r['rawRemainingAmount']?.toString() ?? '') ??
                totalAmount;
        final double customerDebt = r.containsKey('customerCurrentDebt') &&
                r['customerCurrentDebt'] != null
            ? (double.tryParse(r['customerCurrentDebt'].toString()) ?? 0.0)
                .clamp(0.0, double.infinity)
                .toDouble()
            : rawRemaining;

        final double effectiveRemaining =
            (rawRemaining < customerDebt ? rawRemaining : customerDebt)
                .clamp(0.0, totalAmount)
                .toDouble();

        if (effectiveRemaining <= 0.01) {
          await _dbService.execute(
            "UPDATE billing_notes SET status = 'PAID', paymentDate = COALESCE(paymentDate, NOW()) WHERE id = :id",
            {'id': bid},
          );
        }
      }
    } catch (e) {
      debugPrint('Error syncing pending billing notes: $e');
    }
  }

  /// เมื่อยกเลิกใบรับเงินหรือลบรายการชำระ ให้ตรวจใบวางบิลที่เคย PAID ว่ามียอดค้างกลับมาหรือไม่
  Future<void> syncBillingNotesOnReversal(int customerId) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final rows = await _dbService.query('''
        SELECT 
          b.id,
          b.totalAmount,
          MAX(COALESCE(c.currentDebt, 0)) as customerCurrentDebt,
          COUNT(bni.id) as itemCount,
          COALESCE(SUM(
            CASE 
              WHEN o.id IS NULL THEN bni.amount
              WHEN o.status = 'VOID' THEN 0
              WHEN bni.amount < 0 THEN bni.amount
              ELSE LEAST(bni.amount, GREATEST(o.grandTotal - o.received, 0))
            END
          ), 0) as rawRemainingAmount
        FROM billing_notes b
        LEFT JOIN customer c ON b.customerId = c.id
        LEFT JOIN billing_note_items bni ON b.id = bni.billingNoteId
        LEFT JOIN `order` o ON bni.orderId = o.id
        WHERE b.customerId = :cid
          AND b.status = 'PAID'
        GROUP BY b.id
      ''', {'cid': customerId});

      for (final r in rows) {
        final int? bid = int.tryParse(r['id']?.toString() ?? '');
        if (bid == null) continue;
        final double totalAmount =
            double.tryParse(r['totalAmount']?.toString() ?? '') ?? 0.0;
        final int itemCount =
            int.tryParse(r['itemCount']?.toString() ?? '') ?? 0;
        if (itemCount <= 0) continue;

        final double rawRemaining =
            double.tryParse(r['rawRemainingAmount']?.toString() ?? '') ?? 0.0;
        final double customerDebt = r.containsKey('customerCurrentDebt') &&
                r['customerCurrentDebt'] != null
            ? (double.tryParse(r['customerCurrentDebt'].toString()) ?? 0.0)
                .clamp(0.0, double.infinity)
                .toDouble()
            : rawRemaining;

        final double effectiveRemaining =
            (rawRemaining < customerDebt ? rawRemaining : customerDebt)
                .clamp(0.0, totalAmount < 0 ? 0.0 : totalAmount)
                .toDouble();

        if (effectiveRemaining > 0.01) {
          await _dbService.execute(
            "UPDATE billing_notes SET status = 'PENDING', paymentDate = NULL WHERE id = :id",
            {'id': bid},
          );
        }
      }
    } catch (e) {
      debugPrint('Error syncing billing notes on reversal: $e');
    }
  }
}

