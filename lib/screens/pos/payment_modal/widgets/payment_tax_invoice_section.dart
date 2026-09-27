import 'package:flutter/material.dart';
import '../../../../models/customer.dart';
import '../../../../services/tax_invoice_service.dart';
import '../dialogs/customer_tax_info_dialog.dart';

class PaymentTaxInvoiceSection extends StatefulWidget {
  final Customer? customer;
  final bool isTaxInvoiceRequested;
  final String paperFormat;
  final bool canIssueDirectly;
  final ValueChanged<bool> onToggleRequested;
  final ValueChanged<String> onPaperFormatChanged;
  final ValueChanged<Customer> onCustomerUpdated;

  const PaymentTaxInvoiceSection({
    super.key,
    required this.customer,
    required this.isTaxInvoiceRequested,
    required this.paperFormat,
    required this.canIssueDirectly,
    required this.onToggleRequested,
    required this.onPaperFormatChanged,
    required this.onCustomerUpdated,
  });

  @override
  State<PaymentTaxInvoiceSection> createState() => _PaymentTaxInvoiceSectionState();
}

class _PaymentTaxInvoiceSectionState extends State<PaymentTaxInvoiceSection> {
  String _nextNumberText = '';

  @override
  void initState() {
    super.initState();
    _loadNextNumber();
  }

  Future<void> _loadNextNumber() async {
    try {
      final data = await TaxInvoiceService().peekNextInvoiceNumber();
      if (mounted) {
        setState(() {
          _nextNumberText = data['displayText'] ?? '';
        });
      }
    } catch (_) {}
  }

  bool _isCustomerTaxValid(Customer? c) {
    if (c == null || c.id == 0) return false;
    if (c.firstName == 'ลูกค้าทั่วไป (สด)' || c.firstName == 'ลูกค้าทั่วไป') return false;
    final taxId = c.taxId ?? c.nationalId ?? '';
    final address = c.address ?? '';
    return taxId.trim().length == 13 && address.trim().isNotEmpty;
  }

  Future<void> _openEditTaxInfo(BuildContext context) async {
    final updated = await CustomerTaxInfoDialog.show(context, customer: widget.customer);
    if (updated != null) {
      widget.onCustomerUpdated(updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isRequested = widget.isTaxInvoiceRequested;
    final bool isCustomerReady = _isCustomerTaxValid(widget.customer);

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: isRequested
            ? (widget.canIssueDirectly ? Colors.blue.shade50 : Colors.amber.shade50)
            : Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isRequested
              ? (widget.canIssueDirectly ? Colors.blue.shade400 : Colors.amber.shade600)
              : Colors.grey.shade300,
          width: isRequested ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row with Switch
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                Icon(
                  Icons.receipt_long,
                  color: isRequested
                      ? (widget.canIssueDirectly ? Colors.blue.shade700 : Colors.amber.shade800)
                      : Colors.grey.shade600,
                  size: 22,
                ),
                const SizedBox(width: 8),
                const Text(
                  'ออกใบกำกับภาษีเต็มรูป',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
                const SizedBox(width: 8),
                if (isRequested)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: widget.canIssueDirectly ? Colors.blue.shade700 : Colors.amber.shade800,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      widget.canIssueDirectly ? '🖨️ ออกและพิมพ์ทันที' : '📝 สร้างคำขอ (รอแอดมินพิมพ์)',
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                  ),
                const Spacer(),
                Switch(
                  value: isRequested,
                  activeTrackColor: widget.canIssueDirectly ? Colors.blue.shade700 : Colors.amber.shade800,
                  onChanged: (val) {
                    widget.onToggleRequested(val);
                    if (val && !isCustomerReady) {
                      _openEditTaxInfo(context);
                    }
                  },
                ),
              ],
            ),
          ),

          // Expanded Details when toggled ON
          if (isRequested) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Row: Paper format & Sequence Preview
                  Row(
                    children: [
                      const Text('ขนาดพิมพ์:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('A4 (เต็มแผ่น)', style: TextStyle(fontSize: 12)),
                        selected: widget.paperFormat == 'a4',
                        onSelected: (sel) {
                          if (sel) widget.onPaperFormatChanged('a4');
                        },
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('A5 (ครึ่งแผ่น)', style: TextStyle(fontSize: 12)),
                        selected: widget.paperFormat == 'a5',
                        onSelected: (sel) {
                          if (sel) widget.onPaperFormatChanged('a5');
                        },
                      ),
                      const Spacer(),
                      if (widget.canIssueDirectly && _nextNumberText.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.blue.shade100,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: Colors.blue.shade300),
                          ),
                          child: Text(
                            'เลขที่จะออก: $_nextNumberText',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.blue.shade900,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Customer Tax Info Box
                  if (isCustomerReady) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.green.shade400),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.check_circle, color: Colors.green, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'ผู้ซื้อ: ${widget.customer!.name.isNotEmpty ? widget.customer!.name : widget.customer!.firstName}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'เลขประจำตัวผู้เสียภาษี: ${widget.customer!.taxId ?? widget.customer!.nationalId} (สำนักงานใหญ่)',
                                  style: TextStyle(fontSize: 12, color: Colors.grey.shade800),
                                ),
                                Text(
                                  'ที่อยู่: ${widget.customer!.address}',
                                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.edit, size: 18, color: Colors.blue),
                            tooltip: 'แก้ไขข้อมูลภาษี',
                            onPressed: () => _openEditTaxInfo(context),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.orange.shade400),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 22),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'ยังไม่มีเลขประจำตัวผู้เสียภาษี 13 หลัก หรือที่อยู่ตาม ม.86/4',
                              style: TextStyle(fontSize: 12, color: Colors.black87),
                            ),
                          ),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.orange.shade700,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              textStyle: const TextStyle(fontSize: 12),
                            ),
                            icon: const Icon(Icons.edit_note, size: 16),
                            label: const Text('ระบุข้อมูลผู้ซื้อ'),
                            onPressed: () => _openEditTaxInfo(context),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
