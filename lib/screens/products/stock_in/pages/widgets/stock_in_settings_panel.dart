import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../../models/supplier.dart';
import '../../../widgets/supplier_search_dialog.dart';
import '../../../../../widgets/common/custom_text_field.dart';

class StockInSettingsPanel extends StatelessWidget {
  final List<Supplier> suppliers;
  final int? selectedSupplierId;
  final int vatType;
  final TextEditingController docNoCtrl;
  final TextEditingController supplierInvoiceNoCtrl;
  final DateTime? taxInvoiceDate;
  final bool isDisallowedVat;
  final bool isPaid;
  final int creditDays;
  final DateTime? dueDate;
  final TextEditingController creditDaysCtrl;
  final ValueChanged<Supplier?> onSupplierChanged;
  final ValueChanged<int?> onVatChanged;
  final ValueChanged<DateTime?> onTaxInvoiceDateChanged;
  final ValueChanged<bool> onDisallowedVatChanged;
  final VoidCallback onPaymentToggle;
  final ValueChanged<int> onCreditDaysChanged;
  final ValueChanged<DateTime?> onDueDateChanged;

  const StockInSettingsPanel({
    super.key,
    required this.suppliers,
    required this.selectedSupplierId,
    required this.vatType,
    required this.docNoCtrl,
    required this.supplierInvoiceNoCtrl,
    required this.taxInvoiceDate,
    required this.isDisallowedVat,
    required this.isPaid,
    required this.creditDays,
    required this.dueDate,
    required this.creditDaysCtrl,
    required this.onSupplierChanged,
    required this.onVatChanged,
    required this.onTaxInvoiceDateChanged,
    required this.onDisallowedVatChanged,
    required this.onPaymentToggle,
    required this.onCreditDaysChanged,
    required this.onDueDateChanged,
  });

  String _getSupplierName() {
    if (selectedSupplierId == null || suppliers.isEmpty) {
      return '- เลือกผู้ขาย -';
    }
    for (var s in suppliers) {
      if (s.id == selectedSupplierId) {
        return s.name;
      }
    }
    return '- เลือกผู้ขาย -';
  }

  Future<void> _pickDueDate(BuildContext context) async {
    final now = DateTime.now();
    final initialDate = dueDate ?? now.add(Duration(days: creditDays > 0 ? creditDays : 30));
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 5),
      helpText: 'เลือกวันครบกำหนดชำระเงิน',
      cancelText: 'ยกเลิก',
      confirmText: 'ตกลง',
    );
    if (picked != null) {
      onDueDateChanged(picked);
    }
  }

  Widget _buildCreditChip(BuildContext context, int days, String label) {
    final bool isSelected = creditDays == days && !isPaid;
    return InkWell(
      onTap: () {
        if (isPaid) onPaymentToggle();
        creditDaysCtrl.text = days.toString();
        onCreditDaysChanged(days);
      },
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? Colors.indigo : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? Colors.indigo : Colors.grey.shade400,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            color: isSelected ? Colors.white : Colors.grey.shade800,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // ─── Row 1: ผู้ขาย, ประเภทภาษี, เลขที่เอกสาร ─────────────
        Row(
          children: [
            Expanded(
              flex: 3,
              child: InkWell(
                onTap: () async {
                  final Supplier? selected = await showDialog<Supplier>(
                    context: context,
                    builder: (context) => const SupplierSearchDialog(),
                  );
                  if (selected != null) {
                    onSupplierChanged(selected);
                  }
                },
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'ผู้ขาย',
                    border: OutlineInputBorder(),
                    fillColor: Colors.white,
                    filled: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    prefixIcon: Icon(Icons.storefront),
                  ),
                  child: Text(
                    _getSupplierName(),
                    style: TextStyle(
                      color: selectedSupplierId == null
                          ? Colors.grey
                          : Colors.black87,
                      fontWeight: selectedSupplierId != null
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'ประเภทภาษี',
                  border: OutlineInputBorder(),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  fillColor: Colors.white,
                  filled: true,
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    value: vatType,
                    isDense: true,
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('รวมภาษี (Included)')),
                      DropdownMenuItem(value: 1, child: Text('แยกภาษี (Excluded)')),
                      DropdownMenuItem(value: 2, child: Text('ไม่มีภาษี (No VAT)')),
                    ],
                    onChanged: onVatChanged,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: CustomTextField(
                controller: docNoCtrl,
                label: 'เลขที่เอกสาร',
                filled: true,
                fillColor: Colors.white,
                prefixIcon: Icons.receipt_outlined,
              ),
            ),
          ],
        ),

        const SizedBox(height: 10),

        // ─── Row 2: สถานะการเงิน, เครดิต (วัน), วันครบกำหนดชำระ ────
        Row(
          children: [
            Expanded(
              flex: 2,
              child: InkWell(
                onTap: onPaymentToggle,
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'สถานะการเงิน',
                    border: const OutlineInputBorder(),
                    fillColor: isPaid ? Colors.green.shade50 : Colors.red.shade50,
                    filled: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isPaid ? Icons.check_circle : Icons.schedule,
                        color: isPaid ? Colors.green.shade700 : Colors.red.shade700,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        isPaid ? 'จ่ายเงินแล้ว (สด)' : 'ยังไม่จ่าย (ค้างชำระ)',
                        style: TextStyle(
                          color: isPaid ? Colors.green.shade800 : Colors.red.shade800,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),

            Expanded(
              flex: 3,
              child: Row(
                children: [
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: creditDaysCtrl,
                      keyboardType: TextInputType.number,
                      enabled: !isPaid,
                      decoration: InputDecoration(
                        labelText: 'เครดิต (วัน)',
                        border: const OutlineInputBorder(),
                        filled: true,
                        fillColor: isPaid ? Colors.grey.shade100 : Colors.white,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        suffixText: 'วัน',
                      ),
                      onChanged: (val) {
                        final parsed = int.tryParse(val.trim()) ?? 0;
                        onCreditDaysChanged(parsed);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildCreditChip(context, 0, 'สด (0วัน)'),
                          const SizedBox(width: 4),
                          _buildCreditChip(context, 15, '15 วัน'),
                          const SizedBox(width: 4),
                          _buildCreditChip(context, 30, '30 วัน (N/30)'),
                          const SizedBox(width: 4),
                          _buildCreditChip(context, 45, '45 วัน'),
                          const SizedBox(width: 4),
                          _buildCreditChip(context, 60, '60 วัน'),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),

            Expanded(
              flex: 2,
              child: InkWell(
                onTap: isPaid ? null : () => _pickDueDate(context),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'วันครบกำหนดชำระ',
                    border: const OutlineInputBorder(),
                    fillColor: isPaid ? Colors.grey.shade100 : Colors.white,
                    filled: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    prefixIcon: Icon(
                      Icons.calendar_month,
                      color: isPaid ? Colors.grey : Colors.indigo,
                      size: 20,
                    ),
                    suffixIcon: isPaid
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.edit_calendar, size: 18),
                            onPressed: () => _pickDueDate(context),
                            tooltip: 'เลือกวันครบกำหนด',
                          ),
                  ),
                  child: Text(
                    isPaid
                        ? '-'
                        : (dueDate != null
                            ? DateFormat('dd/MM/yyyy').format(dueDate!)
                            : 'ยังไม่ระบุ'),
                    style: TextStyle(
                      color: isPaid
                          ? Colors.grey
                          : (dueDate != null ? Colors.indigo.shade900 : Colors.grey),
                      fontWeight:
                          dueDate != null ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 10),

        // ─── Row 3: หลักฐานใบกำกับภาษีซื้อ (ภ.พ.30 ม.82/3, ม.86/4) ────
        Row(
          children: [
            Expanded(
              flex: 3,
              child: CustomTextField(
                controller: supplierInvoiceNoCtrl,
                label: 'เลขที่ใบกำกับภาษีผู้ขาย (ถ้ามี)',
                filled: true,
                fillColor: Colors.white,
                prefixIcon: Icons.receipt_long_outlined,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: InkWell(
                onTap: () async {
                  final now = DateTime.now();
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: taxInvoiceDate ?? now,
                    firstDate: DateTime(now.year - 3),
                    lastDate: DateTime(now.year + 2),
                    helpText: 'เลือกวันที่บนใบกำกับภาษี (ภ.พ.30)',
                  );
                  if (picked != null) onTaxInvoiceDateChanged(picked);
                },
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'วันที่ใบกำกับภาษี (ภ.พ.30)',
                    border: const OutlineInputBorder(),
                    fillColor: Colors.white,
                    filled: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    prefixIcon: const Icon(Icons.event_note, size: 20, color: Colors.indigo),
                    suffixIcon: taxInvoiceDate == null
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            tooltip: 'ล้างวันที่ใบกำกับ',
                            onPressed: () => onTaxInvoiceDateChanged(null),
                          ),
                  ),
                  child: Text(
                    taxInvoiceDate != null
                        ? DateFormat('dd/MM/yyyy').format(taxInvoiceDate!)
                        : 'ยังไม่ระบุ',
                    style: TextStyle(
                      color: taxInvoiceDate != null ? Colors.indigo.shade900 : Colors.grey,
                      fontWeight: taxInvoiceDate != null ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: CheckboxListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                tileColor: isDisallowedVat ? Colors.red.shade50 : Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4),
                  side: BorderSide(
                    color: isDisallowedVat ? Colors.red.shade300 : Colors.grey.shade400,
                  ),
                ),
                title: const Text('ภาษีซื้อต้องห้าม (ม.82/5)',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                value: isDisallowedVat,
                onChanged: (v) => onDisallowedVatChanged(v ?? false),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
