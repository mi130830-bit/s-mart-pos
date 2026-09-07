import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../models/online_order_model.dart';
import 'online_order_badges.dart';
import 'online_order_items_table.dart';

class OnlineOrderCard extends StatelessWidget {
  final OnlineOrder order;
  final NumberFormat currencyFormat;
  final DateFormat dateFormat;
  final VoidCallback onTransferToPos;
  final ValueChanged<String> onUpdateStatus;
  final VoidCallback onCancelOrder;
  final VoidCallback onDeleteOrder;

  const OnlineOrderCard({
    super.key,
    required this.order,
    required this.currencyFormat,
    required this.dateFormat,
    required this.onTransferToPos,
    required this.onUpdateStatus,
    required this.onCancelOrder,
    required this.onDeleteOrder,
  });

  Future<void> _callPhone(String phone) async {
    final cleanPhone = phone.replaceAll(RegExp(r'[^0-9]'), '');
    final uri = Uri.parse('tel:$cleanPhone');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  Future<void> _openMap(String location) async {
    final mapUrl = location.startsWith('http')
        ? location
        : 'https://www.google.com/maps?q=${Uri.encodeComponent(location)}';
    final uri = Uri.parse(mapUrl);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: order.isPending
              ? const Color(0xFFFCD34D)
              : const Color(0xFFE2E8F0),
          width: order.isPending ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: order.isPending
                  ? const Color(0xFFFFFBEB)
                  : const Color(0xFFF8FAFC),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(11)),
              border:
                  const Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
            ),
            child: Row(
              children: [
                OnlineOrderStatusBadge(status: order.status),
                const SizedBox(width: 10),
                Text(
                  order.orderNumber,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Color(0xFF1E293B),
                  ),
                ),
                const Spacer(),
                Icon(Icons.access_time, size: 14, color: Colors.grey.shade600),
                const SizedBox(width: 4),
                Text(
                  dateFormat.format(order.createdAt),
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),

          // Order Body
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Customer & Delivery Info Row
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Customer info
                    Expanded(
                      flex: 4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.person,
                                  size: 18, color: Color(0xFF059669)),
                              const SizedBox(width: 6),
                              Text(
                                order.customerName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              if (order.lineDisplayName.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Text(
                                  '(LINE: ${order.lineDisplayName})',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Icon(Icons.phone,
                                  size: 16, color: Color(0xFF64748B)),
                              const SizedBox(width: 6),
                              SelectableText(
                                order.customerPhone.isNotEmpty
                                    ? order.customerPhone
                                    : 'ไม่ระบุเบอร์',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: Color(0xFF2563EB),
                                ),
                              ),
                              if (order.customerPhone.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                InkWell(
                                  onTap: () => _callPhone(order.customerPhone),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEFF6FF),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                          color: const Color(0xFFBFDBFE)),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.call,
                                            size: 12, color: Color(0xFF2563EB)),
                                        SizedBox(width: 4),
                                        Text('โทร',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: Color(0xFF2563EB),
                                              fontWeight: FontWeight.bold,
                                            )),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Delivery Type & Address
                    Expanded(
                      flex: 6,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          OnlineOrderDeliveryBadge(
                            isDelivery: order.isDelivery,
                            gpsLocation: order.gpsLocation,
                            onOpenMap: order.gpsLocation.isNotEmpty
                                ? () => _openMap(order.gpsLocation)
                                : null,
                          ),
                          if (order.deliveryAddress.isNotEmpty &&
                              order.isDelivery) ...[
                            const SizedBox(height: 6),
                            Text(
                              '📍 ${order.deliveryAddress}',
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF334155),
                              ),
                            ),
                          ],
                          if (order.notes.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              '📝 หมายเหตุ: ${order.notes}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontStyle: FontStyle.italic,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                          // Special Notices
                          if (order.notes.contains('🎨') ||
                              order.notes.contains('สั่งผสมสี')) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE0F2FE),
                                borderRadius: BorderRadius.circular(6),
                                border:
                                    Border.all(color: const Color(0xFF38BDF8)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.color_lens,
                                      size: 16, color: Color(0xFF0369A1)),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '🎨 มีรายการสั่งผสมสี Beger Cool 2in1 (โปรดโทรแจ้งราคาลูกค้า: ${order.customerPhone})',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF0369A1),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (order.notes.contains('เมทัลชีท') ||
                              order.notes.contains('สั่งตัด') ||
                              order.items
                                  .any((i) => i.name.contains('เมทัลชีท'))) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFF7ED),
                                borderRadius: BorderRadius.circular(6),
                                border:
                                    Border.all(color: const Color(0xFFFDBA74)),
                              ),
                              child: const Row(
                                children: [
                                  Icon(Icons.construction,
                                      size: 16, color: Color(0xFFC2410C)),
                                  SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '🔨 มีรายการสั่งตัดเมทัลชีทตามขนาด (โปรดตรวจสอบความยาวและจำนวนแผ่นก่อนตัด)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFFC2410C),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),

                const Divider(height: 24),

                // Items Table
                OnlineOrderItemsTable(
                  order: order,
                  currencyFormat: currencyFormat,
                ),

                const Divider(height: 24),

                // Actions Footer
                Row(
                  children: [
                    if (order.isPending) ...[
                      ElevatedButton.icon(
                        onPressed: onTransferToPos,
                        icon: const Icon(Icons.check_circle_outline, size: 18),
                        label: const Text('ยืนยันออเดอร์',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            )),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF059669),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (order.isConfirmed && order.isDelivery) ...[
                      OutlinedButton.icon(
                        onPressed: () => onUpdateStatus('DISPATCHED'),
                        icon: const Icon(Icons.local_shipping,
                            size: 16, color: Color(0xFFD97706)),
                        label: const Text('จัดของขึ้นรถ (Dispatched)',
                            style: TextStyle(
                              color: Color(0xFFD97706),
                              fontWeight: FontWeight.bold,
                            )),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Color(0xFFFDE68A)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    const Spacer(),
                    if (!order.isCancelled && !order.isCompleted)
                      TextButton.icon(
                        onPressed: onCancelOrder,
                        icon: const Icon(Icons.cancel_outlined,
                            size: 16, color: Colors.red),
                        label: const Text('ยกเลิก',
                            style: TextStyle(color: Colors.red)),
                      ),
                    if (order.isCancelled || order.isCompleted)
                      TextButton.icon(
                        onPressed: onDeleteOrder,
                        icon: Icon(Icons.delete_outline,
                            size: 16, color: Colors.grey.shade600),
                        label: Text('ลบถาวร',
                            style: TextStyle(color: Colors.grey.shade700)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
