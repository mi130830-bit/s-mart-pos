import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../../../models/order_item.dart';
import '../../../../repositories/debtor_repository.dart';
import '../../../../repositories/sales_repository.dart';
import '../../../../services/alert_service.dart';

class DebtorDialogs {
  /// Shows the detailed order items for a specific order.
  static Future<void> showBillDetails({
    required BuildContext context,
    required int orderId,
    required SalesRepository salesRepo,
  }) async {
    // Show a global loading spinner
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final fullOrderData = await salesRepo.getOrderWithItems(orderId);
      
      // Close the progress spinner if mounted
      if (!context.mounted) return;
      Navigator.pop(context);

      if (fullOrderData == null) return;

      final items = fullOrderData['items'] as List<OrderItem>;
      final order = fullOrderData['order'];

      await showDialog(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: Text('รายละเอียดบิล #$orderId'),
            content: SizedBox(
              width: 500,
              height: 400,
              child: Column(
                children: [
                  ListTile(
                    title: Text(
                      'ลูกค้า: ${order['firstName']} ${order['lastName'] ?? ''}',
                    ),
                    subtitle: Text(
                      'ยอดรวม: ${NumberFormat('#,##0.00').format(double.tryParse(order['grandTotal']?.toString() ?? '0') ?? 0)} บาท',
                    ),
                  ),
                  const Divider(),
                  Expanded(
                    child: ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (ctx, i) {
                        final item = items[i];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 16.0),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 30,
                                child: Text('${i + 1}.', style: const TextStyle(color: Colors.black54)),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(item.productName),
                                    if (item.comment.isNotEmpty)
                                      Text(
                                        item.comment,
                                        style: const TextStyle(color: Colors.grey, fontSize: 12),
                                      ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    '${NumberFormat('#,##0.##').format(item.quantity.toDouble())} x ${NumberFormat('#,##0.00').format(item.price.toDouble())}',
                                    style: const TextStyle(color: Colors.black87),
                                  ),
                                  if (item.discount.toDouble() > 0)
                                    Text(
                                      'ส่วนลด: -${NumberFormat('#,##0.00').format(item.discount.toDouble())}',
                                      style: const TextStyle(color: Colors.red, fontSize: 12, fontWeight: FontWeight.w500),
                                    ),
                                  Text(
                                    NumberFormat('#,##0.00').format(item.total.toDouble()),
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('ปิด'),
              ),
            ],
          );
        },
      );
    } catch (e) {
      // pop the spinner
      if (context.mounted) Navigator.pop(context);
      debugPrint("View Details Error: $e");
      if (context.mounted) {
        AlertService.show(
          context: context,
          message: 'เกิดข้อผิดพลาด: $e',
          type: 'error',
        );
      }
    }
  }

  /// Shows the payment keypad dialog to settle outstanding amount (supports partial payment & cash/transfer).
  static Future<void> showPaymentDialog({
    required BuildContext context,
    required int orderId,
    required double remainingAmount,
    required DebtorRepository debtorRepo,
    required VoidCallback onSuccess,
    double? customerCurrentDebt,
  }) async {
    final double safeRemaining =
        remainingAmount.clamp(0.0, double.infinity).toDouble();
    final double effectiveRemaining = customerCurrentDebt != null
        ? safeRemaining
            .clamp(0.0, customerCurrentDebt.clamp(0.0, double.infinity))
            .toDouble()
        : safeRemaining;

    String formatEditable(double val) {
      if (val <= 0) return '0';
      final s = val.toStringAsFixed(2);
      if (s.endsWith('.00')) return s.substring(0, s.length - 3);
      if (s.endsWith('0')) return s.substring(0, s.length - 1);
      return s;
    }

    final TextEditingController amountController =
        TextEditingController(text: formatEditable(effectiveRemaining));
    final moneyFmt = NumberFormat('#,##0.00');
    String paymentMethod = 'CASH';

    try {
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (builderContext, setStateDialog) {
              double getRawAmount() =>
                  double.tryParse(
                      amountController.text.replaceAll(',', '').trim()) ??
                  0.0;
              final double inputAmount = getRawAmount();
              final bool isExceeded = inputAmount > effectiveRemaining + 0.01;
              final double afterPayRemaining = (effectiveRemaining - inputAmount)
                  .clamp(0.0, double.infinity)
                  .toDouble();

              return AlertDialog(
                title: Text('ชำระเงิน (บิล #$orderId)'),
                content: SizedBox(
                  width: 380,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ยอดคงค้างบิล: ${moneyFmt.format(safeRemaining)} บาท',
                        style: const TextStyle(fontSize: 15, color: Colors.red),
                      ),
                      if (effectiveRemaining < safeRemaining - 0.01) ...[
                        const SizedBox(height: 4),
                        Text(
                          'ยอดสุทธิที่ต้องจ่ายจริง (หักกลบแล้ว): ${moneyFmt.format(effectiveRemaining)} บาท',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Colors.blue,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              label: const Center(child: Text('💵 เงินสด')),
                              selected: paymentMethod == 'CASH',
                              onSelected: (val) {
                                if (val) {
                                  setStateDialog(() => paymentMethod = 'CASH');
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ChoiceChip(
                              label: const Center(child: Text('📲 โอนเงิน')),
                              selected: paymentMethod == 'TRANSFER',
                              onSelected: (val) {
                                if (val) {
                                  setStateDialog(
                                      () => paymentMethod = 'TRANSFER');
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: amountController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                              RegExp(r'^\d*\.?\d{0,2}')),
                        ],
                        autofocus: true,
                        decoration: const InputDecoration(
                          labelText: 'ระบุยอดชำระ (ชำระบางส่วนได้)',
                          border: OutlineInputBorder(),
                          suffixText: 'บาท',
                        ),
                        onChanged: (_) => setStateDialog(() {}),
                      ),
                      const SizedBox(height: 10),
                      if (isExceeded)
                        const Text(
                          '⚠️ ยอดชำระเกินยอดคงค้างสุทธิ!',
                          style: TextStyle(color: Colors.red, fontSize: 12),
                        )
                      else
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'ยอดคงเหลือของบิลหลังชำระครั้งนี้:',
                                style: TextStyle(fontSize: 12),
                              ),
                              Text(
                                '${moneyFmt.format(afterPayRemaining)} บาท',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: afterPayRemaining <= 0.01
                                      ? Colors.green
                                      : Colors.orange.shade800,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('ยกเลิก'),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: (inputAmount > 0 && !isExceeded)
                        ? () async {
                            Navigator.pop(dialogContext);

                            showDialog(
                              context: context,
                              barrierDismissible: false,
                              builder: (_) => const Center(
                                child: CircularProgressIndicator(),
                              ),
                            );

                            final success = await debtorRepo.paySpecificBill(
                              orderId: orderId,
                              amount: inputAmount,
                              paymentMethod: paymentMethod,
                            );

                            if (!context.mounted) return;
                            Navigator.pop(context); // Close loading spinner

                            if (success) {
                              AlertService.show(
                                context: context,
                                message: 'บันทึกการชำระเงินสำเร็จ',
                                type: 'success',
                              );
                              onSuccess();
                            } else {
                              AlertService.show(
                                context: context,
                                message: 'เกิดข้อผิดพลาดในการบันทึก',
                                type: 'error',
                              );
                            }
                          }
                        : null,
                    child: const Text('ยืนยัน'),
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      amountController.dispose();
    }
  }
}
