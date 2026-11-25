import 'package:flutter/foundation.dart';
import 'package:decimal/decimal.dart';
import '../services/mysql_service.dart';
import '../models/billing_note.dart';
import '../models/billing_note_item.dart';
import '../models/debt_payment_receipt.dart';
import '../repositories/debtor_repository.dart';
import '../services/sales/loyalty_award_service.dart';

class BillingRepository {
  final MySQLService _dbService;
  late final LoyaltyAwardService _loyaltyAwardService =
      LoyaltyAwardService(db: _dbService);

  BillingRepository({MySQLService? dbService})
      : _dbService = dbService ?? MySQLService();

  Future<void> initTable() async {
    const sqlMain = '''
      CREATE TABLE IF NOT EXISTS billing_notes (
        id INT AUTO_INCREMENT PRIMARY KEY,
        customerId INT NOT NULL,
        documentNo VARCHAR(50) NOT NULL UNIQUE,
        issueDate DATETIME NOT NULL,
        dueDate DATETIME NOT NULL,
        totalAmount DECIMAL(15, 2) NOT NULL,
        note TEXT,
        status VARCHAR(20) DEFAULT 'PENDING',
        createdAt DATETIME DEFAULT CURRENT_TIMESTAMP
      );
    ''';
    await _dbService.execute(sqlMain);

    const sqlItems = '''
      CREATE TABLE IF NOT EXISTS billing_note_items (
        id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        billingNoteId INT NOT NULL,
        orderId INT,
        amount DECIMAL(15, 2) NOT NULL,
        CONSTRAINT fk_item_billing FOREIGN KEY (billingNoteId) REFERENCES billing_notes (id) ON DELETE CASCADE
      );
    ''';
    await _dbService.execute(sqlItems);

    try {
      final hasPaymentDate = await _dbService
          .query("SHOW COLUMNS FROM billing_notes LIKE 'paymentDate'");
      if (hasPaymentDate.isEmpty) {
        await _dbService.execute(
            "ALTER TABLE billing_notes ADD COLUMN paymentDate DATETIME DEFAULT NULL");
      }
    } catch (e) {
      debugPrint('Error ensure paymentDate: $e');
    }
  }

  Future<bool> createBillingNote(
      BillingNote note, List<BillingNoteItem> items) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    await _dbService.execute('START TRANSACTION;');

    try {
      const sqlNote = '''
        INSERT INTO billing_notes 
        (customerId, documentNo, issueDate, dueDate, totalAmount, note, status, createdAt)
        VALUES (:cid, :docNo, :issue, :due, :amt, :note, :status, NOW());
      ''';

      final res = await _dbService.execute(sqlNote, {
        'cid': note.customerId,
        'docNo': note.documentNo,
        'issue': note.issueDate.toIso8601String(),
        'due': note.dueDate.toIso8601String(),
        'amt': note.totalAmount,
        'note': note.note,
        'status': note.status,
      });

      final billingId = res.lastInsertID.toInt();

      if (items.isNotEmpty && billingId > 0) {
        const sqlItem = '''
          INSERT INTO billing_note_items (billingNoteId, orderId, amount)
          VALUES (:bid, :oid, :amt);
        ''';

        for (final item in items) {
          await _dbService.execute(sqlItem, {
            'bid': billingId,
            'oid': item.orderId,
            'amt': item.amount,
          });
        }
      }

      await _dbService.execute('COMMIT;');
      return true;
    } catch (e) {
      await _dbService.execute('ROLLBACK;');
      debugPrint('Error creating billing note: $e');
      return false;
    }
  }

  Future<List<BillingNote>> getBillingNotes({int? customerId}) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      String sql = '''
        SELECT 
          b.*, 
          c.firstName, 
          c.lastName, 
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
      ''';

      if (customerId != null) {
        sql += ' WHERE b.customerId = :cid';
      }

      sql += ' GROUP BY b.id ORDER BY b.issueDate DESC;';

      final results = await _dbService.query(
          sql, customerId != null ? {'cid': customerId} : null);

      final List<BillingNote> notes = [];
      for (final r in results) {
        final baseNote = BillingNote.fromJson(r);
        final fName = r['firstName']?.toString() ?? '';
        final lName = r['lastName']?.toString() ?? '';
        final customerName = '$fName $lName'.trim();
        final itemCount = int.tryParse(r['itemCount']?.toString() ?? '') ?? 0;
        final paymentDate =
            DateTime.tryParse(r['paymentDate']?.toString() ?? '');
        final safeTotal = baseNote.totalAmount < 0 ? 0.0 : baseNote.totalAmount;

        if (baseNote.status == 'PAID') {
          notes.add(BillingNote(
            id: baseNote.id,
            customerId: baseNote.customerId,
            customerName: customerName,
            documentNo: baseNote.documentNo,
            issueDate: baseNote.issueDate,
            dueDate: baseNote.dueDate,
            totalAmount: baseNote.totalAmount,
            paidAmount: baseNote.totalAmount,
            remainingAmount: 0.0,
            note: baseNote.note,
            status: 'PAID',
            createdAt: baseNote.createdAt,
            itemCount: itemCount,
            paymentDate: paymentDate,
          ));
          continue;
        }

        if (baseNote.status == 'CANCELLED') {
          notes.add(BillingNote(
            id: baseNote.id,
            customerId: baseNote.customerId,
            customerName: customerName,
            documentNo: baseNote.documentNo,
            issueDate: baseNote.issueDate,
            dueDate: baseNote.dueDate,
            totalAmount: baseNote.totalAmount,
            paidAmount: 0.0,
            remainingAmount: safeTotal,
            note: baseNote.note,
            status: baseNote.status,
            createdAt: baseNote.createdAt,
            itemCount: itemCount,
            paymentDate: paymentDate,
          ));
          continue;
        }

        final double rawRemaining = itemCount > 0
            ? (double.tryParse(r['rawRemainingAmount']?.toString() ?? '') ??
                safeTotal)
            : safeTotal;
        final double customerCurrentDebt = r.containsKey('customerCurrentDebt') &&
                r['customerCurrentDebt'] != null
            ? (double.tryParse(r['customerCurrentDebt'].toString()) ?? 0.0)
                .clamp(0.0, double.infinity)
                .toDouble()
            : rawRemaining;

        final double effectiveRemaining = (rawRemaining < customerCurrentDebt
                ? rawRemaining
                : customerCurrentDebt)
            .clamp(0.0, safeTotal)
            .toDouble();
        final double paidAmount = (baseNote.totalAmount - effectiveRemaining)
            .clamp(0.0, safeTotal)
            .toDouble();

        String finalStatus = baseNote.status;
        DateTime? finalPaymentDate = paymentDate;
        double finalRemaining = effectiveRemaining;
        double finalPaid = paidAmount;

        if (baseNote.totalAmount > 0 && effectiveRemaining <= 0.01) {
          finalStatus = 'PAID';
          finalPaymentDate ??= DateTime.now();
          finalRemaining = 0.0;
          finalPaid = baseNote.totalAmount;

          if (baseNote.id != null) {
            await _dbService.execute(
              "UPDATE billing_notes SET status = 'PAID', paymentDate = COALESCE(paymentDate, NOW()) WHERE id = :id",
              {'id': baseNote.id},
            );
          }
        }

        notes.add(BillingNote(
          id: baseNote.id,
          customerId: baseNote.customerId,
          customerName: customerName,
          documentNo: baseNote.documentNo,
          issueDate: baseNote.issueDate,
          dueDate: baseNote.dueDate,
          totalAmount: baseNote.totalAmount,
          paidAmount: finalPaid,
          remainingAmount: finalRemaining,
          note: baseNote.note,
          status: finalStatus,
          createdAt: baseNote.createdAt,
          itemCount: itemCount,
          paymentDate: finalPaymentDate,
        ));
      }

      return notes;
    } catch (e) {
      debugPrint('Error fetching billing notes: $e');
      return [];
    }
  }

  Future<bool> updateStatus(
      int id, String newStatus, double totalAmount, int customerId) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    // ✅ Start Transaction
    await _dbService.execute('START TRANSACTION;');

    try {
      final currentRows = await _dbService.query(
        'SELECT status, customerId FROM billing_notes WHERE id = :id LIMIT 1 FOR UPDATE',
        {'id': id},
      );
      if (currentRows.isEmpty) {
        throw StateError('ไม่พบใบวางบิลที่ต้องการเปลี่ยนสถานะ');
      }
      final currentStatus = currentRows.first['status']?.toString() ?? '';
      final effectiveCustomerId =
          int.tryParse(currentRows.first['customerId']?.toString() ?? '') ??
              customerId;
      if (currentStatus == newStatus) {
        await _dbService.execute('COMMIT;');
        return true;
      }
      if (currentStatus == 'PAID' && newStatus != 'PAID') {
        throw StateError(
          'ไม่สามารถเปลี่ยนใบวางบิลที่ชำระแล้วกลับเป็นสถานะอื่นได้ '
          'เนื่องจากยังไม่มีขั้นตอนย้อนยอดรับชำระและแต้มอย่างปลอดภัย',
        );
      }

      // 1. Update Status & Payment Date
      String sql = 'UPDATE billing_notes SET status = :st WHERE id = :id';
      if (newStatus == 'PAID') {
        sql =
            'UPDATE billing_notes SET status = :st, paymentDate = NOW() WHERE id = :id';
      } else if (newStatus == 'PENDING') {
        sql =
            'UPDATE billing_notes SET status = :st, paymentDate = NULL WHERE id = :id';
      }
      await _dbService.execute(sql, {'st': newStatus, 'id': id});

      Decimal? actualPaidDecimal;
      Decimal? newTotalDebtForNotify;

      // 2. ✅ If PAID -> Trigger Debt Payment for actual remaining only (IN SAME TRANSACTION)
      if (newStatus == 'PAID') {
        final custRows = await _dbService.query(
          'SELECT currentDebt FROM customer WHERE id = :cid FOR UPDATE',
          {'cid': effectiveCustomerId},
        );
        final Decimal currentCustomerDebt = custRows.isNotEmpty
            ? Decimal.parse(custRows.first['currentDebt']?.toString() ?? '0')
            : Decimal.zero;

        final items = await _dbService.query(
            'SELECT orderId, amount FROM billing_note_items WHERE billingNoteId = :bid',
            {'bid': id});

        final Decimal epsilon = Decimal.parse('0.01');
        final List<Map<String, dynamic>> orderTargets = [];
        Decimal sumItemRemaining = Decimal.zero;

        for (final item in items) {
          final int? oid = int.tryParse(item['orderId']?.toString() ?? '');
          final Decimal itemAmt =
              Decimal.parse(item['amount']?.toString() ?? '0');

          if (oid != null && oid > 0 && itemAmt > Decimal.zero) {
            final oRes = await _dbService.query(
                'SELECT grandTotal, received, status FROM `order` WHERE id = :oid FOR UPDATE',
                {'oid': oid});

            if (oRes.isNotEmpty) {
              final oRow = oRes.first;
              if (oRow['status']?.toString() == 'VOID') continue;
              final Decimal grandTotal =
                  Decimal.parse(oRow['grandTotal']?.toString() ?? '0');
              final Decimal currentReceived =
                  Decimal.parse(oRow['received']?.toString() ?? '0');
              final Decimal orderRem = grandTotal > currentReceived
                  ? grandTotal - currentReceived
                  : Decimal.zero;
              final Decimal itemRemaining =
                  orderRem < itemAmt ? orderRem : itemAmt;

              if (itemRemaining > epsilon) {
                sumItemRemaining += itemRemaining;
                orderTargets.add({
                  'orderId': oid,
                  'grandTotal': grandTotal,
                  'currentReceived': currentReceived,
                  'itemRemaining': itemRemaining,
                });
              }
            }
          }
        }

        final Decimal rawPayTarget = items.isEmpty
            ? Decimal.parse(totalAmount.toString())
            : sumItemRemaining;
        final Decimal clampedCustomerDebt =
            currentCustomerDebt > Decimal.zero
                ? currentCustomerDebt
                : Decimal.zero;
        final Decimal actualToPay = rawPayTarget < clampedCustomerDebt
            ? rawPayTarget
            : clampedCustomerDebt;

        if (actualToPay > epsilon) {
          final now = DateTime.now();
          final datePrefix =
              '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
          final countRes = await _dbService.query(
            "SELECT COUNT(*) as c FROM debt_payment_receipt WHERE receiptNo LIKE 'RCP-$datePrefix-%'",
          );
          final seq = (int.tryParse(countRes.first['c'].toString()) ?? 0) + 1;
          final receiptNo = 'RCP-$datePrefix-${seq.toString().padLeft(4, '0')}';

          const insertReceiptSql = '''
            INSERT INTO debt_payment_receipt (
              receiptNo, customerId, amountDue, cashAmount, transferAmount, 
              changeAmount, netCash, totalPaid, paymentMethod, 
              receivedBy, status, note, createdAt
            ) VALUES (
              :no, :cid, :due, 0.00, :xfer,
              0.00, 0.00, :paid, 'TRANSFER',
              1, 'COMPLETED', :note, NOW()
            )
          ''';

          final resReceipt = await _dbService.execute(insertReceiptSql, {
            'no': receiptNo,
            'cid': effectiveCustomerId,
            'due': actualToPay.toDouble(),
            'xfer': actualToPay.toDouble(),
            'paid': actualToPay.toDouble(),
            'note': 'ชำระตามใบวางบิล #$id',
          });
          final int receiptId = resReceipt.lastInsertID.toInt();

          final debtorRepo = DebtorRepository(dbService: _dbService);
          Decimal remainingToAssign = actualToPay;
          Decimal latestDebt = currentCustomerDebt;

          for (final target in orderTargets) {
            if (remainingToAssign <= epsilon) break;
            final int oid = target['orderId'] as int;
            final Decimal grandTotal = target['grandTotal'] as Decimal;
            final Decimal currentReceived =
                target['currentReceived'] as Decimal;
            final Decimal itemRemaining = target['itemRemaining'] as Decimal;

            final Decimal payForThis = remainingToAssign >= itemRemaining
                ? itemRemaining
                : remainingToAssign;
            final Decimal newReceived = currentReceived + payForThis;

            await _dbService.execute(
                'UPDATE `order` SET received = :recv WHERE id = :oid',
                {'recv': newReceived.toDouble(), 'oid': oid});

            if ((grandTotal - newReceived).abs() <= epsilon) {
              await _dbService.execute(
                  "UPDATE `order` SET status = 'COMPLETED', paymentMethod = 'credit' WHERE id = :oid",
                  {'oid': oid});
              await _loyaltyAwardService.awardClosedOrderWithinTransaction(
                orderId: oid,
                source: 'BILLING_NOTE',
              );
            }

            latestDebt = await debtorRepo.transactDebt(
              customerId: effectiveCustomerId,
              amountChange: -payForThis,
              transactionType: 'DEBT_PAYMENT',
              note: 'ชำระตามใบวางบิล #$id บิล #$oid (ใบรับเงิน #$receiptNo)',
              orderId: oid,
              receiptId: receiptId,
              paymentMethod: 'TRANSFER',
            );

            remainingToAssign -= payForThis;
          }

          if (remainingToAssign > epsilon) {
            latestDebt = await debtorRepo.transactDebt(
              customerId: effectiveCustomerId,
              amountChange: -remainingToAssign,
              transactionType: 'DEBT_PAYMENT',
              note: 'ชำระตามใบวางบิล #$id (ใบรับเงิน #$receiptNo)',
              receiptId: receiptId,
              paymentMethod: 'TRANSFER',
            );
          }

          actualPaidDecimal = actualToPay;
          newTotalDebtForNotify = latestDebt;
        }
      }

      // ✅ Commit Everything Together
      await _dbService.execute('COMMIT;');

      // ✅ Trigger Line OA Notification after commit
      if (actualPaidDecimal != null && newTotalDebtForNotify != null) {
        await DebtorRepository(dbService: _dbService).notifyDebtPayment(
          customerId: effectiveCustomerId,
          amountPaid: actualPaidDecimal.toDouble(),
          newTotalDebt: newTotalDebtForNotify,
        );
      }

      return true;
    } on StateError {
      await _dbService.execute('ROLLBACK;');
      rethrow;
    } catch (e) {
      await _dbService.execute('ROLLBACK;');
      debugPrint('Error updating billing note status: $e');
      return false;
    }
  }

  /// ชำระหนี้ตามใบวางบิล (รองรับชำระบางส่วนและชำระเต็มยอดที่เหลือ)
  Future<DebtPaymentReceipt> payBillingNote({
    required int billingNoteId,
    required int customerId,
    required double amountDue,
    required double cashReceived,
    required double transferAmount,
    required String paymentMethod,
    int? shiftId,
    int? receivedBy,
    String? note,
    String? idempotencyKey,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();

    final items = await getBillingNoteItems(billingNoteId);
    final List<int> orderIds = items
        .map((item) => int.tryParse(item['orderId']?.toString() ?? ''))
        .whereType<int>()
        .where((id) => id > 0)
        .toList();

    final debtorRepo = DebtorRepository(dbService: _dbService);
    final receipt = await debtorRepo.settleDebtPayment(
      customerId: customerId,
      amountDue: amountDue,
      cashReceived: cashReceived,
      transferAmount: transferAmount,
      paymentMethod: paymentMethod,
      orderIds: orderIds.isNotEmpty ? orderIds : null,
      shiftId: shiftId,
      receivedBy: receivedBy,
      note: note ?? 'ชำระตามใบวางบิล #$billingNoteId',
      idempotencyKey: idempotencyKey,
    );

    if (orderIds.isEmpty) {
      final notes = await getBillingNotes(customerId: customerId);
      final target = notes.where((n) => n.id == billingNoteId).toList();
      if (target.isNotEmpty &&
          target.first.status != 'PAID' &&
          amountDue + 0.01 >= target.first.effectiveRemaining) {
        await _dbService.execute(
          "UPDATE billing_notes SET status = 'PAID', paymentDate = NOW() WHERE id = :id",
          {'id': billingNoteId},
        );
      }
    } else {
      await debtorRepo.syncPendingBillingNotes(customerId);
    }

    return receipt;
  }

  Future<bool> deleteBillingNote(int id) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      // ON DELETE CASCADE is set for items, so just deleting header is enough.
      // But let's check if we need to do anything else.
      // If status is PAID, we might want to restrict, but UI should handle that.
      // For safety, let's allow it in repo and handle permission in UI.

      await _dbService
          .execute('DELETE FROM billing_notes WHERE id = :id', {'id': id});
      return true;
    } catch (e) {
      debugPrint('Error deleting billing note: $e');
      return false;
    }
  }

  Future<bool> updateBillingNote(
      BillingNote note, List<BillingNoteItem> items) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    await _dbService.execute('START TRANSACTION;');

    try {
      // 1. Update Header
      const sqlNote = '''
        UPDATE billing_notes 
        SET documentNo = :docNo, 
            issueDate = :issue, 
            dueDate = :due, 
            totalAmount = :amt, 
            note = :note,
            customerId = :cid -- Just in case customer changed? (Unlikely but valid)
        WHERE id = :id
      ''';

      await _dbService.execute(sqlNote, {
        'id': note.id,
        'cid': note.customerId,
        'docNo': note.documentNo,
        'issue': note.issueDate.toIso8601String(),
        'due': note.dueDate.toIso8601String(),
        'amt': note.totalAmount,
        'note': note.note,
      });

      // 2. Replace Items
      // Delete old items
      await _dbService.execute(
          'DELETE FROM billing_note_items WHERE billingNoteId = :bid',
          {'bid': note.id});

      // Insert new items
      if (items.isNotEmpty) {
        const sqlItem = '''
          INSERT INTO billing_note_items (billingNoteId, orderId, amount)
          VALUES (:bid, :oid, :amt);
        ''';

        for (final item in items) {
          await _dbService.execute(sqlItem, {
            'bid': note.id,
            'oid': item.orderId,
            'amt': item.amount,
          });
        }
      }

      await _dbService.execute('COMMIT;');
      return true;
    } catch (e) {
      await _dbService.execute('ROLLBACK;');
      debugPrint('Error updating billing note: $e');
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> getBillingNoteItems(int billingId) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      const sql = '''
        SELECT bni.*, o.createdAt as orderDate, o.grandTotal as orderTotal, o.received as orderReceived, o.status as orderStatus
        FROM billing_note_items bni
        LEFT JOIN `order` o ON bni.orderId = o.id
        WHERE bni.billingNoteId = :bid
      ''';
      final rows = await _dbService.query(sql, {'bid': billingId});
      return rows.map((row) {
        final mapped = Map<String, dynamic>.from(row);
        final double billedAmount =
            double.tryParse(row['amount']?.toString() ?? '') ?? 0.0;
        final String? orderStatus = row['orderStatus']?.toString();
        final double orderTotal =
            double.tryParse(row['orderTotal']?.toString() ?? '') ?? billedAmount;
        final double orderReceived =
            double.tryParse(row['orderReceived']?.toString() ?? '') ?? 0.0;

        double remainingAmount;
        if (orderStatus == 'VOID') {
          remainingAmount = 0.0;
        } else if (row['orderId'] == null) {
          remainingAmount = billedAmount;
        } else if (billedAmount < 0) {
          remainingAmount = billedAmount;
        } else {
          final double orderRemaining =
              (orderTotal - orderReceived).clamp(0.0, double.infinity).toDouble();
          remainingAmount =
              orderRemaining < billedAmount ? orderRemaining : billedAmount;
        }

        final double paidAmount = billedAmount >= 0
            ? (billedAmount - remainingAmount).clamp(0.0, billedAmount).toDouble()
            : 0.0;

        mapped['billedAmount'] = billedAmount;
        mapped['remainingAmount'] = remainingAmount;
        mapped['paidAmount'] = paidAmount;
        return mapped;
      }).toList();
    } catch (e) {
      debugPrint('Error fetching billing items: $e');
      return [];
    }
  }
}
