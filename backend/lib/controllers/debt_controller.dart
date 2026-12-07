import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../db_config.dart';
import '../services/loyalty_award_service.dart';
import 'dart:io';
import 'package:decimal/decimal.dart';

class DebtController {
  final LoyaltyAwardService _loyaltyAwardService = LoyaltyAwardService();

  Router get router {
    final router = Router();
    router.post('/cod-payment', _handleCodPayment);
    return router;
  }

  Future<Response> _handleCodPayment(Request request) async {
    try {
      final payload = await request.readAsString();
      final body = jsonDecode(payload);

      final String jobId = body['jobId']?.toString() ?? '';
      final String customerIdStr = body['customerId']?.toString() ?? '';
      final String driverId = body['driverId']?.toString() ?? '';
      final double amount = double.tryParse(body['amount'].toString()) ?? 0.0;
      final int orderId = int.tryParse(body['orderId']?.toString() ?? '0') ?? 0;

      int customerId = int.tryParse(customerIdStr) ?? 0;

      final conn = await DbConfig().connection;

      // ถ้าแปลงเป็นตัวเลขไม่ได้ (เช่นได้เป็น Firebase UID "5VVbmm1u...")
      // ให้ไปดึง customerId ที่ถูกต้องจากตาราง order แทน
      if (customerId <= 0 && orderId > 0) {
        final orderRes = await conn.execute(
          'SELECT customerId FROM `order` WHERE id = :id',
          {'id': orderId},
        );
        if (orderRes.rows.isNotEmpty) {
          customerId =
              int.tryParse(
                orderRes.rows.first.assoc()['customerId']?.toString() ?? '0',
              ) ??
              0;
        }
      }

      if (customerId <= 0) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Invalid customerId'}),
        );
      }
      if (amount <= 0.0) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Amount must be greater than 0'}),
        );
      }

      final Decimal payAmount = Decimal.parse(amount.toString());

      try {
        // START TRANSACTION
        await conn.execute('START TRANSACTION;');

        String note =
            'รับชำระ COD โดยคนขับ${driverId.isNotEmpty ? " ($driverId)" : ""} (Job: $jobId)';

        try {
          // A mobile retry may arrive after the previous request committed but
          // before its response reached the device. Treat the job id as the
          // idempotency key so COD is never deducted twice.
          if (jobId.isNotEmpty) {
            final duplicate = await conn.execute(
              '''
              SELECT id FROM debtor_transaction
              WHERE transactionType = 'DEBT_PAYMENT'
                AND note LIKE :jobMarker
              LIMIT 1
            ''',
              {'jobMarker': '%(Job: $jobId)%'},
            );
            if (duplicate.rows.isNotEmpty) {
              await conn.execute('COMMIT;');
              return Response.ok(
                jsonEncode({
                  'success': true,
                  'message': 'COD already recorded',
                }),
                headers: {'content-type': 'application/json'},
              );
            }
          }

          // 1. Get current debt
          final custRes = await conn.execute(
            'SELECT currentDebt FROM customer WHERE id = :id FOR UPDATE',
            {'id': customerId},
          );

          if (custRes.rows.isEmpty) {
            await conn.execute('ROLLBACK;');
            return Response.notFound(
              jsonEncode({'error': 'Customer not found'}),
              headers: {'content-type': 'application/json'},
            );
          }

          final currentRow = custRes.rows.first.assoc();
          final Decimal currentDebt = Decimal.parse(
            currentRow['currentDebt']?.toString() ?? '0',
          );
          final Decimal epsilon = Decimal.parse('0.01');

          if (payAmount > currentDebt + epsilon) {
            await conn.execute('ROLLBACK;');
            return Response(
              409,
              body: jsonEncode({
                'success': false,
                'alreadySettled': currentDebt <= epsilon,
                'error': 'ยอดชำระ COD ($payAmount) เกินยอดหนี้คงค้าง ($currentDebt)',
              }),
              headers: {'content-type': 'application/json'},
            );
          }

          var closedOrder = false;
          if (orderId > 0) {
            final orderRes = await conn.execute(
              'SELECT grandTotal, received, status FROM `order` WHERE id = :id FOR UPDATE',
              {'id': orderId},
            );

            if (orderRes.rows.isNotEmpty) {
              final oRow = orderRes.rows.first.assoc();
              final String orderStatus = (oRow['status']?.toString() ?? '').toUpperCase();
              if (orderStatus == 'VOID') {
                await conn.execute('ROLLBACK;');
                return Response(
                  409,
                  body: jsonEncode({
                    'success': false,
                    'alreadySettled': true,
                    'error': 'บิล #$orderId ถูกยกเลิกแล้ว',
                  }),
                  headers: {'content-type': 'application/json'},
                );
              }
              final Decimal grandTotal = Decimal.parse(
                oRow['grandTotal']?.toString() ?? '0',
              );
              final Decimal currentReceived = Decimal.parse(
                oRow['received']?.toString() ?? '0',
              );
              final Decimal outstanding = grandTotal - currentReceived;
              if (outstanding <= epsilon) {
                await conn.execute('ROLLBACK;');
                return Response(
                  409,
                  body: jsonEncode({
                    'success': false,
                    'alreadySettled': true,
                    'error': 'บิล #$orderId ถูกชำระครบแล้วในระบบ POS',
                  }),
                  headers: {'content-type': 'application/json'},
                );
              }
              if (payAmount > outstanding + epsilon) {
                await conn.execute('ROLLBACK;');
                return Response.badRequest(
                  body: jsonEncode({
                    'success': false,
                    'alreadySettled': false,
                    'error': 'ยอด COD ($payAmount) เกินยอดค้างของบิล #$orderId ($outstanding)',
                  }),
                  headers: {'content-type': 'application/json'},
                );
              }

              final Decimal newReceived = currentReceived + payAmount;

              await conn.execute(
                'UPDATE `order` SET received = :recv WHERE id = :id',
                {'recv': newReceived.toDouble(), 'id': orderId},
              );

              bool isFullyPaid = newReceived + epsilon >= grandTotal;

              if (isFullyPaid) {
                await conn.execute(
                  "UPDATE `order` SET status = 'COMPLETED' WHERE id = :id",
                  {'id': orderId},
                );
                note =
                    'รับชำระปิดบิล #$orderId ปลายทาง${driverId.isNotEmpty ? " (คนขับ: $driverId)" : ""} (Job: $jobId)';
                closedOrder = true;
              } else {
                note =
                    'ชำระบางส่วน #$orderId ปลายทาง (เหลือ ${(grandTotal - newReceived).toStringAsFixed(2)})${driverId.isNotEmpty ? " (คนขับ: $driverId)" : ""} (Job: $jobId)';
              }
            }
          }

          // Paying debt means REDUCING debt (guarded against negative drift)
          final Decimal amountChange = -payAmount;
          final Decimal balanceAfter = currentDebt + amountChange;

          // 2. Update customer debt
          await conn.execute(
            'UPDATE customer SET currentDebt = :bal WHERE id = :id',
            {'bal': balanceAfter.toDouble(), 'id': customerId},
          );

          // 3.5 Create Receipt for COD (preserve actual tender method + split cash/transfer)
          final rawMethod = (body['paymentMethod']?.toString() ?? 'CASH').trim().toUpperCase();
          final String baseMethod =
              const {'CASH', 'QR', 'PROMPTPAY', 'TRANSFER', 'MIXED'}.contains(rawMethod)
                  ? rawMethod
                  : 'CASH';
          final double? rawTransfer = body['transferAmount'] != null
              ? double.tryParse(body['transferAmount'].toString())
              : null;
          final double xferAmt;
          final double cashAmt;
          if (rawTransfer != null && rawTransfer > 0) {
            xferAmt = double.parse(rawTransfer.clamp(0.0, amount).toStringAsFixed(2));
            cashAmt = double.parse((amount - xferAmt).clamp(0.0, amount).toStringAsFixed(2));
          } else {
            cashAmt = baseMethod == 'CASH' ? amount : 0.0;
            xferAmt = baseMethod != 'CASH' ? amount : 0.0;
          }
          final String paymentMethod;
          if (cashAmt > 0.009 && xferAmt > 0.009) {
            paymentMethod = 'MIXED';
            note = '$note [โอน ฿${xferAmt.toStringAsFixed(2)} + สด ฿${cashAmt.toStringAsFixed(2)}]';
          } else if (xferAmt > 0.009) {
            paymentMethod = 'TRANSFER';
            if (rawMethod == 'QR' || rawMethod == 'PROMPTPAY') {
              note = '$note ($rawMethod)';
            }
          } else {
            paymentMethod = 'CASH';
          }
          final now = DateTime.now();
          final datePrefix = '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
          final seqRes = await conn.execute(
            "SELECT COALESCE(MAX(CAST(SUBSTRING_INDEX(receiptNo, '-', -1) AS UNSIGNED)), 0) AS maxSeq FROM debt_payment_receipt WHERE receiptNo LIKE :prefix FOR UPDATE",
            {'prefix': 'RCP-$datePrefix-%'},
          );
          final seq = (int.tryParse(seqRes.rows.first.assoc()['maxSeq']?.toString() ?? '0') ?? 0) + 1;
          final receiptNo = 'RCP-$datePrefix-${seq.toString().padLeft(4, '0')}';

          final resReceipt = await conn.execute('''
            INSERT INTO debt_payment_receipt (
              receiptNo, customerId, amountDue, cashAmount, transferAmount, 
              changeAmount, netCash, totalPaid, paymentMethod, 
              receivedBy, status, idempotencyKey, note, createdAt
            ) VALUES (
              :no, :cid, :due, :cash, :xfer,
              0.00, :netCash, :paid, :pm,
              1, 'COMPLETED', :idem, :note, NOW()
            )
          ''', {
            'no': receiptNo,
            'cid': customerId,
            'due': amount,
            'cash': cashAmt,
            'xfer': xferAmt,
            'netCash': cashAmt,
            'paid': amount,
            'pm': paymentMethod,
            'idem': jobId.isNotEmpty ? 'COD-$jobId' : null,
            'note': note,
          });
          final int receiptId = resReceipt.lastInsertID.toInt();

          // 4. Record transaction log
          final String sql = '''
            INSERT INTO debtor_transaction 
            (customerId, orderId, receiptId, paymentMethod, transactionType, amount, balanceBefore, balanceAfter, note, createdAt)
            VALUES (:cid, :oid, :rid, :pm, :type, :amt, :bBefore, :bAfter, :note, NOW());
          ''';

          await conn.execute(sql, {
            'cid': customerId,
            'oid': orderId > 0 ? orderId : null,
            'rid': receiptId,
            'pm': paymentMethod,
            'type': 'DEBT_PAYMENT',
            'amt': amountChange.toDouble(),
            'bBefore': currentDebt.toDouble(),
            'bAfter': balanceAfter.toDouble(),
            'note': note,
          });

          if (closedOrder) {
            await _loyaltyAwardService.awardClosedOrderWithinTransaction(
              conn,
              orderId: orderId,
              source: 'BACKEND_COD',
            );
          }

          // Sync any PENDING billing notes whose underlying orders + debt are now settled
          await conn.execute('''
            UPDATE billing_notes b
            SET status = 'PAID',
                paymentDate = COALESCE(paymentDate, NOW())
            WHERE b.customerId = :cid
              AND b.status NOT IN ('PAID', 'CANCELLED')
              AND b.totalAmount > 0
              AND (
                SELECT COALESCE(c.currentDebt, 0) FROM customer c WHERE c.id = b.customerId
              ) <= 0.01
          ''', {'cid': customerId});

          await conn.execute('COMMIT;');
          stdout.writeln(
            '✅ API: Processed COD Payment $amount for Job $jobId (Customer: $customerId, Order: $orderId)',
          );

          return Response.ok(
            jsonEncode({'success': true, 'message': 'ชำระหนี้ปลายทางสำเร็จ'}),
            headers: {'content-type': 'application/json'},
          );
        } catch (txError) {
          await conn.execute('ROLLBACK;');
          rethrow;
        }
      } catch (e, stack) {
        stdout.writeln('❌ API Error (COD Payment Process): $e');
        stdout.writeln(stack);
        rethrow;
      }
    } catch (e, stack) {
      stdout.writeln('❌ API Error (COD Payment Endpoint): $e');
      stdout.writeln(stack);
      return Response.internalServerError(
        body: jsonEncode({'error': 'COD payment failed'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }
}
