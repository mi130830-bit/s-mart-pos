import 'package:flutter/material.dart';

class OnlineOrderFilterTabs extends StatelessWidget {
  final String selectedFilter;
  final int pendingCount;
  final ValueChanged<String> onFilterSelected;

  const OnlineOrderFilterTabs({
    super.key,
    required this.selectedFilter,
    required this.pendingCount,
    required this.onFilterSelected,
  });

  @override
  Widget build(BuildContext context) {
    final filters = [
      {'key': 'ALL', 'label': 'ทั้งหมด'},
      {'key': 'PENDING', 'label': 'รอตรวจสอบ', 'badge': pendingCount},
      {'key': 'CONFIRMED', 'label': 'ยืนยันแล้ว'},
      {'key': 'DISPATCHED', 'label': 'กำลังจัดส่ง'},
      {'key': 'COMPLETED', 'label': 'สำเร็จ'},
      {'key': 'CANCELLED', 'label': 'ยกเลิก'},
    ];

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: filters.map((f) {
            final isSelected = selectedFilter == f['key'];
            final badgeCount = f['badge'] as int? ?? 0;

            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      f['label'] as String,
                      style: TextStyle(
                        fontWeight:
                            isSelected ? FontWeight.bold : FontWeight.normal,
                        color:
                            isSelected ? Colors.white : const Color(0xFF475569),
                      ),
                    ),
                    if (badgeCount > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: isSelected ? Colors.white : Colors.red,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          badgeCount.toString(),
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: isSelected
                                ? const Color(0xFF059669)
                                : Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                selected: isSelected,
                selectedColor: const Color(0xFF059669),
                backgroundColor: const Color(0xFFF1F5F9),
                onSelected: (_) => onFilterSelected(f['key'] as String),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}
