import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../../../models/customer.dart';
import '../../../models/order_item.dart';
import '../../../services/alert_service.dart';
import '../../../services/pdf/quotation_pdf.dart';
import '../../reports/dialogs/accounting_pack_preview.dart';

/// เปิดหน้าต่างสร้างและดูตัวอย่าง/พิมพ์ใบเสนอราคา (Quotation) จากรายการในตะกร้า POS
Future<void> showQuotationDialog(
  BuildContext context, {
  required List<OrderItem> items,
  required Customer? customer,
  required double discount,
  required double grandTotal,
  required bool includeVat,
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _QuotationDialog(
      items: items,
      customer: customer,
      discount: discount,
      grandTotal: grandTotal,
      includeVat: includeVat,
    ),
  );
}

class _QuotationDialog extends StatefulWidget {
  final List<OrderItem> items;
  final Customer? customer;
  final double discount;
  final double grandTotal;
  final bool includeVat;

  const _QuotationDialog({
    required this.items,
    required this.customer,
    required this.discount,
    required this.grandTotal,
    required this.includeVat,
  });

  @override
  State<_QuotationDialog> createState() => _QuotationDialogState();
}

class _QuotationDialogState extends State<_QuotationDialog> {
  late final TextEditingController _qtNoCtrl;
  late final TextEditingController _attnCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _addrCtrl;
  late final TextEditingController _taxIdCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _validDaysCtrl;
  late final TextEditingController _termCtrl;
  late final TextEditingController _remarkCtrl;
  late bool _includeVat;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _qtNoCtrl = TextEditingController(
        text: 'QT-${DateFormat('yyMMdd-HHmm').format(now)}');
    _attnCtrl = TextEditingController(
        text: 'คณะกรรมการจัดซื้อจัดจ้าง / ผู้มีอำนาจสั่งซื้อ');
    final c = widget.customer;
    final fullName = c != null
        ? (c.name.isNotEmpty
            ? c.name
            : '${c.firstName} ${c.lastName ?? ""}'.trim())
        : '';
    _nameCtrl = TextEditingController(
        text: fullName.isNotEmpty
            ? fullName
            : 'องค์การบริหารส่วนตำบลท่าข้าม / ลูกค้า');
    _addrCtrl = TextEditingController(text: c?.address ?? '');
    _taxIdCtrl =
        TextEditingController(text: c?.taxId ?? c?.nationalId ?? '');
    _phoneCtrl = TextEditingController(text: c?.phone ?? '');
    _validDaysCtrl = TextEditingController(text: '30');
    _termCtrl = TextEditingController(text: 'เครดิต 30 วัน / เงินสด');
    _remarkCtrl = TextEditingController(
        text: 'ราคานี้รวมภาษีมูลค่าเพิ่ม 7% แล้ว');
    _includeVat = widget.includeVat;
  }

  @override
  void dispose() {
    _qtNoCtrl.dispose();
    _attnCtrl.dispose();
    _nameCtrl.dispose();
    _addrCtrl.dispose();
    _taxIdCtrl.dispose();
    _phoneCtrl.dispose();
    _validDaysCtrl.dispose();
    _termCtrl.dispose();
    _remarkCtrl.dispose();
    super.dispose();
  }

  Future<void> _generate({required bool previewOnly}) async {
    setState(() => _busy = true);
    try {
      final qtNo = _qtNoCtrl.text.trim().isEmpty
          ? 'QT-${DateFormat('yyMMdd').format(DateTime.now())}'
          : _qtNoCtrl.text.trim();
      final bytes = await QuotationPdfGenerator().generate(
        quotationNo: qtNo,
        issueDate: DateTime.now(),
        validDays: int.tryParse(_validDaysCtrl.text.trim()) ?? 30,
        paymentTerm: _termCtrl.text.trim(),
        customerName: _nameCtrl.text.trim(),
        customerAddress: _addrCtrl.text.trim(),
        customerTaxId: _taxIdCtrl.text.trim(),
        customerPhone: _phoneCtrl.text.trim(),
        attentionTo: _attnCtrl.text.trim(),
        items: widget.items,
        discount: widget.discount,
        grandTotal: widget.grandTotal,
        includeVat: _includeVat,
        remark: _remarkCtrl.text.trim(),
      );

      if (!mounted) return;
      if (previewOnly) {
        await showAccountingPackPreview(
          context,
          bytes: bytes,
          title: 'ตัวอย่างใบเสนอราคา ($qtNo)',
        );
      } else {
        await Printing.layoutPdf(
          name: 'ใบเสนอราคา_$qtNo.pdf',
          onLayout: (_) => bytes,
        );
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'สร้างใบเสนอราคาไม่สำเร็จ: $e',
          type: 'error',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final numFmt = NumberFormat('#,##0.00');
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.request_quote_outlined, color: Colors.indigo),
          SizedBox(width: 8),
          Text('ออกใบเสนอราคา (Quotation มาตรฐาน อบต./บริษัท)'),
        ],
      ),
      content: SizedBox(
        width: 680,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _qtNoCtrl,
                      decoration: const InputDecoration(
                        labelText: 'เลขที่ใบเสนอราคา',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 120,
                    child: TextField(
                      controller: _validDaysCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'ยืนราคา (วัน)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _termCtrl,
                      decoration: const InputDecoration(
                        labelText: 'เงื่อนไขชำระเงิน',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _attnCtrl,
                decoration: const InputDecoration(
                  labelText: 'เรียน (เช่น นายก อบต. / คณะกรรมการจัดซื้อ)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'ชื่อหน่วยงาน / บริษัท / ลูกค้า *',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _taxIdCtrl,
                      decoration: const InputDecoration(
                        labelText: 'เลขประจำตัวผู้เสียภาษี (13 หลัก)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _addrCtrl,
                      decoration: const InputDecoration(
                        labelText: 'ที่อยู่หน่วยงาน / ลูกค้า',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _phoneCtrl,
                      decoration: const InputDecoration(
                        labelText: 'เบอร์โทรศัพท์',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _remarkCtrl,
                decoration: const InputDecoration(
                  labelText: 'หมายเหตุท้ายใบเสนอราคา',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('แสดงแยกภาษีมูลค่าเพิ่ม (VAT 7%) ในใบเสนอราคา',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                value: _includeVat,
                onChanged: (v) => setState(() => _includeVat = v),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.indigo.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('จำนวนรายการในตะกร้า: ${widget.items.length} รายการ',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      'ยอดเสนอราคารวมสุทธิ: ฿${numFmt.format(widget.grandTotal)}',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: Colors.indigo),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('ปิด'),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.visibility_outlined),
          label: const Text('ดูตัวอย่าง (Preview)'),
          onPressed: _busy ? null : () => _generate(previewOnly: true),
        ),
        ElevatedButton.icon(
          icon: const Icon(Icons.print),
          label: const Text('พิมพ์ใบเสนอราคา'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.indigo,
            foregroundColor: Colors.white,
          ),
          onPressed: _busy ? null : () => _generate(previewOnly: false),
        ),
      ],
    );
  }
}
