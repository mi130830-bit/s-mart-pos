import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../models/online_order_model.dart';

class OnlineOrderItemsTable extends StatelessWidget {
  final OnlineOrder order;
  final NumberFormat currencyFormat;

  const OnlineOrderItemsTable({
    super.key,
    required this.order,
    required this.currencyFormat,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Items Table Container
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: const [
                    Expanded(
                        flex: 6,
                        child: Text('รายการสินค้า',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF64748B)))),
                    Expanded(
                        flex: 2,
                        child: Text('จำนวน',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF64748B)))),
                    Expanded(
                        flex: 2,
                        child: Text('ราคา/หน่วย',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF64748B)))),
                    Expanded(
                        flex: 2,
                        child: Text('รวม',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF64748B)))),
                  ],
                ),
              ),
              const Divider(height: 1),
              ...order.items.map((it) => Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                            flex: 6,
                            child: Text(it.name,
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600))),
                        Expanded(
                            flex: 2,
                            child: Text(it.quantity.toStringAsFixed(0),
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 13))),
                        Expanded(
                            flex: 2,
                            child: Text(
                                it.price <= 0
                                    ? 'รอราคา'
                                    : '฿${currencyFormat.format(it.price)}',
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                    fontSize: 12,
                                    color: it.price <= 0
                                        ? const Color(0xFFD97706)
                                        : Colors.black87,
                                    fontWeight: it.price <= 0
                                        ? FontWeight.bold
                                        : FontWeight.normal))),
                        Expanded(
                            flex: 2,
                            child: Text(
                                it.subtotal <= 0
                                    ? 'รอเช็คราคา'
                                    : '฿${currencyFormat.format(it.subtotal)}',
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                    fontSize: 12,
                                    color: it.subtotal <= 0
                                        ? const Color(0xFFD97706)
                                        : Colors.black87,
                                    fontWeight: FontWeight.bold))),
                      ],
                    ),
                  )),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Price Summary
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  children: [
                    const Text('ยอดสินค้า: ',
                        style:
                            TextStyle(fontSize: 13, color: Color(0xFF64748B))),
                    Text(
                      '฿${currencyFormat.format(order.totalAmount)}',
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                if (order.isDelivery) ...[
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Text('ค่าจัดส่ง: ',
                          style: TextStyle(
                              fontSize: 13, color: Color(0xFF64748B))),
                      Text(
                        order.deliveryFee == 0
                            ? '🟢 ฟรี'
                            : '฿${currencyFormat.format(order.deliveryFee)}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: order.deliveryFee == 0
                              ? const Color(0xFF059669)
                              : Colors.black87,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Text('ยอดสุทธิ: ',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F172A))),
                    Text(
                      '฿${currencyFormat.format(order.grandTotal)}',
                      style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF059669)),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
