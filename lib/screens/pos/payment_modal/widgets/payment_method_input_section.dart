import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../pos_payment_panel.dart'; // For PaymentType enum

class PaymentMethodInputSection extends StatelessWidget {
  final TextEditingController amountCtrl;
  final FocusNode amountFocusNode;
  final PaymentType selectedPaymentType;
  final bool isVerifyingSlip;
  final String? slipVerificationMsg;
  final bool? slipVerificationSuccess;
  final TextEditingController noteCtrl;
  final ValueChanged<String> onAmountChanged;
  final ValueChanged<String> onAmountSubmitted;
  final ValueChanged<PaymentType> onPaymentTypeChanged;
  final VoidCallback onVerifySlip;
  final bool isRefund;
  final int creditDays;
  final bool applyLateFee;
  final ValueChanged<int>? onCreditDaysChanged;
  final ValueChanged<bool>? onApplyLateFeeChanged;

  const PaymentMethodInputSection({
    super.key,
    required this.amountCtrl,
    required this.amountFocusNode,
    required this.selectedPaymentType,
    required this.isVerifyingSlip,
    required this.slipVerificationMsg,
    required this.slipVerificationSuccess,
    required this.noteCtrl,
    required this.onAmountChanged,
    required this.onAmountSubmitted,
    required this.onPaymentTypeChanged,
    required this.onVerifySlip,
    this.isRefund = false,
    this.creditDays = 0,
    this.applyLateFee = true,
    this.onCreditDaysChanged,
    this.onApplyLateFeeChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(isRefund ? 'ช่องทางคืนเงิน / ลดหนี้' : 'ใส่จำนวนเงินที่รับมา',
            style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.blueGrey)),
        const SizedBox(height: 12),
        if (!isRefund) Row(
          children: [
            Expanded(
              child: TextField(
                controller: amountCtrl,
                focusNode: amountFocusNode,
                textAlign: TextAlign.center,
                readOnly: selectedPaymentType == PaymentType.credit,
                style: TextStyle(
                    fontSize: 48,
                    fontWeight: FontWeight.bold,
                    color: selectedPaymentType == PaymentType.credit
                        ? Colors.grey
                        : Colors.blue),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: selectedPaymentType == PaymentType.credit
                      ? Colors.grey.shade200
                      : Colors.white,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16)),
                  prefixText: selectedPaymentType == PaymentType.credit ? '' : '฿ ',
                  labelText: selectedPaymentType == PaymentType.credit
                      ? 'ไม่ต้องใส่ยอดเงิน (บันทึกหนี้)'
                      : 'รับเงินสด (Space = ยอดพอดี)',
                  hintText: selectedPaymentType == PaymentType.credit ? '-' : '0.00',
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))
                ],
                onSubmitted: onAmountSubmitted,
                onChanged: onAmountChanged,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (!isRefund && selectedPaymentType == PaymentType.qr) ...[
          Row(
            children: [
              Expanded(
                  child: OutlinedButton.icon(
                onPressed: isVerifyingSlip ? null : onVerifySlip,
                icon: isVerifyingSlip
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.upload_file),
                label: Text(isVerifyingSlip
                    ? 'กำลังตรวจสอบ...'
                    : 'แนบสลิป (Verify Slip)'),
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.all(16)),
              )),
            ],
          ),
          if (slipVerificationMsg != null)
            Padding(
              padding: const EdgeInsets.only(top: 8.0),
              child: Row(
                children: [
                  Icon(
                    slipVerificationSuccess == true
                        ? Icons.check_circle
                        : Icons.error,
                    color: slipVerificationSuccess == true
                        ? Colors.green
                        : Colors.red,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(slipVerificationMsg!,
                          style: TextStyle(
                              color: slipVerificationSuccess == true
                                  ? Colors.green
                                  : Colors.red,
                              fontWeight: FontWeight.bold))),
                ],
              ),
            )
        ],
        const SizedBox(height: 24),
        SegmentedButton<PaymentType>(
          segments: PaymentType.values
              .map((p) => ButtonSegment(
                  value: p, label: Text(isRefund && p == PaymentType.credit ? 'ลดหนี้' : p.label), icon: Icon(p.icon)))
              .toList(),
          selected: {selectedPaymentType},
          onSelectionChanged: (val) => onPaymentTypeChanged(val.first),
        ),
        if (!isRefund && selectedPaymentType == PaymentType.credit) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.amber.shade50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.amber.shade400),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      '📅 ระยะเวลาเครดิต (วันครบกำหนดชำระ):',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    Text(
                      'ครบกำหนด: ${DateFormat('dd/MM/yyyy').format(DateTime.now().add(Duration(days: creditDays)))}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                        color: Colors.red.shade700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [0, 7, 15, 30, 45, 60].map((d) {
                    final selected = creditDays == d;
                    return ChoiceChip(
                      label: Text(
                        d == 0 ? '0 วัน (จ่ายทันที/หน้างาน)' : '$d วัน',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                      selected: selected,
                      selectedColor: Colors.amber.shade200,
                      onSelected: (v) {
                        if (v && onCreditDaysChanged != null) {
                          onCreditDaysChanged!(d);
                        }
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 6),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: Colors.deepOrange.shade700,
                  title: const Text(
                    'พิมพ์เงื่อนไขเบี้ยปรับชำระล่าช้า 1.25% ต่อเดือน ลงท้ายเอกสาร (ปิดได้สำหรับ อบต./ราชการ)',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  value: applyLateFee,
                  onChanged: (v) {
                    if (onApplyLateFeeChanged != null) {
                      onApplyLateFeeChanged!(v ?? true);
                    }
                  },
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: TextField(
            controller: noteCtrl,
            decoration: const InputDecoration(
              labelText: 'หมายเหตุเพิ่มเติม (Note)',
              hintText: 'Note',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.note_alt_outlined),
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
          ),
        ),
      ],
    );
  }
}
