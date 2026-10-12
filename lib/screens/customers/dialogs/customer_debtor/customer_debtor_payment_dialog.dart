import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:decimal/decimal.dart';

import '../../../../models/customer.dart';
import '../../../../models/debtor_transaction.dart';
import '../../../../repositories/debtor_repository.dart';
import '../../../../services/alert_service.dart';
import '../../../../services/system/hardware_service.dart';
import '../../../../services/printing/receipt_service.dart';
import '../../../../state/debt_payment_controller.dart';

enum DebtPaymentType { cash, transfer, mixed }

/// Dialog รับชำระหนี้ พร้อมแยกช่องทาง เงินสด / โอน / จ่ายผสม, เงินทอน และพิมพ์ใบเสร็จ
Future<void> showDebtPaymentDialog({
  required BuildContext context,
  required Customer currentCustomer,
  required List<DebtorTransaction> ledger,
  required Set<int> selectedIds,
  required DebtorRepository debtRepo,
  required VoidCallback onSuccess,
}) async {
  final controller = DebtPaymentController(debtRepo: debtRepo);
  final double defaultAmount =
      controller.calculateDefaultAmount(currentCustomer, ledger, selectedIds);

  final TextEditingController dueController = TextEditingController(
    text: defaultAmount > 0 ? NumberFormat('#,###.##').format(defaultAmount) : '0',
  );
  final TextEditingController cashController = TextEditingController(
    text: defaultAmount > 0 ? NumberFormat('#,###.##').format(defaultAmount) : '0',
  );
  final TextEditingController transferController = TextEditingController(text: '0');

  DebtPaymentType selectedType = DebtPaymentType.cash;
  String activeInput = 'cash'; // 'due', 'cash', 'transfer'

  await showDialog(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      bool isProcessing = false;

      return StatefulBuilder(builder: (builderContext, setStateDialog) {
        double parseAmount(TextEditingController ctrl) {
          final clean = ctrl.text.replaceAll(',', '').trim();
          return double.tryParse(clean) ?? 0.0;
        }

        double amountDue = parseAmount(dueController);
        double cashReceived = parseAmount(cashController);
        double transferAmount = parseAmount(transferController);

        // คำนวณเงินสดที่ต้องจ่ายจริง เงินทอน และเงินสดสุทธิ
        double neededCash = 0.0;
        double change = 0.0;
        double netCash = 0.0;
        double totalPaid = 0.0;

        if (selectedType == DebtPaymentType.cash) {
          transferAmount = 0.0;
          neededCash = amountDue;
          change = cashReceived > neededCash ? cashReceived - neededCash : 0.0;
          netCash = cashReceived - change;
          totalPaid = netCash;
        } else if (selectedType == DebtPaymentType.transfer) {
          transferAmount = amountDue;
          cashReceived = 0.0;
          neededCash = 0.0;
          change = 0.0;
          netCash = 0.0;
          totalPaid = transferAmount;
        } else if (selectedType == DebtPaymentType.mixed) {
          neededCash = (amountDue - transferAmount).clamp(0.0, amountDue);
          change = cashReceived > neededCash ? cashReceived - neededCash : 0.0;
          netCash = cashReceived - change;
          totalPaid = netCash + transferAmount;
        }

        // เช็คความถูกต้อง
        final double maxAllowedDebt = currentCustomer.currentDebt;
        final bool isDebtExceeded = amountDue > maxAllowedDebt + 0.01;
        final bool isExactPaid = (totalPaid - amountDue).abs() <= 0.01 && amountDue > 0;
        final bool canSubmit = !isDebtExceeded && isExactPaid && !isProcessing;

        TextEditingController getActiveController() {
          if (activeInput == 'due') return dueController;
          if (activeInput == 'transfer') return transferController;
          return cashController;
        }

        void updateAmount(String val) {
          if (isProcessing) return;
          final ctrl = getActiveController();
          setStateDialog(() {
            String currentRaw = ctrl.text.replaceAll(',', '');
            if (val == 'C') {
              ctrl.text = '0';
              return;
            } else if (val == '⌫') {
              if (currentRaw.isNotEmpty) {
                currentRaw = currentRaw.substring(0, currentRaw.length - 1);
              }
            } else {
              if (currentRaw == '0') {
                currentRaw = val;
              } else {
                currentRaw += val;
              }
            }

            if (currentRaw.isEmpty) {
              ctrl.text = '0';
            } else {
              double d = double.tryParse(currentRaw) ?? 0.0;
              final fmt = NumberFormat('#,###.##');
              ctrl.text = fmt.format(d);
            }
          });
        }

        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text(
            'รับชำระหนี้ (Debt Settlement)',
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 1. ข้อมูลหนี้สุทธิลูกค้า
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.blue.shade200),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('หนี้คงค้างสุทธิ:', style: TextStyle(fontSize: 15)),
                        Text(
                          '${NumberFormat('#,##0.00').format(maxAllowedDebt)} บาท',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: Colors.blue,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 2. ตัวเลือกวิธีชำระ (เงินสด / โอน / จ่ายผสม)
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(child: Text('💵 เงินสด')),
                          selected: selectedType == DebtPaymentType.cash,
                          onSelected: (val) {
                            if (val) {
                              setStateDialog(() {
                                selectedType = DebtPaymentType.cash;
                                activeInput = 'cash';
                                cashController.text = dueController.text;
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(child: Text('📲 โอนเงิน')),
                          selected: selectedType == DebtPaymentType.transfer,
                          onSelected: (val) {
                            if (val) {
                              setStateDialog(() {
                                selectedType = DebtPaymentType.transfer;
                                activeInput = 'due';
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(child: Text('⚖️ จ่ายผสม')),
                          selected: selectedType == DebtPaymentType.mixed,
                          onSelected: (val) {
                            if (val) {
                              setStateDialog(() {
                                selectedType = DebtPaymentType.mixed;
                                activeInput = 'transfer';
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // 3. ช่องกรอก: ยอดที่ต้องการชำระหนี้
                  InkWell(
                    onTap: () => setStateDialog(() => activeInput = 'due'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: activeInput == 'due' ? Colors.blue.shade50 : Colors.grey.shade50,
                        border: Border.all(
                          color: activeInput == 'due' ? Colors.blue : Colors.grey.shade300,
                          width: activeInput == 'due' ? 2 : 1,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('ยอดชำระหนี้:', style: TextStyle(fontWeight: FontWeight.w600)),
                          Text(
                            '฿ ${dueController.text}',
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ช่องกรอก: ยอดโอน (เฉพาะกรณี จ่ายผสม)
                  if (selectedType == DebtPaymentType.mixed) ...[
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: () => setStateDialog(() => activeInput = 'transfer'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: activeInput == 'transfer' ? Colors.purple.shade50 : Colors.grey.shade50,
                          border: Border.all(
                            color: activeInput == 'transfer' ? Colors.purple : Colors.grey.shade300,
                            width: activeInput == 'transfer' ? 2 : 1,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('ยอดเงินโอน:', style: TextStyle(fontWeight: FontWeight.w600, color: Colors.purple)),
                            Text(
                              '฿ ${transferController.text}',
                              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.purple),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],

                  // ช่องกรอก: เงินสดที่รับมา (กรณี เงินสด หรือ จ่ายผสม)
                  if (selectedType != DebtPaymentType.transfer) ...[
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: () => setStateDialog(() => activeInput = 'cash'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: activeInput == 'cash' ? Colors.green.shade50 : Colors.grey.shade50,
                          border: Border.all(
                            color: activeInput == 'cash' ? Colors.green : Colors.grey.shade300,
                            width: activeInput == 'cash' ? 2 : 1,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('เงินสดรับมา:', style: TextStyle(fontWeight: FontWeight.w600, color: Colors.green)),
                            Text(
                              '฿ ${cashController.text}',
                              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.green),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],

                  // 4. สรุปผลลัพธ์ (เงินทอน & เงินสดสุทธิ & หนี้ลด)
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDebtExceeded ? Colors.red.shade50 : Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isDebtExceeded ? Colors.red.shade300 : Colors.grey.shade300,
                      ),
                    ),
                    child: Column(
                      children: [
                        if (isDebtExceeded)
                          const Text(
                            '⚠️ ยอดชำระเกินหนี้คงค้างสุทธิ กรุณาตรวจยอดอีกครั้ง',
                            style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
                          )
                        else ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('เงินทอน:', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.green)),
                              Text(
                                '${NumberFormat('#,##0.00').format(change)} บาท',
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.green),
                              ),
                            ],
                          ),
                          const Divider(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'สรุป: หนี้ลด ${NumberFormat('#,##0.00').format(amountDue)} บาท '
                                '(สดสุทธิ ${NumberFormat('#,##0.00').format(netCash)} + โอน ${NumberFormat('#,##0.00').format(transferAmount)})',
                                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),

                  if (selectedType == DebtPaymentType.transfer || selectedType == DebtPaymentType.mixed)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'ℹ️ การเลือกโอนเงิน ไม่ถือว่าเงินเข้าจริง กรุณาตรวจสอบสลิปก่อนกดยืนยัน',
                        style: TextStyle(fontSize: 12, color: Colors.orange.shade800),
                        textAlign: TextAlign.center,
                      ),
                    ),

                  const SizedBox(height: 10),
                  const Divider(),

                  // 5. Calculator Numpad
                  Opacity(
                    opacity: isProcessing ? 0.5 : 1.0,
                    child: IgnorePointer(
                      ignoring: isProcessing,
                      child: GridView.count(
                        crossAxisCount: 3,
                        shrinkWrap: true,
                        childAspectRatio: 1.8,
                        mainAxisSpacing: 6,
                        crossAxisSpacing: 6,
                        children: [
                          for (var key in [
                            '7', '8', '9',
                            '4', '5', '6',
                            '1', '2', '3',
                            'C', '0', '⌫'
                          ])
                            ElevatedButton(
                              onPressed: () => updateAmount(key),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: (key == 'C' || key == '⌫')
                                    ? Colors.red.shade50
                                    : Colors.grey.shade100,
                                foregroundColor: (key == 'C' || key == '⌫')
                                    ? Colors.red
                                    : Colors.black,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              child: Text(
                                key,
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

                  // Suggestion Chips (สำหรับช่องเงินสด)
                  if (activeInput == 'cash') ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: [100, 500, 1000].map((note) {
                        return ActionChip(
                          label: Text('+$note'),
                          onPressed: () {
                            double cur = parseAmount(cashController);
                            final fmt = NumberFormat('#,###.##');
                            cashController.text = fmt.format(cur + note);
                            setStateDialog(() {});
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            if (!isProcessing)
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('ยกเลิก', style: TextStyle(fontSize: 16)),
              ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
              ),
              onPressed: canSubmit
                  ? () async {
                      setStateDialog(() => isProcessing = true);
                      final nav = Navigator.of(dialogContext);

                      try {
                        final String paymentMethodStr = selectedType == DebtPaymentType.cash
                            ? 'CASH'
                            : (selectedType == DebtPaymentType.transfer ? 'TRANSFER' : 'MIXED');

                        final receipt = await controller.settlePayment(
                          customer: currentCustomer,
                          amountDue: amountDue,
                          cashReceived: cashReceived,
                          transferAmount: transferAmount,
                          paymentMethod: paymentMethodStr,
                          ledger: ledger,
                          selectedIds: selectedIds,
                        );

                        // 1. ถ้ามีเงินสดสุทธิรับเข้าลิ้นชัก ให้เตะเปิดลิ้นชักเก็บเงิน
                        if (receipt.netCash > Decimal.zero) {
                          try {
                            HardwareService().openDrawer();
                          } catch (e) {
                            debugPrint('Failed to open cash drawer: $e');
                          }
                        }

                        // 2. พิมพ์หลักฐานใบเสร็จรับชำระหนี้
                        try {
                          await ReceiptService().printDebtPayment(
                            transactionId: receipt.id,
                            customer: currentCustomer,
                            amount: receipt.totalPaid.toDouble(),
                            date: receipt.createdAt,
                          );
                        } catch (e) {
                          debugPrint('Failed to print debt receipt: $e');
                        }

                        if (dialogContext.mounted) {
                          nav.pop();
                          onSuccess();
                          AlertService.show(
                            context: dialogContext,
                            message: '✅ บันทึกรับชำระหนี้ #${receipt.receiptNo} สำเร็จ',
                            type: 'success',
                          );
                        }
                      } catch (e) {
                        setStateDialog(() => isProcessing = false);
                        if (dialogContext.mounted) {
                          AlertService.show(
                            context: dialogContext,
                            message: 'เกิดข้อผิดพลาด: $e',
                            type: 'error',
                          );
                        }
                      }
                    }
                  : null,
              child: isProcessing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : const Text('ยืนยันการรับเงิน', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
          ],
        );
      });
    },
  );
}
