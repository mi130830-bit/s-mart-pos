import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../services/alert_service.dart';
import 'delivery_display_item.dart';

class DeliveryRecordsTable extends StatelessWidget {
  final List<DeliveryDisplayItem> items;
  final bool isLoading;
  final VoidCallback onChangeDateRange;
  final void Function(DeliveryDisplayItem) onAssignVehicle;
  final void Function(int) onViewOrderDetails;
  final void Function(int) onEditOrderInPos;
  final void Function(DeliveryDisplayItem) onDeleteJob;

  const DeliveryRecordsTable({
    super.key,
    required this.items,
    required this.isLoading,
    required this.onChangeDateRange,
    required this.onAssignVehicle,
    required this.onViewOrderDetails,
    required this.onEditOrderInPos,
    required this.onDeleteJob,
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (items.isEmpty) {
      return DeliveryEmptyState(onChangeDateRange: onChangeDateRange);
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      itemBuilder: (context, index) {
        return _buildJobCard(context, items[index]);
      },
    );
  }

  Widget _buildJobCard(BuildContext context, DeliveryDisplayItem item) {
    final dateFormat = DateFormat('dd/MM/yyyy HH:mm');
    final moneyFormat = NumberFormat('#,##0.00');

    final dateStr = item.dateTime != null ? dateFormat.format(item.dateTime!) : '-';
    final isPickup = item.jobType == 'pickup' || item.jobType == 'customer_pickup';
    final missingDistance = !item.isActive && item.distanceKm == 0.0;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: item.statusColor.withValues(alpha: 0.35),
          width: 1.5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Top Bar: Status + Order # + Type + Date + Amount ──
            Row(
              children: [
                // Status Badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: item.statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: item.statusColor.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(item.statusIcon, size: 14, color: item.statusColor),
                      const SizedBox(width: 5),
                      Text(
                        item.statusLabel,
                        style: TextStyle(
                          color: item.statusColor,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),

                // Order Number Badge
                if (item.orderId > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: Text(
                      '#บิล ${item.orderId}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: Colors.black87,
                      ),
                    ),
                  ),
                const SizedBox(width: 8),

                // Job Type Chip
                Icon(
                  isPickup ? Icons.storefront : Icons.local_shipping_outlined,
                  size: 16,
                  color: Colors.grey.shade600,
                ),
                const SizedBox(width: 4),
                Text(
                  isPickup ? 'รับหน้าร้าน' : 'จัดส่งสินค้า',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                ),

                const Spacer(),

                // Date Time
                Icon(Icons.schedule, size: 14, color: Colors.grey.shade500),
                const SizedBox(width: 4),
                Text(
                  dateStr,
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
                const SizedBox(width: 14),

                // Amount
                Text(
                  '฿${moneyFormat.format(item.totalAmount)}',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: Colors.green.shade800,
                  ),
                ),
              ],
            ),

            const Divider(height: 16),

            // ── Middle Section: Customer Info & Logistics Info ───
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Left Column: Customer & Delivery Details
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _infoRow(
                        Icons.person_outline,
                        'ลูกค้า',
                        item.customerName,
                        bold: true,
                      ),
                      if (item.customerPhone.isNotEmpty)
                        _infoRow(
                          Icons.phone_outlined,
                          'เบอร์โทร',
                          item.customerPhone,
                        ),
                      if (item.customerAddress.isNotEmpty)
                        _infoRow(
                          Icons.location_on_outlined,
                          'ที่อยู่',
                          item.customerAddress,
                        ),
                    ],
                  ),
                ),

                const SizedBox(width: 16),

                // Right Column: Driver, Vehicle, Distance & Fuel Cost
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _infoRow(
                        Icons.person_search_outlined,
                        'คนขับ',
                        item.driverName.isEmpty ? 'ยังไม่ระบุคนขับ' : item.driverName,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            Icon(Icons.directions_car_outlined, size: 14, color: Colors.grey.shade600),
                            const SizedBox(width: 5),
                            Text('รถ: ', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                            Text(
                              item.vehiclePlate.isEmpty ? 'ไม่ระบุ' : item.vehiclePlate,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              onTap: () => onAssignVehicle(item),
                              borderRadius: BorderRadius.circular(12),
                              child: const Padding(
                                padding: EdgeInsets.all(2),
                                child: Icon(Icons.edit, size: 14, color: Colors.indigo),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (item.distanceKm > 0)
                        _infoRow(
                          Icons.route_outlined,
                          'ระยะทาง',
                          '${item.distanceKm.toStringAsFixed(2)} กม.',
                        ),
                      if (item.fuelCost > 0)
                        _infoRow(
                          Icons.local_gas_station_outlined,
                          'ค่าน้ำมัน',
                          '฿${moneyFormat.format(item.fuelCost)}',
                        ),
                    ],
                  ),
                ),
              ],
            ),

            // ── Items Detail Box (If available from Cloud) ────────
            if (item.details.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.inventory_2_outlined, size: 15, color: Colors.grey.shade700),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'รายการสินค้า: ${item.details}',
                        style: const TextStyle(fontSize: 12, color: Colors.black87),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // ── Note (If present) ─────────────────────────────────
            if (item.note.isNotEmpty && item.note != '-') ...[
              const SizedBox(height: 6),
              _infoRow(Icons.notes_outlined, 'หมายเหตุ', item.note),
            ],

            // ── GPS Link & Actions Bar ────────────────────────────
            const SizedBox(height: 10),
            Row(
              children: [
                // GPS Google Maps Box
                if (item.locationUrl.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.blue.shade100),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.map_outlined, size: 16, color: Colors.blue.shade700),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () async {
                            final url = Uri.parse(item.locationUrl);
                            if (await canLaunchUrl(url)) {
                              await launchUrl(url, mode: LaunchMode.externalApplication);
                            }
                          },
                          child: Text(
                            'เปิด Google Maps',
                            style: TextStyle(
                              color: Colors.blue.shade700,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: item.locationUrl));
                            AlertService.show(context: context, message: 'คัดลอกพิกัดแล้ว', type: 'success');
                          },
                          child: Row(
                            children: [
                              Icon(Icons.copy_outlined, size: 13, color: Colors.grey.shade600),
                              const SizedBox(width: 2),
                              Text('คัดลอก', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                const Spacer(),

                // Action 1: Edit in POS (Only for Active Pending/Preparing)
                if (item.isActive && (item.rawStatus == 'pending' || item.rawStatus == 'preparing' || item.rawStatus == 'accepted')) ...[
                  OutlinedButton.icon(
                    onPressed: item.orderId > 0 ? () => onEditOrderInPos(item.orderId) : null,
                    icon: const Icon(Icons.edit_note, size: 16),
                    label: const Text('แก้ไขรายการใน POS', style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.orange.shade800,
                      side: BorderSide(color: Colors.orange.shade400),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],

                // Action 2: View Order Items Bill (for all completed or active with orderId)
                if (item.orderId > 0) ...[
                  OutlinedButton.icon(
                    onPressed: () => onViewOrderDetails(item.orderId),
                    icon: const Icon(Icons.receipt_long, size: 16, color: Colors.teal),
                    label: const Text('ดูบิลขาย', style: TextStyle(fontSize: 12, color: Colors.teal)),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: Colors.teal.shade300),
                      backgroundColor: Colors.teal.shade50,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],

                // Action 3: Assign Vehicle
                OutlinedButton.icon(
                  onPressed: () => onAssignVehicle(item),
                  icon: const Icon(Icons.directions_car, size: 16, color: Colors.indigo),
                  label: const Text('เลือกรถ', style: TextStyle(fontSize: 12, color: Colors.indigo)),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: Colors.indigo.shade200),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                const SizedBox(width: 6),

                // Action 4: Delete Job
                IconButton(
                  onPressed: () => onDeleteJob(item),
                  icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                  tooltip: 'ลบงาน',
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.red.shade50,
                    padding: const EdgeInsets.all(6),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),

            // Warning Banner for Missing Distance
            if (missingDistance) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.orange.shade200),
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, size: 14, color: Colors.orange.shade800),
                    const SizedBox(width: 6),
                    Text(
                      'ยังไม่มีระยะทาง — กรุณากรอก "ระยะทางจัดส่ง" ในข้อมูลลูกค้า "${item.customerName}"',
                      style: TextStyle(fontSize: 11, color: Colors.orange.shade900),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 14, color: Colors.grey.shade500),
          const SizedBox(width: 5),
          Text(
            '$label: ',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                color: Colors.black87,
              ),
              overflow: TextOverflow.ellipsis,
              maxLines: 2,
            ),
          ),
        ],
      ),
    );
  }
}

class DeliveryEmptyState extends StatelessWidget {
  final VoidCallback onChangeDateRange;

  const DeliveryEmptyState({
    super.key,
    required this.onChangeDateRange,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.indigo.shade50,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.local_shipping_outlined,
              size: 64,
              color: Colors.indigo.shade300,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'ไม่พบรายการจัดส่งตามเงื่อนไขที่เลือก',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'ลองปรับเปลี่ยนคำค้นหา สถานะ หรือช่วงวันที่เลือก',
            style: TextStyle(
              color: Colors.grey,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onChangeDateRange,
            icon: const Icon(Icons.date_range, size: 16),
            label: const Text('เปลี่ยนช่วงวันที่'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.indigo,
              side: const BorderSide(color: Colors.indigo),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
