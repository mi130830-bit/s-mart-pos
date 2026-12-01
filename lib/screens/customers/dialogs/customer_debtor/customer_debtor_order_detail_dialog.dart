import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';

import '../../../../models/customer.dart';
import '../../../../models/order_item.dart';
import '../../../../repositories/customer_repository.dart';
import '../../../../repositories/sales_repository.dart';
import '../../../../services/printing/handlers/tax_invoice_handler.dart';
import '../../../../services/printing/receipt_service.dart';

/// Dialog แสดงรายละเอียดบิล (Order Items + Returns)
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
  final returns = (result['returns'] as List<OrderItem>?) ?? [];
  final order = result['order'];
  final dt = DateTime.parse(order['createdAt'].toString());
  final moneyFormat = NumberFormat('#,##0.00');
  final dateFormat = DateFormat('dd/MM/yyyy HH:mm');

  Future<Customer> loadOrderCustomer() async {
    final int cid =
        int.tryParse(order['customerId']?.toString() ?? '') ?? 0;
    Customer? cust =
        cid > 0 ? await CustomerRepository().getCustomerById(cid) : null;
    return cust ??
        Customer(
          id: cid,
          memberCode: '',
          currentPoints: 0,
          firstName: order['firstName']?.toString() ?? 'ลูกค้าทั่วไป',
          lastName: order['lastName']?.toString(),
          phone: order['phone']?.toString(),
          address: order['address']?.toString() ?? '',
        );
  }

  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        'รายละเอียดบิล #$orderId\n${dateFormat.format(dt)}',
        textAlign: TextAlign.center,
      ),
      content: SizedBox(
        width: 450,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  ...items.map((item) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(item.productName),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                '${item.quantity} x ${moneyFormat.format(item.price.toDouble())}'),
                            if (item.discount.toDouble() > 0)
                              Text(
                                'ส่วนลด: -${moneyFormat.format(item.discount.toDouble())}',
                                style: const TextStyle(
                                    color: Colors.red, fontSize: 12),
                              ),
                          ],
                        ),
                        trailing: Text(
                          moneyFormat.format(item.total.toDouble()),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      )),
                  if (returns.isNotEmpty) ...[
                    const Divider(),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8.0),
                      child: Text('รายการคืนสินค้า / ส่วนลด',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, color: Colors.red)),
                    ),
                    ...returns.map((item) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(item.productName,
                              style: const TextStyle(color: Colors.red)),
                          subtitle: Text(
                              '${item.quantity} x ${moneyFormat.format(item.price.toDouble())}',
                              style: const TextStyle(color: Colors.red)),
                          trailing: Text(
                            moneyFormat.format(item.total.toDouble()),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, color: Colors.red),
                          ),
                        )),
                  ],
                ],
              ),
            ),
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('ยอดรวมสุทธิ',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              trailing: Text(
                '฿${moneyFormat.format(double.tryParse(order['grandTotal'].toString()) ?? 0)}',
                style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Colors.blue),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.local_shipping, size: 18),
          label: const Text('พิมพ์ใบส่งของ'),
          onPressed: () async {
            final cust = await loadOrderCustomer();
            await ReceiptService().printDeliveryNote(
              orderId: orderId,
              items: items,
              customer: cust,
              discount: double.tryParse(order['discount']?.toString() ?? '') ?? 0.0,
              remark: order['notes']?.toString() ?? order['note']?.toString(),
            );
          },
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo),
          icon: const Icon(Icons.receipt_long, size: 18, color: Colors.white),
          label: const Text('ออก/พิมพ์ ใบส่งของ/ใบกำกับภาษี',
              style: TextStyle(color: Colors.white)),
          onPressed: () async {
            final cust = await loadOrderCustomer();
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
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('ปิด')),
      ],
    ),
  );
}
