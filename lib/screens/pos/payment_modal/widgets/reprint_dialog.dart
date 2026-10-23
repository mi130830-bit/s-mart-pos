import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';

import '../../../../models/order_item.dart';
import '../../../../models/customer.dart';
import '../../../../models/payment_record.dart';
import '../../../../services/printing/receipt_service.dart';
import '../../../../widgets/common/barcode_listener_wrapper.dart';

import '../../../../services/tax_invoice_service.dart';

/// Post-checkout dialog that lets the cashier reprint the receipt
/// (80mm thermal or A5 cash bill) or dismiss.
///
/// All business logic lives in [PaymentModalControllerMixin].
/// This widget is Pure UI — only receives data and callbacks via constructor.
///
/// [onBarcodeScanned] fires if the cashier scans a new product barcode
/// while this dialog is open. The controller handles forwarding to POS.
class ReprintDialog extends StatelessWidget {
  final int orderId;
  final List<OrderItem> items;
  final Customer? customer;
  final double total;
  final double discount;
  final double grandTotal;
  final double received;
  final double change;
  final List<PaymentRecord> payments;
  final String cashierName;
  final ReceiptService receiptService;

  /// Called when the cashier scans a barcode while the dialog is open.
  /// The controller closes the dialog and forwards the barcode to POS.
  final void Function(String barcode, BuildContext ctx)? onBarcodeScanned;

  final String? remark;

  const ReprintDialog({
    super.key,
    required this.orderId,
    required this.items,
    required this.customer,
    required this.total,
    required this.discount,
    required this.grandTotal,
    required this.received,
    required this.change,
    required this.payments,
    required this.cashierName,
    required this.receiptService,
    this.remark,
    this.onBarcodeScanned,
  });

  void _print80mm(BuildContext ctx) {
    final String effectiveRemark = (remark != null && remark!.trim().isNotEmpty)
        ? '${remark!.trim()} (สำเนา)'
        : 'ใบเสร็จรับเงิน (สำเนา)';

    receiptService.printReceipt(
      orderId: orderId,
      items: items,
      customer: customer,
      total: total,
      discount: discount,
      grandTotal: grandTotal,
      received: received,
      change: change,
      payments: payments,
      cashierName: cashierName,
      remark: effectiveRemark,
    );
    Navigator.pop(ctx);
  }

  void _printA5(BuildContext ctx) {
    final String effectiveRemark = (remark != null && remark!.trim().isNotEmpty)
        ? '${remark!.trim()} (สำเนา)'
        : 'ใบเสร็จรับเงิน (สำเนา)';

    receiptService.printReceipt(
      orderId: orderId,
      items: items,
      customer: customer,
      total: total,
      discount: discount,
      grandTotal: grandTotal,
      received: received,
      change: change,
      payments: payments,
      cashierName: cashierName,
      remark: effectiveRemark,
      pageFormatOverride: PdfPageFormat.a5,
      useCashBillSettings: true,
    );
    Navigator.pop(ctx);
  }

  Future<String?> _confirmDocChoice(BuildContext ctx, String? invoiceNum) async {
    return showDialog<String>(
      context: ctx,
      builder: (c) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.print, color: Colors.indigo),
            SizedBox(width: 8),
            Text('เลือกรูปแบบใบกำกับภาษี'),
          ],
        ),
        content: Text(
          'บิลนี้ออกใบกำกับภาษีเลขที่ ${invoiceNum ?? "-"} ไปแล้ว\n'
          'คุณต้องการพิมพ์แบบใด?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, 'CANCEL'),
            child: const Text('ยกเลิก'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(c, 'COPY'),
            child: const Text('[ สำเนา / COPY ]'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo),
            onPressed: () => Navigator.pop(c, 'ORIGINAL'),
            child: const Text('[ ต้นฉบับ / ORIGINAL ]',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _printTaxInvoiceA4(BuildContext ctx) async {
    final effectiveCustomer = customer ??
        Customer(
          id: 0,
          memberCode: '-',
          firstName: 'ลูกค้าทั่วไป (สด)',
          currentPoints: 0,
        );

    final taxInv = await TaxInvoiceService().getTaxInvoiceByOrderId(orderId);
    final String? invoiceNum = taxInv?.invoiceNumber;
    bool isCopy = taxInv != null;

    if (isCopy) {
      if (!ctx.mounted) return;
      final docChoice = await _confirmDocChoice(ctx, invoiceNum);
      if (docChoice == null || docChoice == 'CANCEL') return;
      isCopy = (docChoice == 'COPY');
    }

    Customer effCustomer = effectiveCustomer;
    if (taxInv != null) {
      effCustomer = effCustomer.copyWith(
        firstName: taxInv.customerName.isNotEmpty
            ? taxInv.customerName
            : effCustomer.firstName,
        taxId: (effCustomer.taxId?.trim().isNotEmpty == true)
            ? effCustomer.taxId
            : taxInv.customerTaxId,
        address: (effCustomer.address?.trim().isNotEmpty == true)
            ? effCustomer.address
            : taxInv.customerAddress,
        branch: taxInv.customerBranch.isNotEmpty
            ? taxInv.customerBranch
            : effCustomer.branch,
        phone: (effCustomer.phone?.trim().isNotEmpty == true)
            ? effCustomer.phone
            : taxInv.customerPhone,
      );
    }

    receiptService.printTaxInvoice(
      orderId: orderId,
      items: items,
      total: total,
      discount: discount,
      grandTotal: grandTotal,
      vatRate: 7.0,
      customer: effCustomer,
      pageFormatOverride: PdfPageFormat.a4,
      cashierName: cashierName,
      remark: remark,
      isCopy: isCopy,
      invoiceNumberOverride: invoiceNum,
    );
    if (ctx.mounted) Navigator.pop(ctx);
  }

  Future<void> _printTaxInvoiceA5(BuildContext ctx) async {
    final effectiveCustomer = customer ??
        Customer(
          id: 0,
          memberCode: '-',
          firstName: 'ลูกค้าทั่วไป (สด)',
          currentPoints: 0,
        );

    final taxInv = await TaxInvoiceService().getTaxInvoiceByOrderId(orderId);
    final String? invoiceNum = taxInv?.invoiceNumber;
    bool isCopy = taxInv != null;

    if (isCopy) {
      if (!ctx.mounted) return;
      final docChoice = await _confirmDocChoice(ctx, invoiceNum);
      if (docChoice == null || docChoice == 'CANCEL') return;
      isCopy = (docChoice == 'COPY');
    }

    Customer effCustomer = effectiveCustomer;
    if (taxInv != null) {
      effCustomer = effCustomer.copyWith(
        firstName: taxInv.customerName.isNotEmpty
            ? taxInv.customerName
            : effCustomer.firstName,
        taxId: (effCustomer.taxId?.trim().isNotEmpty == true)
            ? effCustomer.taxId
            : taxInv.customerTaxId,
        address: (effCustomer.address?.trim().isNotEmpty == true)
            ? effCustomer.address
            : taxInv.customerAddress,
        branch: taxInv.customerBranch.isNotEmpty
            ? taxInv.customerBranch
            : effCustomer.branch,
        phone: (effCustomer.phone?.trim().isNotEmpty == true)
            ? effCustomer.phone
            : taxInv.customerPhone,
      );
    }

    receiptService.printTaxInvoice(
      orderId: orderId,
      items: items,
      total: total,
      discount: discount,
      grandTotal: grandTotal,
      vatRate: 7.0,
      customer: effCustomer,
      pageFormatOverride: const PdfPageFormat(
        148 * PdfPageFormat.mm,
        210 * PdfPageFormat.mm,
        marginAll: 0,
      ),
      cashierName: cashierName,
      remark: remark,
      isCopy: isCopy,
      invoiceNumberOverride: invoiceNum,
    );
    if (ctx.mounted) Navigator.pop(ctx);
  }

  @override
  Widget build(BuildContext context) {
    return BarcodeListenerWrapper(
      onBarcodeScanned: (scannedCode) {
        Navigator.of(context).pop();
        onBarcodeScanned?.call(scannedCode, context);
      },
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.print, color: Colors.blue, size: 28),
            SizedBox(width: 10),
            Text('พิมพ์เอกสารซ้ำหรือไม่?'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
                'เลือกพิมพ์สลิป, บิลเงินสด หรือใบกำกับภาษีเต็มรูป (A4 / A5) ได้ทันที:'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.receipt_long, size: 18),
                  label: const Text('สลิป 80มม.'),
                  onPressed: () => _print80mm(context),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.description, size: 18),
                  label: const Text('บิลเงินสด A5'),
                  onPressed: () => _printA5(context),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue.shade700,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.picture_as_pdf, size: 18),
                  label: const Text('ใบกำกับภาษี A4'),
                  onPressed: () => _printTaxInvoiceA4(context),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.teal.shade700,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.picture_as_pdf, size: 18),
                  label: const Text('ใบกำกับภาษี A5'),
                  onPressed: () => _printTaxInvoiceA5(context),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.qr_code_scanner,
                    size: 14, color: Colors.grey.shade500),
                const SizedBox(width: 4),
                Text(
                  'หรือสแกนบาร์โค้ดสินค้าถัดไปเพื่อเริ่มขายต่อทันที',
                  style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                      fontStyle: FontStyle.italic),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.grey.shade700),
            onPressed: () => Navigator.pop(context),
            child: const Text('ปิด (ไม่พิมพ์)'),
          ),
        ],
      ),
    );
  }
}
