import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:decimal/decimal.dart';

import '../../../../models/customer.dart';
import '../../../../models/debt_payment_receipt.dart';
import '../../../../models/debtor_transaction.dart';
import '../../../../repositories/billing_repository.dart';
import '../../../../repositories/debtor_repository.dart';
import '../../../../services/alert_service.dart';
import '../../../../services/system/hardware_service.dart';
import '../../../../services/printing/receipt_service.dart';
import '../../../../state/debt_payment_controller.dart';

enum DebtPaymentType { cash, transfer, mixed }

String _formatEditableAmount(double value) {
  if (value <= 0) return '0';
  final fixed = value.toStringAsFixed(2);
  if (fixed.endsWith('.00')) {
    return fixed.substring(0, fixed.length - 3);
  }
  if (fixed.endsWith('0')) {
    return fixed.substring(0, fixed.length - 1);
  }
  return fixed;
}

/// Dialog รับชำระหนี้ พร้อมแยกช่องทาง เงินสด / โอน / จ่ายผสม, ชำระบางส่วน, เงินทอน และพิมพ์ใบเสร็จ
Future<void> showDebtPaymentDialog({
  required BuildContext context,
  required Customer currentCustomer,
  required List<DebtorTransaction> ledger,
  required Set<int> selectedIds,
  required DebtorRepository debtRepo,
  required VoidCallback onSuccess,
  int? billingNoteId,
  double? initialAmountDue,
  List<int>? targetOrderIds,
  Map<int, double>? orderRemainingMap,
  String? customTitle,
  String? customNote,
  double? billedTotalAmount,
  double? alreadyPaidAmount,
}) async {
  final controller = DebtPaymentController(debtRepo: debtRepo);
  final double safeCustomerDebt =
      currentCustomer.currentDebt.clamp(0.0, double.infinity).toDouble();
  final double defaultAmount = (initialAmountDue ??
          controller.calculateDefaultAmount(
            currentCustomer,
            ledger,
            selectedIds,
            orderRemainingMap: orderRemainingMap,
          ))
      .clamp(0.0, safeCustomerDebt)
      .toDouble();

  final TextEditingController dueController = TextEditingController(
    text: _formatEditableAmount(defaultAmount),
  );
  final TextEditingController cashController = TextEditingController(
    text: _formatEditableAmount(defaultAmount),
  );
  final TextEditingController transferController =
      TextEditingController(text: '0');

  final FocusNode dueFocusNode = FocusNode();
  final FocusNode cashFocusNode = FocusNode();
  final FocusNode transferFocusNode = FocusNode();

  DebtPaymentType selectedType = DebtPaymentType.cash;
  String activeInput = 'due'; // 'due', 'cash', 'transfer'
  bool isCashManuallyEdited = false;

  try {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        bool isProcessing = false;
        final moneyFmt = NumberFormat('#,##0.00');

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

          final double maxAllowedDebt = safeCustomerDebt;
          final bool isDebtExceeded = amountDue > maxAllowedDebt + 0.01;
          final bool isTransferExceeded = selectedType == DebtPaymentType.mixed &&
              transferAmount > amountDue + 0.01;
          final bool isUnderpaid =
              amountDue > 0 && totalPaid < amountDue - 0.01;
          final bool isExactPaid =
              (totalPaid - amountDue).abs() <= 0.01 && amountDue > 0;
          final bool canSubmit = !isDebtExceeded &&
              !isTransferExceeded &&
              isExactPaid &&
              !isProcessing;

          final double debtRemainingAfterPay =
              (maxAllowedDebt - amountDue).clamp(0.0, double.infinity).toDouble();

          TextEditingController getActiveController() {
            if (activeInput == 'due') return dueController;
            if (activeInput == 'transfer') return transferController;
            return cashController;
          }

          void syncCashWithDueIfNeeded() {
            if (selectedType == DebtPaymentType.cash && !isCashManuallyEdited) {
              cashController.text = dueController.text;
              cashController.selection = TextSelection.collapsed(
                offset: cashController.text.length,
              );
            }
          }

          void updateAmount(String val) {
            if (isProcessing) return;
            final ctrl = getActiveController();
            setStateDialog(() {
              String currentRaw = ctrl.text.replaceAll(',', '').trim();
              if (val == 'C') {
                ctrl.text = '0';
              } else if (val == '⌫') {
                if (currentRaw.isNotEmpty) {
                  currentRaw = currentRaw.substring(0, currentRaw.length - 1);
                }
                ctrl.text = currentRaw.isEmpty ? '0' : currentRaw;
              } else if (val == '.') {
                if (!currentRaw.contains('.')) {
                  ctrl.text = currentRaw.isEmpty ? '0.' : '$currentRaw.';
                }
              } else {
                if (currentRaw == '0') {
                  currentRaw = val;
                } else if (currentRaw.contains('.')) {
                  final parts = currentRaw.split('.');
                  if (parts.length == 2 && parts[1].length >= 2) {
                    return;
                  }
                  currentRaw += val;
                } else {
                  currentRaw += val;
                }
                ctrl.text = currentRaw;
              }

              ctrl.selection = TextSelection.collapsed(offset: ctrl.text.length);

              if (activeInput == 'due') {
                syncCashWithDueIfNeeded();
              } else if (activeInput == 'cash') {
                isCashManuallyEdited = true;
              }
            });
          }

          Widget buildAmountField({
            required String keyName,
            required String label,
            required TextEditingController ctrl,
            required FocusNode focusNode,
            required MaterialColor color,
            required ValueChanged<String> onChanged,
            Widget? trailingAction,
          }) {
            final bool isActive = activeInput == keyName;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: isActive ? color.shade50 : Colors.grey.shade50,
                border: Border.all(
                  color: isActive ? color : Colors.grey.shade300,
                  width: isActive ? 2 : 1,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: color.shade800,
                          ),
                        ),
                        if (trailingAction != null) trailingAction,
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 5,
                    child: TextField(
                      controller: ctrl,
                      focusNode: focusNode,
                      enabled: !isProcessing,
                      textAlign: TextAlign.right,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*\.?\d{0,2}'),
                        ),
                      ],
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: color.shade900,
                      ),
                      decoration: const InputDecoration(
                        prefixText: '฿ ',
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(vertical: 4),
                      ),
                      onTap: () {
                        setStateDialog(() => activeInput = keyName);
                      },
                      onChanged: onChanged,
                    ),
                  ),
                ],
              ),
            );
          }

          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Text(
              customTitle ?? 'รับชำระหนี้ (Debt Settlement)',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 1. ข้อมูลหนี้สุทธิลูกค้า (และข้อมูลหักกลบใบวางบิลถ้ามี)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.blue.shade200),
                      ),
                      child: Column(
                        children: [
                          if (billedTotalAmount != null &&
                              alreadyPaidAmount != null &&
                              alreadyPaidAmount > 0.01) ...[
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('ยอดใบวางบิลตั้งต้น:',
                                    style: TextStyle(
                                        fontSize: 13,
                                        color: Colors.grey.shade700)),
                                Text('${moneyFmt.format(billedTotalAmount)} บาท',
                                    style: TextStyle(
                                        fontSize: 13,
                                        color: Colors.grey.shade800)),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('หัก ชำระ/ลดหนี้แล้ว:',
                                    style: TextStyle(
                                        fontSize: 13, color: Colors.green)),
                                Text('-${moneyFmt.format(alreadyPaidAmount)} บาท',
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.green)),
                              ],
                            ),
                            const Divider(height: 10),
                          ],
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('หนี้คงค้างสุทธิ:',
                                  style: TextStyle(fontSize: 15)),
                              Text(
                                '${moneyFmt.format(maxAllowedDebt)} บาท',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.blue,
                                ),
                              ),
                            ],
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
                                  activeInput = 'due';
                                  isCashManuallyEdited = false;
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
                                  if (!isCashManuallyEdited) {
                                    final remCash = (parseAmount(dueController) -
                                            parseAmount(transferController))
                                        .clamp(0.0, double.infinity);
                                    cashController.text =
                                        _formatEditableAmount(remCash);
                                  }
                                });
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // 3. ช่องกรอก: ยอดที่ต้องการชำระหนี้ครั้งนี้ (รองรับจ่ายบางส่วน)
                    buildAmountField(
                      keyName: 'due',
                      label: 'ยอดชำระครั้งนี้ (จ่ายบางส่วนได้):',
                      ctrl: dueController,
                      focusNode: dueFocusNode,
                      color: Colors.blue,
                      trailingAction: (amountDue - defaultAmount).abs() > 0.01 &&
                              defaultAmount > 0
                          ? InkWell(
                              onTap: () {
                                setStateDialog(() {
                                  dueController.text =
                                      _formatEditableAmount(defaultAmount);
                                  isCashManuallyEdited = false;
                                  syncCashWithDueIfNeeded();
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  'ใช้ยอดแนะนำ ฿${moneyFmt.format(defaultAmount)}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.blue.shade700,
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                              ),
                            )
                          : null,
                      onChanged: (_) {
                        setStateDialog(() {
                          activeInput = 'due';
                          syncCashWithDueIfNeeded();
                        });
                      },
                    ),

                    // ช่องกรอก: ยอดโอน (เฉพาะกรณี จ่ายผสม)
                    if (selectedType == DebtPaymentType.mixed) ...[
                      const SizedBox(height: 8),
                      buildAmountField(
                        keyName: 'transfer',
                        label: 'ยอดเงินโอน:',
                        ctrl: transferController,
                        focusNode: transferFocusNode,
                        color: Colors.purple,
                        onChanged: (_) {
                          setStateDialog(() {
                            activeInput = 'transfer';
                          });
                        },
                      ),
                    ],

                    // ช่องกรอก: เงินสดที่รับมา (กรณี เงินสด หรือ จ่ายผสม)
                    if (selectedType != DebtPaymentType.transfer) ...[
                      const SizedBox(height: 8),
                      buildAmountField(
                        keyName: 'cash',
                        label: 'เงินสดรับมา:',
                        ctrl: cashController,
                        focusNode: cashFocusNode,
                        color: Colors.green,
                        onChanged: (_) {
                          setStateDialog(() {
                            activeInput = 'cash';
                            isCashManuallyEdited = true;
                          });
                        },
                      ),
                    ],

                    // ปุ่มช่วยเมื่อเผลอพิมพ์ยอดชำระบางส่วนในช่อง "เงินสดรับมา"
                    if (selectedType == DebtPaymentType.cash &&
                        cashReceived > 0 &&
                        cashReceived < amountDue - 0.01) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.orange.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.orange.shade300),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'รับเงินสดน้อยกว่ายอดชำระครั้งนี้',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.orange.shade900,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                backgroundColor: Colors.orange.shade100,
                              ),
                              onPressed: () {
                                setStateDialog(() {
                                  dueController.text = cashController.text;
                                  isCashManuallyEdited = false;
                                  activeInput = 'due';
                                });
                              },
                              child: Text(
                                'ใช้ ฿${moneyFmt.format(cashReceived)} จ่ายบางส่วน',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.orange.shade900,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    // 4. สรุปผลลัพธ์ (เงินทอน & เงินสดสุทธิ & หนี้ลด & หนี้คงเหลือ)
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: (isDebtExceeded || isTransferExceeded)
                            ? Colors.red.shade50
                            : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: (isDebtExceeded || isTransferExceeded)
                              ? Colors.red.shade300
                              : Colors.grey.shade300,
                        ),
                      ),
                      child: Column(
                        children: [
                          if (isDebtExceeded)
                            const Text(
                              '⚠️ ยอดชำระเกินหนี้คงค้างสุทธิ กรุณาตรวจยอดอีกครั้ง',
                              style: TextStyle(
                                  color: Colors.red, fontWeight: FontWeight.bold),
                            )
                          else if (isTransferExceeded)
                            const Text(
                              '⚠️ ยอดเงินโอนเกินยอดที่ต้องการชำระครั้งนี้',
                              style: TextStyle(
                                  color: Colors.red, fontWeight: FontWeight.bold),
                            )
                          else ...[
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('เงินทอน:',
                                    style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.green)),
                                Text(
                                  '${moneyFmt.format(change)} บาท',
                                  style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.green),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('ยอดหนี้คงเหลือหลังชำระ:',
                                    style: TextStyle(fontSize: 13)),
                                Text(
                                  '${moneyFmt.format(debtRemainingAfterPay)} บาท',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: debtRemainingAfterPay <= 0.01
                                        ? Colors.green
                                        : Colors.orange.shade800,
                                  ),
                                ),
                              ],
                            ),
                            if (isUnderpaid)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  '⚠️ ยอดเงินที่รับรวม (${moneyFmt.format(totalPaid)}) ยังน้อยกว่ายอดชำระ (${moneyFmt.format(amountDue)})',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.red.shade700,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            const Divider(height: 12),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'สรุป: ชำระ ${moneyFmt.format(amountDue)} บาท '
                                '(สดสุทธิ ${moneyFmt.format(netCash)} + โอน ${moneyFmt.format(transferAmount)})',
                                style: TextStyle(
                                    fontSize: 12, color: Colors.grey.shade700),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    if (selectedType == DebtPaymentType.transfer ||
                        selectedType == DebtPaymentType.mixed)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'ℹ️ การเลือกโอนเงิน ไม่ถือว่าเงินเข้าจริง กรุณาตรวจสอบสลิปก่อนกดยืนยัน',
                          style: TextStyle(
                              fontSize: 12, color: Colors.orange.shade800),
                          textAlign: TextAlign.center,
                        ),
                      ),

                    const SizedBox(height: 10),
                    const Divider(),

                    // 5. Calculator Numpad (รองรับจุดทศนิยม)
                    Opacity(
                      opacity: isProcessing ? 0.5 : 1.0,
                      child: IgnorePointer(
                        ignoring: isProcessing,
                        child: GridView.count(
                          crossAxisCount: 3,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          childAspectRatio: 2.2,
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                          children: [
                            for (var key in [
                              '7', '8', '9',
                              '4', '5', '6',
                              '1', '2', '3',
                              '.', '0', '⌫'
                            ])
                              ElevatedButton(
                                onPressed: () => updateAmount(key),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: key == '⌫'
                                      ? Colors.red.shade50
                                      : Colors.grey.shade100,
                                  foregroundColor:
                                      key == '⌫' ? Colors.red : Colors.black,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                child: Text(
                                  key,
                                  style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      children: [
                        ActionChip(
                          label: const Text('ล้าง (C)',
                              style: TextStyle(color: Colors.red)),
                          onPressed: () => updateAmount('C'),
                        ),
                        if (activeInput == 'due') ...[
                          if (defaultAmount > 0 &&
                              defaultAmount < maxAllowedDebt - 0.01)
                            ActionChip(
                              label: Text(
                                  'เต็มยอดบิล (${moneyFmt.format(defaultAmount)})'),
                              onPressed: () {
                                setStateDialog(() {
                                  dueController.text =
                                      _formatEditableAmount(defaultAmount);
                                  isCashManuallyEdited = false;
                                  syncCashWithDueIfNeeded();
                                });
                              },
                            ),
                          if (maxAllowedDebt > 0)
                            ActionChip(
                              label: Text(
                                  'ชำระเต็มหนี้ (${moneyFmt.format(maxAllowedDebt)})'),
                              onPressed: () {
                                setStateDialog(() {
                                  dueController.text =
                                      _formatEditableAmount(maxAllowedDebt);
                                  isCashManuallyEdited = false;
                                  syncCashWithDueIfNeeded();
                                });
                              },
                            ),
                        ],
                        if (activeInput == 'cash')
                          ...[100, 500, 1000].map((note) {
                            return ActionChip(
                              label: Text('+$note'),
                              onPressed: () {
                                final double cur = parseAmount(cashController);
                                setStateDialog(() {
                                  isCashManuallyEdited = true;
                                  cashController.text =
                                      _formatEditableAmount(cur + note);
                                });
                              },
                            );
                          }),
                      ],
                    ),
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
                ),
                onPressed: canSubmit
                    ? () async {
                        setStateDialog(() => isProcessing = true);
                        final nav = Navigator.of(dialogContext);

                        try {
                          final String paymentMethodStr =
                              selectedType == DebtPaymentType.cash
                                  ? 'CASH'
                                  : (selectedType == DebtPaymentType.transfer
                                      ? 'TRANSFER'
                                      : 'MIXED');

                          final DebtPaymentReceipt receipt;
                          if (billingNoteId != null) {
                            receipt = await BillingRepository().payBillingNote(
                              billingNoteId: billingNoteId,
                              customerId: currentCustomer.id,
                              amountDue: amountDue,
                              cashReceived: cashReceived,
                              transferAmount: transferAmount,
                              paymentMethod: paymentMethodStr,
                              note: customNote,
                            );
                          } else {
                            receipt = await controller.settlePayment(
                              customer: currentCustomer,
                              amountDue: amountDue,
                              cashReceived: cashReceived,
                              transferAmount: transferAmount,
                              paymentMethod: paymentMethodStr,
                              ledger: ledger,
                              selectedIds: selectedIds,
                              targetOrderIdsOverride: targetOrderIds,
                              note: customNote,
                            );
                          }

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
                          }
                          if (context.mounted) {
                            AlertService.show(
                              context: context,
                              message:
                                  '✅ บันทึกรับชำระหนี้ #${receipt.receiptNo} สำเร็จ',
                              type: 'success',
                            );
                          }
                        } catch (e) {
                          if (dialogContext.mounted) {
                            setStateDialog(() => isProcessing = false);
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
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2),
                      )
                    : const Text('ยืนยันการรับเงิน',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ],
          );
        });
      },
    );
  } finally {
    dueController.dispose();
    cashController.dispose();
    transferController.dispose();
    dueFocusNode.dispose();
    cashFocusNode.dispose();
    transferFocusNode.dispose();
  }
}
