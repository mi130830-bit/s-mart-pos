import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';

import '../../../models/customer.dart';
import '../../../models/order_item.dart';
import '../../../repositories/customer_repository.dart';
import '../../../repositories/sales_repository.dart';
import '../../../services/printing/receipt_service.dart';
import '../../../services/tax_invoice_service.dart';

/// Dialog เลือกประเภทเอกสารแล้วพิมพ์ซ้ำบิลขาย
Future<void> showReprintOrderDialog({
  required BuildContext context,
  required Map<String, dynamic> orderRow,
  required SalesRepository salesRepo,
}) async {
  if (orderRow['type'] == 'DEBT_PAYMENT') return;
  if (!context.mounted) return;

  final orderId = int.tryParse(orderRow['id'].toString()) ?? 0;

  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('เลือกประเภทเอกสาร'),
      children: [
        _printOption(ctx, 'SLIP', Icons.receipt, Colors.green,
            '1. สลิป 80mm/58mm (Thermal)'),
        const Divider(),
        _printOption(ctx, 'RECEIPT_A4', Icons.description, Colors.blue,
            '2. บิลเงินสด A4 (เต็มแผ่น)'),
        _printOption(ctx, 'RECEIPT_A5', Icons.description, Colors.blue,
            '3. บิลเงินสด A5 (ครึ่งแผ่น)'),
        const Divider(),
        _printOption(ctx, 'DELIVERY_A4', Icons.local_shipping, Colors.orange,
            '4. ใบส่งของ A4'),
        _printOption(ctx, 'DELIVERY_A5', Icons.local_shipping, Colors.orange,
            '5. ใบส่งของ A5'),
        const Divider(),
        _printOption(ctx, 'TAX_INVOICE_A4', Icons.receipt_long, Colors.indigo,
            '6. ใบกำกับภาษี A4 (เต็มแผ่น)'),
        _printOption(ctx, 'TAX_INVOICE_A5', Icons.receipt_long, Colors.indigo,
            '7. ใบกำกับภาษี A5 (ครึ่งแผ่น)'),
        _printOption(ctx, 'PREVIEW_TAX_INVOICE', Icons.visibility, Colors.purple,
            '8. ดูตัวอย่าง / บันทึก PDF ใบกำกับภาษี'),
        const Divider(),
        _printOption(ctx, 'SAVE_RECEIPT_PDF', Icons.picture_as_pdf, Colors.red,
            '9. ดาวน์โหลดบิลเงินสด (PDF)'),
        _printOption(ctx, 'SAVE_DELIVERY_PDF', Icons.picture_as_pdf,
            Colors.red, '10. ดาวน์โหลดใบส่งของ (PDF)'),
      ],
    ),
  );

  if (choice == null || !context.mounted) return;

  final result = await salesRepo.getOrderWithItems(orderId);
  if (result == null) return;

  final order = result['order'] as Map<String, dynamic>;
  final items = (result['items'] as List<OrderItem>?) ?? [];

  final cid = int.tryParse(order['customerId']?.toString() ?? '0') ?? 0;
  Customer customer;
  if (cid > 0) {
    final real = await CustomerRepository().getCustomerById(cid);
    customer = real ??
        Customer.fromJson({
          'id': cid,
          'firstName': order['firstName'] ?? 'ลูกค้าทั่วไป (สด)',
          'lastName': order['lastName'] ?? '',
          'phone': order['phone'] ?? '',
          'address': order['address'] ?? '',
        });
  } else {
    customer = Customer.fromJson({
      'id': 0,
      'firstName': order['firstName'] ?? 'ลูกค้าทั่วไป (สด)',
      'lastName': order['lastName'] ?? '',
      'phone': order['phone'] ?? '',
      'address': order['address'] ?? '',
    });
  }

  final String? orderNote =
      order['notes']?.toString() ?? order['note']?.toString();

  if (choice == 'SLIP') {
    await ReceiptService().printReceipt(
      orderId: orderId,
      items: items,
      total: double.tryParse(order['total'].toString()) ?? 0,
      grandTotal: double.tryParse(order['grandTotal'].toString()) ?? 0,
      received: double.tryParse(order['received'].toString()) ?? 0,
      change: double.tryParse(order['changeAmount'].toString()) ?? 0,
      customer: customer,
      isPreview: false,
      useCashBillSettings: false,
      remark: orderNote,
    );
  } else if (choice == 'RECEIPT_A4' || choice == 'RECEIPT_A5') {
    await ReceiptService().printReceipt(
      orderId: orderId,
      items: items,
      total: double.tryParse(order['total'].toString()) ?? 0,
      grandTotal: double.tryParse(order['grandTotal'].toString()) ?? 0,
      received: double.tryParse(order['received'].toString()) ?? 0,
      change: double.tryParse(order['changeAmount'].toString()) ?? 0,
      customer: customer,
      isPreview: false,
      useCashBillSettings: true,
      pageFormatOverride:
          choice == 'RECEIPT_A4' ? PdfPageFormat.a4 : null,
      remark: orderNote,
    );
  } else if (choice == 'DELIVERY_A4' || choice == 'DELIVERY_A5') {
    await ReceiptService().printDeliveryNote(
      orderId: orderId,
      items: items,
      customer: customer,
      discount: double.tryParse(order['discount'].toString()) ?? 0.0,
      isPreview: false,
      pageFormatOverride: choice == 'DELIVERY_A4' ? PdfPageFormat.a4 : null,
      remark: orderNote,
    );
  } else if (choice == 'TAX_INVOICE_A4' ||
      choice == 'TAX_INVOICE_A5' ||
      choice == 'PREVIEW_TAX_INVOICE') {
    TaxInvoiceRecord? taxInv =
        await TaxInvoiceService().getTaxInvoiceByOrderId(orderId);

    if (taxInv != null && taxInv.status == 'PENDING') {
      if (!context.mounted) return;
      final bool? doApprove = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.approval, color: Colors.indigo),
              SizedBox(width: 8),
              Text('อนุมัติออกใบกำกับภาษี'),
            ],
          ),
          content: Text(
            'บิลนี้มีคำขอใบกำกับภาษีรออนุมัติอยู่\n'
            'ลูกค้า: ${taxInv?.customerName}\n'
            'ต้องการอนุมัติและรันเลขที่ใบกำกับภาษีจริงและสั่งพิมพ์เลยหรือไม่?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ยกเลิก'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo),
              child: const Text('อนุมัติ & สั่งพิมพ์',
                  style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );

      if (doApprove == true) {
        taxInv = await TaxInvoiceService().approvePendingTaxInvoice(taxInv.id!);
      } else {
        return;
      }
    }

    final String? invoiceNum = taxInv?.invoiceNumber;
    bool isCopy = taxInv != null && taxInv.status == 'COMPLETED';

    if (isCopy) {
      if (!context.mounted) return;
      final docChoice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.print, color: Colors.indigo),
              SizedBox(width: 8),
              Text('เลือกรูปแบบใบกำกับภาษี'),
            ],
          ),
          content: Text(
            'บิลนี้ออกใบกำกับภาษีเลขที่ $invoiceNum ไปแล้ว\n'
            'คุณต้องการพิมพ์แบบใด?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'CANCEL'),
              child: const Text('ยกเลิก'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, 'COPY'),
              child: const Text('[ สำเนา / COPY ]'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo),
              onPressed: () => Navigator.pop(ctx, 'ORIGINAL'),
              child: const Text('[ ต้นฉบับ / ORIGINAL ]',
                  style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );

      if (docChoice == null || docChoice == 'CANCEL') return;
      isCopy = (docChoice == 'COPY');
    }

    if (taxInv != null) {
      customer = customer.copyWith(
        firstName: taxInv.customerName.isNotEmpty
            ? taxInv.customerName
            : customer.firstName,
        taxId: (customer.taxId?.trim().isNotEmpty == true)
            ? customer.taxId
            : taxInv.customerTaxId,
        address: (customer.address?.trim().isNotEmpty == true)
            ? customer.address
            : taxInv.customerAddress,
        branch: taxInv.customerBranch.isNotEmpty
            ? taxInv.customerBranch
            : customer.branch,
        phone: (customer.phone?.trim().isNotEmpty == true)
            ? customer.phone
            : taxInv.customerPhone,
      );
    }

    if (choice == 'TAX_INVOICE_A4') {
      await ReceiptService().printTaxInvoice(
        orderId: orderId,
        items: items,
        total: double.tryParse(order['total'].toString()) ?? 0,
        discount: double.tryParse(order['discount'].toString()) ?? 0,
        grandTotal: double.tryParse(order['grandTotal'].toString()) ?? 0,
        vatRate: 7.0,
        customer: customer,
        pageFormatOverride: PdfPageFormat.a4,
        isPreview: false,
        remark: orderNote,
        isCopy: isCopy,
        invoiceNumberOverride: invoiceNum,
      );
    } else if (choice == 'TAX_INVOICE_A5') {
      await ReceiptService().printTaxInvoice(
        orderId: orderId,
        items: items,
        total: double.tryParse(order['total'].toString()) ?? 0,
        discount: double.tryParse(order['discount'].toString()) ?? 0,
        grandTotal: double.tryParse(order['grandTotal'].toString()) ?? 0,
        vatRate: 7.0,
        customer: customer,
        pageFormatOverride: const PdfPageFormat(
          148 * PdfPageFormat.mm,
          210 * PdfPageFormat.mm,
          marginAll: 0,
        ),
        isPreview: false,
        remark: orderNote,
        isCopy: isCopy,
        invoiceNumberOverride: invoiceNum,
      );
    } else if (choice == 'PREVIEW_TAX_INVOICE') {
      await ReceiptService().printTaxInvoice(
        orderId: orderId,
        items: items,
        total: double.tryParse(order['total'].toString()) ?? 0,
        discount: double.tryParse(order['discount'].toString()) ?? 0,
        grandTotal: double.tryParse(order['grandTotal'].toString()) ?? 0,
        vatRate: 7.0,
        customer: customer,
        pageFormatOverride: PdfPageFormat.a4,
        isPreview: true,
        remark: orderNote,
        isCopy: isCopy,
        invoiceNumberOverride: invoiceNum,
      );
    }
  } else if (choice == 'SAVE_RECEIPT_PDF') {
    await ReceiptService().printReceipt(
      orderId: orderId,
      items: items,
      total: double.tryParse(order['total'].toString()) ?? 0,
      grandTotal: double.tryParse(order['grandTotal'].toString()) ?? 0,
      received: double.tryParse(order['received'].toString()) ?? 0,
      change: double.tryParse(order['changeAmount'].toString()) ?? 0,
      customer: customer,
      isPreview: true,
      useCashBillSettings: true,
      remark: orderNote,
    );
  } else if (choice == 'SAVE_DELIVERY_PDF') {
    await ReceiptService().printDeliveryNote(
      orderId: orderId,
      items: items,
      customer: customer,
      discount: double.tryParse(order['discount'].toString()) ?? 0.0,
      isPreview: true,
      remark: orderNote,
    );
  }
}

/// Dialog เลือกรูปแบบแล้วพิมพ์ใบเสร็จชำระหนี้
Future<void> showPrintDebtPaymentDialog({
  required BuildContext context,
  required Map<String, dynamic> o,
  required CustomerRepository customerRepo,
}) async {
  final int id = int.tryParse(o['id'].toString()) ?? 0;
  final double amount = double.tryParse(o['amount'].toString()) ?? 0.0;
  final String customerName = o['customerName'] ?? 'ลูกค้าทั่วไป';
  final DateTime date =
      DateTime.tryParse(o['createdAt'].toString()) ?? DateTime.now();

  Customer customer = Customer(
    id: 0,
    firstName: customerName,
    lastName: '',
    currentPoints: 0,
    phone: '',
    address: '',
    memberCode: '',
  );

  int cid = 0;
  if (o.containsKey('customerId')) {
    cid = int.tryParse(o['customerId'].toString()) ?? 0;
  }
  if (cid > 0) {
    final realCustomer = await customerRepo.getCustomerById(cid);
    if (realCustomer != null) customer = realCustomer;
  }

  if (!context.mounted) return;

  await showDialog(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('เลือกรูปแบบใบเสร็จ (Select Format)'),
      children: [
        SimpleDialogOption(
          onPressed: () async {
            Navigator.pop(ctx);
            await ReceiptService().printDebtPayment(
              transactionId: id,
              customer: customer,
              amount: amount,
              date: date,
              paperSizeOverride: '80mm',
            );
          },
          child: const Padding(
            padding: EdgeInsets.symmetric(vertical: 8.0),
            child: Row(children: [
              Icon(Icons.receipt_long, color: Colors.blue),
              SizedBox(width: 10),
              Text('สลิปความร้อน (80mm)'),
            ]),
          ),
        ),
        SimpleDialogOption(
          onPressed: () async {
            Navigator.pop(ctx);
            await ReceiptService().printDebtPayment(
              transactionId: id,
              customer: customer,
              amount: amount,
              date: date,
              paperSizeOverride: 'A5',
            );
          },
          child: const Padding(
            padding: EdgeInsets.symmetric(vertical: 8.0),
            child: Row(children: [
              Icon(Icons.description, color: Colors.green),
              SizedBox(width: 10),
              Text('ใบเสร็จ A5'),
            ]),
          ),
        ),
      ],
    ),
  );
}

// ── Helper ────────────────────────────────────────────────────────────────────

SimpleDialogOption _printOption(
    BuildContext ctx, String value, IconData icon, Color color, String label) {
  return SimpleDialogOption(
    onPressed: () => Navigator.pop(ctx, value),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(children: [
        Icon(icon, color: color),
        const SizedBox(width: 12),
        Text(label, style: const TextStyle(fontSize: 16)),
      ]),
    ),
  );
}

/// Format currency
String fmtMoney(double v) => NumberFormat('#,##0.00').format(v);
