import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class DeliverySummaryCards extends StatelessWidget {
  final int pendingCount;
  final double pendingAmount;
  final int shippingCount;
  final double shippingAmount;
  final int completedCount;
  final double completedAmount;
  final double totalAmount;
  final double totalFuelCost;
  final double totalDistance;
  final int missingDistanceCount;
  final String selectedStatusFilter; // 'ALL', 'PENDING', 'SHIPPING', 'COMPLETED'
  final ValueChanged<String> onStatusFilterChanged;

  const DeliverySummaryCards({
    super.key,
    required this.pendingCount,
    required this.pendingAmount,
    required this.shippingCount,
    required this.shippingAmount,
    required this.completedCount,
    required this.completedAmount,
    required this.totalAmount,
    required this.totalFuelCost,
    required this.totalDistance,
    required this.missingDistanceCount,
    required this.selectedStatusFilter,
    required this.onStatusFilterChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final moneyFormat = NumberFormat('#,##0.00');

    final totalJobs = pendingCount + shippingCount + completedCount;

    return Container(
      color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // 1. Pending (รอส่ง)
              _InteractiveSummaryCard(
                label: 'รอการจัดส่ง',
                value: '$pendingCount งาน',
                subtitle: '฿${moneyFormat.format(pendingAmount)}',
                icon: Icons.hourglass_empty,
                color: Colors.orange.shade800,
                isSelected: selectedStatusFilter == 'PENDING',
                onTap: () {
                  onStatusFilterChanged(
                    selectedStatusFilter == 'PENDING' ? 'ALL' : 'PENDING',
                  );
                },
              ),
              const SizedBox(width: 10),

              // 2. Shipping (กำลังส่ง)
              _InteractiveSummaryCard(
                label: 'กำลังจัดส่ง',
                value: '$shippingCount งาน',
                subtitle: '฿${moneyFormat.format(shippingAmount)}',
                icon: Icons.local_shipping,
                color: Colors.blue.shade700,
                isSelected: selectedStatusFilter == 'SHIPPING',
                onTap: () {
                  onStatusFilterChanged(
                    selectedStatusFilter == 'SHIPPING' ? 'ALL' : 'SHIPPING',
                  );
                },
              ),
              const SizedBox(width: 10),

              // 3. Completed (เสร็จสิ้น)
              _InteractiveSummaryCard(
                label: 'จัดส่งเสร็จสิ้น',
                value: '$completedCount งาน',
                subtitle: '฿${moneyFormat.format(completedAmount)}',
                icon: Icons.check_circle_outline,
                color: Colors.green.shade700,
                isSelected: selectedStatusFilter == 'COMPLETED',
                onTap: () {
                  onStatusFilterChanged(
                    selectedStatusFilter == 'COMPLETED' ? 'ALL' : 'COMPLETED',
                  );
                },
              ),
              const SizedBox(width: 10),

              // 4. Total Amount (ยอดเงินรวม)
              _InteractiveSummaryCard(
                label: 'ยอดเงินรวมทั้งหมด',
                value: '฿${moneyFormat.format(totalAmount)}',
                subtitle: 'รวม $totalJobs งาน',
                icon: Icons.payments_outlined,
                color: Colors.teal.shade700,
                large: true,
                isSelected: selectedStatusFilter == 'ALL',
                onTap: () => onStatusFilterChanged('ALL'),
              ),
              const SizedBox(width: 10),

              // 5. Fuel & Distance (ค่าน้ำมันรวม)
              _InteractiveSummaryCard(
                label: 'ค่าน้ำมันรวม',
                value: '฿${moneyFormat.format(totalFuelCost)}',
                subtitle: 'ระยะทาง ${moneyFormat.format(totalDistance)} กม.',
                icon: Icons.local_gas_station_outlined,
                color: Colors.deepOrange.shade700,
                isSelected: false,
                onTap: null,
              ),
            ],
          ),

          // Missing distance alert banner
          if (missingDistanceCount > 0) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.orange.shade50,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.orange.shade200),
              ),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded, size: 16, color: Colors.orange.shade800),
                  const SizedBox(width: 6),
                  Text(
                    'พบ $missingDistanceCount งานที่ยังไม่ได้บันทึกระยะทางขนส่ง (ระบบจะไม่สามารถคำนวณค่าน้ำมันสำหรับงานเหล่านี้ได้)',
                    style: TextStyle(fontSize: 12, color: Colors.orange.shade900),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _InteractiveSummaryCard extends StatelessWidget {
  final String label;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color color;
  final bool isSelected;
  final bool large;
  final VoidCallback? onTap;

  const _InteractiveSummaryCard({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.isSelected,
    this.large = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: isSelected
                  ? color.withValues(alpha: 0.16)
                  : color.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isSelected ? color : color.withValues(alpha: 0.28),
                width: isSelected ? 2.0 : 1.0,
              ),
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: color.withValues(alpha: 0.2),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              children: [
                Icon(icon, color: color, size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              label,
                              style: TextStyle(
                                color: color,
                                fontSize: 12,
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isSelected)
                            Icon(Icons.check_circle, size: 14, color: color),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        value,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: large ? 17 : 16,
                          color: Colors.black87,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey.shade700,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
