import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../../../models/customer.dart';
import '../../../../models/order_item.dart';
import '../../../../repositories/customer_repository.dart';
import '../../../../repositories/sales_repository.dart';
import '../../../../services/printing/handlers/delivery_note_handler.dart';
import '../../../../services/printing/handlers/tax_invoice_handler.dart';

/// Dialog แสดงบิลลูกหนี้แบบ PDF Preview (ใบส่งของ + ลายเซ็นลูกค้า) พร้อมปุ่มออกใบกำกับภาษี
Future<void> showOrderDetailDialog({
  required BuildContext context,
  required int orderId,
  required SalesRepository salesRepo,
}) async {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => const Center(child: CircularProgressIndicator()),
  );

  final result = await salesRepo.getOrderWithItems(orderId);
  if (!context.mounted) return;
  Navigator.pop(context); // Close Loading

  if (result == null) return;

  final items = result['items'] as List<OrderItem>;
  final order = result['order'];
  final dt = DateTime.parse(order['createdAt'].toString());
  final dateFormat = DateFormat('dd/MM/yyyy HH:mm');

  final int cid = int.tryParse(order['customerId']?.toString() ?? '') ?? 0;
  final Customer? fetchedCust =
      cid > 0 ? await CustomerRepository().getCustomerById(cid) : null;
  final Customer cust = fetchedCust ??
      Customer(
        id: cid,
        memberCode: '',
        currentPoints: 0,
        firstName: order['firstName']?.toString() ?? 'ลูกค้าทั่วไป',
        lastName: order['lastName']?.toString(),
        phone: order['phone']?.toString(),
        address: order['address']?.toString() ?? '',
      );

  if (!context.mounted) return;

  final discount =
      double.tryParse(order['discount']?.toString() ?? '') ?? 0.0;
  final remark = order['notes']?.toString() ?? order['note']?.toString();

  showDialog(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: SizedBox(
        width: 900,
        height: 760,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.indigo.shade50,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(12)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.picture_as_pdf, color: Colors.indigo),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'บิลลูกหนี้ #$orderId  (${dateFormat.format(dt)})',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.indigo,
                      ),
                    ),
                  ),
                  ElevatedButton.icon(
                    style:
                        ElevatedButton.styleFrom(backgroundColor: Colors.indigo),
                    icon: const Icon(Icons.receipt_long,
                        size: 18, color: Colors.white),
                    label: const Text(
                      'ออก/พิมพ์ ใบส่งของ/ใบกำกับภาษี',
                      style: TextStyle(color: Colors.white),
                    ),
                    onPressed: () async {
                      if (!ctx.mounted) return;
                      await TaxInvoiceHandler.issueOrPrintOrderTaxInvoice(
                        ctx,
                        orderId: orderId,
                        items: items,
                        orderData: order,
                        customer: cust,
                        pageFormat: PdfPageFormat.a4,
                        forceCreditHeader: true,
                      );
                    },
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'ปิด',
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PdfPreview(
                allowPrinting: true,
                allowSharing: true,
                canChangeOrientation: false,
                canChangePageFormat: false,
                pdfFileName: 'bill_$orderId.pdf',
                build: (format) => DeliveryNoteHandler.generateDeliveryNoteData(
                  orderId: orderId,
                  items: items,
                  customer: cust,
                  discount: discount,
                  remark: remark,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
