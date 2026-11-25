import '../models/customer.dart';
import '../models/debtor_transaction.dart';
import '../models/debt_payment_receipt.dart';
import '../repositories/debtor_repository.dart';

class DebtPaymentController {
  final DebtorRepository debtRepo;

  DebtPaymentController({required this.debtRepo});

  /// คำนวณยอดหนี้เริ่มต้นจากรายการที่เลือก (หักยอดที่เคยชำระแล้วออก) หรือยอดรวมลูกค้า
  double calculateDefaultAmount(
    Customer customer,
    List<DebtorTransaction> ledger,
    Set<int> selectedIds, {
    Map<int, double>? orderRemainingMap,
  }) {
    final double safeCustomerDebt =
        customer.currentDebt.clamp(0.0, double.infinity).toDouble();
    if (selectedIds.isEmpty) {
      return safeCustomerDebt;
    }

    // Fallback กรณีไม่ได้ส่ง orderRemainingMap: รวมยอดที่เคยชำระ/ลดหนี้ผูกกับแต่ละ orderId
    final Map<int, double> paidByOrderFromLedger = {};
    for (final tx in ledger) {
      if (tx.orderId != null &&
          (tx.type == 'DEBT_PAYMENT' ||
              tx.type == 'RETURN_REFUND' ||
              tx.type == 'RETURN_CREDIT')) {
        paidByOrderFromLedger[tx.orderId!] =
            (paidByOrderFromLedger[tx.orderId!] ?? 0.0) +
                tx.amount.toDouble().abs();
      }
    }

    double selectedTotal = 0.0;
    final Set<int> countedOrderIds = {};
    for (final item in ledger) {
      if (item.type == 'CREDIT_SALE' && selectedIds.contains(item.id)) {
        final int? oid = item.orderId;
        if (oid != null &&
            orderRemainingMap != null &&
            orderRemainingMap.containsKey(oid)) {
          if (countedOrderIds.add(oid)) {
            selectedTotal +=
                orderRemainingMap[oid]!.clamp(0.0, double.infinity).toDouble();
          }
        } else if (oid != null) {
          if (countedOrderIds.add(oid)) {
            final double original = item.amount.toDouble();
            final double alreadyPaid = paidByOrderFromLedger[oid] ?? 0.0;
            selectedTotal +=
                (original - alreadyPaid).clamp(0.0, original).toDouble();
          }
        } else {
          selectedTotal += item.amount.toDouble();
        }
      }
    }
    return selectedTotal.clamp(0.0, safeCustomerDebt).toDouble();
  }

  /// ประมวลผลการรับชำระหนี้แบบมีหลักฐานใบรับเงิน (รองรับ เงินสด / โอน / ผสม)
  Future<DebtPaymentReceipt> settlePayment({
    required Customer customer,
    required double amountDue,
    required double cashReceived,
    required double transferAmount,
    required String paymentMethod,
    required List<DebtorTransaction> ledger,
    required Set<int> selectedIds,
    List<int>? targetOrderIdsOverride,
    int? shiftId,
    int? receivedBy,
    String? note,
    String? idempotencyKey,
  }) async {
    final List<int> targetOrderIds = (targetOrderIdsOverride != null &&
            targetOrderIdsOverride.isNotEmpty)
        ? targetOrderIdsOverride
        : (selectedIds.isNotEmpty
            ? ledger
                .where((item) =>
                    selectedIds.contains(item.id) && item.orderId != null)
                .map((item) => item.orderId!)
                .toSet()
                .toList()
            : []);

    return await debtRepo.settleDebtPayment(
      customerId: customer.id,
      amountDue: amountDue,
      cashReceived: cashReceived,
      transferAmount: transferAmount,
      paymentMethod: paymentMethod,
      orderIds: targetOrderIds.isNotEmpty ? targetOrderIds : null,
      shiftId: shiftId,
      receivedBy: receivedBy,
      note: note,
      idempotencyKey: idempotencyKey,
    );
  }

  /// ประมวลผลการรับชำระหนี้ (Legacy compatibility)
  Future<void> processPayment({
    required Customer customer,
    required double payAmount,
    required List<DebtorTransaction> ledger,
    required Set<int> selectedIds,
  }) async {
    if (payAmount <= 0 || payAmount > customer.currentDebt + 0.001) {
      throw StateError('ยอดชำระเกินหนี้สุทธิ กรุณาตรวจรายการเครดิตคืนสินค้า');
    }
    final bool succeeded;
    if (selectedIds.isNotEmpty) {
      final selectedOrderIds = ledger
          .where((item) =>
              selectedIds.contains(item.id) && item.orderId != null)
          .map((item) => item.orderId!)
          .toList();

      succeeded = await debtRepo.processBatchPayment(
          customerId: customer.id,
          payAmount: payAmount,
          orderIds: selectedOrderIds);
    } else {
      final pendingBills = await debtRepo.getPendingBills(customer.id);
      final pendingOrderIds = pendingBills.map((b) => b.orderId).toList();

      if (pendingOrderIds.isNotEmpty) {
        succeeded = await debtRepo.processBatchPayment(
            customerId: customer.id,
            payAmount: payAmount,
            orderIds: pendingOrderIds);
      } else {
        succeeded = await debtRepo.payDebt(
            customerId: customer.id, amount: payAmount);
      }
    }
    if (!succeeded) throw StateError('บันทึกชำระหนี้ไม่สำเร็จ กรุณาโหลดหนี้ล่าสุดและตรวจยอดสุทธิ');
  }
}

