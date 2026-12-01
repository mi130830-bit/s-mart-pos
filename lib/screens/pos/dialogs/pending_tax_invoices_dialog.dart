import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';

import '../../../models/customer.dart';
import '../../../models/order_item.dart';
import '../../../repositories/sales_repository.dart';
import '../../../services/printing/receipt_service.dart';
import '../../../services/order_signature_service.dart';
import '../../../services/tax_invoice_service.dart';
import '../../../services/alert_service.dart';
import '../../../utils/snackbar_utils.dart';

/// หน้าต่างจัดการและอนุมัติคำขอออกใบกำกับภาษีเต็มรูป (สำหรับ Admin / เจ้าของร้าน)
class PendingTaxInvoicesDialog extends StatefulWidget {
  const PendingTaxInvoicesDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog(
      context: context,
      builder: (_) => const PendingTaxInvoicesDialog(),
    );
  }

  @override
  State<PendingTaxInvoicesDialog> createState() =>
      _PendingTaxInvoicesDialogState();
}

class _PendingTaxInvoicesDialogState extends State<PendingTaxInvoicesDialog> {
  final TaxInvoiceService _taxInvoiceService = TaxInvoiceService();
  final SalesRepository _salesRepo = SalesRepository();
  final ReceiptService _receiptService = ReceiptService();

  List<TaxInvoiceRecord> _pendingList = [];
  bool _isLoading = true;
  String? _processingId;
  String _nextPreviewNumber = '';

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final list = await _taxInvoiceService.getPendingTaxInvoices();
      final nextData = await _taxInvoiceService.peekNextInvoiceNumber();
      if (mounted) {
        setState(() {
          _pendingList = list;
          _nextPreviewNumber = nextData['displayText'] ?? '';
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _approveAndPrint(
      TaxInvoiceRecord item, String selectedFormat) async {
    setState(() => _processingId = item.id.toString());
    try {
      // 1. อนุมัติและรันเลขที่จริงจากฐานข้อมูล
      final approvedRecord =
          await _taxInvoiceService.approvePendingTaxInvoice(item.id!);
      if (approvedRecord == null) {
        throw Exception('ไม่สามารถบันทึกอนุมัติเลขที่ใบกำกับภาษีได้');
      }

      // 2. ดึงรายการสินค้าของบิล
      final orderResult =
          await _salesRepo.getOrderWithItems(item.orderId ?? 0);
      final items = (orderResult?['items'] as List<OrderItem>?) ?? [];
      final order = orderResult?['order'] as Map<String, dynamic>?;

      final double total =
          double.tryParse(order?['total']?.toString() ?? '') ??
              item.grandTotal;
      final double discount =
          double.tryParse(order?['discount']?.toString() ?? '') ?? 0.0;

      // สร้างอ็อบเจ็กต์ Customer สำหรับพิมพ์
      final customer = Customer(
        id: item.customerId ?? 0,
        memberCode: '-',
        firstName: item.customerName,
        taxId: item.customerTaxId,
        address: item.customerAddress,
        phone: item.customerPhone,
        branch: item.customerBranch,
        currentPoints: 0,
      );

      final bool isCredit = await OrderSignatureService().isOrderCreditSale(
        item.orderId ?? 0,
        orderRow: order,
      );

      // 3. สั่งพิมพ์เอกสาร
      await _receiptService.printTaxInvoice(
        orderId: item.orderId ?? 0,
        items: items,
        total: total,
        discount: discount,
        grandTotal: item.grandTotal,
        vatRate: item.vatRate,
        customer: customer,
        pageFormatOverride:
            selectedFormat == 'a5' ? PdfPageFormat.a5 : PdfPageFormat.a4,
        cashierName: item.cashierName,
        remark: item.remark,
        isCopy: false,
        isCreditSale: isCredit,
        invoiceNumberOverride: approvedRecord.invoiceNumber,
        issuedAt: approvedRecord.createdAt,
      );

      if (mounted) {
        SnackbarUtils.showLeft(
          context,
          '✅ อนุมัติและสั่งพิมพ์ ${approvedRecord.invoiceNumber} เรียบร้อย',
        );
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'เกิดข้อผิดพลาดในการอนุมัติ: $e',
          type: 'error',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _processingId = null);
        await _loadData();
      }
    }
  }

  Future<void> _cancelRequest(TaxInvoiceRecord item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันยกเลิกคำขอ'),
        content: Text(
            'ต้องการยกเลิกคำขอใบกำกับภาษีของบิล #${item.orderId} (${item.customerName}) ใช่หรือไม่?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ไม่ใช่'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ยกเลิกคำขอ',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _processingId = item.id.toString());
    try {
      await _taxInvoiceService.cancelTaxInvoice(item.id!);
      if (mounted) {
        SnackbarUtils.showLeft(context, 'ยกเลิกคำขอเรียบร้อยแล้ว');
      }
    } finally {
      if (mounted) {
        setState(() => _processingId = null);
        await _loadData();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final moneyFmt = NumberFormat('#,##0.00');

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 850,
        height: 600,
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Title Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.indigo.shade50,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.receipt_long,
                          color: Colors.indigo, size: 28),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'คำขอออกใบกำกับภาษีเต็มรูป (รออนุมัติ)',
                          style: TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        if (_nextPreviewNumber.isNotEmpty)
                          Text(
                            'เลขที่ถัดไปที่จะออก: $_nextPreviewNumber',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.indigo.shade700,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const Divider(height: 24),

            // Content Body
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _pendingList.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.assignment_turned_in_outlined,
                                  size: 64, color: Colors.grey.shade400),
                              const SizedBox(height: 12),
                              const Text(
                                'ไม่มีคำขอใบกำกับภาษีที่ค้างอนุมัติ',
                                style:
                                    TextStyle(fontSize: 16, color: Colors.grey),
                              ),
                            ],
                          ),
                        )
                      : ListView.separated(
                          itemCount: _pendingList.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 12),
                          itemBuilder: (ctx, index) {
                            final item = _pendingList[index];
                            final isProcessing =
                                _processingId == item.id.toString();

                            return _PendingInvoiceCard(
                              item: item,
                              moneyFmt: moneyFmt,
                              isProcessing: isProcessing,
                              onApprove: (format) =>
                                  _approveAndPrint(item, format),
                              onCancel: () => _cancelRequest(item),
                            );
                          },
                        ),
            ),

            const Divider(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'ค้างอนุมัติทั้งหมด: ${_pendingList.length} รายการ',
                  style: TextStyle(
                      color: Colors.grey.shade700, fontWeight: FontWeight.bold),
                ),
                ElevatedButton.icon(
                  onPressed: _loadData,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('รีเฟรช'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.grey.shade100,
                    foregroundColor: Colors.black87,
                    elevation: 0,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingInvoiceCard extends StatefulWidget {
  final TaxInvoiceRecord item;
  final NumberFormat moneyFmt;
  final bool isProcessing;
  final ValueChanged<String> onApprove;
  final VoidCallback onCancel;

  const _PendingInvoiceCard({
    required this.item,
    required this.moneyFmt,
    required this.isProcessing,
    required this.onApprove,
    required this.onCancel,
  });

  @override
  State<_PendingInvoiceCard> createState() => _PendingInvoiceCardState();
}

class _PendingInvoiceCardState extends State<_PendingInvoiceCard> {
  late String _format;

  @override
  void initState() {
    super.initState();
    _format = widget.item.paperFormat.toLowerCase() == 'a5' ? 'a5' : 'a4';
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final createdStr = item.createdAt != null
        ? DateFormat('dd/MM/yyyy HH:mm').format(item.createdAt!)
        : '-';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.amber.shade300, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.amber.withValues(alpha: 0.05),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.indigo.shade50,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.indigo.shade200),
                    ),
                    child: Text(
                      'บิล #${item.orderId}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.indigo.shade900,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    item.customerName,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              Text(
                'ยอดรวม: ฿${widget.moneyFmt.format(item.grandTotal)}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.green,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'เลขภาษี 13 หลัก: ${item.customerTaxId ?? '-'}  |  สาขา: ${item.customerBranch}',
                      style: TextStyle(
                          fontSize: 13, color: Colors.grey.shade700),
                    ),
                    if (item.customerAddress != null &&
                        item.customerAddress!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          'ที่อยู่: ${item.customerAddress}',
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade600),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      'ผู้ขอ: ${item.cashierName ?? 'พนักงาน'}  •  เวลา: $createdStr',
                      style: TextStyle(
                          fontSize: 12, color: Colors.grey.shade500),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              // เลือกขนาดกระดาษ
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ChoiceChip(
                    label: const Text('A4'),
                    selected: _format == 'a4',
                    onSelected: (val) {
                      if (val) setState(() => _format = 'a4');
                    },
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('A5'),
                    selected: _format == 'a5',
                    onSelected: (val) {
                      if (val) setState(() => _format = 'a5');
                    },
                  ),
                ],
              ),
              const SizedBox(width: 16),
              // ปุ่มคำสั่ง
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    tooltip: 'ยกเลิกคำขอ',
                    onPressed: widget.isProcessing ? null : widget.onCancel,
                  ),
                  const SizedBox(width: 4),
                  ElevatedButton.icon(
                    onPressed: widget.isProcessing
                        ? null
                        : () => widget.onApprove(_format),
                    icon: widget.isProcessing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.print, size: 18),
                    label: const Text('อนุมัติ & สั่งพิมพ์'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.indigo,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
